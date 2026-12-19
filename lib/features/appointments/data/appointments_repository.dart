// Appointments read model + write side (spec section 8).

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

/// New appointment input (write side, Phase 5). The default duration is the
/// spec's 15 minutes; the DB enforces overlap and past-time guards.
class AppointmentDraft {
  const AppointmentDraft({
    required this.patientId,
    required this.appointmentTime,
    this.durationMinutes = 15,
    this.notes,
    this.status = 'scheduled',
  });

  final String patientId;
  final DateTime appointmentTime;
  final int durationMinutes;
  final String? notes;
  final String status;

  DateTime get endsAt =>
      appointmentTime.add(Duration(minutes: durationMinutes));
}

/// One row of the day list with the patient denormalized.
class AppointmentListItem {
  const AppointmentListItem({
    required this.id,
    required this.appointmentTime,
    required this.endsAt,
    required this.status,
    required this.patientId,
    required this.patientName,
    required this.patientPhone,
    this.notes,
  });

  final String id;
  final DateTime appointmentTime;
  final DateTime endsAt;
  final String status;
  final String patientId;
  final String patientName;
  final String patientPhone;
  final String? notes;

  int get durationMinutes =>
      endsAt.difference(appointmentTime).inMinutes;
}

/// Full appointment row for the details screen.
class AppointmentDetails {
  const AppointmentDetails({
    required this.id,
    required this.appointmentTime,
    required this.endsAt,
    required this.status,
    required this.reminderAcknowledged,
    required this.patientId,
    required this.patientName,
    required this.patientPhone,
    this.notes,
  });

  final String id;
  final DateTime appointmentTime;
  final DateTime endsAt;
  final String status;
  final bool reminderAcknowledged;
  final String patientId;
  final String patientName;
  final String patientPhone;
  final String? notes;

  int get durationMinutes =>
      endsAt.difference(appointmentTime).inMinutes;

  bool get isClosed =>
      status == 'completed' || status == 'cancelled' || status == 'no_show';
}

abstract interface class AppointmentsRepository {
  /// The patient's appointments, newest first, capped at [limit].
  Future<List<AppointmentSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  });

  /// All appointments of the Baghdad day containing [day], oldest first.
  Future<List<AppointmentListItem>> listDay(DateTime day);

  /// One appointment by id (with patient name/phone), or null.
  Future<AppointmentDetails?> getById(String id);

  /// Creates the appointment; the DB rejects past times (P0001) and
  /// overlapping scheduled/confirmed slots (23P01).
  Future<void> create(AppointmentDraft draft);

  /// Transitions the status; the DB validates the state machine.
  Future<void> updateStatus(String id, {required String status});
}
