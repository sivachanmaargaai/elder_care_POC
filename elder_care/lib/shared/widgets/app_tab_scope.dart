import 'package:flutter/widgets.dart';

/// Main-section navigation shared by the tab pages and their child routes.
class AppTabScope extends InheritedWidget {
  final void Function(int) select;
  const AppTabScope({super.key, required this.select, required super.child});

  static AppTabScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppTabScope>();

  @override
  bool updateShouldNotify(AppTabScope oldWidget) => false;
}
