import 'package:clinic_app/features/patients/data/vitals_repository.dart';

/// In-memory [VitalsRepository] for widget tests.
class FakeVitalsRepository implements VitalsRepository {
  FakeVitalsRepository({VitalsSnapshot? initial}) : _row = initial;

  VitalsSnapshot? _row;

  @override
  Future<VitalsSnapshot?> fetchForPatient(String patientId) async => _row;

  @override
  Future<VitalsSnapshot> save(VitalsDraft draft) async {
    _row = draft.toSnapshot();
    return _row!;
  }
}
