import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/responsive/responsive_layout.dart';

class AuthLayout extends StatelessWidget {
  final Widget child;
  final Widget? footer;

  const AuthLayout({super.key, required this.child, this.footer});

  @override
  Widget build(BuildContext context) {
    final screenPadding = ResponsiveLayout.screenPadding(context);
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isMobile =
                constraints.maxWidth < AppConstants.mobileBreakpoint;

            final topPadding = isMobile && !keyboardVisible
                ? AppSpacing.xxxl
                : screenPadding;

            final content = SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: footer == null ? constraints.maxHeight : 0,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    screenPadding,
                    topPadding,
                    screenPadding,
                    screenPadding,
                  ),
                  child: Align(
                    alignment: isMobile
                        ? Alignment.topCenter
                        : Alignment.center,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppDimensions.authMaxWidth,
                      ),
                      child: SizedBox(width: double.infinity, child: child),
                    ),
                  ),
                ),
              ),
            );
            if (footer == null) return content;
            return Column(
              children: [
                Expanded(child: content),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppDimensions.authMaxWidth,
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        screenPadding,
                        AppSpacing.sm,
                        screenPadding,
                        screenPadding,
                      ),
                      child: SizedBox(width: double.infinity, child: footer),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
