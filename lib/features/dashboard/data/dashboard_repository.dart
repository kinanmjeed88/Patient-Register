/// Dashboard domain models and repository contract (spec section 8).
library;

/// The four headline numbers coming from the `dashboard_stats` RPC.
class DashboardStats {
  const DashboardStats({
    required this.totalPatients,
    required this.weekPatients,
    required this.monthPatients,
    required this.yearPatients,
  });

  final int totalPatients;
  final int weekPatients;
  final int monthPatients;
  final int yearPatients;

  Map<String, dynamic> toJson() => {
        'total_patients': totalPatients,
        'week_patients': weekPatients,
        'month_patients': monthPatients,
        'year_patients': yearPatients,
      };

  factory DashboardStats.fromJson(Map<String, dynamic> row) => DashboardStats(
        totalPatients: (row['total_patients'] as num).toInt(),
        weekPatients: (row['week_patients'] as num).toInt(),
        monthPatients: (row['month_patients'] as num).toInt(),
        yearPatients: (row['year_patients'] as num).toInt(),
      );
}

/// One appointment of today with its embedded patient info.
class TodayAppointment {
  const TodayAppointment({
    required this.id,
    required this.appointmentTime,
    required this.status,
    required this.reminderAcknowledged,
    required this.patientId,
    required this.patientName,
    required this.patientPhone,
  });

  final String id;
  final DateTime appointmentTime;
  final String status;
  final bool reminderAcknowledged;
  final String patientId;
  final String patientName;
  final String patientPhone;

  /// `مراجعو اليوم` are scheduled or confirmed appointments (spec section 3).
  bool get countsAsVisitor =>
      status == 'scheduled' || status == 'confirmed';

  Map<String, dynamic> toJson() => {
        'id': id,
        'appointment_time': appointmentTime.toIso8601String(),
        'status': status,
        'reminder_acknowledged': reminderAcknowledged,
        'patient_id': patientId,
        'patient_name': patientName,
        'patient_phone': patientPhone,
      };

  factory TodayAppointment.fromJson(Map<String, dynamic> row) =>
      TodayAppointment(
        id: row['id'] as String,
        appointmentTime: DateTime.parse(row['appointment_time'] as String),
        status: row['status'] as String,
        reminderAcknowledged: (row['reminder_acknowledged'] as bool?) ?? false,
        patientId: row['patient_id'] as String,
        patientName: (row['patient_name'] as String?) ?? '',
        patientPhone: (row['patient_phone'] as String?) ?? '',
      );
}

/// Cancelled / no-show appointment counts for one period window.
class AppointmentStatusCounts {
  const AppointmentStatusCounts({
    this.cancelled = 0,
    this.noShow = 0,
    this.total = 0,
  });

  final int cancelled;
  final int noShow;
  final int total;

  Map<String, dynamic> toJson() => {
        'cancelled': cancelled,
        'no_show': noShow,
        'total': total,
      };

  factory AppointmentStatusCounts.fromJson(Map<String, dynamic> row) =>
      AppointmentStatusCounts(
        cancelled: (row['cancelled'] as num?)?.toInt() ?? 0,
        noShow: (row['no_show'] as num?)?.toInt() ?? 0,
        total: (row['total'] as num?)?.toInt() ?? 0,
      );
}

/// Period keys of [DashboardRepository.fetchStatusCounts].
const String statusPeriodMonth = 'month';
const String statusPeriodYear = 'year';

abstract interface class DashboardRepository {
  Future<DashboardStats> fetchStats();
  Future<List<TodayAppointment>> fetchTodayAppointments();

  /// Cancelled and no-show counts for the month and year windows (keys:
  /// [statusPeriodMonth] / [statusPeriodYear]).
  Future<Map<String, AppointmentStatusCounts>> fetchStatusCounts();

  /// Sets `reminder_acknowledged = true` for one appointment.
  Future<void> acknowledgeReminder(String appointmentId);

  /// Sets `reminder_acknowledged = true` for today's appointments.
  Future<void> acknowledgeAllReminders();
}
