import 'package:clinic_app/core/arabic_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('capitalizeFirstLetter', () {
    test('uppercases a leading lowercase letter', () {
      expect(capitalizeFirstLetter('aspirin'), 'Aspirin');
      expect(capitalizeFirstLetter('panadol 500 mg'), 'Panadol 500 mg');
      expect(capitalizeFirstLetter('éclair'), 'Éclair');
    });

    test('abbreviations and the rest of the text stay untouched', () {
      expect(capitalizeFirstLetter('ECG normal'), 'ECG normal');
      expect(capitalizeFirstLetter('cBC panel'), 'CBC panel');
      expect(capitalizeFirstLetter('bp 120/80'), 'Bp 120/80');
      expect(capitalizeFirstLetter('take ONE tablet'), 'Take ONE tablet');
    });

    test('leaves capitals, Arabic, digits and empty text unchanged', () {
      expect(capitalizeFirstLetter('Aspirin'), 'Aspirin');
      expect(capitalizeFirstLetter('مرحبا'), 'مرحبا');
      expect(capitalizeFirstLetter('500 mg'), '500 mg');
      expect(capitalizeFirstLetter(''), '');
    });
  });

  group('normalizeArabic (mirrors the DB search_name column)', () {
    test('alef variants collapse to plain alef', () {
      expect(normalizeArabic('أحمد'), 'احمد');
      expect(normalizeArabic('إبراهيم'), 'ابراهيم');
      expect(normalizeArabic('آمنة'), 'امنه');
    });

    test('final alef maqsura becomes ya', () {
      expect(normalizeArabic('مصطف\u0649'), 'مصطفي'); // ى -> ي
      expect(normalizeArabic('مصطفي'), 'مصطفي'); // ya already stays
    });

    test('ta marbuta becomes ha', () {
      expect(normalizeArabic('مدرسة'), 'مدرسه');
    });

    test('tashkeel is stripped', () {
      expect(normalizeArabic('أ\u064Eح\u0652مد'), 'احمد');
      expect(normalizeArabic('م\u0651د\u064Eرس\u064Eة'), 'مدرسه');
    });

    test('tatweel is stripped', () {
      expect(normalizeArabic('م\u0640رح\u0640با'), 'مرحبا');
    });

    test('latin letters are lowercased', () {
      expect(normalizeArabic('AHMED'), 'ahmed');
    });
  });

  group('cleanSearchTerm', () {
    test('keeps letters, digits and single spaces only', () {
      expect(cleanSearchTerm('أحمد %(_'), 'احمد');
      expect(cleanSearchTerm('  أحمد   محمد  '), 'احمد محمد');
      expect(cleanSearchTerm('أحمد، حسين'), 'احمد حسين');
      expect(cleanSearchTerm('أحمد.'), 'احمد');
      expect(cleanSearchTerm('  770   123  '), '770 123');
    });
  });

  group('parsePatientSearch', () {
    test('a plain name becomes a search_name term', () {
      final q = parsePatientSearch('أحمد');
      expect(q.nameTerm, 'احمد');
      expect(q.phoneTerm, isEmpty);
      expect(q.toOrFilter(), 'search_name.ilike.%احمد%');
    });

    test('a 07 number becomes a phone term without the leading zero', () {
      final q = parsePatientSearch('07701234567');
      expect(q.phoneTerm, '7701234567');
    });

    test('a 964 number loses its country prefix', () {
      expect(parsePatientSearch('9647701234567').phoneTerm, '7701234567');
      expect(parsePatientSearch('+9647701234567').phoneTerm, '7701234567');
      expect(parsePatientSearch('009647701234567').phoneTerm, '7701234567');
    });

    test('Arabic-Indic digits are converted for phone search', () {
      expect(parsePatientSearch('٠٧٧٠').phoneTerm, '770');
    });

    test('mixed text contributes both terms through one .or() filter', () {
      final q = parsePatientSearch('أحمد 7');
      expect(q.nameTerm, 'احمد 7');
      expect(q.phoneTerm, '7');
      expect(
        q.toOrFilter(),
        'search_name.ilike.%احمد 7%,phone.ilike.%7%',
      );
    });

    test('empty input produces no filter', () {
      final q = parsePatientSearch('   ');
      expect(q.isEmpty, isTrue);
      expect(q.toOrFilter(), isNull);
    });

    test('PostgREST-breaking characters never reach the filter', () {
      final q = parsePatientSearch('أ%ح_م%د()');
      expect(q.nameTerm, 'احمد');
      expect(q.toOrFilter(), 'search_name.ilike.%احمد%');
    });
  });
}
