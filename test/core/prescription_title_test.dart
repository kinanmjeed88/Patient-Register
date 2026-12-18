import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/core/strings.dart';

void main() {
  group('prescriptionTitle (spec section 3)', () {
    test('numbers 1..10 use Arabic ordinal names', () {
      expect(prescriptionTitle(1), 'الوصفة الأولى');
      expect(prescriptionTitle(2), 'الوصفة الثانية');
      expect(prescriptionTitle(3), 'الوصفة الثالثة');
      expect(prescriptionTitle(4), 'الوصفة الرابعة');
      expect(prescriptionTitle(5), 'الوصفة الخامسة');
      expect(prescriptionTitle(6), 'الوصفة السادسة');
      expect(prescriptionTitle(7), 'الوصفة السابعة');
      expect(prescriptionTitle(8), 'الوصفة الثامنة');
      expect(prescriptionTitle(9), 'الوصفة التاسعة');
      expect(prescriptionTitle(10), 'الوصفة العاشرة');
    });

    test('numbers above 10 use «الوصفة رقم N»', () {
      expect(prescriptionTitle(11), 'الوصفة رقم 11');
      expect(prescriptionTitle(12), 'الوصفة رقم 12');
      expect(prescriptionTitle(99), 'الوصفة رقم 99');
    });
  });
}
