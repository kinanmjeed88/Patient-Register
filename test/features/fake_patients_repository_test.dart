import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/features/patients/data/fake_patients_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';

void main() {
  FakePatientsRepository build() => FakePatientsRepository(
        records: const [
          PatientDetails(
            id: 'p1',
            fullName: 'أحمد علي',
            phone: '+9647701112223',
            isActive: true,
          ),
          PatientDetails(
            id: 'p2',
            fullName: 'خالد ناصر',
            phone: '+9647704445556',
            isActive: true,
          ),
          PatientDetails(
            id: 'p3',
            fullName: 'مروان قديم',
            phone: '+9647707778889',
            isActive: false,
          ),
        ],
      );

  group('FakePatientsRepository contract', () {
    test('list hides inactive unless includeInactive', () async {
      final repo = build();
      final active = await repo.list();
      expect(active.map((p) => p.id), ['p1', 'p2']);

      final all = await repo.list(includeInactive: true);
      expect(all.map((p) => p.id), ['p1', 'p2', 'p3']);
    });

    test('list orders by full name', () async {
      final repo = build();
      final all = await repo.list(includeInactive: true);
      expect(all.map((p) => p.fullName),
          ['أحمد علي', 'خالد ناصر', 'مروان قديم']);
    });

    test('list searches name and phone', () async {
      final repo = build();
      final byName = await repo.list(query: 'خالد');
      expect(byName.map((p) => p.id), ['p2']);

      final byPhone = await repo.list(query: '770444');
      expect(byPhone.map((p) => p.id), ['p2']);
    });

    test('list pages with offset/limit', () async {
      final records = [
        for (var i = 1; i <= 25; i++)
          PatientDetails(
            id: 'x$i',
            fullName: 'مريض$i'.padLeft(6, '0'),
            phone: '+9647700000$i',
            isActive: true,
          ),
      ];
      final repo = FakePatientsRepository(records: records);
      final page1 = await repo.list(offset: 0, limit: 20);
      final page2 = await repo.list(offset: 20, limit: 20);
      expect(page1, hasLength(20));
      expect(page2, hasLength(5));
    });

    test('findByPhone honors excludeId', () async {
      final repo = build();
      final found = await repo.findByPhone('+9647701112223');
      expect(found?.id, 'p1');

      final excluded = await repo.findByPhone('+9647701112223',
          excludeId: 'p1');
      expect(excluded, isNull);
    });

    test('save creates then updates', () async {
      final repo = FakePatientsRepository();
      final created = await repo.save(
        PatientDraft(fullName: 'جديد مولود', phone: '+9647701230000'),
      );
      expect(created.id, isNotEmpty);

      final updated = await repo.save(
        PatientDraft(
          id: created.id,
          fullName: 'جديد مولود',
          phone: '+9647701230001',
        ),
      );
      expect(updated.phone, '+9647701230001');

      final fetched = await repo.getById(created.id);
      expect(fetched?.phone, '+9647701230001');
      expect(fetched?.isActive, isTrue);
    });

    test('setActive disables and re-enables', () async {
      final repo = build();
      await repo.setActive('p1', active: false);
      expect((await repo.getById('p1'))?.isActive, isFalse);
      expect((await repo.list()).map((p) => p.id), ['p2']);

      await repo.setActive('p1', active: true);
      expect((await repo.list()).map((p) => p.id), ['p1', 'p2']);
    });
  });
}
