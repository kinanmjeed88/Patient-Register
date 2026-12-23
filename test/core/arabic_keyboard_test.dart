import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/core/arabic_keyboard.dart';

void main() {
  group('convertArabicKeyboardText', () {
    test('maps each Arabic keyboard row to its English keys', () {
      expect(convertArabicKeyboardText('ضصثقفغعهخحجد', 0).text,
          'qwertyuiop[]');
      // (Split around the ل+ا adjacency: together they are the لا
      // ligature, which converts to b — tested separately below.)
      expect(convertArabicKeyboardText('شسيب', 0).text, 'asdf');
      expect(convertArabicKeyboardText('اتنمكط', 0).text, "hjkl;'");
      expect(convertArabicKeyboardText('ئءؤر', 0).text, 'zxcv');
      expect(convertArabicKeyboardText('ىةوزظ', 0).text, 'nm,./');
    });

    test('a drug name typed on an Arabic keyboard becomes English', () {
      // Dexamethasone typed with the layout left on Arabic.
      expect(convertArabicKeyboardText('يثءشةثفاشخسىث', 13).text,
          'dexamethasone');
      expect(convertArabicKeyboardText('١٢٣', 3).text, '123');
    });

    test('the لا ligature (B key) becomes b', () {
      expect(convertArabicKeyboardText('لا', 2).text, 'b');
      expect(convertArabicKeyboardText('بلا', 3).text, 'fb');
    });

    test('diacritics and tatweel are dropped', () {
      expect(convertArabicKeyboardText('قً', 2).text, 'r');
      expect(convertArabicKeyboardText('قـ', 2).text, 'r');
      expect(convertArabicKeyboardText('قَx', 3).text, 'rx');
    });

    test('English text passes through untouched', () {
      const english = 'Paracetamol 500 mg';
      final converted = convertArabicKeyboardText(english, 5);
      expect(converted.text, english);
      expect(converted.cursor, 5);
    });

    test('cursor offsets map through conversions', () {
      expect(convertArabicKeyboardText('ق', 1).cursor, 1);
      expect(convertArabicKeyboardText('لا', 2).cursor, 1);
      // A cursor inside the ligature lands after its b.
      expect(convertArabicKeyboardText('لا', 1).cursor, 1);
      expect(convertArabicKeyboardText('aق', 2).cursor, 2);
      expect(convertArabicKeyboardText('قًx', 2).cursor, 1);
      expect(convertArabicKeyboardText('قًx', 3).cursor, 2);
      expect(convertArabicKeyboardText('قx', 0).cursor, 0);
    });
  });

  group('convertArabicKeyboardValue', () {
    test('converts text and maps the selection', () {
      final converted = convertArabicKeyboardValue(
        const TextEditingValue(
          text: 'قb',
          selection: TextSelection(baseOffset: 0, extentOffset: 2),
        ),
      );
      expect(converted.text, 'rb');
      expect(converted.selection.baseOffset, 0);
      expect(converted.selection.extentOffset, 2);
    });

    test('an invalid selection collapses to the end', () {
      final converted = convertArabicKeyboardValue(
        const TextEditingValue(text: 'ق'),
      );
      expect(converted.text, 'r');
      expect(converted.selection.isCollapsed, isTrue);
      expect(converted.selection.extentOffset, 1);
    });
  });
}
