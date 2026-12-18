import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/appointments/data/supabase_appointments_repository.dart';

/// The app-wide appointments repository (Supabase implementation).
final appointmentsRepositoryProvider = Provider<AppointmentsRepository>(
  (ref) => SupabaseAppointmentsRepository(ClinicSupabase.client),
);

/// One patient's appointments for the file screen (auto-disposed).
final patientAppointmentsProvider =
    FutureProvider.autoDispose.family<List<AppointmentSummary>, String>(
  (ref, patientId) =>
      ref.watch(appointmentsRepositoryProvider).listForPatient(patientId),
);
