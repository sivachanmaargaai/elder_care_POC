import 'dart:async';
import 'dart:convert';
import 'package:elder_care/features/auth/data/repositories/auth_api_repository.dart';
import 'package:elder_care/features/auth/domain/entities/registration_draft.dart';
import 'package:elder_care/features/auth/domain/repositories/auth_repository.dart';
import 'package:elder_care/features/onboarding/domain/family_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'support/auth_api_fakes.dart';

final baseUri = Uri.parse('http://localhost:8000/api/v1/');
RegistrationDraft draft() => RegistrationDraft(
  fullName: 'Demo User',
  mobileNumber: '9000000001',
  email: 'demo@example.com',
  password: 'DemoPassword123',
);
List<FamilyProfile> profiles() => [
  FamilyProfile(
    relationship: 'Myself',
    name: 'Demo User',
    dateOfBirth: DateTime(1990, 1, 2),
    gender: 'Male',
    bloodGroup: 'O+',
    conditions: 'Asthma, Diabetes',
    allergies: 'Pollen; Dust',
  ),
];

void main() {
  test(
    'A delayed profile response cannot restore a session after logout',
    () async {
      final store = MemoryRefreshTokens();
      var delay = false;
      final barrier = Completer<void>();
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: store,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/login')) {
            return apiResponse(apiLogin());
          }
          if (request.url.path.endsWith('/logout')) {
            return apiResponse({'message': 'Logged out'});
          }
          if (delay) await barrier.future;
          return apiResponse(apiUser());
        }),
      );
      addTearDown(repo.dispose);
      await repo.signInWithPassword(
        mobileNumber: '9000000001',
        password: 'DemoPassword123',
      );
      delay = true;
      final profileRequest = repo.loadCurrentUser();
      await Future<void>.delayed(Duration.zero);
      await repo.logout();
      barrier.complete();
      await profileRequest;
      expect(repo.session, isNull);
      expect(store.value, isNull);
    },
  );

  test(
    'Failed secure writes revoke the new session and never publish a signed-in user',
    () async {
      final store = MemoryRefreshTokens()..failWrite = true;
      var revoked = false;
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: store,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/login')) {
            return apiResponse(apiLogin());
          }
          if (request.url.path.endsWith('/logout')) {
            revoked = true;
            return apiResponse({'message': 'Revoked'});
          }
          return apiResponse(apiUser());
        }),
      );
      addTearDown(repo.dispose);
      await expectLater(
        repo.signInWithPassword(
          mobileNumber: '9000000001',
          password: 'DemoPassword123',
        ),
        throwsA(isA<AuthException>()),
      );
      expect(repo.session, isNull);
      expect(store.value, isNull);
      expect(revoked, isTrue);
    },
  );

  test(
    'A committed registration with a failed /me response is not submitted twice',
    () async {
      final store = MemoryRefreshTokens();
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: store,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/send-otp')) {
            return apiResponse({
              'success': true,
              'retry_after': 60,
              'expires_in': 300,
            });
          }
          if (request.url.path.endsWith('/verify-otp')) {
            return apiResponse({
              'verified': true,
              'verification_id': 'verified-phone-proof',
            });
          }
          if (request.url.path.endsWith('/register')) {
            return apiResponse(apiLogin(), 201);
          }
          return apiResponse({'detail': 'Unavailable'}, 503);
        }),
      );
      addTearDown(repo.dispose);
      final registration = draft();
      await repo.requestOtp('9000000001');
      await repo.verifyOtp('9000000001', '123456');
      await expectLater(
        repo.register(
          draft: registration,
          mode: CareMode.myself,
          profiles: profiles(),
          abha: {},
        ),
        throwsA(isA<AccountCreatedException>()),
      );
      expect(store.value, 'refresh-1');
      expect(repo.session, isNull);
      expect(
        () => registration.toJson(
          verificationId: 'x',
          mode: CareMode.myself,
          profiles: profiles(),
          abha: {},
        ),
        throwsStateError,
      );
    },
  );

  test(
    'OTP throttling preserves server retry timing and never fakes delivery',
    () async {
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: MemoryRefreshTokens(),
        client: MockClient(
          (_) async => apiResponse({
            'detail': 'Please wait 47 seconds before requesting another OTP.',
          }, 429),
        ),
      );
      addTearDown(repo.dispose);
      await expectLater(
        repo.requestOtp('9000000001'),
        throwsA(
          isA<AuthApiException>().having(
            (error) => error.retryAfter,
            'retryAfter',
            47,
          ),
        ),
      );
      expect(repo.otpChallenge, isNull);
    },
  );

  test(
    'Password login verifies bearer /me and stores only the refresh token',
    () async {
      final store = MemoryRefreshTokens();
      final calls = <String>[];
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: store,
        client: MockClient((request) async {
          calls.add('${request.method} ${request.url.path}');
          if (request.url.path.endsWith('/login')) {
            expect(jsonDecode(request.body), {
              'identifier': '9000000001',
              'password': 'DemoPassword123',
            });
            return apiResponse(apiLogin());
          }
          expect(request.headers['Authorization'], 'Bearer access-1');
          return apiResponse(apiUser(name: 'Verified Backend User'));
        }),
      );
      addTearDown(repo.dispose);
      expect(
        await repo.signInWithPassword(
          mobileNumber: '9000000001',
          password: 'DemoPassword123',
        ),
        isTrue,
      );
      expect(repo.session!.fullName, 'Verified Backend User');
      expect(store.writes, ['refresh-1']);
      expect(calls, ['POST /api/v1/auth/login', 'GET /api/v1/auth/me']);
    },
  );

  test(
    'Wrong credentials and server failures never create a mock session',
    () async {
      for (final status in [401, 503]) {
        final store = MemoryRefreshTokens();
        final repo = AuthApiRepository(
          baseUri: baseUri,
          tokenStore: store,
          client: MockClient(
            (_) async => apiResponse({'detail': 'Unavailable'}, status),
          ),
        );
        if (status == 401) {
          expect(
            await repo.signInWithPassword(
              mobileNumber: '9000000001',
              password: 'WrongPassword',
            ),
            isFalse,
          );
        } else {
          await expectLater(
            repo.signInWithPassword(
              mobileNumber: '9000000001',
              password: 'DemoPassword123',
            ),
            throwsA(isA<AuthException>()),
          );
        }
        expect(repo.session, isNull);
        expect(store.value, isNull);
        repo.dispose();
      }
    },
  );

  test(
    'Concurrent expired access requests rotate refresh exactly once',
    () async {
      final store = MemoryRefreshTokens();
      final barrier = Completer<void>();
      var refreshCount = 0;
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: store,
        now: () => DateTime.now().add(const Duration(hours: 1)),
        client: MockClient((request) async {
          if (request.url.path.endsWith('/login')) {
            return apiResponse(apiLogin());
          }
          if (request.url.path.endsWith('/refresh')) {
            refreshCount++;
            expect(jsonDecode(request.body)['refresh_token'], 'refresh-1');
            await barrier.future;
            return apiResponse(apiTokens(2));
          }
          return apiResponse(apiUser());
        }),
      );
      addTearDown(repo.dispose);
      await repo.signInWithPassword(
        mobileNumber: '9000000001',
        password: 'DemoPassword123',
      );
      final first = repo.loadCurrentUser();
      final second = repo.loadCurrentUser();
      await Future<void>.delayed(Duration.zero);
      barrier.complete();
      await Future.wait([first, second]);
      expect(refreshCount, 1);
      expect(store.value, 'refresh-2');
      expect(repo.session!.accessToken, 'access-2');
    },
  );

  test(
    'Restart restores via refresh and /me without password storage',
    () async {
      final store = MemoryRefreshTokens('refresh-1');
      final paths = <String>[];
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: store,
        client: MockClient((request) async {
          paths.add(request.url.path);
          return apiResponse(
            request.url.path.endsWith('/refresh') ? apiTokens(2) : apiUser(),
          );
        }),
      );
      addTearDown(repo.dispose);
      expect(await repo.restoreSession(), isTrue);
      expect(store.value, 'refresh-2');
      expect(paths, ['/api/v1/auth/refresh', '/api/v1/auth/me']);
    },
  );

  test(
    'Rejected refresh clears storage; temporary failures preserve it for retry',
    () async {
      for (final status in [401, 503]) {
        final store = MemoryRefreshTokens('refresh-1');
        final repo = AuthApiRepository(
          baseUri: baseUri,
          tokenStore: store,
          client: MockClient(
            (_) async => apiResponse({'detail': 'Session unavailable'}, status),
          ),
        );
        if (status == 401) {
          expect(await repo.restoreSession(), isFalse);
          expect(store.value, isNull);
        } else {
          await expectLater(
            repo.restoreSession(),
            throwsA(isA<AuthException>()),
          );
          expect(store.value, 'refresh-1');
        }
        expect(repo.session, isNull);
        repo.dispose();
      }
    },
  );

  test(
    'Rotated token is retained if /me temporarily fails after rotation',
    () async {
      final store = MemoryRefreshTokens('refresh-1');
      var unavailable = true;
      var version = 1;
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: store,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/refresh')) {
            expect(
              jsonDecode(request.body)['refresh_token'],
              'refresh-$version',
            );
            return apiResponse(apiTokens(++version));
          }
          return unavailable
              ? apiResponse({'detail': 'Unavailable'}, 503)
              : apiResponse(apiUser());
        }),
      );
      addTearDown(repo.dispose);
      await expectLater(repo.restoreSession(), throwsA(isA<AuthException>()));
      expect(store.value, 'refresh-2');
      unavailable = false;
      expect(await repo.restoreSession(), isTrue);
      expect(store.value, 'refresh-3');
    },
  );

  test(
    'Logout revokes the server session then clears stored credentials',
    () async {
      final store = MemoryRefreshTokens();
      var failLogout = true;
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: store,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/login')) {
            return apiResponse(apiLogin());
          }
          if (request.url.path.endsWith('/logout')) {
            expect(jsonDecode(request.body), {'refresh_token': 'refresh-1'});
            return apiResponse({
              'message': 'Logged out',
            }, failLogout ? 503 : 200);
          }
          return apiResponse(apiUser());
        }),
      );
      addTearDown(repo.dispose);
      await repo.signInWithPassword(
        mobileNumber: '9000000001',
        password: 'DemoPassword123',
      );
      await expectLater(repo.logout(), throwsA(isA<AuthException>()));
      expect(store.value, 'refresh-1');
      expect(repo.session, isNotNull);
      failLogout = false;
      await repo.logout();
      expect(store.value, isNull);
      expect(repo.session, isNull);
    },
  );

  test(
    'Registration uses purpose-bound OTP proof and complete onboarding payload',
    () async {
      final store = MemoryRefreshTokens();
      Map<String, dynamic>? submitted;
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: store,
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/send-otp')) {
            expect(jsonDecode(request.body)['purpose'], 'registration');
            return apiResponse({
              'success': true,
              'retry_after': 75,
              'expires_in': 300,
              'debug_otp': '654321',
            });
          }
          if (path.endsWith('/verify-otp')) {
            expect(jsonDecode(request.body)['otp'], '654321');
            return apiResponse({
              'verified': true,
              'verification_id': 'verified-phone-proof',
            });
          }
          if (path.endsWith('/register')) {
            submitted = jsonDecode(request.body) as Map<String, dynamic>;
            return apiResponse(apiLogin(), 201);
          }
          return apiResponse(apiUser());
        }),
      );
      addTearDown(repo.dispose);
      final registration = draft();
      await expectLater(
        repo.register(
          draft: registration,
          mode: CareMode.myself,
          profiles: profiles(),
          abha: {},
        ),
        throwsA(isA<AuthApiException>()),
      );
      await repo.requestOtp('9000000001');
      expect(repo.otpChallenge!.retryAfter, 75);
      await repo.verifyOtp('9000000001', '654321');
      await repo.register(
        draft: registration,
        mode: CareMode.myself,
        profiles: profiles(),
        abha: {'Myself': '1234 5678 9012 34'},
      );
      expect(submitted!['verification_id'], 'verified-phone-proof');
      expect(submitted!['care_type'], 'myself');
      final profile = (submitted!['patient_profiles'] as List).single as Map;
      expect(profile['relationship'], 'self');
      expect(profile['date_of_birth'], '1990-01-02');
      expect(profile['medical_conditions'], ['Asthma', 'Diabetes']);
      expect(profile['allergies'], ['Pollen', 'Dust']);
      expect(profile['abha_number'], '12345678901234');
      expect(store.value, 'refresh-1');
      expect(
        () => registration.toJson(
          verificationId: 'x',
          mode: CareMode.myself,
          profiles: profiles(),
          abha: {},
        ),
        throwsStateError,
      );
    },
  );

  test(
    'Expired registration proof retains the draft for re-verification',
    () async {
      var expire = true;
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: MemoryRefreshTokens(),
        client: MockClient((request) async {
          if (request.url.path.endsWith('/send-otp')) {
            return apiResponse({
              'success': true,
              'retry_after': 60,
              'expires_in': 300,
            });
          }
          if (request.url.path.endsWith('/verify-otp')) {
            return apiResponse({
              'verified': true,
              'verification_id': 'verified-phone-proof',
            });
          }
          if (request.url.path.endsWith('/register')) {
            return expire
                ? apiResponse({
                    'detail':
                        'Phone number verification is missing, expired, or already used. Please verify again.',
                  }, 400)
                : apiResponse(apiLogin(), 201);
          }
          return apiResponse(apiUser());
        }),
      );
      addTearDown(repo.dispose);
      final registration = draft();
      await repo.requestOtp('9000000001');
      await repo.verifyOtp('9000000001', '123456');
      await expectLater(
        repo.register(
          draft: registration,
          mode: CareMode.myself,
          profiles: profiles(),
          abha: {},
        ),
        throwsA(
          isA<AuthApiException>().having(
            (error) => error.requiresVerification,
            'requiresVerification',
            true,
          ),
        ),
      );
      expect(repo.session, isNull);
      expire = false;
      await repo.requestOtp('9000000001');
      await repo.verifyOtp('9000000001', '654321');
      await repo.register(
        draft: registration,
        mode: CareMode.myself,
        profiles: profiles(),
        abha: {},
      );
      expect(repo.session, isNotNull);
    },
  );

  test(
    'Email verification never silently succeeds against an absent endpoint',
    () async {
      final repo = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: MemoryRefreshTokens(),
        client: MockClient(
          (_) async => throw StateError('No endpoint should be called'),
        ),
      );
      addTearDown(repo.dispose);
      await expectLater(
        repo.requestEmailOtp('demo@example.com'),
        throwsA(isA<AuthException>()),
      );
      await expectLater(
        repo.verifyEmailOtp('demo@example.com', '123456'),
        throwsA(isA<AuthException>()),
      );
    },
  );

  test(
    'requestOtp keeps debugCode only when debug OTP display is enabled',
    () async {
      final responsePayload = {
        'success': true,
        'retry_after': 60,
        'expires_in': 300,
        'debug_otp': '654321',
      };
      final hidden = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: MemoryRefreshTokens(),
        showDebugOtp: false,
        client: MockClient((_) async => apiResponse(responsePayload)),
      );
      addTearDown(hidden.dispose);
      await hidden.requestOtp('9000000001');
      expect(hidden.otpChallenge!.debugCode, isNull);

      final shown = AuthApiRepository(
        baseUri: baseUri,
        tokenStore: MemoryRefreshTokens(),
        showDebugOtp: true,
        client: MockClient((_) async => apiResponse(responsePayload)),
      );
      addTearDown(shown.dispose);
      await shown.requestOtp('9000000001');
      expect(shown.otpChallenge!.debugCode, '654321');
    },
  );
}
