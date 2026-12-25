import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:clinic_app/core/errors.dart' show errInvalidValue;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/appointments/data/offline_appointments_repository.dart';
import 'package:clinic_app/features/dashboard/data/dashboard_repository.dart';
import 'package:clinic_app/features/dashboard/data/offline_dashboard_repository.dart';
import 'package:clinic_app/features/patients/data/offline_patients_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/prescriptions/data/offline_prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/records/data/offline_records_repository.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

import 'offline_stubs.dart';

void main() {
  final uuidRe = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

  late InMemoryOfflineStore store;
  late StubPatients patients;
  late StubAppointments appts;
  late StubDashboard dash;
  late SyncEngine engine;

  setUp(() {
    store = InMemoryOfflineStore();
    patients = StubPatients();
    appts = StubAppointments();
    dash = StubDashboard();
    engine = SyncEngine(store: store, handlers: {
      OfflineOpKinds.patientSave: (op) async => patients.save(
            PatientDraft.fromJson(Map<String, dynamic>.from(op.payload['draft'] as Map)),
          ),
      OfflineOpKinds.patientSetActive: (op) async => patients.setActive(
            op.payload['id'] as String,
            active: op.payload['active'] as bool,
          ),
      OfflineOpKinds.appointmentCreate: (op) async => appts.create(
            AppointmentDraft.fromJson(Map<String, dynamic>.from(op.payload['draft'] as Map)),
          ),
      OfflineOpKinds.appointmentStatus: (op) async => appts.updateStatus(
            op.payload['id'] as String,
            status: op.payload['status'] as String,
          ),
      OfflineOpKinds.reminderAck: (op) async => dash.acknowledgeReminder(
            op.payload['appointmentId'] as String,
          ),
      OfflineOpKinds.remindersAckAll: (op) async => dash.acknowledgeAllReminders(),
    });
  });

  group('OfflinePatientsRepository', () {
    test('offline save is queued, optimistic and visible in the offline list',
        () async {
      final repo = OfflinePatientsRepository(patients, store, engine);
      patients.failNetwork = true;

      final saved = await repo.save(
        PatientDraft(fullName: 'أحمد تجريبي', phone: '07701234567'),
      );

      expect(saved.id, matches(uuidRe));
      expect(saved.phone, '+9647701234567');
      expect(store.ops.single.kind, OfflineOpKinds.patientSave);
      expect((await repo.list()).map((p) => p.id), [saved.id]);
      expect(engine.status.isOnline, isFalse);
    });

    test('offline patient rejected on reconnect is preserved and not retried',
        () async {
      final repo = OfflinePatientsRepository(patients, store, engine);
      patients.failNetwork = true;

      final saved = await repo.save(
        PatientDraft(
          fullName: 'x',
          phone: '07701234567',
          notes: 'keep this draft',
        ),
      );

      expect(store.ops, hasLength(1));
      expect(store.ops.single.blocked, isFalse);
      expect((await repo.list()).single.id, saved.id);

      patients.failNetwork = false;
      patients.saveError = PostgrestException(
        message: 'new row violates check constraint',
        code: '23514',
      );

      await engine.flush();

      expect(patients.saveAttempts, 1);
      expect(store.ops, hasLength(1));
      final rejected = store.ops.single;
      expect(rejected.blocked, isTrue);
      expect(rejected.attempts, 1);
      expect(rejected.payload['draft']['full_name'], 'x');
      expect(rejected.payload['draft']['notes'], 'keep this draft');
      expect(rejected.payload['draft']['assigned_id'], saved.id);
      expect(engine.status.failedCount, 1);
      expect(engine.status.lastError, errInvalidValue);
      expect(engine.status.showBanner, isTrue);
      expect(engine.status.isOnline, isTrue);

      final cached =
          (await store.getJson(OfflineCacheKeys.patientsIndex())) as List;
      expect(cached.single['full_name'], 'x');
      expect(cached.single['notes'], 'keep this draft');

      // Recreating the engine (for example after an app restart) must not
      // hide the stored rejection or replay the blocked operation.
      final restartedEngine = SyncEngine(store: store, handlers: {
        OfflineOpKinds.patientSave: (op) async => patients.save(
              PatientDraft.fromJson(
                Map<String, dynamic>.from(op.payload['draft'] as Map),
              ),
            ),
      });
      await restartedEngine.flush();
      expect(restartedEngine.status.failedCount, 1);
      expect(restartedEngine.status.lastError, errInvalidValue);
      expect(patients.saveAttempts, 1);

      // A business rejection is terminal until the user explicitly retries or
      // discards it. Automatic flushes must not retry it forever.
      await engine.flush();
      await engine.flush();
      expect(patients.saveAttempts, 1);
      expect(store.ops.single.blocked, isTrue);
      expect(store.ops.single.payload['draft']['notes'], 'keep this draft');
    });

    test('online save syncs immediately and keeps the client id', () async {
      final repo = OfflinePatientsRepository(patients, store, engine);

      final saved = await repo.save(
        PatientDraft(fullName: 'زينب تجريبي', phone: '07709876543'),
      );

      expect(store.ops, isEmpty);
      expect(patients.saved.single.assignedId, saved.id);
      expect(engine.status.isOnline, isTrue);
    });

    test('list falls back to the cached rows while offline', () async {
      final repo = OfflinePatientsRepository(patients, store, engine);
      patients.listRows.add(const PatientSummary(
          id: 'p1', fullName: 'زينب', phone: '+9647701112223'));

      expect((await repo.list()).map((p) => p.id), ['p1']); // seeds cache
      patients.failNetwork = true;
      expect((await repo.list()).map((p) => p.id), ['p1']);
    });

    test('getById falls back to cache and never fabricates a missing row',
        () async {
      final repo = OfflinePatientsRepository(patients, store, engine);
      patients.details['p1'] = const PatientDetails(
          id: 'p1', fullName: 'زينب', phone: '+9647701112223', isActive: true);

      expect((await repo.getById('p1'))?.fullName, 'زينب'); // seeds cache
      patients.failNetwork = true;
      expect((await repo.getById('p1'))?.id, 'p1');
      await expectLater(repo.getById('nope'), throwsA(isA<Exception>()));
    });

    test('setActive is queued and applied optimistically', () async {
      final repo = OfflinePatientsRepository(patients, store, engine);
      patients.listRows.add(const PatientSummary(
          id: 'p1', fullName: 'أ', phone: '+9647701112223'));
      await repo.list();
      patients.failNetwork = true;

      await repo.setActive('p1', active: false);

      expect(store.ops.single.kind, OfflineOpKinds.patientSetActive);
      expect((await repo.list(includeInactive: true)).single.isActive, isFalse);
    });

    test('findByPhone works offline with normalized matching', () async {
      final repo = OfflinePatientsRepository(patients, store, engine);
      patients.listRows.add(const PatientSummary(
          id: 'p1', fullName: 'أحمد', phone: '+9647701234567'));
      await repo.list();
      patients.failNetwork = true;

      final found = await repo.findByPhone('0770 123 4567');
      expect(found?.id, 'p1');
    });

    test('a rejected delete rolls the optimistic hide back and throws',
        () async {
      // The remote rejects the delete (e.g. FK restrict 23503): the call
      // must surface the error and undo the cached hide — never fake success.
      final localStore = InMemoryOfflineStore();
      final localPatients = StubPatients();
      final localEngine = SyncEngine(store: localStore, handlers: {
        OfflineOpKinds.patientDelete: (op) async {
          throw StateError('fk-reject');
        },
      });
      final repo =
          OfflinePatientsRepository(localPatients, localStore, localEngine);
      localPatients.listRows.add(const PatientSummary(
          id: 'p1', fullName: 'أ', phone: '+9647701112223'));
      await repo.list();
      localPatients.failNetwork = true;

      await expectLater(repo.delete('p1'), throwsA(isA<StateError>()));

      final rows = await repo.list(includeInactive: true);
      expect(rows.single.id, 'p1'); // optimistic hide rolled back
      final pending = await localStore.pendingOps();
      expect(pending.single.kind, OfflineOpKinds.patientDelete);
      expect(pending.single.blocked, isTrue); // kept for retry/discard
      expect(pending.single.lastError, isNotEmpty);
    });
  });

  group('OfflineAppointmentsRepository', () {
    // A fixed far-future day keeps the past-guard and day keys deterministic.
    final base = DateTime.utc(2027, 6, 15, 9);
    AppointmentListItem item(String id, DateTime start, {String status = 'scheduled'}) =>
        AppointmentListItem(
          id: id,
          appointmentTime: start,
          endsAt: start.add(const Duration(minutes: 15)),
          status: status,
          patientId: 'p1',
          patientName: 'أحمد',
          patientPhone: '+9647701234567',
        );

    test('create rejects past times exactly like the database', () async {
      final repo = OfflineAppointmentsRepository(appts, store, engine);
      await expectLater(
        repo.create(AppointmentDraft(
          patientId: 'p1',
          appointmentTime: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
        )),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', 'P0001')
            .having((e) => e.message, 'message', 'appointment_in_past')),
      );
    });

    test('granted local path bypasses past guard but keeps overlap checks',
        () async {
      final repo = OfflineAppointmentsRepository(
        appts,
        store,
        engine,
        allowGuardBypass: true,
      );
      appts.failNetwork = true;
      final past = DateTime.now().toUtc().subtract(const Duration(days: 1));

      await repo.create(AppointmentDraft(
        patientId: 'p1',
        appointmentTime: past,
      ));
      expect(store.ops.single.kind, OfflineOpKinds.appointmentCreate);

      await expectLater(
        repo.create(AppointmentDraft(
          patientId: 'p2',
          appointmentTime: past.add(const Duration(minutes: 5)),
        )),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '23P01')),
      );
      expect(store.ops, hasLength(1));
    });

    test('create rejects an overlap with a cached row (23P01)', () async {
      final repo = OfflineAppointmentsRepository(appts, store, engine);
      appts.dayRows.add(item('a1', base));
      await repo.listDay(base); // seeds the day cache
      appts.failNetwork = true;

      await expectLater(
        repo.create(AppointmentDraft(
          patientId: 'p2',
          appointmentTime: base.add(const Duration(minutes: 5)),
        )),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '23P01')),
      );
    });

    test('create rejects an overlap with another queued create (23P01)',
        () async {
      final repo = OfflineAppointmentsRepository(appts, store, engine);
      appts.failNetwork = true;

      await repo.create(AppointmentDraft(patientId: 'p1', appointmentTime: base));
      await expectLater(
        repo.create(AppointmentDraft(
          patientId: 'p2',
          appointmentTime: base.add(const Duration(minutes: 10)),
        )),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '23P01')),
      );
    });

    test('offline create is queued and visible in the offline day list',
        () async {
      final repo = OfflineAppointmentsRepository(appts, store, engine);
      appts.failNetwork = true;

      await repo.create(AppointmentDraft(patientId: 'p1', appointmentTime: base));

      expect(store.ops.single.kind, OfflineOpKinds.appointmentCreate);
      final day = await repo.listDay(base);
      expect(day.single.id, matches(uuidRe));
      expect(engine.status.isOnline, isFalse);
    });

    test('updateStatus patches cached rows and queues the change', () async {
      final repo = OfflineAppointmentsRepository(appts, store, engine);
      appts.dayRows.add(item('a1', base));
      await repo.listDay(base); // seeds the day cache
      appts.failNetwork = true;

      await repo.updateStatus('a1', status: 'confirmed');

      expect((await repo.listDay(base)).single.status, 'confirmed');
      expect(store.ops.single.kind, OfflineOpKinds.appointmentStatus);
    });
  });

  group('appointment and prescription deletes (full access)', () {
    test('appointment delete clears every cached list and syncs immediately',
        () async {
      final localStore = InMemoryOfflineStore();
      final localAppts = StubAppointments();
      final localEngine = SyncEngine(store: localStore, handlers: {
        OfflineOpKinds.appointmentDelete: (op) async {
          localAppts.deletedIds.add(op.payload['id'] as String);
        },
      });
      final repo =
          OfflineAppointmentsRepository(localAppts, localStore, localEngine);
      const key = 'appts.day.2026-12-25';
      await localStore.putJson('appts.manifest', [key]);
      await localStore.putJson(key, [
        {'id': 'a1'},
      ]);
      await localStore.putJson(OfflineCacheKeys.apptById('a1'), {'id': 'a1'});
      await localStore.putJson(OfflineCacheKeys.dashToday(), [
        {'id': 'a1'},
      ]);

      await repo.delete('a1');

      // No local block: the delete reaches the server path immediately.
      expect(localAppts.deletedIds, ['a1']);
      expect(await localStore.pendingOps(), isEmpty);
      expect(await localStore.getJson(key), isEmpty);
      expect(await localStore.getJson(OfflineCacheKeys.dashToday()), isEmpty);
    });

    test('a rejected appointment delete restores the cached rows', () async {
      final localStore = InMemoryOfflineStore();
      final localAppts = StubAppointments();
      final localEngine = SyncEngine(store: localStore, handlers: {
        OfflineOpKinds.appointmentDelete: (op) async {
          throw StateError('server-reject');
        },
      });
      final repo =
          OfflineAppointmentsRepository(localAppts, localStore, localEngine);
      const key = 'appts.day.2026-12-25';
      await localStore.putJson('appts.manifest', [key]);
      await localStore.putJson(key, [
        {'id': 'a1'},
      ]);

      await expectLater(repo.delete('a1'), throwsA(isA<StateError>()));

      expect((await localStore.getJson(key) as List), isNotEmpty);
      final pending = await localStore.pendingOps();
      expect(pending.single.kind, OfflineOpKinds.appointmentDelete);
      expect(pending.single.blocked, isTrue);
    });

    test('prescription delete clears the patient cache and syncs immediately',
        () async {
      final localStore = InMemoryOfflineStore();
      final rxs = StubPrescriptions();
      final localEngine = SyncEngine(store: localStore, handlers: {
        OfflineOpKinds.prescriptionDelete: (op) async {
          rxs.deletedIds.add(op.payload['id'] as String);
        },
      });
      final repo = OfflinePrescriptionsRepository(rxs, localStore, localEngine);
      await localStore.putJson(OfflineCacheKeys.rxByPatient('p1'), [
        {'id': 'rx1'},
        {'id': 'rx2'},
      ]);

      await repo.delete('rx1', patientId: 'p1');

      expect(rxs.deletedIds, ['rx1']);
      expect(await localStore.pendingOps(), isEmpty);
      final rows =
          await localStore.getJson(OfflineCacheKeys.rxByPatient('p1')) as List;
      expect(rows, [
        {'id': 'rx2'},
      ]);
    });

    test('a rejected prescription delete restores the cached rows', () async {
      final localStore = InMemoryOfflineStore();
      final rxs = StubPrescriptions();
      final localEngine = SyncEngine(store: localStore, handlers: {
        OfflineOpKinds.prescriptionDelete: (op) async {
          throw StateError('server-reject');
        },
      });
      final repo = OfflinePrescriptionsRepository(rxs, localStore, localEngine);
      await localStore.putJson(OfflineCacheKeys.rxByPatient('p1'), [
        {'id': 'rx1'},
      ]);

      await expectLater(
          repo.delete('rx1', patientId: 'p1'), throwsA(isA<StateError>()));

      final rows =
          await localStore.getJson(OfflineCacheKeys.rxByPatient('p1')) as List;
      expect(rows, [
        {'id': 'rx1'},
      ]);
      final pending = await localStore.pendingOps();
      expect(pending.single.kind, OfflineOpKinds.prescriptionDelete);
      expect(pending.single.blocked, isTrue);
    });
  });

  test('an offline record keeps its examination in the cache and the queue',
      () async {
    final stub = StubRecords()..failNetwork = true;
    final recordsEngine = SyncEngine(store: store, handlers: {
      OfflineOpKinds.recordSave: (op) async => stub.save(
            MedicalRecordDraft.fromJson(
                Map<String, dynamic>.from(op.payload['draft'] as Map)),
          ),
    });
    final repo = OfflineRecordsRepository(stub, store, recordsEngine);

    await repo.save(MedicalRecordDraft(
      patientId: 'p1',
      visitDate: DateTime.utc(2026, 1, 1),
      examination: 'Chest clear',
    ));
    final cached = await repo.listForPatient('p1');
    expect(cached.single.examination, 'Chest clear');

    stub.failNetwork = false;
    await recordsEngine.flush();
    expect(stub.saved.single.examination, 'Chest clear');
  });

  group('read-only fallbacks (records, prescriptions, dashboard)', () {
    test('records fall back to the cached rows', () async {
      final stub = StubRecords();
      final repo = OfflineRecordsRepository(stub, store, engine);
      stub.rows.add(MedicalRecordSummary(
          id: 'r1', visitDate: DateTime.utc(2026, 1, 1), patientId: 'p1'));

      expect((await repo.listForPatient('p1')).map((r) => r.id), ['r1']);
      stub.failNetwork = true;
      expect((await repo.listForPatient('p1')).map((r) => r.id), ['r1']);
    });

    test('prescriptions fall back to the cached rows', () async {
      final stub = StubPrescriptions();
      final repo = OfflinePrescriptionsRepository(stub, store, engine);
      stub.rows.add(PrescriptionSummary(
        id: 'rx1',
        rxNumber: 1,
        items: const [DrugItem(name: 'باراسيتامول')],
        visitDate: DateTime.utc(2026, 1, 1),
      ));

      expect((await repo.listForPatient('p1')).single.rxNumber, 1);
      stub.failNetwork = true;
      expect((await repo.listForPatient('p1')).single.items.single.name, 'باراسيتامول');
    });

    test('stats fall back to the last synced numbers, never fabricated',
        () async {
      final repo = OfflineDashboardRepository(dash, store, engine);
      dash.stats = const DashboardStats(
          totalPatients: 10, weekPatients: 4, monthPatients: 6, yearPatients: 9);

      expect((await repo.fetchStats()).totalPatients, 10); // seeds cache
      dash.failNetwork = true;
      expect((await repo.fetchStats()).totalPatients, 10);

      final empty = OfflineDashboardRepository(
          StubDashboard()..failNetwork = true, InMemoryOfflineStore(), engine);
      await expectLater(empty.fetchStats(), throwsA(isA<Exception>()));
    });

    test('reminder ack is queued and applied optimistically', () async {
      final repo = OfflineDashboardRepository(dash, store, engine);
      dash.today = [
        TodayAppointment(
          id: 'a1',
          appointmentTime: DateTime.now().toUtc(),
          status: 'scheduled',
          reminderAcknowledged: false,
          patientId: 'p1',
          patientName: 'أحمد',
          patientPhone: '+9647701234567',
        ),
      ];
      await repo.fetchTodayAppointments(); // seeds cache
      dash.failNetwork = true;

      await repo.acknowledgeReminder('a1');

      expect((await repo.fetchTodayAppointments()).single.reminderAcknowledged, isTrue);
      expect(store.ops.single.kind, OfflineOpKinds.reminderAck);
    });
  });

  group('prescription and appointment edits (2026-12-20)', () {
    test('PrescriptionDraft round-trips the existing row id', () {
      final draft = PrescriptionDraft.fromJson({
        'id': 'rx-1',
        'patient_id': 'p1',
        'medical_record_id': 'r1',
        'visit_date': '2026-12-01T00:00:00.000Z',
        'items': [
          {'drug_name': 'Panadol', 'note': '1x1'},
        ],
        'review_after': 'أسبوع',
      });
      expect(draft.id, 'rx-1');
      expect(draft.reviewAfter, 'أسبوع');
      expect(draft.toJson()['id'], 'rx-1');
      expect(draft.toJson()['review_after'], 'أسبوع');
    });

    test('AppointmentDraft round-trips the existing row id', () {
      final draft = AppointmentDraft.fromJson({
        'id': 'a-9',
        'patient_id': 'p1',
        'appointment_time': '2026-12-25T10:00:00.000Z',
        'duration_minutes': 30,
      });
      expect(draft.id, 'a-9');
      expect(draft.toJson()['id'], 'a-9');
    });

    test('offline prescription update replaces the cached row and '
        'keeps the rx number', () async {
      final localStore = InMemoryOfflineStore();
      final localRxs = StubPrescriptions();
      final localEngine = SyncEngine(store: localStore, handlers: {
        OfflineOpKinds.prescriptionUpdate: (op) async => localRxs.update(
              PrescriptionDraft.fromJson(
                Map<String, dynamic>.from(op.payload['draft'] as Map),
              ),
            ),
      });
      final repo = OfflinePrescriptionsRepository(
        localRxs,
        localStore,
        localEngine,
      );
      await localStore.putJson(OfflineCacheKeys.rxByPatient('p1'), [
        {
          'id': 'rx-1',
          'rx_number': 7,
          'items': [
            {'drug_name': 'قديم'},
          ],
          'visit_date': '2026-12-01T00:00:00.000Z',
          'medical_record_id': 'r1',
          'notes': 'n',
          'review_after': 'قديم',
        },
      ]);

      final updated = await repo.update(
        PrescriptionDraft(
          id: 'rx-1',
          patientId: 'p1',
          medicalRecordId: 'r1',
          visitDate: DateTime.utc(2026, 12, 1),
          items: const [DrugItem(name: 'Panadol', note: '1x1')],
          reviewAfter: 'أسبوع',
        ),
      );

      expect(updated.rxNumber, 7);
      final rows =
          (await localStore.getJson(OfflineCacheKeys.rxByPatient('p1'))) as List;
      expect(rows, hasLength(1));
      final row = Map<String, dynamic>.from(rows.single as Map);
      expect(row['review_after'], 'أسبوع');
      expect(row['rx_number'], 7);
      expect(localRxs.updated.single.id, 'rx-1');
      expect(await localStore.pendingOps(), isEmpty);
    });

    test('a rejected prescription update restores the cached rows', () async {
      final localStore = InMemoryOfflineStore();
      final localRxs = StubPrescriptions();
      final localEngine = SyncEngine(store: localStore, handlers: {
        OfflineOpKinds.prescriptionUpdate: (op) async {
          throw StateError('server-reject');
        },
      });
      final repo = OfflinePrescriptionsRepository(
        localRxs,
        localStore,
        localEngine,
      );
      await localStore.putJson(OfflineCacheKeys.rxByPatient('p1'), [
        {
          'id': 'rx-1',
          'rx_number': 7,
          'items': [
            {'drug_name': 'قديم'},
          ],
          'visit_date': '2026-12-01T00:00:00.000Z',
          'medical_record_id': 'r1',
        },
      ]);

      await expectLater(
        repo.update(
          PrescriptionDraft(
            id: 'rx-1',
            patientId: 'p1',
            medicalRecordId: 'r1',
            visitDate: DateTime.utc(2026, 12, 1),
            items: const [DrugItem(name: 'Panadol')],
          ),
        ),
        throwsA(isA<StateError>()),
      );

      final rows =
          (await localStore.getJson(OfflineCacheKeys.rxByPatient('p1'))) as List;
      expect(Map<String, dynamic>.from(rows.single as Map)['rx_number'], 7);
      final pending = await localStore.pendingOps();
      expect(pending.single.kind, OfflineOpKinds.prescriptionUpdate);
      expect(pending.single.blocked, isTrue);
    });

    test('offline appointment update moves the row to the new day and '
        'queues the op', () async {
      final localStore = InMemoryOfflineStore();
      final localAppts = StubAppointments();
      final localEngine = SyncEngine(store: localStore, handlers: {
        OfflineOpKinds.appointmentUpdate: (op) async => localAppts.update(
              AppointmentDraft.fromJson(
                Map<String, dynamic>.from(op.payload['draft'] as Map),
              ),
            ),
      });
      final repo = OfflineAppointmentsRepository(
        localAppts,
        localStore,
        localEngine,
      );
      const key = 'appts.day.2026-12-25';
      await localStore.putJson('appts.manifest', [key]);
      await localStore.putJson(key, [
        {'id': 'a1', 'appointment_time': '2026-12-25T10:00:00.000Z'},
      ]);
      await localStore.putJson(OfflineCacheKeys.apptById('a1'), {'id': 'a1'});

      await repo.update(
        AppointmentDraft(
          id: 'a1',
          patientId: 'p1',
          appointmentTime: DateTime.utc(2026, 12, 26, 13),
          durationMinutes: 30,
          notes: 'ملاحظة',
        ),
      );

      expect(localAppts.updatedDrafts.single.id, 'a1');
      expect(await localStore.getJson(key), isEmpty);
      final moved = await localStore.getJson(OfflineCacheKeys.apptDay(
        OfflineAppointmentsRepository.dayKeyOf(DateTime.utc(2026, 12, 26, 13)),
      ));
      final row = Map<String, dynamic>.from((moved as List).single as Map);
      expect(row['id'], 'a1');
      expect(row['notes'], 'ملاحظة');
      expect(await localStore.pendingOps(), isEmpty);
    });
  });
}
