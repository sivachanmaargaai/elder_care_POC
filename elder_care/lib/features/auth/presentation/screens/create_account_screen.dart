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
import '../../data/repositories/auth_api_repository.dart';
import '../../domain/entities/registration_draft.dart';
import '../widgets/auth_header.dart';
import 'otp_verification_screen.dart';
import 'verify_email_screen.dart';

class CreateAccountScreen extends StatefulWidget {
  final AuthRepository authRepository;

  const CreateAccountScreen({super.key, required this.authRepository});

  @override
  State<CreateAccountScreen> createState() => _CreateAccountScreenState();
}

class _CreateAccountScreenState extends State<CreateAccountScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _mobileController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _emailController = TextEditingController();
  bool get _realRegistration => widget.authRepository is AuthApiRepository;

  bool _acceptedTerms = false;
  bool _hasSubmitted = false;
  bool _isLoading = false;

  String? _requestError;

  @override
  void dispose() {
    _nameController.dispose();
    _mobileController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _createAccount() async {
    if (_isLoading) return;

    setState(() {
      _hasSubmitted = true;
      _requestError = null;
    });

    final validForm = _formKey.currentState!.validate();

    if (!validForm || !_acceptedTerms) {
      return;
    }

    FocusScope.of(context).unfocus();

    final fullName = _nameController.text.trim();
    final mobileNumber = _mobileController.text.trim();
    final password = _passwordController.text;
    final repository = widget.authRepository;

    if (_realRegistration) {
      final draft = RegistrationDraft(
        fullName: fullName,
        mobileNumber: mobileNumber,
        email: _emailController.text.trim().toLowerCase(),
        password: password,
      );
      setState(() => _isLoading = true);
      try {
        await repository.requestOtp(mobileNumber);
        if (!mounted) {
          draft.clearSecrets();
          return;
        }
        var continued = false;
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (otpContext) => OtpVerificationScreen(
              authRepository: repository,
              mobileNumber: mobileNumber,
              onContinue: () {
                continued = true;
                Navigator.of(
                  otpContext,
                ).pushReplacementNamed(AppRoutes.familySetup, arguments: draft);
              },
            ),
          ),
        );
        if (!continued) draft.clearSecrets();
      } on AuthException catch (error) {
        draft.clearSecrets();
        if (mounted) setState(() => _requestError = error.message);
      } catch (_) {
        draft.clearSecrets();
        if (mounted) {
          setState(
            () => _requestError = 'Unable to start registration. Please retry.',
          );
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      await repository.requestOtp(mobileNumber);

      if (!mounted) return;

      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (mobileOtpContext) => OtpVerificationScreen(
            authRepository: repository,
            mobileNumber: mobileNumber,
            onContinue: () {
              Navigator.of(mobileOtpContext).pushReplacement<void, void>(
                MaterialPageRoute<void>(
                  builder: (emailContext) => VerifyEmailScreen(
                    onSendOtp: (enteredEmail) async {
                      final email = enteredEmail.trim().toLowerCase();
                      await repository.requestEmailOtp(email);
                      if (!emailContext.mounted) return;
                      await Navigator.of(emailContext).push<void>(
                        MaterialPageRoute<void>(
                          builder: (emailOtpContext) => OtpVerificationScreen(
                            authRepository: repository,
                            emailAddress: email,
                            onVerified: () => repository.createAccount(
                              fullName: fullName,
                              mobileNumber: mobileNumber,
                              email: email,
                              password: password,
                              acceptedTerms: true,
                            ),
                            onContinue: () {
                              Navigator.of(
                                emailOtpContext,
                              ).pushNamedAndRemoveUntil(
                                AppRoutes.familySetup,
                                (_) => false,
                                arguments: fullName,
                              );
                            },
                            successMessage:
                                'Account created successfully. '
                                'You can now sign in with your password.',
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
      );
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() => _requestError = error.message);
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _requestError =
            'Unable to start mobile verification. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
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
            title: 'Create your account',
            subtitle: 'Set up your family care space in a few steps.',
          ),
          const SizedBox(height: AppSpacing.xxl),
          Form(
            key: _formKey,
            autovalidateMode: _hasSubmitted
                ? AutovalidateMode.onUserInteraction
                : AutovalidateMode.disabled,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  label: 'FULL NAME',
                  hint: 'Enter your full name',
                  controller: _nameController,
                  enabled: !_isLoading,
                  keyboardType: TextInputType.name,
                  textInputAction: TextInputAction.next,
                  validator: AppValidators.fullName,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  label: 'MOBILE NUMBER',
                  hint: 'Enter mobile number',
                  controller: _mobileController,
                  enabled: !_isLoading,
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
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_realRegistration) ...[
                  AppTextField(
                    label: 'EMAIL ADDRESS',
                    hint: 'Enter your email address',
                    controller: _emailController,
                    enabled: !_isLoading,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    validator: AppValidators.email,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
                AppTextField(
                  label: 'Create password',
                  hint: _realRegistration
                      ? 'At least 12 characters'
                      : 'At least 8 characters',
                  controller: _passwordController,
                  enabled: !_isLoading,
                  isPassword: true,
                  keyboardType: TextInputType.visiblePassword,
                  textInputAction: TextInputAction.next,
                  validator: (value) {
                    if (_realRegistration) {
                      if (value == null ||
                          value.length < 12 ||
                          value.length > 128) {
                        return 'Password must contain 12 to 128 characters.';
                      }
                      return null;
                    }
                    return AppValidators.password(value);
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  label: 'Confirm password',
                  hint: 'Re-enter your password',
                  controller: _confirmPasswordController,
                  enabled: !_isLoading,
                  isPassword: true,
                  keyboardType: TextInputType.visiblePassword,
                  textInputAction: TextInputAction.done,
                  validator: (value) {
                    return AppValidators.confirmPassword(
                      value,
                      _passwordController.text,
                    );
                  },
                  onSubmitted: (_) => _createAccount(),
                ),
                const SizedBox(height: AppSpacing.sm),
                CheckboxListTile(
                  value: _acceptedTerms,
                  onChanged: _isLoading
                      ? null
                      : (value) {
                          setState(() {
                            _acceptedTerms = value ?? false;
                          });
                        },
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'I agree to the Terms of Service and Privacy Policy.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                if (_hasSubmitted && !_acceptedTerms) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      'Please accept the Terms of Service and Privacy Policy.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                if (_requestError != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _requestError!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  text: 'Create account',
                  isLoading: _isLoading,
                  onPressed: _createAccount,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.xs,
            children: [
              Text(
                'Already have an account?',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              TextButton(
                onPressed: _isLoading
                    ? null
                    : () => Navigator.of(context).pop(),
                child: const Text('Sign in'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxl),
          Text(
            _realRegistration
                ? 'Your account and profiles will be saved after family setup.'
                : 'Prototype only: verified demo accounts are kept in memory until the app restarts.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
