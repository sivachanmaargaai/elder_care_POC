import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract interface class ThemePreferenceStore {
  Future<String?> read();
  Future<void> write(String value);
}

class DeviceThemePreferences implements ThemePreferenceStore {
  late final _preferences = SharedPreferencesAsync();
  @override
  Future<String?> read() => _preferences.getString('eldercare_theme_mode');
  @override
  Future<void> write(String value) =>
      _preferences.setString('eldercare_theme_mode', value);
}

/// Controls the application-wide theme mode.
///
/// Defaults to [ThemeMode.system] so the app automatically follows the
/// device preference. Call [setThemeMode] to allow manual overrides in the
/// future (e.g. from a Settings screen).
class ThemeController extends ChangeNotifier {
  ThemeMode _themeMode;
  final ThemePreferenceStore _store;
  int _revision = 0;
  bool _disposed = false;
  Future<void> _writes = Future.value();
  String? error;

  ThemeController({
    ThemeMode initial = ThemeMode.system,
    ThemePreferenceStore? store,
  }) : _themeMode = initial,
       _store = store ?? DeviceThemePreferences();

  Future<void> load() async {
    final revision = _revision;
    try {
      final value = await _store.read();
      if (_disposed || revision != _revision) return;
      _themeMode =
          ThemeMode.values.where((mode) => mode.name == value).firstOrNull ??
          ThemeMode.system;
      notifyListeners();
    } catch (_) {
      /* Keep device default if preferences cannot be read. */
    }
  }

  /// The currently active [ThemeMode].
  ThemeMode get themeMode => _themeMode;

  /// Convenience getters ─────────────────────────────────────────────────────

  bool get isLight => _themeMode == ThemeMode.light;
  bool get isDark => _themeMode == ThemeMode.dark;
  bool get isSystem => _themeMode == ThemeMode.system;

  /// Sets a new [ThemeMode] and notifies listeners.
  Future<void> setThemeMode(ThemeMode mode) async {
    _revision++;
    _themeMode = mode;
    error = null;
    notifyListeners();
    _writes = _writes.then((_) async {
      try {
        await _store.write(mode.name);
      } catch (_) {
        error = 'Theme changed, but could not be saved for next time.';
        if (!_disposed) notifyListeners();
      }
    });
    await _writes;
  }

  /// Toggles between [ThemeMode.light] and [ThemeMode.dark].
  /// If the current mode is [ThemeMode.system] it switches to light.
  void toggleTheme() {
    setThemeMode(isLight ? ThemeMode.dark : ThemeMode.light);
  }

  /// Resets to [ThemeMode.system] (follows device setting).
  void resetToSystem() => setThemeMode(ThemeMode.system);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
