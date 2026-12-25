import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/shared_prefs_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/offline/sync_authorization.dart';
import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/appointments/data/offline_appointments_repository.dart';
import 'package:clinic_app/features/appointments/data/supabase_appointments_repository.dart';
import 'package:clinic_app/features/dashboard/data/dashboard_repository.dart';
import 'package:clinic_app/features/dashboard/data/offline_dashboard_repository.dart';
import 'package:clinic_app/features/dashboard/data/supabase_dashboard_repository.dart';
import 'package:clinic_app/features/patients/data/offline_patients_repository.dart';
import 'package:clinic_app/features/patients/data/offline_vitals_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/data/supabase_patients_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/patients/data/supabase_vitals_repository.dart';
import 'package:clinic_app/features/prescriptions/data/offline_prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/data/supabase_prescriptions_repository.dart';
import 'package:clinic_app/features/records/data/offline_records_repository.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/data/supabase_records_repository.dart';
import 'package:clinic_app/features/suggestions/data/offline_suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/data/supabase_suggestions_repository.dart';

export 'sync_authorization.dart' show canSyncForRole;

/// Local cache + pending-write queue (shared_preferences backing).
final offlineStoreProvider = Provider<OfflineStore>(
  (ref) => SharedPrefsOfflineStore.defaults(),
);

/// Connectivity belief + queue length watched by the dashboard banner.
final syncStatusProvider = StateProvider<SyncStatus>(
  (ref) => const SyncStatus(isOnline: true, pendingCount: 0),
);

/// Replays queued writes against Supabase (FIFO) and retries on a timer.
///
/// Handlers call the plain Supabase repositories (not the offline
/// decorators) so a replay is a pure remote write.
final syncEngineProvider = Provider<SyncEngine>((ref) {
  final remotePatients = SupabasePatientsRepository(ClinicSupabase.client);
  final remoteAppointments = SupabaseAppointmentsRepository(ClinicSupabase.client);
  final remoteDashboard = SupabaseDashboardRepository(ClinicSupabase.client);
  final remoteRecords = SupabaseRecordsRepository(ClinicSupabase.client);
  final remotePrescriptions = SupabasePrescriptionsRepository(ClinicSupabase.client);
  final remoteVitals = SupabaseVitalsRepository(ClinicSupabase.client);
  final remoteSuggestions = SupabaseSuggestionsRepository(ClinicSupabase.client);

  final engine = SyncEngine(
    store: ref.watch(offlineStoreProvider),
    handlers: {
      OfflineOpKinds.patientSave: (op) async {
        final draft = PatientDraft.fromJson(
          Map<String, dynamic>.from(op.payload['draft'] as Map),
        );
        await remotePatients.save(draft);
      },
      OfflineOpKinds.patientSetActive: (op) async {
        await remotePatients.setActive(
          op.payload['id'] as String,
          active: op.payload['active'] as bool,
        );
      },
      OfflineOpKinds.patientDelete: (op) async {
        await remotePatients.delete(op.payload['id'] as String);
      },
      OfflineOpKinds.appointmentCreate: (op) async {
        final draft = AppointmentDraft.fromJson(
          Map<String, dynamic>.from(op.payload['draft'] as Map),
        );
        await remoteAppointments.create(draft);
      },
      OfflineOpKinds.appointmentStatus: (op) async {
        await remoteAppointments.updateStatus(
          op.payload['id'] as String,
          status: op.payload['status'] as String,
        );
      },
      OfflineOpKinds.appointmentDelete: (op) async {
        await remoteAppointments.delete(op.payload['id'] as String);
      },
      OfflineOpKinds.appointmentUpdate: (op) async {
        await remoteAppointments.update(
          AppointmentDraft.fromJson(
            Map<String, dynamic>.from(op.payload['draft'] as Map),
          ),
        );
      },
      OfflineOpKinds.reminderAck: (op) async {
        await remoteDashboard.acknowledgeReminder(
          op.payload['appointmentId'] as String,
        );
      },
      OfflineOpKinds.remindersAckAll: (op) async {
        await remoteDashboard.acknowledgeAllReminders();
      },
      OfflineOpKinds.recordSave: (op) async {
        final draft = MedicalRecordDraft.fromJson(
          Map<String, dynamic>.from(op.payload['draft'] as Map),
        );
        await remoteRecords.save(draft);
      },
      OfflineOpKinds.recordDelete: (op) async {
        await remoteRecords.delete(op.payload['id'] as String);
      },
      OfflineOpKinds.prescriptionCreate: (op) async {
        final draft = PrescriptionDraft.fromJson(
          Map<String, dynamic>.from(op.payload['draft'] as Map),
        );
        await remotePrescriptions.create(draft);
      },
      OfflineOpKinds.prescriptionDelete: (op) async {
        await remotePrescriptions.delete(
          op.payload['id'] as String,
          patientId: op.payload['patientId'] as String,
        );
      },
      OfflineOpKinds.prescriptionUpdate: (op) async {
        await remotePrescriptions.update(
          PrescriptionDraft.fromJson(
            Map<String, dynamic>.from(op.payload['draft'] as Map),
          ),
        );
      },
      OfflineOpKinds.vitalsSave: (op) async {
        final draft = VitalsDraft.fromJson(
          Map<String, dynamic>.from(op.payload['draft'] as Map),
        );
        await remoteVitals.save(draft);
      },
      OfflineOpKinds.suggestionRecord: (op) async {
        await remoteSuggestions.record(
          op.payload['scope'] as String,
          [for (final v in op.payload['values'] as List) v as String],
        );
      },
    },
    autoFlushInterval: const Duration(seconds: 30),
    onStatus: (status) => ref.read(syncStatusProvider.notifier).state = status,
    canHandle: (op) async {
      final role = ref.read(accountRoleProvider);
      final permissions = ref.read(accountPermissionsProvider);
      if (!canSyncForRole(role, op, permissions: permissions)) return false;
      if (role.isSecondary && op.kind == OfflineOpKinds.vitalsSave) {
        final draft = VitalsDraft.fromJson(
          Map<String, dynamic>.from(op.payload['draft'] as Map),
        );
        // A first measurement keeps the original create-only path. If a row
        // already exists, re-check with its actual existence so only the
        // patient-edit grant can authorize an update. This also gives the
        // caller an immediate rejection and rolls back the optimistic cache.
        final existing = await remoteVitals.fetchForPatient(draft.patientId);
        if (!canSyncForRole(
          role,
          op,
          permissions: permissions,
          vitalsExists: existing != null,
        )) {
          return false;
        }
        // Do not replay under a different account/role/permission set after
        // the asynchronous existing-row check.
        return ref.read(accountRoleProvider) == role &&
            ref.read(accountPermissionsProvider) == permissions;
      }
      // Re-check after the asynchronous authorization boundary so a session
      // or permission change cannot replay an older queued operation.
      return ref.read(accountRoleProvider) == role &&
          ref.read(accountPermissionsProvider) == permissions;
    },
  );
  ref.onDispose(engine.dispose);
  return engine;
});

