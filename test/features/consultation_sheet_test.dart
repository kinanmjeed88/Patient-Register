import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/features/patients/data/offline_vitals_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/ui/clinic_sheet_lines.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/suggestions/data/fake_suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/data/offline_suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';

import '../core/offline/offline_stubs.dart';

void main() {
  group('consultation sheet lines (A4 design 2026-12-20)', () {
    test('personal fields are four single-line label/value pairs', () {
      final fields = personalFields(
        name: 'أحمد علي',
        age: 40,
        phone: '07701234567',
        date: '21/12/2026',
      );
      expect(fields, [
        'الاسم: أحمد علي',
        'العمر: 40',
        'التاريخ: 21/12/2026',
        'الهاتف: 07701234567',
      ]);
      // Missing age/address degrade to dashes, still one line each.
      final fallback = personalFields(
        name: 'أحمد',
        age: null,
        phone: '07701234567',
        date: '  ',
      );
      expect(fallback[1], 'العمر: -');
      expect(fallback[2], 'التاريخ: -');
      expect(
        personalFieldsInLtrTableOrder(fields),
        [
          'الهاتف: 07701234567',
          'التاريخ: 21/12/2026',
          'العمر: 40',
          'الاسم: أحمد علي',
        ],
      );
      expect(fallback.any((line) => line.contains('\n')), isFalse);
    });

    test('vitals fields are four LTR label/value pairs with fixed labels', () {
      final fields = vitalsFields(VitalsSnapshot(
        patientId: 'p1',
        measuredAt: _instant,
        bpSys: 120,
        bpDia: 70,
        pr: 60,
        spo2: 95,
        temperature: 36,
      ));
      expect(fields, [
        'BP: 120/70 mmHg',
        'PR: 60 bpm',
        'SpO₂: 95%',
        'Temperature: 36°C',
      ]);
    });

    test('missing numbers print as zeros', () {
      final fields = vitalsFields(VitalsSnapshot(
        patientId: 'p1',
        measuredAt: _instant,
      ));
      expect(fields, [
        'BP: 0/0 mmHg',
        'PR: 0 bpm',
        'SpO₂: 0%',
        'Temperature: 0°C',
      ]);
    });

    test('treatment rows render name — note, number shown as a circle', () {
      expect(
        treatmentRowText(
          const DrugItem(
            name: 'Aspirin tab 100 mg',
            note: 'Once daily.',
          ),
        ),
        'Aspirin tab 100 mg — Once daily.',
      );
      expect(
        treatmentRowText(const DrugItem(name: 'Atorvastatin 20mg')),
        'Atorvastatin 20mg',
      );
    });

    test('sheet values start with a capital letter', () {
      expect(
        treatmentRowText(
          const DrugItem(name: 'panadol 500', note: 'twice daily'),
        ),
        'Panadol 500 — Twice daily',
      );
      expect(
        fieldLineText('Chief complaint', 'chest pain'),
        'Chief complaint: Chest pain',
      );
      expect(
        reviewAfterText('after 2 weeks'),
        'Review after: After 2 weeks',
      );
      final fields = findingsFields(
        MedicalRecordSummary(
          id: 'r1',
          visitDate: DateTime.utc(2026, 12, 20),
          examination: 'normal chest',
          labTests: 'cbc normal',
        ),
      );
      expect(fields.first.$2, 'Normal chest');
      expect(fields.last.$2, 'Cbc normal');
    });

    test('legacy items render through displayNote', () {
      const legacy = DrugItem(
        name: 'Metformin 500mg',
        dose: '1x2',
        duration: 'أسبوع',
      );
      expect(legacy.displayNote, '1x2 أسبوع');
      expect(treatmentRowText(legacy), 'Metformin 500mg — 1x2 أسبوع');
    });

    test('review-after line includes the entered duration verbatim', () {
      expect(reviewAfterText('أسبوعين'), 'Review after: أسبوعين');
      expect(reviewAfterRuns('أسبوعين'), [
        ('المراجعة بعد: ', true),
        ('أسبوعين', true),
      ]);
    });

    test('empty review-after produces no line (box hidden on the sheet)', () {
      expect(reviewAfterText('  '), '');
      expect(reviewAfterText(null), '');
      expect(reviewAfterRuns('  '), isEmpty);
      expect(reviewAfterRuns(null), isEmpty);
    });

    test('sheet section headings are English', () {
      expect(sheetHistoryTitle, 'Medical History');
      expect(sheetFindingsTitle, 'Examinations & Investigations');
      expect(sheetTreatmentLabel, 'Treatments');
      expect(sheetPshLabel, 'PSH');
      expect(sheetDoctorName, 'حسن علي عجيل الجبوري');
      expect(sheetCredentials, 'F.I.C.M.S (Cardiol.), CABM(Med.), M.B.Ch.B');
      expect(sheetSpecialtyLines, [
        'اختصاص دقيق (بورد) بأمراض القلب وقسطرة الشرايين وارتفاع ضغط الدم',
        'اختصاص (بورد) باطنية - صدرية - وداء السكري',
        'Interventional cardiologist',
      ]);
      expect(sheetFooter, 'مع تمنياتنا لكم بالصحة والعافية');
      expect(
        sheetClinicAddress,
        'الحلة / شارع ٦٠ / مجمع الأمل الطبي مجاور مجمع عشتار / مقابل شارع الحسينية',
      );
    });

    test('findings are five rows starting with Examination', () {
      expect(
        findingsFields(MedicalRecordSummary(
          id: 'r1',
          visitDate: _instant,
          examination: 'Chest clear',
          ecg: 'Normal sinus rhythm',
          echo: 'EF 55%',
          cathReport: 'Not done',
          labTests: 'CBC',
        )),
        [
          ('Examination', 'Chest clear'),
          ('ECG', 'Normal sinus rhythm'),
          ('Echo', 'EF 55%'),
          ('Cath report', 'Not done'),
          ('Lab tests', 'CBC'),
        ],
      );
      // Without a record every label still prints.
      expect(findingsFields(null).map((row) => row.$1),
          ['Examination', 'ECG', 'Echo', 'Cath report', 'Lab tests']);
    });

    test('formatTemp prints whole numbers without decimals', () {
      expect(formatTemp(36), '36');
      expect(formatTemp(36.5), '36.5');
      expect(formatTemp(null), '0');
    });
  });

  group('demo patient (2026-12-20 design reference)', () {
    test('every demo value renders through the sheet builders', () {
      final personal = personalFields(
        name: 'أحمد محمد علي',
        age: 58,
        phone: '07700000000',
        date: '19/12/2026',
      );
      expect(personal.first, 'الاسم: أحمد محمد علي');
      expect(personal[1], 'العمر: 58');
      expect(personal[2], 'التاريخ: 19/12/2026');
      expect(personal[3], 'الهاتف: 07700000000');

      final vitals4 = vitalsFields(VitalsSnapshot(
        patientId: 'demo',
        measuredAt: _instant,
        bpSys: 140,
        bpDia: 90,
        pr: 82,
        spo2: 97,
        temperature: 36.8,
      ));
      expect(vitals4, [
        'BP: 140/90 mmHg',
        'PR: 82 bpm',
        'SpO₂: 97%',
        'Temperature: 36.8°C',
      ]);

      expect(
        fieldLineText(sheetPmhLabel, 'Hypertension, Type 2 Diabetes Mellitus.'),
        'PMH: Hypertension, Type 2 Diabetes Mellitus.',
      );
      expect(
        fieldLineText(sheetChiefComplaintLabel,
            'Cough with shortness of breath on exertion.'),
        'Chief Complaint: Cough with shortness of breath on exertion.',
      );

      final treatments = [
        const DrugItem(name: 'Aspirin tab 100 mg', note: 'Once daily.'),
        const DrugItem(name: 'Plavix tab 75 mg', note: 'Once daily.'),
        const DrugItem(name: 'Metoprolol tab 50 mg', note: 'Half tablet daily.'),
        const DrugItem(name: 'Rosuvastatin tab 40 mg', note: 'Once daily.'),
        const DrugItem(
          name: 'Pantoprazole tab 40 mg',
          note: 'Once daily before food.',
        ),
      ];
      expect(treatmentRowText(treatments[0]), 'Aspirin tab 100 mg — Once daily.');
      expect(
        treatmentRowText(treatments[4]),
        'Pantoprazole tab 40 mg — Once daily before food.',
      );
      expect(reviewAfterText('أسبوعين'), 'Review after: أسبوعين');
    });
  });

  group('vitals 24-hour window', () {
    test('fresh values stay; stale values read as zeros', () {
      final measured = DateTime.utc(2026, 12, 18, 10);
      final fresh = VitalsSnapshot(
        patientId: 'p1',
        measuredAt: measured,
        bpSys: 120,
        bpDia: 70,
        pr: 60,
        spo2: 95,
        temperature: 36,
      );
      final within = measured.add(const Duration(hours: 23));
      final after = measured.add(const Duration(hours: 25));

      expect(fresh.isFresh(within), isTrue);
      expect(fresh.effectiveAt(within).bpSys, 120);

      expect(fresh.isFresh(after), isFalse);
      final zeroed = fresh.effectiveAt(after);
      expect(zeroed.bpSys, isNull);
      expect(zeroed.pr, isNull);
      expect(
        vitalsFields(zeroed),
        ['BP: 0/0 mmHg', 'PR: 0 bpm', 'SpO₂: 0%', 'Temperature: 0°C'],
      );
    });
  });

  group('suggestions dictionary (fake)', () {
    test('prefix match is case-insensitive and most-used first', () async {
      final repo = FakeSuggestionsRepository();
      await repo.record(SuggestionScopes.drugName,
          ['Aspirin tab 100mg', 'Aspirin', 'Amoxicillin']);
      await repo.record(SuggestionScopes.drugName, ['Aspirin']);

      final ordered = await repo.suggest(SuggestionScopes.drugName, 'as');
      expect(ordered.first, 'Aspirin'); // used twice -> first
      expect(ordered, containsAll(['Aspirin tab 100mg']));
      expect(ordered, isNot(contains('Amoxicillin')));

      expect(await repo.suggest(SuggestionScopes.drugName, 'asp'),
          containsAll(['Aspirin', 'Aspirin tab 100mg']));
      expect(await repo.suggest(SuggestionScopes.drugName, 'amo'),
          ['Amoxicillin']);
      expect(await repo.suggest(SuggestionScopes.drugName, 'zzz'), isEmpty);
    });

    test('scopes are independent', () async {
      final repo = FakeSuggestionsRepository();
      await repo.record(SuggestionScopes.pmh, ['سكري']);
      await repo.record(SuggestionScopes.ecg, ['normal sinus rhythm']);
      expect(await repo.suggest(SuggestionScopes.pmh, 'س'), ['سكري']);
      expect(await repo.suggest(SuggestionScopes.echo, 'س'), isEmpty);
    });
  });

  group('offline queueing for vitals and suggestions', () {
    late InMemoryOfflineStore store;

    setUp(() => store = InMemoryOfflineStore());

    test('vitals save is queued and cached', () async {
      final stub = StubVitals()..failNetwork = true;
      final engine = SyncEngine(store: store, handlers: {
        OfflineOpKinds.vitalsSave: (op) async => stub.save(
              VitalsDraft.fromJson(
                  Map<String, dynamic>.from(op.payload['draft'] as Map)),
            ),
      });
      final repo = OfflineVitalsRepository(stub, store, engine);

      await repo.save(VitalsDraft(
        patientId: 'p1',
        bpSys: 120,
        bpDia: 70,
        pr: 60,
        spo2: 95,
        temperature: 36,
        measuredAt: _instant,
      ));

      expect(store.ops.single.kind, OfflineOpKinds.vitalsSave);
      final cached = await repo.fetchForPatient('p1');
      expect(cached!.bpSys, 120);
    });

    test('complete prescription field values are queued and suggested offline',
        () async {
      final stub = StubSuggestions()..failNetwork = true;
      final engine = SyncEngine(store: store, handlers: {
        OfflineOpKinds.suggestionRecord: (op) async => stub.record(
              op.payload['scope'] as String,
              [for (final v in op.payload['values'] as List) v as String],
            ),
      });
      final repo = OfflineSuggestionsRepository(stub, store, engine);
      const note = 'Take one tablet every morning after breakfast';
      const reviewAfter = 'بعد أسبوعين من بدء العلاج';

      await repo.record(SuggestionScopes.drugNote, [note]);
      await repo.record(SuggestionScopes.reviewAfter, [reviewAfter]);
      expect(store.ops, hasLength(2));
      expect(store.ops.map((op) => op.kind),
          everyElement(OfflineOpKinds.suggestionRecord));

      expect(await repo.suggest(SuggestionScopes.drugNote, 'Take one'), [note]);
      expect(await repo.suggest(SuggestionScopes.reviewAfter, 'بعد أسبوع'),
          [reviewAfter]);
    });
  });

  group('bidi runs (Arabic fix 2026-12-20)', () {
    test('treatmentRuns splits name and note into single-direction runs',
        () {
      const latinName = DrugItem(name: 'Aspirin tab 100 mg', note: 'مرة واحدة.');
      expect(treatmentRuns(latinName), [
        ('Aspirin tab 100 mg', false),
        (' — ', false),
        ('مرة واحدة.', true),
      ]);

      const arabicName = DrugItem(name: 'مرتين يوميا', note: 'aspren 1*2');
      // The note's first letter is capitalized on the sheet.
      expect(treatmentRuns(arabicName), [
        ('Aspren 1*2', false),
        (' — ', false),
        ('مرتين يوميا', true),
      ]);
      expect(treatmentRowText(arabicName), 'Aspren 1*2 — مرتين يوميا');

      const noNote = DrugItem(name: 'X');
      expect(treatmentRuns(noNote), [('X', false)]);
    });

    test('isArabicText detects the Arabic script', () {
      expect(isArabicText('مرتين'), isTrue);
      expect(isArabicText('Aspirin 100 mg'), isFalse);
      expect(isArabicText('Aspirin — مرة'), isTrue);
      expect(isArabicText(''), isFalse);
      expect(isArabicText('07700000000'), isFalse);
    });
  });
}

final _instant = DateTime.utc(2026, 12, 19, 9);
