import 'package:flutter/material.dart';

import '../../app/routes/app_routes.dart';
import 'app_tab_scope.dart';

class AppBottomNavigation extends StatelessWidget {
  final int selectedIndex;
  final bool isSubpage;

  const AppBottomNavigation({
    super.key,
    required this.selectedIndex,
    this.isSubpage = false,
  });

  static void selectTab(BuildContext context, int index) {
    final tabs = AppTabScope.maybeOf(context);
    if (tabs != null && index != 2) {
      tabs.select(index);
      return;
    }
    _navigate(context, index);
  }

  void _select(BuildContext context, int index) {
    if (index == selectedIndex && !isSubpage) return;
    selectTab(context, index);
  }

  static void _navigate(BuildContext context, int index) {
    if (index == 3) {
      Navigator.of(context).pushNamed(AppRoutes.profile);
      return;
    }

    if (index == 0 || index == 1) {
      final route = index == 0
          ? AppRoutes.familyDashboard
          : AppRoutes.healthRecords;

      Navigator.of(context).pushNamedAndRemoveUntil(route, (route) => false);
      return;
    }

    final feature = index == 2 ? 'Care' : 'Profile';

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('$feature screen will be added later.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    return NavigationBar(
      selectedIndex: selectedIndex,
      onDestinationSelected: (index) => _select(context, index),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Home',
        ),
        NavigationDestination(
          icon: Icon(Icons.receipt_long_outlined),
          selectedIcon: Icon(Icons.receipt_long),
          label: 'Records',
        ),
        NavigationDestination(icon: Icon(Icons.favorite_border), label: 'Care'),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: 'Profile',
        ),
      ],
    );
  }
}
