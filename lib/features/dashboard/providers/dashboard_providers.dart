import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/offline/offline_providers.dart';
import '../data/dashboard_repository.dart';

/// The app-wide dashboard repository: offline-first decorator over Supabase.
/// Widget tests override it with `FakeDashboardRepository`.
final dashboardRepositoryProvider = Provider<DashboardRepository>(
  (ref) => ref.watch(offlineDashboardRepositoryProvider),
);

/// The four dashboard numbers, refreshed by pull-to-refresh.
final dashboardStatsProvider = FutureProvider<DashboardStats>(
  (ref) => ref.watch(dashboardRepositoryProvider).fetchStats(),
);

/// Today's appointments (Baghdad day), refreshed after acknowledgements.
final todayAppointmentsProvider = FutureProvider<List<TodayAppointment>>(
  (ref) => ref.watch(dashboardRepositoryProvider).fetchTodayAppointments(),
);

/// Cancelled / no-show counts for the month and year windows.
final dashboardStatusCountsProvider =
    FutureProvider<Map<String, AppointmentStatusCounts>>(
  (ref) => ref.watch(dashboardRepositoryProvider).fetchStatusCounts(),
);
