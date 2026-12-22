import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/features/records/data/records_repository.dart';

/// Supabase implementation of [RecordsRepository].
class SupabaseRecordsRepository implements RecordsRepository {
  SupabaseRecordsRepository(this._db);

  final SupabaseClient _db;

  static const _columns =
      'id, patient_id, visit_date, complaint, pmh, ph, examination, ecg, '
      'echo, cath_report, lab_tests, diagnosis, follow_up_date, '
      'disease_type, diagnosis_date, illness_duration, notes';

  @override
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    final rows = await _db
        .from('medical_records')
        .select(_columns)
        .eq('patient_id', patientId)
        .order('visit_date', ascending: false)
        .limit(limit);

    return rows.map(MedicalRecordSummary.fromJson).toList();
  }

  @override
  Future<MedicalRecordSummary> save(MedicalRecordDraft draft) async {
    final data = draft.toRow();
    if (draft.id == null) {
      final row = await _db
          .from('medical_records')
          .insert({
            ...data,
            if (draft.assignedId != null) 'id': draft.assignedId,
          })
          .select(_columns)
          .single();
      return MedicalRecordSummary.fromJson(row);
    }
    final row = await _db
        .from('medical_records')
        .update(data)
        .eq('id', draft.id!)
        .select(_columns)
        .single();
    return MedicalRecordSummary.fromJson(row);
  }

  @override
  Future<void> delete(String id) async {
    await _db.from('medical_records').delete().eq('id', id);
  }
}
