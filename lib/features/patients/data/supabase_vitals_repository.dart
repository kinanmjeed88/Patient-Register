import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/data/supabase_auth_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';

/// Supabase implementation of [VitalsRepository] (one row per patient).
/// Administrators upsert; secondary accounts create a first measurement or
/// update an existing one only when they have the patient-edit grant.
class SupabaseVitalsRepository implements VitalsRepository {
  SupabaseVitalsRepository(this._db);

  final SupabaseClient _db;

  static const _columns =
      'patient_id, measured_at, bp_sys, bp_dia, pr, spo2, temperature';

  @override
  Future<VitalsSnapshot?> fetchForPatient(String patientId) async {
    final rows = await _db
        .from('patient_vitals')
        .select(_columns)
        .eq('patient_id', patientId)
        .limit(1);
    if (rows.isEmpty) return null;
    return VitalsSnapshot.fromJson(rows.first);
  }

  @override
  Future<VitalsSnapshot> save(VitalsDraft draft) async {
    final row = {
      'patient_id': draft.patientId,
      'measured_at': draft.measuredAt.toUtc().toIso8601String(),
      'bp_sys': draft.bpSys,
      'bp_dia': draft.bpDia,
      'pr': draft.pr,
      'spo2': draft.spo2,
      'temperature': draft.temperature,
    };
    final auth = SupabaseAuthRepository(_db);
    final role = await auth.getCurrentRole();
    if (role.isAdmin) {
      await _db
          .from('patient_vitals')
          .upsert(row, onConflict: 'patient_id');
    } else if (role.isSecondary) {
      final existing = await fetchForPatient(draft.patientId);
      if (existing == null) {
        // The original secondary baseline still permits the first measurement,
        // without requiring a permissions RPC.
        await _db.from('patient_vitals').insert(row);
      } else {
        var permissions = AccountPermissions.none;
        try {
          permissions = await auth.getCurrentPermissions();
        } catch (_) {
          // An unavailable permissions RPC must not become a grant. Existing
          // rows stay read-only unless the server explicitly returns true.
        }
        if (!permissions.canEditPatients) {
          throw const AuthOperationException('not_admin');
        }
        await _db
            .from('patient_vitals')
            .update(row)
            .eq('patient_id', draft.patientId);
      }
    } else {
      throw const AuthOperationException('role_unavailable');
    }
    return draft.toSnapshot();
  }
}
