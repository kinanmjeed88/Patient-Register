import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/arabic_text.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/phone.dart';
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
    return rows.map(_summary).toList();
  }

  @override
  Future<PatientDetails?> getById(String id) async {
    final rows =
        await _db.from('patients').select(_detailColumns).eq('id', id).limit(1);
    if (rows.isEmpty) return null;
    return _details(rows.first);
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
    return _summary(rows.first);
  }

  @override
  Future<PatientSummary> save(PatientDraft draft) async {
    final phone = normalizePhone(draft.phone);
    if (phone == null) {
      throw FormatException(errPhoneInvalid);
    }
    final data = <String, dynamic>{
      'full_name': draft.fullName.trim(),
      'phone': phone,
      'date_of_birth': _dateString(draft.dateOfBirth),
      'gender': draft.gender,
      'address': draft.address,
      'disease_type': draft.diseaseType,
      'diagnosis_date': _dateString(draft.diagnosisDate),
      'illness_duration': draft.illnessDuration,
      'notes': draft.notes,
    };

    if (draft.id == null) {
      final row = await _db
          .from('patients')
          .insert(data)
          .select(_summaryColumns)
          .single();
      return _summary(row);
    }

    final row = await _db
        .from('patients')
        .update(data)
        .eq('id', draft.id!)
        .select(_summaryColumns)
        .single();
    return _summary(row);
  }

  @override
  Future<void> setActive(String id, {required bool active}) async {
    await _db.from('patients').update({'is_active': active}).eq('id', id);
  }

  String? _dateString(DateTime? date) {
    if (date == null) return null;
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '${date.year}-$m-$d';
  }

  PatientSummary _summary(Map<String, dynamic> row) => PatientSummary(
        id: row['id'] as String,
        fullName: row['full_name'] as String,
        phone: row['phone'] as String,
        isActive: row['is_active'] as bool,
      );

  PatientDetails _details(Map<String, dynamic> row) => PatientDetails(
        id: row['id'] as String,
        fullName: row['full_name'] as String,
        phone: row['phone'] as String,
        isActive: row['is_active'] as bool,
        dateOfBirth: _parseDate(row['date_of_birth'] as String?),
        gender: row['gender'] as String?,
        address: row['address'] as String?,
        diseaseType: row['disease_type'] as String?,
        diagnosisDate: _parseDate(row['diagnosis_date'] as String?),
        illnessDuration: row['illness_duration'] as String?,
        firstVisitDate: (row['first_visit_date'] as String?) != null
            ? DateTime.parse(row['first_visit_date'] as String)
            : null,
        lastVisitDate: (row['last_visit_date'] as String?) != null
            ? DateTime.parse(row['last_visit_date'] as String)
            : null,
        notes: row['notes'] as String?,
      );

  DateTime? _parseDate(String? raw) =>
      raw == null || raw.isEmpty ? null : DateTime.parse(raw);
}
