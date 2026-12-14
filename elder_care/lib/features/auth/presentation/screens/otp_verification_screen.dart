import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/utils/app_validators.dart';
import '../../../../shared/layouts/auth_layout.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_logo.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../data/repositories/auth_api_repository.dart';
import '../../data/repositories/auth_repository_impl.dart';
import '../widgets/auth_header.dart';
import '../widgets/otp_code_input.dart';

class OtpVerificationScreen extends StatefulWidget {
  final AuthRepository authRepository;
  final String mobileNumber;
  final String? emailAddress;
  final Future<void> Function()? onVerified;
  final VoidCallback? onLoginVerified;
  final VoidCallback? onContinue;
  final String successMessage;

  const OtpVerificationScreen({
    super.key,
    required this.authRepository,
    this.mobileNumber = '',
    this.emailAddress,
    this.onVerified,
    this.onLoginVerified,
    this.onContinue,
    this.successMessage = 'Verification successful',
  }) : assert(
         (emailAddress == null && mobileNumber != '') ||
             (emailAddress != null && emailAddress != '' && mobileNumber == ''),
         'Provide either a mobile number or an email address.',
       );

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen>
    with WidgetsBindingObserver {
  Timer? _timer;
  late DateTime _resendAt;
  int _secondsRemaining = AppConstants.otpResendSeconds;
  int _inputVersion = 0;
  int _cooldownLimit = AppConstants.otpResendSeconds;
  String _code = '';
  String? _error;
  String? _notice;
  bool _isVerifying = false;
  bool _isResending = false;
  bool _verified = false;

  bool get _busy => _isVerifying || _isResending;

  bool get _isEmail => widget.emailAddress != null;
  AuthApiRepository? get _api => widget.authRepository is AuthApiRepository
      ? widget.authRepository as AuthApiRepository
      : null;

  String? get _demoCode {
    final repository = widget.authRepository;
    if (_verified || repository is! AuthRepositoryImpl) return null;
    return _isEmail
        ? repository.emailDemoCode(widget.emailAddress!)
        : repository.mobileDemoCode(widget.mobileNumber);
  }

  String get _contactLabel {
    if (!_isEmail) {
      return '${AppConstants.countryCode} ${widget.mobileNumber}';
    }
    final email = widget.emailAddress!;
    final at = email.indexOf('@');
    if (at <= 0) return email;
    return '${email.substring(0, 1)}***${email.substring(at)}';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startCooldown();
  }

  void _startCooldown([int? seconds]) {
    _timer?.cancel();
    _cooldownLimit =
        seconds ??
        _api?.otpChallenge?.retryAfter ??
        AppConstants.otpResendSeconds;
    _secondsRemaining = _cooldownLimit;
    _resendAt = DateTime.now().add(Duration(seconds: _secondsRemaining));
    if (_secondsRemaining > 0) _runTimer();
  }

  void _runTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _secondsRemaining--);
      if (_secondsRemaining <= 0) timer.cancel();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _verified) return;
    _timer?.cancel();
    final remaining =
        (_resendAt.difference(DateTime.now()).inMilliseconds / 1000).ceil();
    setState(() => _secondsRemaining = remaining.clamp(0, _cooldownLimit));
    if (_secondsRemaining > 0) _runTimer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_busy || _verified) return;
    final validation = AppValidators.otp(_code);
    setState(() {
      _error = validation;
      _notice = null;
    });
    if (validation != null) return;

    FocusScope.of(context).unfocus();
    setState(() => _isVerifying = true);
    try {
      final accepted = _isEmail
          ? await widget.authRepository.verifyEmailOtp(
              widget.emailAddress!,
              _code,
            )
          : await widget.authRepository.verifyOtp(widget.mobileNumber, _code);
      if (!mounted) return;

      if (!accepted) {
        setState(() => _error = 'Incorrect OTP. Please try again.');
        return;
      }

      final onVerified = widget.onVerified;
      if (onVerified != null) {
        await onVerified();
      }
      if (!mounted) return;

      final onContinue = widget.onContinue;
      if (onContinue != null) {
        _timer?.cancel();
        setState(() => _verified = true);
        onContinue();
        return;
      }

      final onLoginVerified = widget.onLoginVerified;
      if (onVerified == null && onLoginVerified != null) {
        _timer?.cancel();
        onLoginVerified();
        return;
      }

      setState(() {
        _verified = true;
        _notice = widget.successMessage;
        _timer?.cancel();
      });
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = 'Unable to complete verification. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  Future<void> _resend() async {
    if (_busy || _verified || _secondsRemaining > 0) return;
    setState(() {
      _isResending = true;
      _error = null;
      _notice = null;
    });
    try {
      if (_isEmail) {
        await widget.authRepository.requestEmailOtp(widget.emailAddress!);
      } else {
        await widget.authRepository.requestOtp(widget.mobileNumber);
      }
      if (!mounted) return;
      setState(() {
        _code = '';
        _inputVersion++;
        _notice = _api != null
            ? 'A new verification code was requested.'
            : _isEmail
            ? 'Demo code reset. No email has been sent.'
            : 'Demo code reset. No SMS has been sent.';
        _startCooldown();
      });
    } on AuthApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        if (error.retryAfter != null) _startCooldown(error.retryAfter);
      });
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Unable to resend OTP. Please try again.');
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final minutes = (_secondsRemaining ~/ 60).toString().padLeft(2, '0');
    final seconds = (_secondsRemaining % 60).toString().padLeft(2, '0');
    final countdown = '$minutes:$seconds';
    final demoCode = _demoCode;

    return AuthLayout(
      footer: demoCode == null
          ? null
          : Semantics(
              liveRegion: true,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(AppSpacing.sm),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(
                    'Demo OTP: $demoCode',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                ),
              ),
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppLogo(),
          const SizedBox(height: AppSpacing.xxxl),
          AuthHeader(
            title: 'OTP Verification',
            subtitle: _isEmail
                ? 'Enter the 6-digit code for your email address.'
                : 'Enter the 6-digit code for your mobile number.',
            showBackButton: true,
            onBack: _verified
                ? () => Navigator.of(context).popUntil((route) => route.isFirst)
                : null,
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            children: [
              Text(
                _contactLabel,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextButton(
                onPressed: _busy || _verified
                    ? null
                    : () => Navigator.of(context).pop(),
                child: Text(_isEmail ? 'Change Email' : 'Change Number'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Enter verification code', style: theme.textTheme.titleSmall),
          const SizedBox(height: AppSpacing.md),
          OtpCodeInput(
            key: ValueKey(_inputVersion),
            enabled: !_busy && !_verified,
            onChanged: (code) => setState(() {
              _code = code;
              _error = null;
            }),
            onSubmitted: _verify,
          ),
          if (_api?.otpChallenge?.debugCode != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Development code: ${_api!.otpChallenge!.debugCode}. No SMS was sent.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          if (!_verified)
            Text(
              _secondsRemaining > 0
                  ? 'Resend code in $countdown'
                  : 'You can resend the code now.',
              style: theme.textTheme.bodySmall,
            ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            text: 'Verify & Continue',
            isLoading: _isVerifying,
            isDisabled: _isResending || _verified,
            onPressed: _verify,
          ),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text("Didn't receive the code?"),
              TextButton(
                onPressed: _secondsRemaining == 0 && !_busy && !_verified
                    ? _resend
                    : null,
                child: Text(_isResending ? 'Resending…' : 'Resend OTP'),
              ),
            ],
          ),
          if (_notice != null) ...[
            const SizedBox(height: AppSpacing.md),
            Semantics(
              liveRegion: true,
              child: Text(_notice!, style: theme.textTheme.bodyMedium),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          if (_verified && widget.onVerified != null)
            TextButton(
              onPressed: () {
                Navigator.of(context).popUntil((route) => route.isFirst);
              },
              child: const Text('Back to Sign in'),
            ),
          Text(
            _api != null
                ? 'Mobile verification does not sign you in. Complete registration to create your account.'
                : _isEmail
                ? 'Demo only. No email is sent and no signed-in session is created.'
                : 'Demo only. No SMS is sent and no signed-in session is created.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
