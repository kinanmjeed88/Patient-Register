import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/arabic_text.dart';
import 'patients_repository.dart';

/// Supabase implementation of [PatientsRepository] (search part).
class SupabasePatientsRepository implements PatientsRepository {
  SupabasePatientsRepository(this._db);

  final SupabaseClient _db;

  @override
  Future<List<PatientSummary>> search({
    required String query,
    int limit = 20,
  }) async {
    var builder = _db.from('patients').select('id, full_name, phone, is_active');
    final filter = parsePatientSearch(query).toOrFilter();
    if (filter != null) {
      builder = builder.or(filter);
    }
    final rows = await builder
        .eq('is_active', true)
        .order('full_name')
        .order('id')
        .limit(limit);

    return rows
        .map((row) => PatientSummary(
              id: row['id'] as String,
              fullName: row['full_name'] as String,
              phone: row['phone'] as String,
              isActive: row['is_active'] as bool,
            ))
        .toList();
  }
}
