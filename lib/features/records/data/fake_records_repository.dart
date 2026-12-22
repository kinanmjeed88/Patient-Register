import 'package:clinic_app/features/records/data/records_repository.dart';

/// In-memory fake for widget/unit tests, keyed by patient id.
class FakeRecordsRepository implements RecordsRepository {
  FakeRecordsRepository({Map<String, List<MedicalRecordSummary>>? byPatient})
      : _byPatient = {
          for (final e in (byPatient ?? const {}).entries)
            e.key: List.of(e.value),
        };

  final Map<String, List<MedicalRecordSummary>> _byPatient;
  int _nextId = 1;

  @override
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    final items = [...?_byPatient[patientId]]
      ..sort((a, b) => b.visitDate.compareTo(a.visitDate));
    return items.take(limit).toList();
  }

  @override
  Future<MedicalRecordSummary> save(MedicalRecordDraft draft) async {
    final row = MedicalRecordSummary(
      id: draft.id ?? draft.assignedId ?? 'rec-${_nextId++}',
      visitDate: draft.visitDate,
      patientId: draft.patientId,
      complaint: draft.complaint,
      examination: draft.examination,
      diagnosis: draft.diagnosis,
      followUpDate: draft.followUpDate,
      diseaseType: draft.diseaseType,
      diagnosisDate: draft.diagnosisDate,
      illnessDuration: draft.illnessDuration,
      notes: draft.notes,
    );
    final rows = _byPatient.putIfAbsent(draft.patientId, () => []);
    rows.removeWhere((r) => r.id == row.id);
    rows.add(row);
    return row;
  }

  @override
  Future<void> delete(String id) async {
    for (final rows in _byPatient.values) {
      rows.removeWhere((r) => r.id == id);
    }
  }
}
