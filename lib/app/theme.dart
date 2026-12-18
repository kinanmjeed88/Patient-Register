import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// Material 3 theme with the embedded Cairo font (assets, never fetched at
/// run time — `GoogleFonts.config.allowRuntimeFetching` is disabled in main).
ThemeData buildClinicTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF00695C));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Cairo',
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      centerTitle: true,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      isDense: true,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Bold heading style using the embedded Cairo-Bold.ttf (weight 700).
TextStyle clinicHeading({double? fontSize, Color? color}) {
  return GoogleFonts.cairo(fontWeight: FontWeight.w700, fontSize: fontSize, color: color);
}
