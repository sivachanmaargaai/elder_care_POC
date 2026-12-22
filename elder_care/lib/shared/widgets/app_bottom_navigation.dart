import 'package:flutter/material.dart';

import '../../app/routes/app_routes.dart';
import 'app_tab_scope.dart';

/// Compact glowing circular pop-up button positioned above the center of the
/// bottom navigation bar to open the dedicated full-screen Report Assistant.
class ReportAssistantDockButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String tooltip;

  const ReportAssistantDockButton({
    super.key,
    required this.onPressed,
    this.tooltip = 'Ask AI Report Assistant',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final haloColor = isDark
        ? const Color(0xFF3EF3D2)
        : const Color(0xFF19D3B8);

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: haloColor.withValues(alpha: isDark ? 0.55 : 0.45),
                blurRadius: 16,
                spreadRadius: 1.5,
                offset: const Offset(0, 2),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.22),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(
                colors: [
                  haloColor,
                  const Color(0xFF47C6F5),
                  const Color(0xFF845EF7),
                  haloColor,
                ],
              ),
            ),
            child: Material(
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              color: Colors.transparent,
              child: Ink(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? const [Color(0xFF5A379B), Color(0xFF282D7B)]
                        : const [Color(0xFF5D2EA8), Color(0xFF2B2E83)],
                  ),
                ),
                child: InkWell(
                  key: const ValueKey('report_assistant_dock_button'),
                  customBorder: const CircleBorder(),
                  onTap: onPressed,
                  child: const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                        Text(
                          'AI',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            height: 1.05,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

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
    if (tabs != null) {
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
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return BottomAppBar(
      shape: const CircularNotchedRectangle(),
      notchMargin: 8,
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      color: theme.colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
      child: Row(
        children: [
          Expanded(
            child: _NavBarItem(
              icon: Icons.home_outlined,
              selectedIcon: Icons.home,
              label: 'Home',
              selected: selectedIndex == 0,
              onTap: () => _select(context, 0),
            ),
          ),
          Expanded(
            child: _NavBarItem(
              icon: Icons.receipt_long_outlined,
              selectedIcon: Icons.receipt_long,
              label: 'Records',
              selected: selectedIndex == 1,
              onTap: () => _select(context, 1),
            ),
          ),
          const SizedBox(width: 64),
          Expanded(
            child: _NavBarItem(
              icon: Icons.favorite_border,
              selectedIcon: Icons.favorite,
              label: 'Care',
              selected: selectedIndex == 2,
              onTap: () => _select(context, 2),
            ),
          ),
          Expanded(
            child: _NavBarItem(
              icon: Icons.person_outline,
              selectedIcon: Icons.person,
              label: 'Profile',
              selected: selectedIndex == 3,
              onTap: () => _select(context, 3),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavBarItem extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavBarItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colorScheme = theme.colorScheme;
    final activePillColor = isDark
        ? colorScheme.primary
        : colorScheme.secondary;
    final activeIconColor = isDark
        ? colorScheme.onPrimary
        : colorScheme.primary;
    final activeLabelColor = isDark
        ? colorScheme.primary
        : colorScheme.primary;
    final inactiveColor = isDark
        ? colorScheme.onSurface.withValues(alpha: 0.85)
        : colorScheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: selected ? activePillColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  selected ? selectedIcon : icon,
                  color: selected ? activeIconColor : inactiveColor,
                  size: 22,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? activeLabelColor : inactiveColor,
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
