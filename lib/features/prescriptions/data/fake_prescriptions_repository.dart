import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';

/// In-memory fake for widget/unit tests, keyed by patient id. Prescriptions
/// come back ordered by `rx_number` ascending, and creation numbers like the
/// DB trigger (next per-patient number).
class FakePrescriptionsRepository implements PrescriptionsRepository {
  FakePrescriptionsRepository({
    Map<String, List<PrescriptionSummary>>? byPatient,
  }) : _byPatient = {
          for (final e in (byPatient ?? const {}).entries)
            e.key: List.of(e.value),
        };

  final Map<String, List<PrescriptionSummary>> _byPatient;
  int _nextId = 1;

  @override
  Future<List<PrescriptionSummary>> listForPatient(String patientId) async {
    final items = [...?_byPatient[patientId]]
      ..sort((a, b) => a.rxNumber.compareTo(b.rxNumber));
    return items;
  }

  @override
  Future<PrescriptionSummary> create(PrescriptionDraft draft) async {
    final rows = _byPatient.putIfAbsent(draft.patientId, () => []);
    final nextNo = rows.isEmpty
        ? 1
        : rows.map((r) => r.rxNumber).reduce((a, b) => a > b ? a : b) + 1;
    final row = PrescriptionSummary(
      id: draft.assignedId ?? 'rx-${_nextId++}',
      rxNumber: nextNo,
      items: draft.items,
      visitDate: draft.visitDate,
      medicalRecordId: draft.medicalRecordId,
      notes: draft.notes,
      reviewAfter: draft.reviewAfter,
    );
    rows.add(row);
    return row;
  }

  @override
  Future<PrescriptionSummary> update(PrescriptionDraft draft) async {
    final rows = _byPatient.putIfAbsent(draft.patientId, () => []);
    final index = rows.indexWhere((row) => row.id == draft.id);
    final updated = PrescriptionSummary(
      id: draft.id!,
      rxNumber: index >= 0 ? rows[index].rxNumber : 1,
      items: draft.items,
      visitDate: draft.visitDate,
      medicalRecordId: draft.medicalRecordId,
      notes: draft.notes,
      reviewAfter: draft.reviewAfter,
    );
    if (index >= 0) {
      rows[index] = updated;
    } else {
      rows.add(updated);
    }
    return updated;
  }

  @override
  Future<void> delete(String id, {required String patientId}) async {
    _byPatient[patientId]?.removeWhere((row) => row.id == id);
  }
}
