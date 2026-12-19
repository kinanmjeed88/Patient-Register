import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/errors.dart';

void main() {
  group('mapErrorToArabic (spec section 9)', () {
    test('postgres codes map to the table messages', () {
      expect(
        mapErrorToArabic(PostgrestException(message: 'x', code: '23P01')),
        errTimeBooked,
      );
      expect(
        mapErrorToArabic(PostgrestException(message: 'x', code: '42501')),
        errNoPermission,
      );
      expect(
        mapErrorToArabic(PostgrestException(message: 'x', code: '23503')),
        errHasRelatedData,
      );
      expect(
        mapErrorToArabic(PostgrestException(message: 'x', code: '23505')),
        errAlreadyRegistered,
      );
      expect(
        mapErrorToArabic(PostgrestException(message: 'x', code: '23514')),
        errInvalidValue,
      );
    });

    test('plpgsql guard messages (P0001) map to appointment messages', () {
      expect(
        mapErrorToArabic(
          PostgrestException(message: 'appointment_in_past', code: 'P0001'),
        ),
        errAppointmentInPast,
      );
      expect(
        mapErrorToArabic(
          PostgrestException(
            message: 'invalid_status_transition',
            code: 'P0001',
          ),
        ),
        errInvalidTransition,
      );
      expect(
        mapErrorToArabic(
          PostgrestException(message: 'appointment_closed', code: 'P0001'),
        ),
        errAppointmentClosed,
      );
      expect(
        mapErrorToArabic(
          PostgrestException(message: 'other', code: 'P0001'),
        ),
        errUnexpected,
      );
    });

    test('auth, network and fallback', () {
      expect(
        mapErrorToArabic(AuthException('Invalid login credentials')),
        errInvalidCredentials,
      );
      expect(
        mapErrorToArabic(Exception('SocketException: failed host lookup')),
        errNoInternet,
      );
      expect(mapErrorToArabic(Object()), errUnexpected);
    });
  });
}
