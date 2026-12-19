import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';

/// The app-wide prescriptions repository: offline-first decorator over
/// Supabase. Widget tests override it with `FakePrescriptionsRepository`.
final prescriptionsRepositoryProvider = Provider<PrescriptionsRepository>(
  (ref) => ref.watch(offlinePrescriptionsRepositoryProvider),
);

/// One patient's prescriptions for the file screen (auto-disposed).
final patientPrescriptionsProvider =
    FutureProvider.autoDispose.family<List<PrescriptionSummary>, String>(
  (ref, patientId) =>
      ref.watch(prescriptionsRepositoryProvider).listForPatient(patientId),
);
