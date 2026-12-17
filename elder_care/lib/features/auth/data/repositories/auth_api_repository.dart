import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
import '../../../onboarding/domain/family_setup.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/registration_draft.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/refresh_token_store.dart';

class AuthApiException extends AuthException {
  final int? statusCode;
  final int? retryAfter;
  const AuthApiException(super.message, {this.statusCode, this.retryAfter});
  bool get requiresVerification =>
      statusCode == 400 && message.contains('Phone number verification');
}

class OtpChallenge {
  final int retryAfter;
  final int expiresIn;
  final String? debugCode;
  const OtpChallenge({
    required this.retryAfter,
    required this.expiresIn,
    this.debugCode,
  });
}

class AccountCreatedException extends AuthException {
  const AccountCreatedException()
    : super(
        'Your account was created, but the session could not be confirmed. Please sign in to continue.',
      );
}

class AuthApiRepository extends ChangeNotifier implements AuthRepository {
  final http.Client _client;
  final Uri _baseUri;
  final RefreshTokenStore _tokens;
  final DateTime Function() _now;
  final bool _showDebugOtp;
  AuthSession? _session;
  OtpChallenge? otpChallenge;
  String? _verifiedPhone;
  String? _verificationId;
  Future<void>? _refreshing;
  bool _loggingOut = false;
  bool _disposed = false;
  int _sessionEpoch = 0;
  AuthApiRepository({
    http.Client? client,
    Uri? baseUri,
    RefreshTokenStore? tokenStore,
    DateTime Function()? now,
    bool? showDebugOtp,
  }) : _client = client ?? http.Client(),
       _baseUri = baseUri ?? ApiConfig.apiBaseUri,
       _tokens =
           tokenStore ??
           SecureRefreshTokenStore(server: baseUri ?? ApiConfig.apiBaseUri),
       _now = now ?? DateTime.now,
       _showDebugOtp = showDebugOtp ?? (kDebugMode || ApiConfig.showDebugOtp);
  AuthSession? get session => _session;
  int get sessionGeneration => _sessionEpoch;

