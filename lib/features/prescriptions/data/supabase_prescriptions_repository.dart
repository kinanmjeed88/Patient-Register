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
        .select('id, rx_number, items, notes, medical_records(visit_date)')
        .eq('patient_id', patientId)
        .order('rx_number');

    return rows.map((row) {
      final record = row['medical_records'] as Map<String, dynamic>;
      final items = (row['items'] as List)
          .map((e) => DrugItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      return PrescriptionSummary(
        id: row['id'] as String,
        rxNumber: (row['rx_number'] as num).toInt(),
        items: items,
        visitDate: DateTime.parse(record['visit_date'] as String),
        notes: row['notes'] as String?,
      );
    }).toList();
  }
}
