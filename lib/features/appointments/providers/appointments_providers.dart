import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';

/// The app-wide appointments repository: offline-first decorator over
/// Supabase. Widget tests override it with `FakeAppointmentsRepository`.
final appointmentsRepositoryProvider = Provider<AppointmentsRepository>(
  (ref) => ref.watch(offlineAppointmentsRepositoryProvider),
);

/// Refresh token: bumped after any create/status change so day lists,
/// details and the dashboard banners reload.
final appointmentsVersionProvider = StateProvider<int>((ref) => 0);

/// All appointments of a Baghdad day. The family key is `yyyy-MM-dd`.
final appointmentsDayProvider =
    FutureProvider.autoDispose.family<List<AppointmentListItem>, String>(
  (ref, dayKey) {
    ref.watch(appointmentsVersionProvider);
    final parsed = DateTime.parse(dayKey);
    final day = DateTime(parsed.year, parsed.month, parsed.day, 12);
    return ref.watch(appointmentsRepositoryProvider).listDay(day);
  },
);

/// One appointment by id (auto-disposed).
final appointmentDetailsProvider =
    FutureProvider.autoDispose.family<AppointmentDetails?, String>(
  (ref, id) {
    ref.watch(appointmentsVersionProvider);
    return ref.watch(appointmentsRepositoryProvider).getById(id);
  },
);

/// One patient's appointments for the file screen (auto-disposed).
final patientAppointmentsProvider =
    FutureProvider.autoDispose.family<List<AppointmentSummary>, String>(
  (ref, patientId) =>
      ref.watch(appointmentsRepositoryProvider).listForPatient(patientId),
);

/// Appointments with one status inside a period window. The family key is a
/// record: (status: 'cancelled' | 'no_show', period: 'month' | 'year').
final statusAppointmentsProvider = FutureProvider.autoDispose
    .family<List<AppointmentListItem>, ({String status, String period})>(
  (ref, args) {
    final nowUtc = DateTime.now().toUtc();
    final from = args.period == 'year'
        ? startOfYearUtc(nowUtc)
        : startOfMonthUtc(nowUtc);
    return ref.watch(appointmentsRepositoryProvider).listByStatus(
          status: args.status,
          from: from,
          to: endOfDayUtc(nowUtc),
        );
  },
);

/// Best-effort system roll (scheduled/confirmed of elapsed days -> no_show).
/// Failures are never fatal for the UI: it retries on the next screen load.
final autoCloseOverdueProvider = FutureProvider<void>((ref) async {
  if (!ref.read(accountRoleProvider).isAdmin) return;
  try {
    await ref.read(appointmentsRepositoryProvider).closeOverdue();
  } catch (_) {
    // Maintenance only — offline and test environments are non-fatal.
  }
});
