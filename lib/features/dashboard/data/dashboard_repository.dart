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
}

abstract interface class DashboardRepository {
  Future<DashboardStats> fetchStats();
  Future<List<TodayAppointment>> fetchTodayAppointments();

  /// Sets `reminder_acknowledged = true` for one appointment.
  Future<void> acknowledgeReminder(String appointmentId);

  /// Sets `reminder_acknowledged = true` for today's appointments.
  Future<void> acknowledgeAllReminders();
}
