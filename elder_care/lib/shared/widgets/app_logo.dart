import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/constants/app_spacing.dart';

class AppLogo extends StatelessWidget {
  final double size;
  final bool showBrandName;
  final bool showTagline;
  final Axis direction;

  const AppLogo({
    super.key,
    this.size = AppDimensions.logoSmall,
    this.showBrandName = true,
    this.showTagline = true,
    this.direction = Axis.horizontal,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final logo = SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        AppConstants.logoPath,
        fit: BoxFit.contain,
        semanticLabel: AppConstants.appName,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            decoration: BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMedium),
            ),
            child: Icon(
              Icons.auto_awesome,
              color: colors.onPrimary,
              size: size * 0.55,
            ),
          );
        },
      ),
    );

    final branding = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: direction == Axis.horizontal
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        if (showBrandName)
          Text(
            AppConstants.brandName,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),

        if (showBrandName && showTagline)
          const SizedBox(height: AppSpacing.xxs),

        if (showTagline)
          Text(
            AppConstants.tagline,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontSize: 10,
            ),
          ),
      ],
    );

    final showBranding = showBrandName || showTagline;

    if (direction == Axis.vertical) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          logo,

          if (showBranding) ...[
            const SizedBox(height: AppSpacing.sm),
            branding,
          ],
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        logo,

        if (showBranding) ...[
          const SizedBox(width: AppSpacing.md),
          Flexible(child: branding),
        ],
      ],
    );
  }
}
