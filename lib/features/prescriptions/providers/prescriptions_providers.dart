import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/data/supabase_prescriptions_repository.dart';

/// The app-wide prescriptions repository (Supabase implementation).
final prescriptionsRepositoryProvider = Provider<PrescriptionsRepository>(
  (ref) => SupabasePrescriptionsRepository(ClinicSupabase.client),
);

/// One patient's prescriptions for the file screen (auto-disposed).
final patientPrescriptionsProvider =
    FutureProvider.autoDispose.family<List<PrescriptionSummary>, String>(
  (ref, patientId) =>
      ref.watch(prescriptionsRepositoryProvider).listForPatient(patientId),
);
