import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/time.dart';
import 'dashboard_repository.dart';

/// Supabase implementation of [DashboardRepository].
class SupabaseDashboardRepository implements DashboardRepository {
  SupabaseDashboardRepository(this._db);

  final SupabaseClient _db;

  @override
  Future<DashboardStats> fetchStats() async {
    final nowUtc = DateTime.now().toUtc();
    final data = await _db.rpc('dashboard_stats', params: {
      'p_week_start': startOfWeekUtc(nowUtc).toIso8601String(),
      'p_month_start': startOfMonthUtc(nowUtc).toIso8601String(),
      'p_year_start': startOfYearUtc(nowUtc).toIso8601String(),
    });

    final Map<String, dynamic> row;
    if (data is List && data.isNotEmpty) {
      row = Map<String, dynamic>.from(data.first as Map);
    } else if (data is Map) {
      row = Map<String, dynamic>.from(data);
    } else {
      throw StateError('unexpected dashboard_stats response');
    }

    return DashboardStats(
      totalPatients: (row['total_patients'] as num).toInt(),
      weekPatients: (row['week_patients'] as num).toInt(),
      monthPatients: (row['month_patients'] as num).toInt(),
      yearPatients: (row['year_patients'] as num).toInt(),
    );
  }

  @override
  Future<List<TodayAppointment>> fetchTodayAppointments() async {
    final nowUtc = DateTime.now().toUtc();
    final rows = await _db
        .from('appointments')
        .select(
          'id, appointment_time, status, reminder_acknowledged, '
          'patients(id, full_name, phone)',
        )
        .gte('appointment_time', startOfDayUtc(nowUtc).toIso8601String())
        .lt('appointment_time', endOfDayUtc(nowUtc).toIso8601String())
        .order('appointment_time');

    return rows.map((row) {
      final patient = row['patients'] as Map<String, dynamic>;
      return TodayAppointment(
        id: row['id'] as String,
        appointmentTime: DateTime.parse(row['appointment_time'] as String),
        status: row['status'] as String,
        reminderAcknowledged: row['reminder_acknowledged'] as bool,
        patientId: patient['id'] as String,
        patientName: patient['full_name'] as String,
        patientPhone: patient['phone'] as String,
      );
    }).toList();
  }

  @override
  Future<void> acknowledgeReminder(String appointmentId) async {
    await _db
        .from('appointments')
        .update({'reminder_acknowledged': true}).eq('id', appointmentId);
  }

  @override
  Future<void> acknowledgeAllReminders() async {
    final nowUtc = DateTime.now().toUtc();
    await _db
        .from('appointments')
        .update({'reminder_acknowledged': true})
        .gte('appointment_time', startOfDayUtc(nowUtc).toIso8601String())
        .lt('appointment_time', endOfDayUtc(nowUtc).toIso8601String())
        .eq('reminder_acknowledged', false)
        .inFilter('status', ['scheduled', 'confirmed']);
  }
}
