import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/features/patients/data/offline_vitals_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/ui/clinic_sheet_lines.dart';
import 'package:clinic_app/features/suggestions/data/fake_suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/data/offline_suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';

import '../core/offline/offline_stubs.dart';

void main() {
  group('consultation sheet lines (A4, user 2026-12-19)', () {
    test('personal strip is exactly one line with the four fields', () {
      expect(
        personalLineText(
          name: 'أحمد علي',
          age: 40,
          phone: '07701234567',
          address: 'بغداد',
        ),
        'الاسم: أحمد علي   العمر: 40   الهاتف: 07701234567   العنوان: بغداد',
      );
      // Missing age/address degrade to dashes, still one line.
      final line = personalLineText(
        name: 'أحمد',
        age: null,
        phone: '07701234567',
        address: '  ',
      );
      expect(line, 'الاسم: أحمد   العمر: -   الهاتف: 07701234567   العنوان: -');
      expect(line.contains('\n'), isFalse);
    });

    test('vitals strip is exactly one LTR line with fixed labels', () {
      final line = vitalsLineText(const VitalsSnapshot(
        patientId: 'p1',
        measuredAt: _instant,
        bpSys: 120,
        bpDia: 70,
        pr: 60,
        spo2: 95,
        temperature: 36,
      ));
      expect(line,
          'BP: 120/70 mmHg   PR: 60 bpm   SpO₂: 95%   Temperature: 36°C');
    });

    test('missing numbers print as zeros', () {
      final line = vitalsLineText(const VitalsSnapshot(
        patientId: 'p1',
        measuredAt: _instant,
      ));
      expect(line,
          'BP: 0/0 mmHg   PR: 0 bpm   SpO₂: 0%   Temperature: 0°C');
    });

    test('treatment lines are numbered with the note after the name', () {
      expect(
        treatmentLineText(
          1,
          const DrugItem(
            name: 'Aspirin tab 100m 1x1',
            note: 'بعد الطعام لمدة شهر',
          ),
        ),
        '1- Aspirin tab 100m 1x1   بعد الطعام لمدة شهر',
      );
      expect(
        treatmentLineText(2, const DrugItem(name: 'Atorvastatin 20mg')),
        '2- Atorvastatin 20mg',
      );
    });

    test('legacy items render through displayNote', () {
      const legacy = DrugItem(
        name: 'Metformin 500mg',
        dose: '1x2',
        duration: 'أسبوع',
      );
      expect(legacy.displayNote, '1x2 أسبوع');
      expect(treatmentLineText(1, legacy), '1- Metformin 500mg   1x2 أسبوع');
    });

    test('formatTemp prints whole numbers without decimals', () {
      expect(formatTemp(36), '36');
      expect(formatTemp(36.5), '36.5');
      expect(formatTemp(null), '0');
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
        vitalsLineText(zeroed),
        'BP: 0/0 mmHg   PR: 0 bpm   SpO₂: 0%   Temperature: 0°C',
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

    test('suggestion recording is queued and serves offline', () async {
      final stub = StubSuggestions()..failNetwork = true;
      final engine = SyncEngine(store: store, handlers: {
        OfflineOpKinds.suggestionRecord: (op) async => stub.record(
              op.payload['scope'] as String,
              [for (final v in op.payload['values'] as List) v as String],
            ),
      });
      final repo = OfflineSuggestionsRepository(stub, store, engine);

      await repo.record(SuggestionScopes.drugName, ['Aspirin']);
      expect(store.ops.single.kind, OfflineOpKinds.suggestionRecord);

      expect(await repo.suggest(SuggestionScopes.drugName, 'asp'),
          ['Aspirin']);
    });
  });
}

const _instant = DateTime.utc(2026, 12, 19, 9);
