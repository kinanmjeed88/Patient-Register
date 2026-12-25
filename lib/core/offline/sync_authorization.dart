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

String? _payloadId(PendingOp op, String key) {
  final value = op.payload[key];
  return value is String && value.isNotEmpty ? value : null;
}

/// Whether the current account may replay [op] without relying on the UI.
///
/// This is deliberately a second authorization boundary: queued operations
/// may have been created by another user, or while the device was offline.
/// Unknown roles, malformed operations, and missing grants fail closed. The
/// database RLS and triggers remain the final authority for direct PostgREST
/// calls. Administrators retain the existing full-access behavior.
/// [vitalsExists] supplies the server-side existence check for a vitals save:
/// a secondary account may create a first measurement without the edit grant,
/// but updating an existing measurement requires [AccountPermissions.canEditPatients].
bool canSyncForRole(
  AccountRole role,
  PendingOp op, {
  AccountPermissions permissions = AccountPermissions.none,
  bool? vitalsExists,
}) {
  if (role.isAdmin) return true;
  if (!role.isSecondary) return false;

  final effective = AccountPermissions.forRole(role, permissions);
  try {
    switch (op.kind) {
      case OfflineOpKinds.patientSave:
        final draft = PatientDraft.fromJson(_draftMap(op));
        if (draft.id != null) {
          // Editing an existing patient is a separate grant. The database
          // trigger still protects identity, visit dates, and active state.
          return effective.canEditPatients && draft.id!.isNotEmpty;
        }
        // Creating a patient retains the original create-only field
        // restrictions even when the account can edit existing patients.
        return draft.gender == null &&
            draft.diseaseType == null &&
            draft.diagnosisDate == null &&
            draft.illnessDuration == null &&
            draft.notes == null;
      case OfflineOpKinds.patientDelete:
        return effective.canDeletePatients &&
            _payloadId(op, 'id') != null;
      case OfflineOpKinds.appointmentCreate:
        final draft = AppointmentDraft.fromJson(_draftMap(op));
        if (draft.id != null ||
            draft.patientId.isEmpty ||
            draft.durationMinutes <= 0) {
          return false;
        }
        if (!effective.canManageAppointments) {
          return draft.status == 'scheduled';
        }
        // The user-confirmed unrestricted secondary path bypasses
        // guard_appointment, including initial status and past-time rules.
        // The database CHECK still limits status to these five values and
        // FK/CHECK/exclusion constraints remain enforced.
        return const {
          'scheduled',
          'confirmed',
          'completed',
          'cancelled',
          'no_show',
        }.contains(draft.status);
      case OfflineOpKinds.appointmentUpdate:
        if (!effective.canManageAppointments) return false;
        final draft = AppointmentDraft.fromJson(_draftMap(op));
        return draft.id != null &&
            draft.id!.isNotEmpty &&
            draft.patientId.isNotEmpty &&
            draft.durationMinutes > 0 &&
            const {
              'scheduled',
              'confirmed',
              'completed',
              'cancelled',
              'no_show',
            }.contains(draft.status);
      case OfflineOpKinds.appointmentStatus:
        if (!effective.canManageAppointments ||
            _payloadId(op, 'id') == null) {
          return false;
        }
        final status = op.payload['status'];
        return status is String &&
            const {
              'scheduled',
              'confirmed',
              'completed',
              'cancelled',
              'no_show',
            }.contains(status);
      case OfflineOpKinds.appointmentDelete:
        return effective.canManageAppointments &&
            _payloadId(op, 'id') != null;
      case OfflineOpKinds.reminderAck:
        return effective.canManageAppointments &&
            _payloadId(op, 'appointmentId') != null;
      case OfflineOpKinds.remindersAckAll:
        return effective.canManageAppointments;
      case OfflineOpKinds.vitalsSave:
        final draft = VitalsDraft.fromJson(_draftMap(op));
        if (draft.patientId.isEmpty) return false;
        // Creating the first measurement remains part of the secondary
        // baseline. An existing row is an update and needs the patient-edit
        // grant; the provider supplies vitalsExists after reading the server.
        return vitalsExists != true || effective.canEditPatients;
      default:
        // patientSetActive, medical records, prescriptions, suggestions, and
        // every unknown operation remain admin-only for secondary accounts.
        return false;
    }
  } catch (_) {
    // Invalid JSON/date/type data is not a reason to execute anything.
    return false;
  }
}
