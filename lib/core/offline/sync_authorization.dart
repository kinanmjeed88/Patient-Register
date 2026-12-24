import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';

Map<String, dynamic> _draftMap(PendingOp op) {
  final draft = op.payload['draft'];
  if (draft is! Map) throw const FormatException('missing draft');
  return Map<String, dynamic>.from(draft);
}

/// Whether the current role may replay [op] without relying on the UI.
///
/// This is deliberately a second authorization boundary: queued operations
/// may have been created by another user, or while the device was offline.
/// Unknown roles and malformed operations fail closed. The database RLS and
/// triggers remain the final authority for direct PostgREST calls.
bool canSyncForRole(AccountRole role, PendingOp op) {
  if (role.isAdmin) return true;
  if (!role.isSecondary) return false;

  try {
    switch (op.kind) {
      case OfflineOpKinds.patientSave:
        final draft = PatientDraft.fromJson(_draftMap(op));
        // A secondary may create a patient, but may not supply the legacy
        // clinical fields which the database trigger reserves for admins.
        return draft.id == null &&
            draft.gender == null &&
            draft.diseaseType == null &&
            draft.diagnosisDate == null &&
            draft.illnessDuration == null &&
            draft.notes == null;
      case OfflineOpKinds.appointmentCreate:
        final draft = AppointmentDraft.fromJson(_draftMap(op));
        // Do not let a forged queued payload turn a create into an update or
        // a non-default appointment status.
        return draft.id == null && draft.status == 'scheduled';
      case OfflineOpKinds.vitalsSave:
        final draft = VitalsDraft.fromJson(_draftMap(op));
        // SupabaseVitalsRepository uses INSERT (never upsert) for this role.
        // The provider additionally checks for an existing row before replay.
        return draft.patientId.isNotEmpty;
      default:
        return false;
    }
  } catch (_) {
    // Invalid JSON/date/type data is not a reason to execute anything.
    return false;
  }
}
