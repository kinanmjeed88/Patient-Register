import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/data/supabase_patients_repository.dart';

/// The app-wide patients repository (Supabase implementation).
/// Widget tests override it with `FakePatientsRepository`.
final patientsRepositoryProvider = Provider<PatientsRepository>(
  (ref) => SupabasePatientsRepository(ClinicSupabase.client),
);

/// Debounced search used by the dashboard quick list. The family argument is
/// the raw (already debounced) search box text.
final patientsSearchProvider =
    FutureProvider.autoDispose.family<List<PatientSummary>, String>(
  (ref, query) =>
      ref.watch(patientsRepositoryProvider).list(query: query, limit: 20),
);

/// Full patient record for the file screen (auto-disposed when closed).
final patientDetailsProvider =
    FutureProvider.autoDispose.family<PatientDetails?, String>(
  (ref, id) => ref.watch(patientsRepositoryProvider).getById(id),
);

/// Bumped after every create/edit/enable/disable so the patients list (which
/// keeps its own pagination state) reloads when the user comes back.
final patientsListVersionProvider = StateProvider<int>((ref) => 0);
