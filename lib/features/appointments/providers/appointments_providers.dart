import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/appointments/data/supabase_appointments_repository.dart';

/// The app-wide appointments repository (Supabase implementation).
final appointmentsRepositoryProvider = Provider<AppointmentsRepository>(
  (ref) => SupabaseAppointmentsRepository(ClinicSupabase.client),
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
