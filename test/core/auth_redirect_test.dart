import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/core/auth_redirect.dart';

void main() {
  final expected = Uri.parse('clinicapp://reset-password');

  AuthRedirect? parse(String value) {
    // Validate the original string before Uri.parse normalizes bad escapes.
    return AuthRedirect.parseRaw(value, expected);
  }

  test('accepts a PKCE recovery code in the query', () {
    final callback = parse('clinicapp://reset-password?code=one-time-code');

    expect(callback, isNotNull);
    expect(callback!.code, 'one-time-code');
    expect(callback.hasSessionPayload, isTrue);
    expect(callback.isRecovery, isTrue);
    expect(callback.hasError, isFalse);
  });

  test('accepts Supabase implicit recovery parameters in the fragment', () {
    final callback = parse(
      'clinicapp://reset-password#access_token=access&refresh_token=refresh'
      '&expires_in=3600&token_type=bearer&type=recovery',
    );

    expect(callback, isNotNull);
    expect(callback!.accessToken, 'access');
    expect(callback.refreshToken, 'refresh');
    expect(callback.isRecovery, isTrue);
  });

  test('accepts a trailing slash and case-insensitive scheme and host', () {
    final callback = parse('CLINICAPP://RESET-PASSWORD/?code=abc');

    expect(callback, isNotNull);
    expect(callback!.code, 'abc');
  });

  test('rejects another host, path, port, or embedded credentials', () {
    for (final value in [
      'clinicapp://other-host?code=abc',
      'clinicapp://reset-password/other?code=abc',
      'clinicapp://reset-password:443?code=abc',
      'clinicapp://user@reset-password?code=abc',
      'https://reset-password?code=abc',
    ]) {
      expect(parse(value), isNull, reason: value);
    }
  });

  test('rejects ambiguous query and fragment values', () {
    expect(
      parse('clinicapp://reset-password?code=first#code=second'),
      isNull,
    );
    expect(
      parse('clinicapp://reset-password?code=same#code=same'),
      isNotNull,
    );
  });

  test('does not mistake a normal sign-in token for recovery', () {
    final callback = parse(
      'clinicapp://reset-password#access_token=access&refresh_token=refresh'
      '&expires_in=3600&token_type=bearer&type=magiclink',
    );

    expect(callback, isNotNull);
    expect(callback!.isRecovery, isFalse);
  });

  test('recognizes recovery errors without exposing them to the router', () {
    final callback = parse(
      'clinicapp://reset-password?error=access_denied'
      '&error_code=otp_expired&error_description=Email+link+expired',
    );

    expect(callback, isNotNull);
    expect(callback!.hasError, isTrue);
    expect(callback.isAuthCallback, isTrue);
    expect(callback.isRecovery, isTrue);
    expect(callback.errorCode, 'otp_expired');
    expect(callback.errorDescription, 'Email link expired');
  });

  test('ignores a destination-only URI and malformed query encoding', () {
    final destination = parse('clinicapp://reset-password');
    expect(destination, isNotNull);
    expect(destination!.isAuthCallback, isFalse);
    expect(parse('clinicapp://reset-password?code=%ZZ'), isNull);
  });
}
