import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/features/records/data/records_repository.dart';

/// Supabase implementation of [RecordsRepository].
class SupabaseRecordsRepository implements RecordsRepository {
  SupabaseRecordsRepository(this._db);

  final SupabaseClient _db;

  @override
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    final rows = await _db
        .from('medical_records')
        .select('id, visit_date, complaint, diagnosis, follow_up_date')
        .eq('patient_id', patientId)
        .order('visit_date', ascending: false)
        .limit(limit);

    return rows
        .map((row) => MedicalRecordSummary(
              id: row['id'] as String,
              visitDate: DateTime.parse(row['visit_date'] as String),
              complaint: row['complaint'] as String?,
              diagnosis: row['diagnosis'] as String?,
              followUpDate: (row['follow_up_date'] as String?) != null
                  ? DateTime.parse(row['follow_up_date'] as String)
                  : null,
            ))
        .toList();
  }
}
