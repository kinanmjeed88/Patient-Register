import 'package:supabase_flutter/supabase_flutter.dart';

/// Central access to the Supabase connection.
///
/// Values come from `--dart-define-from-file=env.json` at run time:
/// `flutter run --dart-define-from-file=env.json`.
/// Only the anon key is ever used — never a service-role key.
class ClinicSupabase {
  static const String url = String.fromEnvironment('SUPABASE_URL');
  static const String anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// `false` when either value is missing: the app must show the
  /// "لم يتم ضبط الاتصال" screen instead of crashing.
  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;

  /// Initializes the Supabase client; a no-op when not configured.
  static Future<void> initialize() async {
    if (!isConfigured) return;
    await Supabase.initialize(url: url, publishableKey: anonKey);
  }

  /// The shared client (only valid when [isConfigured] is `true`).
  static SupabaseClient get client => Supabase.instance.client;
}
