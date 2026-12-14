import 'package:flutter/material.dart';

import '../../../../core/constants/app_spacing.dart';
import '../../../../core/utils/app_validators.dart';
import '../../../../shared/layouts/auth_layout.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_logo.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../widgets/auth_header.dart';

class VerifyEmailScreen extends StatefulWidget {
  final String initialEmail;
  final Future<void> Function(String email)? onSendOtp;

  const VerifyEmailScreen({super.key, this.initialEmail = '', this.onSendOtp});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  bool _hasSubmitted = false;
  bool _isLoading = false;
  bool _hasError = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    if (_isLoading) return;
    setState(() {
      _hasSubmitted = true;
      _hasError = false;
      _message = null;
    });
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    final emailAddress = _emailController.text.trim();
    final onSendOtp = widget.onSendOtp;
    if (onSendOtp == null) {
      setState(() {
        _message =
            'Email address validated. '
            'Email OTP verification will be connected next. '
            'No email has been sent.';
      });
      return;
    }

    setState(() => _isLoading = true);
    try {
      await onSendOtp(emailAddress);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _message = 'Unable to request the verification code. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AuthLayout(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppLogo(),
          const SizedBox(height: AppSpacing.xxxl),
          const AuthHeader(
            title: 'Verify Your Email',
            subtitle: 'Enter your email address to receive an OTP.',
            showBackButton: true,
          ),
          const SizedBox(height: AppSpacing.xxl),
          Form(
            key: _formKey,
            autovalidateMode: _hasSubmitted
                ? AutovalidateMode.onUserInteraction
                : AutovalidateMode.disabled,
            child: Semantics(
              label: 'Email address',
              child: AppTextField(
                label: 'EMAIL ADDRESS',
                hint: 'Enter email address',
                controller: _emailController,
                enabled: !_isLoading,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                validator: AppValidators.email,
                onSubmitted: (_) => _sendOtp(),
                onChanged: (_) {
                  if (_message != null) {
                    setState(() {
                      _message = null;
                      _hasError = false;
                    });
                  }
                },
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          AppButton(
            text: 'Send OTP',
            isLoading: _isLoading,
            onPressed: _sendOtp,
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Email verification uses a 6-digit code.',
            style: theme.textTheme.bodySmall,
          ),
          if (_message != null) ...[
            const SizedBox(height: AppSpacing.lg),
            Semantics(
              liveRegion: true,
              child: Text(
                _message!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: _hasError ? colors.error : colors.onSurface,
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Prototype only. No verification email is sent.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
