import 'package:flutter/material.dart';
import '../../shared/widgets/app_tab_scope.dart';

/// Lazily creates each main page once. Child routes share a nested navigator,
/// so Back from an upload/details page returns to the original tab state.
class AppTabShell extends StatefulWidget {
  final Map<int, WidgetBuilder> pages;
  final Map<String, WidgetBuilder> routes;
  const AppTabShell({super.key, required this.pages, required this.routes});

  @override
  State<AppTabShell> createState() => _AppTabShellState();
}

class _AppTabShellState extends State<AppTabShell> {
  final _navigator = GlobalKey<NavigatorState>();
  final _visited = <int>{0};
  final _index = ValueNotifier<int>(0);

  @override
  void dispose() {
    _index.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (!widget.pages.containsKey(index)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _navigator.currentState?.popUntil((route) => route.isFirst);
    if (_index.value == index) return;
    _visited.add(index);
    _index.value = index;
  }

  @override
  Widget build(BuildContext context) => AppTabScope(
    select: _select,
    child: NavigatorPopHandler<Object?>(
      onPopWithResult: (result) => _navigator.currentState?.pop(result),
      child: Navigator(
        key: _navigator,
        onGenerateRoute: (settings) => MaterialPageRoute<Object?>(
          settings: settings,
          builder: settings.name == '/'
              ? (context) => ValueListenableBuilder<int>(
                  valueListenable: _index,
                  builder: (_, index, _) => _TabPages(
                    index: index,
                    visited: _visited,
                    pages: widget.pages,  
                  ),
                )
              : widget.routes[settings.name] ??
                    (_) => const Scaffold(
                      body: Center(child: Text('Page unavailable.')),
                    ),
        ),
      ),
    ),
  );
}

class _TabPages extends StatelessWidget {
  final int index;
  final Set<int> visited;
  final Map<int, WidgetBuilder> pages;
  const _TabPages({
    required this.index,
    required this.visited,
    required this.pages,
  });

  @override
  Widget build(BuildContext context) => IndexedStack(
    index: index,
    children: [
      for (var i = 0; i < 4; i++)
        TickerMode(
          enabled: i == index,
          child: visited.contains(i)
              ? Builder(builder: pages[i]!)
              : const SizedBox.shrink(),
        ),
    ],
  );
}
