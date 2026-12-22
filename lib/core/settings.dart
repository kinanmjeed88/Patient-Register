// App-level user settings: theme mode and UI language, persisted with
// shared_preferences. The strings registry has no BuildContext, so the
// active locale is read from the global below; the Riverpod providers drive
// widget rebuilds when a setting changes.

import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Global settings snapshot (defaults: Arabic + follow the system theme).
class AppSettings {
  AppSettings._();

  static String localeCode = 'ar'; // 'ar' | 'en'
  static ThemeMode themeMode = ThemeMode.system;

  /// Optional user image printed at the top-left of the clinic sheet
  /// (PNG or JPEG bytes, chosen in Settings). Kept only on this device.
  static Uint8List? sheetImageBytes;

  /// Loads persisted values at startup (before `runApp`).
  static void loadFrom(SharedPreferences prefs) {
    localeCode = prefs.getString('app_locale') ?? 'ar';
    themeMode = switch (prefs.getString('theme_mode')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.system,
    };
    sheetImageBytes = null;
    final encoded = prefs.getString(sheetImagePreferenceKey);
    if (encoded != null) {
      try {
        sheetImageBytes = Uint8List.fromList(base64Decode(encoded));
      } on FormatException {
        sheetImageBytes = null; // A corrupted value must never break startup.
      }
    }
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

/// SharedPreferences key holding the clinic-sheet image (base64).
const String sheetImagePreferenceKey = 'sheet_image_base64';

/// Largest accepted clinic-sheet image (2 MiB): the sheet only renders it
/// at 84×72pt, so anything bigger buys nothing but storage and PDF weight.
const int maxSheetImageBytes = 2 * 1024 * 1024;

/// Whether [bytes] really is a PNG or a JPEG (magic bytes, not extension).
bool isSupportedSheetImage(Uint8List bytes) {
  final isPng = bytes.length >= 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47;
  final isJpeg = bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF;
  return isPng || isJpeg;
}

/// The optional clinic-sheet image; null means the sheet has none.
final sheetImageProvider =
    StateProvider<Uint8List?>((ref) => AppSettings.sheetImageBytes);

/// Persists (or clears, when null) the clinic-sheet image.
Future<void> applySheetImage(Uint8List? bytes) async {
  AppSettings.sheetImageBytes = bytes;
  final prefs = await SharedPreferences.getInstance();
  if (bytes == null) {
    await prefs.remove(sheetImagePreferenceKey);
  } else {
    await prefs.setString(sheetImagePreferenceKey, base64Encode(bytes));
  }
}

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
