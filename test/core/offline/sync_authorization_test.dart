import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_authorization.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';

import 'offline_stubs.dart';

void main() {
  PendingOp queued(String kind, Map<String, dynamic> draft) => PendingOp(
        id: 'op-${draft.hashCode}',
        kind: kind,
        payload: {'draft': draft},
        createdAt: DateTime.utc(2026, 12, 24),
      );

  PendingOp operation(String kind, Map<String, dynamic> payload) => PendingOp(
        id: 'op-${payload.hashCode}',
        kind: kind,
        payload: payload,
        createdAt: DateTime.utc(2026, 12, 24),
      );

  Map<String, dynamic> patient({String? id, String? notes}) => {
        'id': id,
        'full_name': 'Test Patient',
        'phone': '07700000000',
        'notes': notes,
      };

  Map<String, dynamic> appointment({String? id, String status = 'scheduled'}) =>
      {
        'id': id,
        'patient_id': 'patient-1',
        'appointment_time': '2026-12-25T10:00:00Z',
        'status': status,
      };

  test('unknown role and malformed queued data fail closed', () {
    final create = queued(OfflineOpKinds.patientSave, patient());
    expect(canSyncForRole(AccountRole.unknown, create), isFalse);
    expect(canSyncForRole(AccountRole.secondary, create), isTrue);
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(OfflineOpKinds.patientSave, {'full_name': 'missing fields'}),
      ),
      isFalse,
    );
  });

  test('secondary patient create cannot edit or supply clinical fields', () {
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(OfflineOpKinds.patientSave, patient(id: 'existing')),
      ),
      isFalse,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(OfflineOpKinds.patientSave, patient(notes: 'admin only')),
      ),
      isFalse,
    );
    expect(
      canSyncForRole(
        AccountRole.admin,
        queued(OfflineOpKinds.patientSave, patient(id: 'existing')),
      ),
      isTrue,
    );
  });

  test('secondary appointment create is limited to a new scheduled row', () {
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(OfflineOpKinds.appointmentCreate, appointment()),
      ),
      isTrue,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(
          OfflineOpKinds.appointmentCreate,
          appointment(id: 'existing'),
        ),
      ),
      isFalse,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(
          OfflineOpKinds.appointmentCreate,
          appointment(status: 'confirmed'),
        ),
      ),
      isFalse,
    );
  });

  test('vitals update requires the patient edit grant', () {
    final valid = queued(OfflineOpKinds.vitalsSave, {
      'patient_id': 'patient-1',
      'bp_sys': 120,
    });
    final edit = AccountPermissions(canEditPatients: true);

    // The first measurement remains available without an additional grant.
    expect(canSyncForRole(AccountRole.secondary, valid), isTrue);
    expect(
      canSyncForRole(
        AccountRole.secondary,
        valid,
        vitalsExists: false,
      ),
      isTrue,
    );
    // Once the server reports an existing row, the same operation is an update.
    expect(
      canSyncForRole(
        AccountRole.secondary,
        valid,
        vitalsExists: true,
      ),
      isFalse,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        valid,
        permissions: AccountPermissions(canDeletePatients: true),
        vitalsExists: true,
      ),
      isFalse,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        valid,
        permissions: edit,
        vitalsExists: true,
      ),
      isTrue,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(OfflineOpKinds.vitalsSave, {'bp_sys': 120}),
        vitalsExists: false,
      ),
      isFalse,
    );
  });

  test('patient edit and delete grants remain independent', () {
    final editOnly = AccountPermissions(canEditPatients: true);
    final deleteOnly = AccountPermissions(canDeletePatients: true);
    final update = queued(
      OfflineOpKinds.patientSave,
      patient(id: 'existing'),
    );
    final delete = operation(OfflineOpKinds.patientDelete, {
      'id': 'existing',
    });

    expect(
      canSyncForRole(
        AccountRole.secondary,
        update,
        permissions: editOnly,
      ),
      isTrue,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        delete,
        permissions: editOnly,
      ),
      isFalse,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        update,
        permissions: deleteOnly,
      ),
      isFalse,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        delete,
        permissions: deleteOnly,
      ),
      isTrue,
    );
    // Edit permission never turns a create into permission to supply the
    // legacy clinical fields reserved by the database trigger.
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(OfflineOpKinds.patientSave, patient(notes: 'admin only')),
        permissions: editOnly,
      ),
      isFalse,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        operation(OfflineOpKinds.patientSetActive, {
          'id': 'existing',
          'active': false,
        }),
        permissions: AccountPermissions.full,
      ),
      isFalse,
    );
  });

  test('full appointment grant covers queued appointment operations only', () {
    final manage = AccountPermissions(canManageAppointments: true);
    final update = queued(
      OfflineOpKinds.appointmentUpdate,
      appointment(id: 'appointment-1'),
    );
    final status = operation(OfflineOpKinds.appointmentStatus, {
      'id': 'appointment-1',
      'status': 'completed',
    });
    final delete = operation(OfflineOpKinds.appointmentDelete, {
      'id': 'appointment-1',
    });
    final reminder = operation(OfflineOpKinds.reminderAck, {
      'appointmentId': 'appointment-1',
    });

    for (final op in [update, status, delete, reminder]) {
      expect(
        canSyncForRole(
          AccountRole.secondary,
          op,
          permissions: manage,
        ),
        isTrue,
      );
      expect(
        canSyncForRole(AccountRole.secondary, op),
        isFalse,
      );
    }
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(
          OfflineOpKinds.appointmentCreate,
          appointment(status: 'confirmed'),
        ),
        permissions: manage,
      ),
      isTrue,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(
          OfflineOpKinds.appointmentCreate,
          appointment(status: 'completed'),
        ),
        permissions: manage,
      ),
      isTrue,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        queued(
          OfflineOpKinds.appointmentCreate,
          appointment(status: 'not-a-status'),
        ),
        permissions: manage,
      ),
      isFalse,
    );
    expect(
      canSyncForRole(
        AccountRole.secondary,
        operation(OfflineOpKinds.recordSave, const {}),
        permissions: AccountPermissions.full,
      ),
      isFalse,
    );
  });

  test('authorization runs before an unknown handler is discarded', () async {
    final store = InMemoryOfflineStore();
    final op = PendingOp(
      id: 'unknown',
      kind: 'future_operation',
      payload: const {},
      createdAt: DateTime.utc(2026, 12, 24),
    );
    await store.enqueue(op);
    final engine = SyncEngine(
      store: store,
      handlers: <String, PendingOpHandler>{},
      canHandle: (op) async => false,
    );

    await engine.flush();

    final pending = await store.pendingOps();
    expect(pending, hasLength(1));
    expect(pending.single.id, 'unknown');
    expect(pending.single.blocked, isTrue);
    expect(engine.status.failedCount, 1);
  });
}
