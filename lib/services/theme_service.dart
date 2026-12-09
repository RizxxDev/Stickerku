import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists and broadcasts the user's preferred [ThemeMode] (Dark Studio default).
class ThemeController extends ValueNotifier<ThemeMode> {
  static const String prefKey = 'stikerku_theme_mode';

  ThemeController([super.initial = ThemeMode.dark]);

  Future<void> loadSavedMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(prefKey);
      value = _fromStorage(saved);
    } catch (_) {
      value = ThemeMode.dark;
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    if (value == mode) return;
    value = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefKey, _toStorage(mode));
    } catch (_) {
      // Ignore preference write errors in ephemeral test contexts
    }
  }

  Future<void> cycleMode() {
    final next = switch (value) {
      ThemeMode.dark => ThemeMode.light,
      ThemeMode.light => ThemeMode.system,
      ThemeMode.system => ThemeMode.dark,
    };
    return setMode(next);
  }

  String get modeLabel => switch (value) {
        ThemeMode.dark => 'Mode Gelap',
        ThemeMode.light => 'Mode Terang',
        ThemeMode.system => 'Ikut Sistem',
      };

  IconData get modeIcon => switch (value) {
        ThemeMode.dark => Icons.dark_mode_rounded,
        ThemeMode.light => Icons.light_mode_rounded,
        ThemeMode.system => Icons.brightness_auto_rounded,
      };

  static ThemeMode _fromStorage(String? raw) {
    return switch (raw) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
  }

  static String _toStorage(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    };
  }
}
