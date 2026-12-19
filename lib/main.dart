import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/connection_screen.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/settings.dart';
import 'core/strings.dart';
import 'core/supabase_client.dart';
import 'core/time.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Fonts are embedded in assets: never fetch them at run time.
  GoogleFonts.config.allowRuntimeFetching = false;
  initializeClinicTimezone();
  await ClinicSupabase.initialize();
  // Theme mode + UI language are restored before the first frame.
  AppSettings.loadFrom(await SharedPreferences.getInstance());
  runApp(const ProviderScope(child: ClinicApp()));
}

const List<LocalizationsDelegate<dynamic>> _localizationsDelegates = [
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

const List<Locale> _supportedLocales = [Locale('ar'), Locale('en')];

/// Root widget: Arabic RTL Material 3 app; falls back to the
/// "لم يتم ضبط الاتصال" screen when Supabase keys are missing.
class ClinicApp extends ConsumerWidget {
  const ClinicApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ClinicSupabase.isConfigured) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: appTitle,
        theme: buildClinicTheme(),
        locale: const Locale('ar'),
        supportedLocales: _supportedLocales,
        localizationsDelegates: _localizationsDelegates,
        home: const ConnectionScreen(),
      );
    }

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: appTitle,
      theme: buildClinicTheme(),
      darkTheme: buildClinicDarkTheme(),
      themeMode: ref.watch(themeModeProvider),
      locale: Locale(ref.watch(localeProvider)),
      supportedLocales: _supportedLocales,
      localizationsDelegates: _localizationsDelegates,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
