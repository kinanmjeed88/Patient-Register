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

    return DashboardStats.fromJson(row);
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
      return TodayAppointment.fromJson({
        ...row,
        'patient_id': patient['id'],
        'patient_name': patient['full_name'],
        'patient_phone': patient['phone'],
      });
    }).toList();
  }

  @override
  Future<Map<String, AppointmentStatusCounts>> fetchStatusCounts() async {
    final nowUtc = DateTime.now().toUtc();
    final to = endOfDayUtc(nowUtc);
    return {
      statusPeriodMonth:
          await _statusCounts(startOfMonthUtc(nowUtc), to),
      statusPeriodYear: await _statusCounts(startOfYearUtc(nowUtc), to),
    };
  }

  Future<AppointmentStatusCounts> _statusCounts(
    DateTime from,
    DateTime to,
  ) async {
    final data = await _db.rpc('appointment_status_stats', params: {
      'p_from': from.toIso8601String(),
      'p_to': to.toIso8601String(),
    });
    var cancelled = 0;
    var noShow = 0;
    var total = 0;
    for (final row in (data as List)) {
      final map = Map<String, dynamic>.from(row as Map);
      final cnt = (map['cnt'] as num).toInt();
      total += cnt;
      switch (map['status'] as String) {
        case 'cancelled':
          cancelled = cnt;
        case 'no_show':
          noShow = cnt;
      }
    }
    return AppointmentStatusCounts(
      cancelled: cancelled,
      noShow: noShow,
      total: total,
    );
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
