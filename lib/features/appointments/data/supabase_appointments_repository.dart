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
    return rows
        .map((row) => AppointmentSummary(
              id: row['id'] as String,
              appointmentTime: DateTime.parse(row['appointment_time'] as String),
              status: row['status'] as String,
              notes: row['notes'] as String?,
            ))
        .toList();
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
    final row = rows.first;
    final patient = row['patients'] as Map<String, dynamic>;
    return AppointmentDetails(
      id: row['id'] as String,
      appointmentTime: DateTime.parse(row['appointment_time'] as String),
      endsAt: DateTime.parse(row['ends_at'] as String),
      status: row['status'] as String,
      reminderAcknowledged: (row['reminder_acknowledged'] as bool?) ?? false,
      patientId: row['patient_id'] as String,
      patientName: patient['full_name'] as String,
      patientPhone: patient['phone'] as String,
      notes: row['notes'] as String?,
    );
  }

  @override
  Future<void> create(AppointmentDraft draft) async {
    await _db.from('appointments').insert({
      'patient_id': draft.patientId,
      'appointment_time': draft.appointmentTime.toUtc().toIso8601String(),
      'ends_at': draft.endsAt.toUtc().toIso8601String(),
      'status': draft.status,
      if (draft.notes != null && draft.notes!.trim().isNotEmpty)
        'notes': draft.notes!.trim(),
    });
  }

  @override
  Future<void> updateStatus(String id, {required String status}) async {
    await _db.from('appointments').update({'status': status}).eq('id', id);
  }

  AppointmentListItem _listItem(Map<String, dynamic> row) {
    final patient = row['patients'] as Map<String, dynamic>;
    return AppointmentListItem(
      id: row['id'] as String,
      appointmentTime: DateTime.parse(row['appointment_time'] as String),
      endsAt: DateTime.parse(row['ends_at'] as String),
      status: row['status'] as String,
      patientId: row['patient_id'] as String,
      patientName: patient['full_name'] as String,
      patientPhone: patient['phone'] as String,
      notes: row['notes'] as String?,
    );
  }
}
