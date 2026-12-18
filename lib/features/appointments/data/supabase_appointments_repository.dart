import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/features/appointments/data/appointments_repository.dart';

/// Supabase implementation of [AppointmentsRepository].
class SupabaseAppointmentsRepository implements AppointmentsRepository {
  SupabaseAppointmentsRepository(this._db);

  final SupabaseClient _db;

  @override
  Future<List<AppointmentSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    final rows = await _db
        .from('appointments')
        .select('id, appointment_time, status, notes')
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
}
