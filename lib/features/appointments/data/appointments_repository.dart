// Appointments read model for the patient file (write side arrives in Phase 5).

/// One appointment row of the patient file list.
class AppointmentSummary {
  const AppointmentSummary({
    required this.id,
    required this.appointmentTime,
    required this.status,
    this.notes,
  });

  final String id;
  final DateTime appointmentTime;
  final String status; // scheduled | confirmed | completed | cancelled | no_show
  final String? notes;
}

abstract interface class AppointmentsRepository {
  /// The patient's appointments, newest first, capped at [limit].
  Future<List<AppointmentSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  });
}
