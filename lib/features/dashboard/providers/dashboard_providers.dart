import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase_client.dart';
import '../data/dashboard_repository.dart';
import '../data/supabase_dashboard_repository.dart';

/// The app-wide dashboard repository (Supabase implementation).
/// Widget tests override it with `FakeDashboardRepository`.
final dashboardRepositoryProvider = Provider<DashboardRepository>(
  (ref) => SupabaseDashboardRepository(ClinicSupabase.client),
);

/// The four dashboard numbers, refreshed by pull-to-refresh.
final dashboardStatsProvider = FutureProvider<DashboardStats>(
  (ref) => ref.watch(dashboardRepositoryProvider).fetchStats(),
);

/// Today's appointments (Baghdad day), refreshed after acknowledgements.
final todayAppointmentsProvider = FutureProvider<List<TodayAppointment>>(
  (ref) => ref.watch(dashboardRepositoryProvider).fetchTodayAppointments(),
);
