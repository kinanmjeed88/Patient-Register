import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/auth_redirect.dart';

/// Central access to the Supabase connection and native auth callbacks.
///
/// Values come from `--dart-define-from-file=env.json` at run time:
/// `flutter run --dart-define-from-file=env.json`.
/// Only the anon key is ever used — never a service-role key.
class ClinicSupabase {
  static const String url = String.fromEnvironment('SUPABASE_URL');
  static const String anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Custom-scheme callback used by Supabase password-recovery emails.
  /// Keep it identical to the redirect URL registered in Supabase Auth.
  /// It can be overridden at build time for another environment.
  static const String authRedirectUrl = String.fromEnvironment(
    'SUPABASE_AUTH_REDIRECT_URL',
    defaultValue: 'clinicapp://reset-password',
  );

  /// `false` when either value is missing: the app must show the
  /// "لم يتم ضبط الاتصال" screen instead of crashing.
  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;

  static final StreamController<bool> _recoveryEvents =
      StreamController<bool>.broadcast();
  static StreamSubscription<Uri>? _deepLinkSubscription;
  static final Set<String> _attemptedDeepLinks = <String>{};
  static bool _deepLinkHandlingStarted = false;
  static bool _passwordRecoveryPending = false;
  static bool _passwordRecoverySessionValid = false;

  /// Emits `true` when a recovery callback needs the reset screen and `false`
  /// after that flow is abandoned or completed. The initial value is also
  /// available synchronously through [passwordRecoveryPending] because Supabase
  /// may restore a callback before the router is built.
  static Stream<bool> get recoveryEvents => _recoveryEvents.stream;
  static bool get passwordRecoveryPending => _passwordRecoveryPending;

  /// `true` only after Supabase successfully established a session from a
  /// recovery callback. An older signed-in session must not authorize Reset.
  static bool get passwordRecoverySessionValid =>
      _passwordRecoverySessionValid;

  /// Initializes the Supabase client; a no-op when not configured.
  static Future<void> initialize() async {
    if (!isConfigured) return;
    // Supabase's built-in observer starts during initialize(), before the
    // router exists. Handle callbacks ourselves so the recovery event cannot
    // be lost during application startup.
    await Supabase.initialize(
      url: url,
      // The environment variable keeps its existing name, while the pinned
      // SDK's preferred parameter is publishableKey. Never use a service-role
      // key in this client.
      publishableKey: anonKey,
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
      ),
    );
    await _startDeepLinkHandling();
  }

  /// The shared client (only valid when [isConfigured] is `true`).
  static SupabaseClient get client => Supabase.instance.client;

  static Future<void> _startDeepLinkHandling() async {
    if (_deepLinkHandlingStarted) return;
    _deepLinkHandlingStarted = true;
    try {
      final links = AppLinks();
      _deepLinkSubscription = links.uriLinkStream.listen(
        (uri) => unawaited(_handleDeepLink(uri)),
        onError: (Object error, StackTrace stack) {
          // Do not log the URI: it can contain a one-time auth token.
          debugPrint('Auth deep-link stream error: ${error.runtimeType}');
        },
      );

      // app_links 7.x exposes getInitialLink on every supported platform.
      // Listening to the stream alone can miss a link received before Flutter
      // registered its listener, especially during a cold start.
      final initial = await links.getInitialLink();
      if (initial != null) await _handleDeepLink(initial);
    } catch (error) {
      // A missing platform implementation must not crash the rest of the app.
      // Keep the subscription, when it was created, active for later links.
      debugPrint('Auth deep links unavailable: ${error.runtimeType}');
    }
  }

  static Future<void> _handleDeepLink(Uri uri) async {
    if (!isConfigured) return;
    final callback = AuthRedirect.parseRaw(
      uri.toString(),
      Uri.parse(authRedirectUrl),
    );
    if (callback == null || !callback.isAuthCallback) return;
    // The initial URI can also be delivered by uriLinkStream. Never exchange
    // the same PKCE code or reuse the same implicit token twice.
    if (!_attemptedDeepLinks.add(uri.toString())) return;
    try {
      final response = await client.auth.getSessionFromUrl(uri);
      final type = response.redirectType;
      if (callback.isRecovery ||
          type == 'recovery' ||
          type == 'passwordRecovery') {
        // Do not infer recovery authority from a pre-existing session.
        _setPasswordRecoveryState(true, true);
      } else {
        // A normal auth callback supersedes an abandoned recovery flow.
        _setPasswordRecoveryState(false, false);
      }
    } on AuthException {
      if (callback.isRecovery) {
        // An expired/invalid recovery link still needs a useful destination;
        // the reset screen will offer a fresh recovery email instead of
        // exposing a form without a valid recovery session.
        _setPasswordRecoveryState(true, false);
      }
    } catch (_) {
      if (callback.isRecovery) _setPasswordRecoveryState(true, false);
    }
  }

  static void _setPasswordRecoveryState(bool pending, bool sessionValid) {
    if (_passwordRecoveryPending == pending &&
        _passwordRecoverySessionValid == sessionValid) {
      return;
    }
    _passwordRecoveryPending = pending;
    _passwordRecoverySessionValid = sessionValid;
    // Emit even when only session validity changed, so an already-built Reset
    // screen re-evaluates whether it may show the password form.
    _recoveryEvents.add(pending);
  }

  /// Clears the recovery redirect after the user completes or abandons it.
  static void markPasswordRecoveryHandled() =>
      _setPasswordRecoveryState(false, false);

  /// Releases the native link subscription when a host embeds the app and
  /// tears down its Supabase instance (the normal `main` app lives forever).
  static void disposeDeepLinkHandling() {
    unawaited(_deepLinkSubscription?.cancel());
    _deepLinkSubscription = null;
    _deepLinkHandlingStarted = false;
  }
}
