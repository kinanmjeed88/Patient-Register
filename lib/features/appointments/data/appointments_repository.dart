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

  Map<String, dynamic> toJson() => {
        'id': id,
        'appointment_time': appointmentTime.toIso8601String(),
        'status': status,
        'notes': notes,
      };

  factory AppointmentSummary.fromJson(Map<String, dynamic> row) =>
      AppointmentSummary(
        id: row['id'] as String,
        appointmentTime: DateTime.parse(row['appointment_time'] as String),
        status: row['status'] as String,
        notes: row['notes'] as String?,
      );
}

/// New appointment input (write side, Phase 5). The default duration is the
/// spec's 15 minutes. Normal DB guards enforce overlap and past times; the
/// explicitly unrestricted secondary path bypasses guard_appointment only.
class AppointmentDraft {
  const AppointmentDraft({
    required this.patientId,
    required this.appointmentTime,
    this.durationMinutes = 15,
    this.notes,
    this.status = 'scheduled',
    this.assignedId,
    this.id,
    this.updatePatient = false,
    this.updateStatus = false,
  });

  final String patientId;
  final DateTime appointmentTime;
  final int durationMinutes;
  final String? notes;
  final String status;

  /// Client-generated id for rows created while offline; honored on insert.
  final String? assignedId;

  /// Existing row id — set when updating, null when creating.
  final String? id;

  /// Optional update fields used by the explicitly unrestricted secondary
  /// appointment path. They default to false so existing admin/update callers
  /// keep the legacy payload (times and notes only).
  final bool updatePatient;
  final bool updateStatus;

  DateTime get endsAt =>
      appointmentTime.add(Duration(minutes: durationMinutes));

  /// Insert row for the remote write (times as UTC instants).
  Map<String, dynamic> toRow() => {
        if (assignedId != null) 'id': assignedId,
        'patient_id': patientId,
        'appointment_time': appointmentTime.toUtc().toIso8601String(),
        'ends_at': endsAt.toUtc().toIso8601String(),
        'status': status,
        if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
      };

  AppointmentDraft copyWith({String? assignedId}) => AppointmentDraft(
        patientId: patientId,
        appointmentTime: appointmentTime,
        durationMinutes: durationMinutes,
        notes: notes,
        status: status,
        assignedId: assignedId ?? this.assignedId,
        updatePatient: updatePatient,
        updateStatus: updateStatus,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'patient_id': patientId,
        'appointment_time': appointmentTime.toIso8601String(),
        'duration_minutes': durationMinutes,
        'notes': notes,
        'status': status,
        'assigned_id': assignedId,
        'update_patient': updatePatient,
        'update_status': updateStatus,
      };

  factory AppointmentDraft.fromJson(Map<String, dynamic> json) =>
      AppointmentDraft(
        id: json['id'] as String?,
        patientId: json['patient_id'] as String,
        appointmentTime: DateTime.parse(json['appointment_time'] as String),
        durationMinutes: (json['duration_minutes'] as num?)?.toInt() ?? 15,
        notes: json['notes'] as String?,
        status: (json['status'] as String?) ?? 'scheduled',
        assignedId: json['assigned_id'] as String?,
        updatePatient: (json['update_patient'] as bool?) ?? false,
        updateStatus: (json['update_status'] as bool?) ?? false,
      );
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

  Map<String, dynamic> toJson() => {
        'id': id,
        'appointment_time': appointmentTime.toIso8601String(),
        'ends_at': endsAt.toIso8601String(),
        'status': status,
        'patient_id': patientId,
        'patient_name': patientName,
        'patient_phone': patientPhone,
        'notes': notes,
      };

  factory AppointmentListItem.fromJson(Map<String, dynamic> row) =>
      AppointmentListItem(
        id: row['id'] as String,
        appointmentTime: DateTime.parse(row['appointment_time'] as String),
        endsAt: DateTime.parse(row['ends_at'] as String),
        status: row['status'] as String,
        patientId: row['patient_id'] as String,
        patientName: (row['patient_name'] as String?) ?? '',
        patientPhone: (row['patient_phone'] as String?) ?? '',
        notes: row['notes'] as String?,
      );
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

  Map<String, dynamic> toJson() => {
        'id': id,
        'appointment_time': appointmentTime.toIso8601String(),
        'ends_at': endsAt.toIso8601String(),
        'status': status,
        'reminder_acknowledged': reminderAcknowledged,
        'patient_id': patientId,
        'patient_name': patientName,
        'patient_phone': patientPhone,
        'notes': notes,
      };

  factory AppointmentDetails.fromJson(Map<String, dynamic> row) =>
      AppointmentDetails(
        id: row['id'] as String,
        appointmentTime: DateTime.parse(row['appointment_time'] as String),
        endsAt: DateTime.parse(row['ends_at'] as String),
        status: row['status'] as String,
        reminderAcknowledged: (row['reminder_acknowledged'] as bool?) ?? false,
        patientId: row['patient_id'] as String,
        patientName: (row['patient_name'] as String?) ?? '',
        patientPhone: (row['patient_phone'] as String?) ?? '',
        notes: row['notes'] as String?,
      );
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

  /// Reschedules/updates the notes of an existing appointment
  /// ([AppointmentDraft.id] required). Status changes normally use
  /// [updateStatus]; [AppointmentDraft.updatePatient] and
  /// [AppointmentDraft.updateStatus] are reserved for the explicitly
  /// unrestricted secondary appointment path.
  Future<void> update(AppointmentDraft draft);

  /// Transitions the status; the DB validates the state machine.
  Future<void> updateStatus(String id, {required String status});

  /// Hard-deletes the appointment. The appointment's patient keeps their
  /// records; the DB cascade keeps everything consistent.
  Future<void> delete(String id);

  /// System roll: marks scheduled/confirmed appointments of fully elapsed
  /// Baghdad days as `no_show` (approved scope extension).
  Future<void> closeOverdue();

  /// Appointments with [status] starting in [from, to), newest first.
  Future<List<AppointmentListItem>> listByStatus({
    required String status,
    required DateTime from,
    required DateTime to,
    int limit = 200,
  });
}
