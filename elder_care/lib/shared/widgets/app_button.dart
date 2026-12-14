import 'package:flutter/material.dart';

import '../../core/constants/app_dimensions.dart';

enum AppButtonType { primary, secondary, outlined, text }

class AppButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final AppButtonType type;
  final bool isLoading;
  final bool isDisabled;
  final bool fullWidth;
  final IconData? icon;
  final double? height;

  const AppButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.type = AppButtonType.primary,
    this.isLoading = false,
    this.isDisabled = false,
    this.fullWidth = true,
    this.icon,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final disabled = isDisabled || isLoading || onPressed == null;

    final callback = disabled ? null : onPressed;

    final foregroundColor = switch (type) {
      AppButtonType.primary => colors.onPrimary,
      AppButtonType.secondary => colors.onSecondary,
      AppButtonType.outlined => colors.primary,
      AppButtonType.text => colors.primary,
    };

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppDimensions.buttonRadius),
    );

    final Widget content = isLoading
        ? SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: foregroundColor,
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          );

    final Widget button;

    switch (type) {
      case AppButtonType.primary:
        button = ElevatedButton(
          onPressed: callback,
          style: ElevatedButton.styleFrom(
            backgroundColor: colors.primary,
            foregroundColor: colors.onPrimary,
            disabledBackgroundColor: isLoading
                ? colors.primary
                : colors.onSurface.withValues(alpha: 0.12),
            elevation: 0,
            shape: shape,
          ),
          child: content,
        );

      case AppButtonType.secondary:
        button = FilledButton(
          onPressed: callback,
          style: FilledButton.styleFrom(
            backgroundColor: colors.secondary,
            foregroundColor: colors.onSecondary,
            disabledBackgroundColor: isLoading
                ? colors.secondary
                : colors.onSurface.withValues(alpha: 0.12),
            shape: shape,
          ),
          child: content,
        );

      case AppButtonType.outlined:
        button = OutlinedButton(
          onPressed: callback,
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.primary,
            side: BorderSide(
              color: disabled && !isLoading ? colors.outline : colors.primary,
            ),
            shape: shape,
          ),
          child: content,
        );

      case AppButtonType.text:
        button = TextButton(
          onPressed: callback,
          style: TextButton.styleFrom(
            foregroundColor: colors.primary,
            shape: shape,
          ),
          child: content,
        );
    }

    return SizedBox(
      width: fullWidth ? double.infinity : null,
      height: height ?? AppDimensions.buttonHeight,
      child: button,
    );
  }
}
