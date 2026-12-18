import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase_client.dart';
import '../data/patients_repository.dart';
import '../data/supabase_patients_repository.dart';

/// The app-wide patients repository (Supabase implementation).
/// Widget tests override it with `FakePatientsRepository`.
final patientsRepositoryProvider = Provider<PatientsRepository>(
  (ref) => SupabasePatientsRepository(ClinicSupabase.client),
);

/// Debounced search used by the dashboard quick list and the patients tab.
/// The family argument is the raw (already debounced) search box text.
final patientsSearchProvider =
    FutureProvider.autoDispose.family<List<PatientSummary>, String>(
  (ref, query) =>
      ref.watch(patientsRepositoryProvider).search(query: query),
);
