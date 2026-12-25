import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';

/// The app-wide patients repository: offline-first decorator over Supabase.
/// Widget tests override it with `FakePatientsRepository`.
final patientsRepositoryProvider = Provider<PatientsRepository>(
  (ref) => ref.watch(offlinePatientsRepositoryProvider),
);

/// The app-wide vitals repository (offline-first).
final vitalsRepositoryProvider = Provider<VitalsRepository>(
  (ref) => ref.watch(offlineVitalsRepositoryProvider),
);

/// The patient's last vitals measurement (raw; the 24h zeroing happens in
/// the UI/print through [VitalsSnapshot.effectiveAt]).
final patientVitalsProvider =
    FutureProvider.autoDispose.family<VitalsSnapshot?, String>(
  (ref, id) => ref.watch(vitalsRepositoryProvider).fetchForPatient(id),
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

/// The patients list keeps its own paginated state instead of using a
/// FutureProvider. This small controller lets the global manual refresh await
/// that list's actual reload rather than firing an untracked request.
final patientsListReloadControllerProvider =
    Provider<PatientsListReloadController>(
  (ref) => PatientsListReloadController(),
);

class PatientsListReloadController {
  Future<void> Function({bool reset})? _reload;
  Object? _registration;

  /// Registers the visible list and returns an idempotent unregister callback.
  void Function() register(Future<void> Function({bool reset}) reload) {
    final registration = Object();
    _registration = registration;
    _reload = reload;
    return () {
      if (identical(_registration, registration)) {
        _registration = null;
        _reload = null;
      }
    };
  }

  Future<void> reload() {
    final reload = _reload;
    return reload == null ? Future<void>.value() : reload(reset: true);
  }
}
