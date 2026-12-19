// App-level user settings: theme mode and UI language, persisted with
// shared_preferences. The strings registry has no BuildContext, so the
// active locale is read from the global below; the Riverpod providers drive
// widget rebuilds when a setting changes.

import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Global settings snapshot (defaults: Arabic + follow the system theme).
class AppSettings {
  AppSettings._();

  static String localeCode = 'ar'; // 'ar' | 'en'
  static ThemeMode themeMode = ThemeMode.system;

  /// Loads persisted values at startup (before `runApp`).
  static void loadFrom(SharedPreferences prefs) {
    localeCode = prefs.getString('app_locale') ?? 'ar';
    themeMode = switch (prefs.getString('theme_mode')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.system,
    };
  }
}

/// Localized string lookup used by the strings registry and error messages.
String tr(String ar, String en) =>
    AppSettings.localeCode == 'en' ? en : ar;

/// UI language code ('ar' / 'en'); changing it rebuilds the whole app.
final localeProvider = StateProvider<String>((ref) => AppSettings.localeCode);

/// Theme mode (light / dark / system).
final themeModeProvider =
    StateProvider<ThemeMode>((ref) => AppSettings.themeMode);

/// Applies a settings change: flips the global used by [tr] and persists it.
Future<void> applySetting({String? localeCode, ThemeMode? themeMode}) async {
  final prefs = await SharedPreferences.getInstance();
  if (localeCode != null) {
    AppSettings.localeCode = localeCode;
    await prefs.setString('app_locale', localeCode);
  }
  if (themeMode != null) {
    AppSettings.themeMode = themeMode;
    await prefs.setString(
      'theme_mode',
      switch (themeMode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      },
    );
  }
}
