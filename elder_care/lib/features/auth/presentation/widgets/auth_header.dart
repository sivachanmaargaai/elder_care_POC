import 'package:flutter/material.dart';

import '../../../../core/constants/app_spacing.dart';

class AuthHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool showBackButton;
  final VoidCallback? onBack;

  const AuthHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.showBackButton = false,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showBackButton) ...[
          TextButton.icon(
            onPressed:
                onBack ??
                () {
                  Navigator.maybePop(context);
                },
            icon: const Icon(Icons.arrow_back, size: 20),
            label: const Text('Back'),
            style: TextButton.styleFrom(
              foregroundColor: colors.onSurface,
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 48),
              alignment: Alignment.centerLeft,
            ),
          ),

          const SizedBox(height: AppSpacing.xs),
        ],

        Text(
          title,
          style: theme.textTheme.headlineMedium?.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),

        if (subtitle != null) ...[
          const SizedBox(height: AppSpacing.sm),

          Text(
            subtitle!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ],
    );
  }
}
