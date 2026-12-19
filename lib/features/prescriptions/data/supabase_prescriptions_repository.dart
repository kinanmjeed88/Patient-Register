import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';

/// Supabase implementation of [PrescriptionsRepository].
class SupabasePrescriptionsRepository implements PrescriptionsRepository {
  SupabasePrescriptionsRepository(this._db);

  final SupabaseClient _db;

  @override
  Future<List<PrescriptionSummary>> listForPatient(String patientId) async {
    final rows = await _db
        .from('prescriptions')
        .select('id, rx_number, items, notes, review_after, medical_record_id, medical_records(visit_date)')
        .eq('patient_id', patientId)
        .order('rx_number');

    return rows
        .map((row) {
          final record = row['medical_records'] as Map<String, dynamic>;
          return PrescriptionSummary.fromJson({
            ...row,
            'visit_date': record['visit_date'],
          });
        })
        .toList();
  }

  @override
  Future<PrescriptionSummary> create(PrescriptionDraft draft) async {
    // The DB trigger assigns the next per-patient rx_number on insert.
    final row = await _db
        .from('prescriptions')
        .insert(draft.toRow())
        .select('id, rx_number, items, notes, review_after, medical_record_id, medical_records(visit_date)')
        .single();
    final record = row['medical_records'] as Map<String, dynamic>;
    return PrescriptionSummary.fromJson({
      ...row,
      'visit_date': record['visit_date'],
    });
  }

  @override
  Future<void> delete(String id, {required String patientId}) async {
    await _db.from('prescriptions').delete().eq('id', id);
  }
}
