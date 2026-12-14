import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/utils/app_validators.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_text_field.dart';

class SignInForm extends StatefulWidget {
  final void Function(String mobileNumber, String password) onSignIn;
  final ValueChanged<String> onContinueWithOtp;
  final VoidCallback onForgotPassword;
  final VoidCallback onCreateAccount;

  const SignInForm({
    super.key,
    required this.onSignIn,
    required this.onContinueWithOtp,
    required this.onForgotPassword,
    required this.onCreateAccount,
  });

  @override
  State<SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<SignInForm> {
  final _formKey = GlobalKey<FormState>();
  final _mobileFieldKey = GlobalKey<FormFieldState<String>>();

  final _mobileController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();

  bool _hasSubmitted = false;

  @override
  void dispose() {
    _mobileController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _signIn() {
    setState(() {
      _hasSubmitted = true;
    });

    if (!_formKey.currentState!.validate()) {
      return;
    }

    FocusScope.of(context).unfocus();

    widget.onSignIn(_mobileController.text.trim(), _passwordController.text);
  }

  void _continueWithOtp() {
    // OTP login validates the mobile number only.
    // A password is not required for this alternative.
    if (!_mobileFieldKey.currentState!.validate()) {
      return;
    }

    FocusScope.of(context).unfocus();

    widget.onContinueWithOtp(_mobileController.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Form(
      key: _formKey,
      autovalidateMode: _hasSubmitted
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: 'Mobile number',
            child: AppTextField(
              fieldKey: _mobileFieldKey,
              label: 'MOBILE NUMBER',
              hint: 'Enter mobile number',
              controller: _mobileController,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              maxLength: AppConstants.mobileNumberLength,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(
                  AppConstants.mobileNumberLength,
                ),
              ],
              prefixIcon: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AppConstants.countryCode,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Text(
                      '|',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.outline,
                      ),
                    ),
                  ],
                ),
              ),
              validator: AppValidators.mobileNumber,
              onSubmitted: (_) => _passwordFocus.requestFocus(),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            label: 'Password',
            child: AppTextField(
              label: 'PASSWORD',
              hint: 'Enter your password',
              controller: _passwordController,
              focusNode: _passwordFocus,
              isPassword: true,
              keyboardType: TextInputType.visiblePassword,
              textInputAction: TextInputAction.done,
              validator: AppValidators.password,
              onSubmitted: (_) => _signIn(),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: widget.onForgotPassword,
              child: const Text('Forgot password?'),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(text: 'Sign in', onPressed: _signIn),
          const SizedBox(height: AppSpacing.xl),
          Row(
            children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Text(
                  'OR CONTINUE WITH',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const Expanded(child: Divider()),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          AppButton(
            text: 'Continue with OTP',
            type: AppButtonType.secondary,
            onPressed: _continueWithOtp,
          ),
          const SizedBox(height: AppSpacing.xl),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.xs,
            children: [
              Text(
                'New to Elder Care?',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              TextButton(
                onPressed: widget.onCreateAccount,
                child: const Text('Create account'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
