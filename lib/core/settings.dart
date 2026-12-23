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

  /// Optional user image printed on the clinic sheet
  /// (PNG or JPEG bytes, chosen in Settings). Kept only on this device.
  static Uint8List? sheetImageBytes;

  /// Sheet-image size relative to the default 84x72pt box (1.0 = 100%).
  static double sheetImageScale = 1.0;

  /// Sheet-image horizontal position as a fraction (0 = left, 1 = right).
  static double sheetImagePosX = 0.0;

  /// Sheet-image vertical position as a fraction (0 = top, 1 = bottom).
  static double sheetImagePosY = 0.0;

  /// Loads persisted values at startup (before `runApp`).
  static void loadFrom(SharedPreferences prefs) {
    localeCode = prefs.getString('app_locale') ?? 'ar';
    themeMode = switch (prefs.getString('theme_mode')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.system,
    };
    sheetImageScale =
        clampSheetImageScale(prefs.getDouble(sheetImageScaleKey) ?? 1.0);
    sheetImagePosX =
        clampSheetImagePosition(prefs.getDouble(sheetImagePosXKey) ?? 0.0);
    sheetImagePosY =
        clampSheetImagePosition(prefs.getDouble(sheetImagePosYKey) ?? 0.0);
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

/// SharedPreferences keys for the sheet-image size/position controls.
const String sheetImageScaleKey = 'sheet_image_scale';
const String sheetImagePosXKey = 'sheet_image_pos_x';
const String sheetImagePosYKey = 'sheet_image_pos_y';

/// Bounds for the sheet-image size slider (100% = the 84x72pt default box).
const double minSheetImageScale = 0.25;
const double maxSheetImageScale = 3.0;

/// Clamps a sheet-image scale to the supported range (1.0 when invalid).
double clampSheetImageScale(double value) => !value.isFinite
    ? 1.0
    : value.clamp(minSheetImageScale, maxSheetImageScale).toDouble();

/// Clamps a sheet-image position fraction to 0..1 (0.0 when invalid).
double clampSheetImagePosition(double value) =>
    !value.isFinite ? 0.0 : value.clamp(0.0, 1.0).toDouble();

/// Sheet-image size relative to the default box; driven by a slider.
final sheetImageScaleProvider =
    StateProvider<double>((ref) => AppSettings.sheetImageScale);

/// Sheet-image horizontal position fraction (0 = left, 1 = right).
final sheetImagePosXProvider =
    StateProvider<double>((ref) => AppSettings.sheetImagePosX);

/// Sheet-image vertical position fraction (0 = top, 1 = bottom).
final sheetImagePosYProvider =
    StateProvider<double>((ref) => AppSettings.sheetImagePosY);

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

/// Persists sheet-image placement changes (any subset; values clamped).
Future<void> applySheetImagePlacement({
  double? scale,
  double? posX,
  double? posY,
}) async {
  final prefs = await SharedPreferences.getInstance();
  if (scale != null) {
    AppSettings.sheetImageScale = clampSheetImageScale(scale);
    await prefs.setDouble(sheetImageScaleKey, AppSettings.sheetImageScale);
  }
  if (posX != null) {
    AppSettings.sheetImagePosX = clampSheetImagePosition(posX);
    await prefs.setDouble(sheetImagePosXKey, AppSettings.sheetImagePosX);
  }
  if (posY != null) {
    AppSettings.sheetImagePosY = clampSheetImagePosition(posY);
    await prefs.setDouble(sheetImagePosYKey, AppSettings.sheetImagePosY);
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