/// Offline-first patients repository (Supabase + cache + queue).
final offlinePatientsRepositoryProvider = Provider<PatientsRepository>((ref) {
  return OfflinePatientsRepository(
    SupabasePatientsRepository(ClinicSupabase.client),
    ref.watch(offlineStoreProvider),
    ref.watch(syncEngineProvider),
  );
});

/// Offline-first appointments repository.
final offlineAppointmentsRepositoryProvider =
    Provider<AppointmentsRepository>((ref) {
  final role = ref.watch(accountRoleProvider);
  final permissions = ref.watch(accountPermissionsProvider);
  return OfflineAppointmentsRepository(
    SupabaseAppointmentsRepository(ClinicSupabase.client),
    ref.watch(offlineStoreProvider),
    ref.watch(syncEngineProvider),
    allowGuardBypass:
        role.isSecondary && permissions.canManageAppointments,
  );
});

/// Offline-first records repository.
final offlineRecordsRepositoryProvider = Provider<RecordsRepository>((ref) {
  return OfflineRecordsRepository(
    SupabaseRecordsRepository(ClinicSupabase.client),
    ref.watch(offlineStoreProvider),
    ref.watch(syncEngineProvider),
  );
});

/// Offline-first prescriptions repository.
final offlinePrescriptionsRepositoryProvider =
    Provider<PrescriptionsRepository>((ref) {
  return OfflinePrescriptionsRepository(
    SupabasePrescriptionsRepository(ClinicSupabase.client),
    ref.watch(offlineStoreProvider),
    ref.watch(syncEngineProvider),
  );
});

/// Offline-first dashboard repository.
final offlineDashboardRepositoryProvider = Provider<DashboardRepository>((ref) {
  return OfflineDashboardRepository(
    SupabaseDashboardRepository(ClinicSupabase.client),
    ref.watch(offlineStoreProvider),
    ref.watch(syncEngineProvider),
  );
});

/// Offline-first vitals repository.
final offlineVitalsRepositoryProvider = Provider<VitalsRepository>((ref) {
  return OfflineVitalsRepository(
    SupabaseVitalsRepository(ClinicSupabase.client),
    ref.watch(offlineStoreProvider),
    ref.watch(syncEngineProvider),
  );
});

/// Offline-first suggestions repository.
final offlineSuggestionsRepositoryProvider =
    Provider<SuggestionsRepository>((ref) {
  return OfflineSuggestionsRepository(
    SupabaseSuggestionsRepository(ClinicSupabase.client),
    ref.watch(offlineStoreProvider),
    ref.watch(syncEngineProvider),
  );
});
