import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../constants/app_dimensions.dart';

enum DeviceType { mobile, tablet, desktop }

class ResponsiveLayout extends StatelessWidget {
  final Widget mobile;
  final Widget? tablet;
  final Widget? desktop;

  const ResponsiveLayout({
    super.key,
    required this.mobile,
    this.tablet,
    this.desktop,
  });

  // Get screen width
  static double screenWidth(BuildContext context) {
    return MediaQuery.sizeOf(context).width;
  }

  // Get screen height
  static double screenHeight(BuildContext context) {
    return MediaQuery.sizeOf(context).height;
  }

  // Check mobile layout
  static bool isMobile(BuildContext context) {
    return screenWidth(context) < AppConstants.mobileBreakpoint;
  }

  // Check tablet layout
  static bool isTablet(BuildContext context) {
    final width = screenWidth(context);

    return width >= AppConstants.mobileBreakpoint &&
        width < AppConstants.tabletBreakpoint;
  }

  // Check desktop layout
  static bool isDesktop(BuildContext context) {
    return screenWidth(context) >= AppConstants.tabletBreakpoint;
  }

  // Get device layout type
  static DeviceType deviceType(BuildContext context) {
    if (isMobile(context)) {
      return DeviceType.mobile;
    }

    if (isTablet(context)) {
      return DeviceType.tablet;
    }

    return DeviceType.desktop;
  }

  // Get responsive screen padding
  static double screenPadding(BuildContext context) {
    if (isMobile(context)) {
      return AppDimensions.mobilePadding;
    }

    if (isTablet(context)) {
      return AppDimensions.tabletPadding;
    }

    return AppDimensions.desktopPadding;
  }

  // Get responsive value
  static T value<T>(
    BuildContext context, {
    required T mobile,
    T? tablet,
    T? desktop,
  }) {
    if (isMobile(context)) {
      return mobile;
    }

    if (isTablet(context)) {
      return tablet ?? mobile;
    }

    return desktop ?? tablet ?? mobile;
  }

  @override
  Widget build(BuildContext context) {
    return value<Widget>(
      context,
      mobile: mobile,
      tablet: tablet,
      desktop: desktop,
    );
  }
}
