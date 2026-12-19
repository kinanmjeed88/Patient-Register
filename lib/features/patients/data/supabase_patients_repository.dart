import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/arabic_text.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';

/// Supabase implementation of [PatientsRepository].
class SupabasePatientsRepository implements PatientsRepository {
  SupabasePatientsRepository(this._db);

  final SupabaseClient _db;

  static const _summaryColumns = 'id, full_name, phone, is_active';
  static const _detailColumns = 'id, full_name, phone, is_active, date_of_birth, '
      'gender, address, disease_type, diagnosis_date, illness_duration, '
      'first_visit_date, last_visit_date, notes';

  @override
  Future<List<PatientSummary>> list({
    String query = '',
    bool includeInactive = false,
    int offset = 0,
    int limit = 20,
  }) async {
    var builder = _db.from('patients').select(_summaryColumns);
    final filter = parsePatientSearch(query).toOrFilter();
    if (filter != null) {
      builder = builder.or(filter);
    }
    if (!includeInactive) {
      builder = builder.eq('is_active', true);
    }
    final rows = await builder
        .order('full_name')
        .order('id')
        .range(offset, offset + limit - 1);
    return rows.map(PatientSummary.fromJson).toList();
  }

  @override
  Future<PatientDetails?> getById(String id) async {
    final rows =
        await _db.from('patients').select(_detailColumns).eq('id', id).limit(1);
    if (rows.isEmpty) return null;
    return PatientDetails.fromJson(rows.first);
  }

  @override
  Future<PatientSummary?> findByPhone(String phone, {String? excludeId}) async {
    var builder =
        _db.from('patients').select(_summaryColumns).eq('phone', phone);
    if (excludeId != null) {
      builder = builder.neq('id', excludeId);
    }
    final rows = await builder.limit(1);
    if (rows.isEmpty) return null;
    return PatientSummary.fromJson(rows.first);
  }

  @override
  Future<PatientSummary> save(PatientDraft draft) async {
    // toRow() normalizes the phone and throws FormatException(errPhoneInvalid)
    // on invalid input (spec section 9).
    final data = draft.toRow();

    if (draft.id == null) {
      final row = await _db
          .from('patients')
          .insert({
            ...data,
            if (draft.assignedId != null) 'id': draft.assignedId,
          })
          .select(_summaryColumns)
          .single();
      return PatientSummary.fromJson(row);
    }

    final row = await _db
        .from('patients')
        .update(data)
        .eq('id', draft.id!)
        .select(_summaryColumns)
        .single();
    return PatientSummary.fromJson(row);
  }

  @override
  Future<void> setActive(String id, {required bool active}) async {
    await _db.from('patients').update({'is_active': active}).eq('id', id);
  }

  @override
  Future<void> delete(String id) async {
    // FKs on appointments/medical_records restrict when related rows exist.
    await _db.from('patients').delete().eq('id', id);
  }
}
