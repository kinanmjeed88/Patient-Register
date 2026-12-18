import 'dashboard_repository.dart';

/// In-memory fake for widget/unit tests.
class FakeDashboardRepository implements DashboardRepository {
  FakeDashboardRepository({
    DashboardStats? stats,
    List<TodayAppointment>? todayAppointments,
  })  : stats = stats ??
            const DashboardStats(
              totalPatients: 0,
              weekPatients: 0,
              monthPatients: 0,
              yearPatients: 0,
            ),
        todayAppointments = todayAppointments ?? <TodayAppointment>[];

  DashboardStats stats;
  List<TodayAppointment> todayAppointments;
  int acknowledgeCalls = 0;
  int acknowledgeAllCalls = 0;

  @override
  Future<DashboardStats> fetchStats() async => stats;

  @override
  Future<List<TodayAppointment>> fetchTodayAppointments() async =>
      todayAppointments;

  @override
  Future<void> acknowledgeReminder(String appointmentId) async {
    acknowledgeCalls += 1;
    todayAppointments = [
      for (final a in todayAppointments)
        a.id == appointmentId
            ? TodayAppointment(
                id: a.id,
                appointmentTime: a.appointmentTime,
                status: a.status,
                reminderAcknowledged: true,
                patientId: a.patientId,
                patientName: a.patientName,
                patientPhone: a.patientPhone,
              )
            : a,
    ];
  }

  @override
  Future<void> acknowledgeAllReminders() async {
    acknowledgeAllCalls += 1;
    todayAppointments = [
      for (final a in todayAppointments)
        TodayAppointment(
          id: a.id,
          appointmentTime: a.appointmentTime,
          status: a.status,
          reminderAcknowledged: true,
          patientId: a.patientId,
          patientName: a.patientName,
          patientPhone: a.patientPhone,
        ),
    ];
  }
}
