import 'package:flutter/material.dart';

import '../../../../core/constants/app_spacing.dart';
import '../../../../shared/layouts/auth_layout.dart';
import '../../../../shared/widgets/app_logo.dart';
import '../../domain/repositories/auth_repository.dart';
import '../widgets/auth_header.dart';
import '../widgets/sign_in_form.dart';
import 'create_account_screen.dart';
import 'otp_login_screen.dart';
import '../../../../app/routes/app_routes.dart';

class SignInScreen extends StatefulWidget {
  final AuthRepository authRepository;
  final bool passwordLoginOnly;

  const SignInScreen({
    super.key,
    required this.authRepository,
    this.passwordLoginOnly = false,
  });

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  bool _isSigningIn = false;

  void _showNotice(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.of(context);

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _signIn(String mobileNumber, String password) async {
    if (_isSigningIn) return;

    setState(() => _isSigningIn = true);

    try {
      final accepted = await widget.authRepository.signInWithPassword(
        mobileNumber: mobileNumber,
        password: password,
      );

      if (!mounted) return;

      if (!accepted) {
        _showNotice(context, 'Incorrect mobile number or password.');
        return;
      }

      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(AppRoutes.familyDashboard, (route) => false);
    } on AuthException catch (error) {
      if (!mounted) return;
      _showNotice(context, error.message);
    } catch (_) {
      if (!mounted) return;

      _showNotice(context, 'Unable to sign in. Please try again.');
    } finally {
      if (mounted) {
        setState(() => _isSigningIn = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthLayout(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppLogo(),
          const SizedBox(height: AppSpacing.xxxl),
          const AuthHeader(
            title: 'Welcome back',
            subtitle: 'Sign in to care for the people who matter.',
          ),
          const SizedBox(height: AppSpacing.xxl),
          if (_isSigningIn) ...[
            const LinearProgressIndicator(semanticsLabel: 'Signing in'),
            const SizedBox(height: AppSpacing.lg),
          ],
          AbsorbPointer(
            absorbing: _isSigningIn,
            child: ExcludeFocus(
              excluding: _isSigningIn,
              child: SignInForm(
                onSignIn: _signIn,
                onContinueWithOtp: (mobileNumber) {
                  if (widget.passwordLoginOnly) {
                    _showNotice(
                      context,
                      'Real OTP login will be connected next. '
                      'Please use your password.',
                    );
                    return;
                  }
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => OtpLoginScreen(
                        authRepository: widget.authRepository,
                        initialMobileNumber: mobileNumber,
                      ),
                    ),
                  );
                },
                onForgotPassword: () {
                  _showNotice(
                    context,
                    'The password recovery screen is not connected yet.',
                  );
                },
                onCreateAccount: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => CreateAccountScreen(
                        authRepository: widget.authRepository,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
