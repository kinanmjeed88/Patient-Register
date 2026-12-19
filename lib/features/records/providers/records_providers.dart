import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/data/supabase_records_repository.dart';

/// The app-wide medical records repository (Supabase implementation).
final recordsRepositoryProvider = Provider<RecordsRepository>(
  (ref) => SupabaseRecordsRepository(ClinicSupabase.client),
);

/// One patient's medical records for the file screen (auto-disposed).
final patientRecordsProvider =
    FutureProvider.autoDispose.family<List<MedicalRecordSummary>, String>(
  (ref, patientId) =>
      ref.watch(recordsRepositoryProvider).listForPatient(patientId),
);
