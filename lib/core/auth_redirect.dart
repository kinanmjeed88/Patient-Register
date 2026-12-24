/// A validated Supabase Auth callback delivered to the app's custom scheme.
///
/// This file deliberately has no Flutter or Supabase imports so callback
/// parsing can be tested without a device or a network connection.
class AuthRedirect {
  const AuthRedirect._({
    required this.uri,
    required this.query,
    required this.fragment,
  });

  final Uri uri;
  final Map<String, String> query;
  final Map<String, String> fragment;

  /// Parses [uri] only when it targets [expectedRedirect].
  ///
  /// Supabase may put recovery parameters in either the query or the fragment.
  /// Ambiguous callbacks (the same key with different values in both places)
  /// are rejected rather than guessed. The expected redirect is compared by
  /// scheme, host and normalized path; query and fragment are not part of the
  /// destination comparison.
  static AuthRedirect? parse(Uri uri, Uri expectedRedirect) {
    if (uri.scheme.toLowerCase() != expectedRedirect.scheme.toLowerCase() ||
        uri.host.toLowerCase() != expectedRedirect.host.toLowerCase() ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        _normalizedPath(uri) != _normalizedPath(expectedRedirect)) {
      return null;
    }
    // Uri.splitQueryString is intentionally tolerant of some malformed
    // percent escapes. Auth callbacks must reject them instead of silently
    // exchanging a different value than the sender intended.
    if (!_validPercentEncoding(uri.query) ||
        !_validPercentEncoding(uri.fragment)) {
      return null;
    }
    try {
      final query = Uri.splitQueryString(uri.query);
      final fragment = Uri.splitQueryString(uri.fragment);
      for (final key in query.keys) {
        if (fragment.containsKey(key) && fragment[key] != query[key]) {
          return null;
        }
      }
      return AuthRedirect._(
        uri: uri,
        query: Map.unmodifiable(query),
        fragment: Map.unmodifiable(fragment),
      );
    } on FormatException {
      return null;
    }
  }

  static String _normalizedPath(Uri value) => value.path.isEmpty ? '/' : value.path;

  static bool _validPercentEncoding(String value) {
    final units = value.codeUnits;
    for (var i = 0; i < units.length; i++) {
      if (units[i] != 0x25) continue; // '%'
      if (i + 2 >= units.length ||
          !_isHex(units[i + 1]) ||
          !_isHex(units[i + 2])) {
        return false;
      }
      i += 2;
    }
    return true;
  }

  static bool _isHex(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x46) ||
      (unit >= 0x61 && unit <= 0x66);

  String? get type => query['type'] ?? fragment['type'];
  String? get code => query['code'] ?? fragment['code'];
  String? get accessToken => query['access_token'] ?? fragment['access_token'];
  String? get refreshToken => query['refresh_token'] ?? fragment['refresh_token'];
  String? get error => query['error'] ?? fragment['error'];
  String? get errorCode => query['error_code'] ?? fragment['error_code'];
  String? get errorDescription =>
      query['error_description'] ?? fragment['error_description'];

  bool get hasError => error != null || errorCode != null || errorDescription != null;

  /// True for the two Supabase callback shapes supported by getSessionFromUrl.
  bool get hasSessionPayload => code != null || accessToken != null;

  /// True when Supabase should be given a URL that it can exchange or reject.
  bool get isAuthCallback => hasSessionPayload || hasError;

  /// The redirect URL is dedicated to password recovery. PKCE code callbacks
  /// do not always repeat `type=recovery`, so a code on this destination is
  /// also a recovery callback. Implicit access-token callbacks must say so
  /// explicitly; otherwise a normal sign-in could be mistaken for recovery.
  bool get isRecovery =>
      type == 'recovery' ||
      (code != null && type == null) ||
      hasError;
}
