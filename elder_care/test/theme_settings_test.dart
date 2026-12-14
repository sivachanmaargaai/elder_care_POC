import 'dart:async';
import 'package:elder_care/app/theme/theme_controller.dart';
import 'package:elder_care/app/theme/theme_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryThemeStore implements ThemePreferenceStore {
  String? value;
  final Completer<String?>? delayedRead;
  MemoryThemeStore({this.value, this.delayedRead});
  @override
  Future<String?> read() async =>
      delayedRead == null ? value : delayedRead!.future;
  @override
  Future<void> write(String mode) async {
    value = mode;
  }
}

void main() {
  test(
    'Theme defaults to system, persists, and restores after restart',
    () async {
      final store = MemoryThemeStore();
      final first = ThemeController(store: store);
      await first.load();
      expect(first.themeMode, ThemeMode.system);
      await first.setThemeMode(ThemeMode.dark);
      final restarted = ThemeController(store: store);
      await restarted.load();
      expect(restarted.themeMode, ThemeMode.dark);
      await restarted.setThemeMode(ThemeMode.light);
      await restarted.setThemeMode(ThemeMode.system);
      expect(store.value, 'system');
      first.dispose();
      restarted.dispose();
    },
  );

  test('Late preference read cannot overwrite a new selection', () async {
    final delayed = Completer<String?>();
    final controller = ThemeController(
      store: MemoryThemeStore(delayedRead: delayed),
    );
    final loading = controller.load();
    await controller.setThemeMode(ThemeMode.dark);
    delayed.complete('light');
    await loading;
    expect(controller.themeMode, ThemeMode.dark);
    controller.dispose();
  });

  testWidgets('Appearance dropdown updates the actual application theme', (
    tester,
  ) async {
    final controller = ThemeController(store: MemoryThemeStore());
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: controller,
        builder: (_, _) => MaterialApp(
          themeMode: controller.themeMode,
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          home: Scaffold(body: ThemeSettings(controller: controller)),
        ),
      ),
    );
    await tester.tap(find.byType(DropdownButtonFormField<ThemeMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark mode').last);
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Appearance'))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.byType(DropdownButtonFormField<ThemeMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Device default').last);
    await tester.pumpAndSettle();
    expect(controller.themeMode, ThemeMode.system);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}
