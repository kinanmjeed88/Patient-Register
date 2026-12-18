import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(initializeClinicTimezone);

  group('formatAge', () {
    test('missing date of birth shows غير مسجّل', () {
      expect(formatAge(null), notRegistered);
      expect(formatAge(null), 'غير مسجّل');
    });

    group('years (1 year and older)', () {
      test('1 -> سنة', () {
        expect(
          formatAge(DateTime(2025, 6, 15), today: DateTime(2026, 6, 15)),
          'سنة',
        );
      });

      test('2 -> سنتان', () {
        expect(
          formatAge(DateTime(2024, 6, 15), today: DateTime(2026, 6, 15)),
          'سنتان',
        );
      });

      test('3..10 -> N سنوات', () {
        expect(
          formatAge(DateTime(2023, 6, 15), today: DateTime(2026, 6, 15)),
          '3 سنوات',
        );
        expect(
          formatAge(DateTime(2016, 6, 15), today: DateTime(2026, 6, 15)),
          '10 سنوات',
        );
      });

      test('11+ -> N سنة', () {
        expect(
          formatAge(DateTime(2015, 6, 15), today: DateTime(2026, 6, 15)),
          '11 سنة',
        );
        expect(
          formatAge(DateTime(1991, 6, 15), today: DateTime(2026, 6, 15)),
          '35 سنة',
        );
      });
    });

    group('months (under 1 year)', () {
      test('1 -> شهر', () {
        expect(
          formatAge(DateTime(2026, 11, 20), today: DateTime(2026, 12, 20)),
          'شهر',
        );
      });

      test('2 -> شهران', () {
        expect(
          formatAge(DateTime(2026, 10, 20), today: DateTime(2026, 12, 20)),
          'شهران',
        );
      });

      test('3..10 -> N أشهر', () {
        expect(
          formatAge(DateTime(2026, 2, 20), today: DateTime(2026, 12, 20)),
          '10 أشهر',
        );
      });

      test('11 -> N شهراً', () {
        expect(
          formatAge(DateTime(2026, 1, 20), today: DateTime(2026, 12, 20)),
          '11 شهراً',
        );
      });
    });

    group('days (under 1 month)', () {
      test('1 -> يوم', () {
        expect(
          formatAge(DateTime(2026, 12, 17), today: DateTime(2026, 12, 18)),
          'يوم',
        );
      });

      test('2 -> يومان', () {
        expect(
          formatAge(DateTime(2026, 12, 16), today: DateTime(2026, 12, 18)),
          'يومان',
        );
      });

      test('3..10 -> N أيام', () {
        expect(
          formatAge(DateTime(2026, 12, 13), today: DateTime(2026, 12, 18)),
          '5 أيام',
        );
      });

      test('11+ -> N يوماً (month boundary borrow)', () {
        // Born 28 Nov, today 18 Dec: 0 months + 20 days.
        expect(
          formatAge(DateTime(2026, 11, 28), today: DateTime(2026, 12, 18)),
          '20 يوماً',
        );
      });
    });

    group('29 February birthdays', () {
      test('before the birthday in a non-leap year', () {
        expect(
          formatAge(DateTime(2004, 2, 29), today: DateTime(2026, 2, 28)),
          '21 سنة',
        );
      });

      test('on/after 1 March the age increments', () {
        expect(
          formatAge(DateTime(2004, 2, 29), today: DateTime(2026, 3, 1)),
          '22 سنة',
        );
      });
    });

    test('defaults to today in Baghdad when [today] is omitted', () {
      final age = formatAge(DateTime(2000, 1, 1));
      expect(age, matches(RegExp(r'^\d+ سنة$')));
    });
  });
}
