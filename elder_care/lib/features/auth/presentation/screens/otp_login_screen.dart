import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/routes/app_routes.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/utils/app_validators.dart';
import '../../../../shared/layouts/auth_layout.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_logo.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../domain/repositories/auth_repository.dart';
import '../widgets/auth_header.dart';
import 'otp_verification_screen.dart';

class OtpLoginScreen extends StatefulWidget {
  final AuthRepository authRepository;
  final String initialMobileNumber;

  const OtpLoginScreen({
    super.key,
    required this.authRepository,
    this.initialMobileNumber = '',
  });

  @override
  State<OtpLoginScreen> createState() => _OtpLoginScreenState();
}

class _OtpLoginScreenState extends State<OtpLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _mobileController;
  bool _hasSubmitted = false;
  bool _isLoading = false;
  bool _hasError = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _mobileController = TextEditingController(text: widget.initialMobileNumber);
  }

  @override
  void dispose() {
    _mobileController.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    if (_isLoading) return;

    setState(() {
      _hasSubmitted = true;
      _message = null;
      _hasError = false;
    });

    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() => _isLoading = true);

    try {
      await widget.authRepository.requestOtp(_mobileController.text.trim());
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => OtpVerificationScreen(
            authRepository: widget.authRepository,
            mobileNumber: _mobileController.text.trim(),
            onLoginVerified: () {
              if (!mounted) return;
              Navigator.of(context).pushNamedAndRemoveUntil(
                AppRoutes.familyDashboard,
                (route) => false,
              );
            },
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _message = 'Unable to request OTP. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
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
            title: 'Login with OTP',
            subtitle: 'Enter your mobile number to receive an OTP.',
            showBackButton: true,
          ),
          const SizedBox(height: AppSpacing.xxl),
          Form(
            key: _formKey,
            autovalidateMode: _hasSubmitted
                ? AutovalidateMode.onUserInteraction
                : AutovalidateMode.disabled,
            child: Semantics(
              label: 'Mobile number',
              child: AppTextField(
                label: 'MOBILE NUMBER',
                hint: 'Enter mobile number',
                controller: _mobileController,
                enabled: !_isLoading,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                maxLength: AppConstants.mobileNumberLength,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                prefixIcon: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        AppConstants.countryCode,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                validator: AppValidators.mobileNumber,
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
            'Prototype only — requests are simulated. No SMS is sent.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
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
        ],
      ),
    );
  }
}
