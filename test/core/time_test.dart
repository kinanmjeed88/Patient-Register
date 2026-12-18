import 'package:clinic_app/core/time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(initializeClinicTimezone);

  group('toBaghdad / formatting', () {
    test('converts a UTC instant to Baghdad wall time (+03:00)', () {
      final b = toBaghdad(DateTime.utc(2026, 12, 18, 12));
      expect(b.year, 2026);
      expect(b.month, 12);
      expect(b.day, 18);
      expect(b.hour, 15);
      expect(b.minute, 0);
    });

    test('formatDate renders dd/MM/yyyy with western digits', () {
      expect(formatDate(DateTime.utc(2026, 12, 18, 12)), '18/12/2026');
      expect(formatDate(DateTime.utc(2026, 1, 5, 12)), '05/01/2026');
    });

    test('formatTime12 renders a 12-hour clock with ص/م', () {
      // 06:05 UTC = 09:05 Baghdad
      expect(formatTime12(DateTime.utc(2026, 12, 18, 6, 5)), '09:05 ص');
      // 18:30 UTC = 21:30 Baghdad
      expect(formatTime12(DateTime.utc(2026, 12, 18, 18, 30)), '09:30 م');
      // 21:15 UTC (previous day) = 00:15 Baghdad
      expect(formatTime12(DateTime.utc(2026, 12, 17, 21, 15)), '12:15 ص');
      // 09:00 UTC = 12:00 Baghdad
      expect(formatTime12(DateTime.utc(2026, 12, 18, 9, 0)), '12:00 م');
    });

    test('formatClock handles midnight and noon edges', () {
      expect(formatClock(0, 5), '12:05 ص');
      expect(formatClock(12, 0), '12:00 م');
      expect(formatClock(13, 5), '01:05 م');
      expect(formatClock(23, 59), '11:59 م');
    });

    test('no Arabic-Indic digit ever appears in formatted output', () {
      final text = '${formatDate(DateTime.utc(2026, 12, 18))} '
          '${formatTime12(DateTime.utc(2026, 12, 18, 12))}';
      expect(text, matches(RegExp(r'^[0-9/:\sصم]+$')));
    });
  });

  group('day / week / month / year bounds (Asia/Baghdad)', () {
    // Friday 2026-12-18, 15:00 Baghdad (= 12:00 UTC).
    final instant = DateTime.utc(2026, 12, 18, 12);

    test('startOfDayUtc = Baghdad midnight as UTC', () {
      expect(startOfDayUtc(instant), DateTime.utc(2026, 12, 17, 21));
    });

    test('endOfDayUtc = next Baghdad midnight as UTC (exclusive)', () {
      expect(endOfDayUtc(instant), DateTime.utc(2026, 12, 18, 21));
    });

    test('startOfWeekUtc is the Sunday of that week', () {
      final s = startOfWeekUtc(instant);
      expect(s, DateTime.utc(2026, 12, 12, 21)); // Sun 13 Dec 00:00 Baghdad
      expect(toBaghdad(s).weekday, DateTime.sunday);
      expect(s.isUtc, isTrue);
    });

    test('a Sunday morning belongs to its own week', () {
      // Sunday 2026-12-13, 00:30 Baghdad (= 21:30 UTC on the 12th).
      final sunday = DateTime.utc(2026, 12, 12, 21, 30);
      expect(startOfWeekUtc(sunday), DateTime.utc(2026, 12, 12, 21));
      expect(startOfDayUtc(sunday), DateTime.utc(2026, 12, 12, 21));
    });

    test('Saturday 23:30 Baghdad still belongs to the previous Sunday', () {
      final saturday = DateTime.utc(2026, 12, 12, 20, 30);
      expect(startOfWeekUtc(saturday), DateTime.utc(2026, 12, 5, 21));
    });

    test('startOfMonthUtc = 1st of the month at Baghdad midnight', () {
      expect(startOfMonthUtc(instant), DateTime.utc(2026, 11, 30, 21));
    });

    test('startOfYearUtc = 1 January at Baghdad midnight', () {
      expect(startOfYearUtc(instant), DateTime.utc(2025, 12, 31, 21));
    });

    test('all bounds are UTC instants ready for PostgREST queries', () {
      for (final bound in [
        startOfDayUtc(instant),
        endOfDayUtc(instant),
        startOfWeekUtc(instant),
        startOfMonthUtc(instant),
        startOfYearUtc(instant),
      ]) {
        expect(bound.isUtc, isTrue);
        expect(bound.toIso8601String(), endsWith('Z'));
      }
    });
  });
}
