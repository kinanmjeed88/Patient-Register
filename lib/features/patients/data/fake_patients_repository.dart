import 'patients_repository.dart';

/// In-memory fake for widget/unit tests.
class FakePatientsRepository implements PatientsRepository {
  FakePatientsRepository({List<PatientSummary>? patients})
      : patients = patients ?? <PatientSummary>[];

  List<PatientSummary> patients;
  String? lastQuery;

  @override
  Future<List<PatientSummary>> search({
    required String query,
    int limit = 20,
  }) async {
    lastQuery = query;
    final q = query.trim();
    if (q.isEmpty) return patients.take(limit).toList();
    return patients
        .where((p) =>
            p.fullName.contains(q) || p.phone.contains(q))
        .take(limit)
        .toList();
  }
}
