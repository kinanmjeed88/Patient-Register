import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';

/// In-memory fake for widget/unit tests, keyed by patient id. Prescriptions
/// come back ordered by `rx_number` ascending, like the Supabase query.
class FakePrescriptionsRepository implements PrescriptionsRepository {
  FakePrescriptionsRepository({
    Map<String, List<PrescriptionSummary>>? byPatient,
  }) : _byPatient = {...?byPatient};

  final Map<String, List<PrescriptionSummary>> _byPatient;

  @override
  Future<List<PrescriptionSummary>> listForPatient(String patientId) async {
    final items = [...?_byPatient[patientId]]
      ..sort((a, b) => a.rxNumber.compareTo(b.rxNumber));
    return items;
  }
}
