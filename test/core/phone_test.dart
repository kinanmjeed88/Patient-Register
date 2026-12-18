import 'package:clinic_app/core/phone.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizePhone', () {
    test('Iraqi mobile with leading zero (11 digits)', () {
      expect(normalizePhone('07701234567'), '+9647701234567');
    });

    test('Iraqi mobile without leading zero (10 digits)', () {
      expect(normalizePhone('7701234567'), '+9647701234567');
    });

    test('international 00964 prefix', () {
      expect(normalizePhone('009647701234567'), '+9647701234567');
    });

    test('bare 964 prefix', () {
      expect(normalizePhone('9647701234567'), '+9647701234567');
    });

    test('already international number keeps its plus', () {
      expect(normalizePhone('+9647701234567'), '+9647701234567');
    });

    test('Arabic-Indic digits (٠-٩)', () {
      expect(normalizePhone('٠٧٧٠١٢٣٤٥٦٧'), '+9647701234567');
    });

    test('Persian digits (۰-۹)', () {
      expect(normalizePhone('۰۷۷۰۱۲۳۴۵۶۷'), '+9647701234567');
    });

    test('spaces, dashes and parentheses are removed', () {
      expect(normalizePhone('0770-123 4567'), '+9647701234567');
      expect(normalizePhone('(0770) 123-4567'), '+9647701234567');
      expect(normalizePhone('00964 770 123 4567'), '+9647701234567');
    });

    test('too short numbers are invalid', () {
      expect(normalizePhone('12345'), isNull);
      expect(normalizePhone(''), isNull);
      expect(normalizePhone('abc'), isNull);
      expect(normalizePhone('   '), isNull);
    });

    test('too long numbers are invalid', () {
      expect(normalizePhone('0770123456789012'), isNull);
      expect(normalizePhone('+96477012345678901'), isNull);
    });

    test('valid non-Iraqi international number is kept', () {
      expect(normalizePhone('+1234567890'), '+1234567890');
    });

    test('other local numbers are kept as cleaned', () {
      expect(normalizePhone('0551234567'), '0551234567');
    });

    test('isValidPhone mirrors normalizePhone', () {
      expect(isValidPhone('07701234567'), isTrue);
      expect(isValidPhone('123'), isFalse);
    });
  });
}
