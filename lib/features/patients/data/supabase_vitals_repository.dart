import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/data/supabase_auth_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';

/// Supabase implementation of [VitalsRepository] (one row per patient,
/// upserted on every measurement).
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
    final role = await SupabaseAuthRepository(_db).getCurrentRole();
    if (role.isAdmin) {
      await _db
          .from('patient_vitals')
          .upsert(row, onConflict: 'patient_id');
    } else if (role.isSecondary) {
      // INSERT is the final database boundary too, but checking first avoids
      // turning an attempted overwrite into a misleading constraint error.
      if (await fetchForPatient(draft.patientId) != null) {
        throw const AuthOperationException('not_admin');
      }
      await _db.from('patient_vitals').insert(row);
    } else {
      throw const AuthOperationException('role_unavailable');
    }
    return draft.toSnapshot();
  }
}
