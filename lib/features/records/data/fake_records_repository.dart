import 'package:clinic_app/features/records/data/records_repository.dart';

/// In-memory fake for widget/unit tests, keyed by patient id.
class FakeRecordsRepository implements RecordsRepository {
  FakeRecordsRepository({Map<String, List<MedicalRecordSummary>>? byPatient})
      : _byPatient = {...?byPatient};

  final Map<String, List<MedicalRecordSummary>> _byPatient;

  @override
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    final items = [...?_byPatient[patientId]]
      ..sort((a, b) => b.visitDate.compareTo(a.visitDate));
    return items.take(limit).toList();
  }
}
