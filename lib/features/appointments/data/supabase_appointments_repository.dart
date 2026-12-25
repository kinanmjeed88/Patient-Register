import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';

/// Supabase implementation of [AppointmentsRepository].
class SupabaseAppointmentsRepository implements AppointmentsRepository {
  SupabaseAppointmentsRepository(this._db);

  final SupabaseClient _db;

  static const _listColumns =
      'id, appointment_time, ends_at, status, notes';
  static const _withPatientColumns =
      '$_listColumns, patient_id, patients(full_name, phone)';

  @override
  Future<List<AppointmentSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    final rows = await _db
        .from('appointments')
        .select(_listColumns)
        .eq('patient_id', patientId)
        .order('appointment_time', ascending: false)
        .limit(limit);
    return rows.map(AppointmentSummary.fromJson).toList();
  }

  @override
  Future<List<AppointmentListItem>> listDay(DateTime day) async {
    final start = startOfDayUtc(day);
    final end = endOfDayUtc(day);
    final rows = await _db
        .from('appointments')
        .select(_withPatientColumns)
        .gte('appointment_time', start.toIso8601String())
        .lt('appointment_time', end.toIso8601String())
        .order('appointment_time');
    return rows.map(_listItem).toList();
  }

  @override
  Future<AppointmentDetails?> getById(String id) async {
    final rows = await _db
        .from('appointments')
        .select(_withPatientColumns)
        .eq('id', id)
        .limit(1);
    if (rows.isEmpty) return null;
    return AppointmentDetails.fromJson(_flatten(rows.first));
  }

  @override
  Future<void> create(AppointmentDraft draft) async {
    // toRow() includes the client-assigned id when present (offline-created
    // rows keep their identity across sync).
    await _db.from('appointments').insert(draft.toRow());
  }

  @override
  Future<void> updateStatus(String id, {required String status}) async {
    await _db.from('appointments').update({'status': status}).eq('id', id);
  }

  @override
  Future<void> update(AppointmentDraft draft) async {
    await _db
        .from('appointments')
        .update({
          'appointment_time': draft.appointmentTime.toUtc().toIso8601String(),
          'ends_at': draft.endsAt.toUtc().toIso8601String(),
          'notes': draft.notes?.trim(),
          if (draft.updatePatient) 'patient_id': draft.patientId,
          if (draft.updateStatus) 'status': draft.status,
        })
        .eq('id', draft.id!);
  }

  @override
  Future<void> delete(String id) async {
    await _db.from('appointments').delete().eq('id', id);
  }

  @override
  Future<void> closeOverdue() async {
    // One statement; the row trigger validates each scheduled/confirmed ->
    // no_show transition (both are legal state-machine moves).
    await _db
        .from('appointments')
        .update({'status': 'no_show'})
        .lt('appointment_time', startOfDayUtc(DateTime.now()).toIso8601String())
        .inFilter('status', ['scheduled', 'confirmed']);
  }

  @override
  Future<List<AppointmentListItem>> listByStatus({
    required String status,
    required DateTime from,
    required DateTime to,
    int limit = 200,
  }) async {
    final rows = await _db
        .from('appointments')
        .select(_withPatientColumns)
        .eq('status', status)
        .gte('appointment_time', from.toUtc().toIso8601String())
        .lt('appointment_time', to.toUtc().toIso8601String())
        .order('appointment_time', ascending: false)
        .limit(limit);
    return rows.map(_listItem).toList();
  }

  /// Flattens the embedded `patients(...)` join into the cache-friendly row.
  Map<String, dynamic> _flatten(Map<String, dynamic> row) {
    final patient = row['patients'] as Map<String, dynamic>;
    return {
      ...row,
      'patient_name': patient['full_name'],
      'patient_phone': patient['phone'],
      'reminder_acknowledged': (row['reminder_acknowledged'] as bool?) ?? false,
    };
  }

  AppointmentListItem _listItem(Map<String, dynamic> row) =>
      AppointmentListItem.fromJson(_flatten(row));
}