  /// Rebuild the request on a 401 so multipart bodies can be sent again safely.
  /// Never retries network failures or server errors on mutating requests.
  Future<http.Response> sendAuthenticated(
    http.BaseRequest Function(Uri baseUri, String accessToken) build, {
    Duration timeout = const Duration(seconds: 120),
  }) async {
    if (_loggingOut || _session == null) {
      throw const AuthApiException('Please sign in again.', statusCode: 401);
    }
    final epoch = _sessionEpoch;
    if (!_session!.accessTokenExpiresAt.isAfter(
      _now().toUtc().add(const Duration(seconds: 30)),
    )) {
      await refreshSession();
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      final current = _session;
      if (_loggingOut || epoch != _sessionEpoch || current == null) {
        throw const AuthApiException('Please sign in again.', statusCode: 401);
      }
      final response = await (() async {
        final streamed = await _client.send(
          build(_baseUri, current.accessToken),
        );
        return http.Response.fromStream(streamed);
      })().timeout(timeout);
      if (_loggingOut || epoch != _sessionEpoch || _session == null) {
        throw const AuthApiException('Please sign in again.', statusCode: 401);
      }
      if (response.statusCode != 401) return response;
      if (attempt == 1) {
        await _clearSession();
        throw const AuthApiException(
          'Your session expired. Please sign in again.',
          statusCode: 401,
        );
      }
      // Another request may already have rotated the same access token.
      if (_session!.accessToken == current.accessToken) await refreshSession();
    }
    throw const AuthApiException('Please sign in again.', statusCode: 401);
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? accessToken,
  }) async {
    try {
      final headers = {
        'Accept': 'application/json',
        if (body != null) 'Content-Type': 'application/json',
        if (accessToken != null) 'Authorization': 'Bearer $accessToken',
      };
      final uri = _baseUri.resolve(path);
      final response =
          await (method == 'GET'
                  ? _client.get(uri, headers: headers)
                  : _client.post(
                      uri,
                      headers: headers,
                      body: body == null ? null : jsonEncode(body),
                    ))
              .timeout(const Duration(seconds: 15));
      Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        decoded = null;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final detail = decoded is Map ? decoded['detail'] : null;
        String message;
        if (response.statusCode >= 500) {
          message = 'The server is temporarily unavailable. Please try again.';
        } else if (detail is String) {
          message = detail;
        } else if (detail is List) {
          message = detail
              .whereType<Map>()
              .map((item) => item['msg'])
              .whereType<String>()
              .take(3)
              .join('\n');
        } else {
          message = 'Request failed (HTTP ${response.statusCode}).';
        }
        final retry =
            int.tryParse(response.headers['retry-after'] ?? '') ??
            (response.statusCode == 429 && detail is String
                ? int.tryParse(
                    RegExp(
                          r'wait (\d+) seconds',
                        ).firstMatch(detail)?.group(1) ??
                        '',
                  )
                : null);
        throw AuthApiException(
          message.isEmpty ? 'Please check the entered details.' : message,
          statusCode: response.statusCode,
          retryAfter: retry,
        );
      }
      if (decoded is! Map<String, dynamic>) {
        throw const AuthException(
          'The server returned an unexpected response.',
        );
      }
      return decoded;
    } on TimeoutException {
      throw const AuthException(
        'Request timed out. Check your connection and try again.',
      );
    } on http.ClientException {
      throw const AuthException(
        'Cannot connect to the server. Please check your connection.',
      );
    }
  }

  Future<void> _writeToken(String token) async {
    try {
      await _tokens.write(token);
    } catch (_) {
      // Do not fall back to plaintext or retry a superseded refresh token.
      try {
        await _request('POST', 'auth/logout', body: {'refresh_token': token});
      } catch (_) {
        /* Best effort revocation. */
      }
      try {
        await _tokens.delete();
      } catch (_) {
        /* Report storage failure below. */
      }
      _session = null;
      _changed();
      throw const AuthException(
        'Unable to save the session securely. Please sign in again.',
      );
    }
  }

  Future<void> _clearSession() async {
    _sessionEpoch++;
    _session = null;
    try {
      await _tokens.delete();
    } catch (_) {
      throw const AuthException(
        'Unable to clear saved session data. Please retry.',
      );
    } finally {
      _changed();
    }
  }

  Future<AuthSession> _verifySession(AuthSession candidate) async {
    final user = await _request(
      'GET',
      'auth/me',
      accessToken: candidate.accessToken,
    );
    final verified = AuthSession.fromJson({
      'user': user,
      'tokens': {
        'access_token': candidate.accessToken,
        'refresh_token': candidate.refreshToken,
        'expires_in': 1,
        'token_type': 'bearer',
      },
    });
    if (verified.userId != candidate.userId) {
      throw const AuthException(
        'The server returned a different user. Please sign in again.',
      );
    }
    return AuthSession(
      userId: verified.userId,
      fullName: verified.fullName,
      email: verified.email,
      phoneNumber: verified.phoneNumber,
      accessToken: candidate.accessToken,
      refreshToken: candidate.refreshToken,
      accessTokenExpiresAt: candidate.accessTokenExpiresAt,
    );
  }

  Future<void> _acceptSession(Map<String, dynamic> response) async {
    AuthSession candidate;
    try {
      candidate = AuthSession.fromJson(response);
    } on FormatException {
      throw const AuthException('The server returned an invalid session.');
    }
    await _writeToken(candidate.refreshToken);
    final verified = await _verifySession(candidate);
    _sessionEpoch++;
    _session = verified;
    _changed();
  }

  @override
  Future<bool> signInWithPassword({
    required String mobileNumber,
    required String password,
  }) async {
    try {
      final response = await _request(
        'POST',
        'auth/login',
        body: {'identifier': mobileNumber.trim(), 'password': password},
      );
      try {
        await _acceptSession(response);
      } on AuthApiException catch (error) {
        if (error.statusCode == 401) {
          await _clearSession();
          throw const AuthException(
            'The session could not be verified. Please sign in again.',
          );
        }
        rethrow;
      }
      return true;
    } on AuthApiException catch (error) {
      if (error.statusCode == 401) return false;
      rethrow;
    }
  }

  Future<bool> restoreSession() async {
    if (_session != null) return true;
    String? saved;
    try {
      saved = await _tokens.read();
    } catch (_) {
      throw const AuthException(
        'Unable to read the saved session. Please retry.',
      );
    }
    if (saved == null) return false;
    try {
      await refreshSession();
      return true;
    } on AuthApiException catch (error) {
      if (error.statusCode == 401) return false;
      rethrow;
    }
  }

  Future<void> refreshSession() async {
    if (_loggingOut) throw const AuthException('Sign out is in progress.');
    final pending = _refreshing;
    if (pending != null) return pending;
    final operation = _refreshSession();
    _refreshing = operation;
    try {
      await operation;
    } finally {
      _refreshing = null;
    }
  }

  Future<void> _refreshSession() async {
    final epoch = _sessionEpoch;
    try {
      final raw = await _tokens.read();
      if (raw == null) {
        throw const AuthApiException('Please sign in again.', statusCode: 401);
      }
      final tokens = await _request(
        'POST',
        'auth/refresh',
        body: {'refresh_token': raw},
      );
      final access = tokens['access_token'];
      final refresh = tokens['refresh_token'];
      final expires = tokens['expires_in'];
      if (access is! String ||
          access.isEmpty ||
          refresh is! String ||
          refresh.isEmpty ||
          expires is! int ||
          expires <= 0 ||
          tokens['token_type'] != 'bearer') {
        throw const AuthException(
          'The server returned invalid session tokens. Please sign in again.',
        );
      }
      // Preserve rotation before another network request can fail.
      await _writeToken(refresh);
      final user = await _request('GET', 'auth/me', accessToken: access);
      if (_loggingOut || epoch != _sessionEpoch) return;
      _session = AuthSession.fromJson({'user': user, 'tokens': tokens});
      _changed();
    } on AuthApiException catch (error) {
      if (error.statusCode == 401) await _clearSession();
      rethrow;
    } on FormatException {
      throw const AuthException('The server returned invalid user details.');
    }
  }

  Future<void> loadCurrentUser() async {
    if (_loggingOut) throw const AuthException('Sign out is in progress.');
    if (_session == null) throw const AuthException('Please sign in again.');
    if (!_session!.accessTokenExpiresAt.isAfter(
      _now().toUtc().add(const Duration(seconds: 30)),
    )) {
      await refreshSession();
      return;
    }
    final epoch = _sessionEpoch;
    try {
      final verified = await _verifySession(_session!);
      if (_loggingOut || epoch != _sessionEpoch) return;
      _session = verified;
      _changed();
    } on AuthApiException catch (error) {
      if (_loggingOut || epoch != _sessionEpoch) return;
      if (error.statusCode != 401) rethrow;
      await refreshSession();
    } on FormatException {
      throw const AuthException('The server returned invalid user details.');
    }
  }

  Future<void> logout() async {
    _loggingOut = true;
    _sessionEpoch++;
    try {
      try {
        await _refreshing;
      } on AuthException {
        /* Revoke the latest stored token below. */
      }
      final raw = await _tokens.read();
      if (raw != null) {
        try {
          await _request('POST', 'auth/logout', body: {'refresh_token': raw});
        } on AuthApiException catch (error) {
          if (error.statusCode != 401) rethrow;
        }
      }
      await _clearSession();
    } finally {
      _loggingOut = false;
    }
  }

  @override
  Future<void> requestOtp(String mobileNumber) async {
    final response = await _request(
      'POST',
      'auth/send-otp',
      body: {'phone_number': mobileNumber.trim(), 'purpose': 'registration'},
    );
    final retry = response['retry_after'];
    final expires = response['expires_in'];
    if (response['success'] != true ||
        retry is! int ||
        retry < 0 ||
        expires is! int ||
        expires <= 0) {
      throw const AuthException('The server returned invalid OTP information.');
    }
    _verifiedPhone = null;
    _verificationId = null;
    otpChallenge = OtpChallenge(
      retryAfter: retry,
      expiresIn: expires,
      debugCode: _showDebugOtp && response['debug_otp'] is String
          ? response['debug_otp'] as String
          : null,
    );
  }

  @override
  Future<bool> verifyOtp(String mobileNumber, String code) async {
    final response = await _request(
      'POST',
      'auth/verify-otp',
      body: {
        'phone_number': mobileNumber.trim(),
        'otp': code,
        'purpose': 'registration',
      },
    );
    final proof = response['verification_id'];
    if (response['verified'] != true || proof is! String || proof.isEmpty) {
      throw const AuthException('Mobile verification could not be completed.');
    }
    _verifiedPhone = mobileNumber.trim();
    _verificationId = proof;
    return true;
  }

  Future<void> register({
    required RegistrationDraft draft,
    required CareMode mode,
    required List<FamilyProfile> profiles,
    required Map<String, String> abha,
  }) async {
    if (_verificationId == null ||
        _verifiedPhone != draft.mobileNumber.trim()) {
      throw const AuthApiException(
        'Phone number verification is required. Please verify again.',
        statusCode: 400,
      );
    }
    final payload = draft.toJson(
      verificationId: _verificationId!,
      mode: mode,
      profiles: profiles,
      abha: abha,
    );
    final response = await _request('POST', 'auth/register', body: payload);
    _verificationId = null;
    _verifiedPhone = null;
    draft.clearSecrets();
    try {
      await _acceptSession(response);
    } on AuthException {
      throw const AccountCreatedException();
    }
  }

  @override
  Future<void> requestEmailOtp(String email) async =>
      throw const AuthException('Email OTP is not supported by this backend.');
  @override
  Future<bool> verifyEmailOtp(String email, String code) async =>
      throw const AuthException('Email OTP is not supported by this backend.');
  @override
  Future<void> createAccount({
    required String fullName,
    required String mobileNumber,
    required String email,
    required String password,
    required bool acceptedTerms,
  }) async => throw const AuthException(
    'Complete family setup to submit registration.',
  );
  @override
  void dispose() {
    _disposed = true;
    _session = null;
    _client.close();
    super.dispose();
  }
}
