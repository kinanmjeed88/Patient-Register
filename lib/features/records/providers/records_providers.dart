import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

/// The app-wide medical records repository: offline-first decorator over
/// Supabase. Widget tests override it with `FakeRecordsRepository`.
final recordsRepositoryProvider = Provider<RecordsRepository>(
  (ref) => ref.watch(offlineRecordsRepositoryProvider),
);

/// One patient's medical records for the file screen (auto-disposed).
final patientRecordsProvider =
    FutureProvider.autoDispose.family<List<MedicalRecordSummary>, String>(
  (ref, patientId) =>
      ref.watch(recordsRepositoryProvider).listForPatient(patientId),
);

/// Broader record view for Echo import de-duplication (normal view shows 50).
final patientRecordsForEchoImportProvider =
    FutureProvider.autoDispose.family<List<MedicalRecordSummary>, String>(
  (ref, patientId) => ref
      .watch(recordsRepositoryProvider)
      .listForPatient(patientId, limit: 1000),
);
