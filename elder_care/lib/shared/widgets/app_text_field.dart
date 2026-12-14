import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_spacing.dart';

class AppTextField extends StatefulWidget {
  final String? label;
  final String? hint;
  final TextEditingController? controller;
  final TextInputType keyboardType;
  final TextInputAction? textInputAction;
  final GlobalKey<FormFieldState<String>>? fieldKey;

  final bool isPassword;
  final bool enabled;
  final bool readOnly;
  final bool autofocus;

  final int? maxLength;
  final int maxLines;

  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final Widget? prefix;

  final FocusNode? focusNode;

  final List<TextInputFormatter>? inputFormatters;

  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;

  const AppTextField({
    super.key,
    this.label,
    this.hint,
    this.controller,
    this.keyboardType = TextInputType.text,
    this.textInputAction,
    this.isPassword = false,
    this.enabled = true,
    this.readOnly = false,
    this.autofocus = false,
    this.maxLength,
    this.maxLines = 1,
    this.prefixIcon,
    this.suffixIcon,
    this.prefix,
    this.focusNode,
    this.inputFormatters,
    this.validator,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.fieldKey,
  });

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  bool _obscureText = true;

  void _togglePasswordVisibility() {
    setState(() {
      _obscureText = !_obscureText;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Field label
        if (widget.label != null) ...[
          Text(
            widget.label!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),

          const SizedBox(height: AppSpacing.sm),
        ],

        // Input field
        TextFormField(
          key: widget.fieldKey,
          controller: widget.controller,
          focusNode: widget.focusNode,

          keyboardType: widget.keyboardType,
          textInputAction: widget.textInputAction,

          enabled: widget.enabled,
          readOnly: widget.readOnly,
          autofocus: widget.autofocus,

          obscureText: widget.isPassword && _obscureText,

          maxLength: widget.maxLength,
          maxLines: widget.isPassword ? 1 : widget.maxLines,

          autocorrect: !widget.isPassword,
          enableSuggestions: !widget.isPassword,

          inputFormatters: widget.inputFormatters,

          validator: widget.validator,
          onChanged: widget.onChanged,
          onFieldSubmitted: widget.onSubmitted,
          onTap: widget.onTap,

          cursorColor: colors.primary,

          style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurface),

          decoration: InputDecoration(
            hintText: widget.hint,
            counterText: '',

            prefix: widget.prefix,
            prefixIcon: widget.prefixIcon,

            suffixIcon: widget.isPassword
                ? IconButton(
                    tooltip: _obscureText ? 'Show password' : 'Hide password',
                    onPressed: widget.enabled
                        ? _togglePasswordVisibility
                        : null,
                    icon: Icon(
                      _obscureText
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: colors.onSurfaceVariant,
                      size: 20,
                    ),
                  )
                : widget.suffixIcon,

            errorMaxLines: 2,
          ),
        ),
      ],
    );
  }
}
