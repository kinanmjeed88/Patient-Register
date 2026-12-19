import 'package:clinic_app/features/patients/data/patients_repository.dart';

/// In-memory fake for widget/unit tests.
class FakePatientsRepository implements PatientsRepository {
  FakePatientsRepository({List<PatientDetails>? records})
      : _records = List<PatientDetails>.of(records ?? const <PatientDetails>[]);

  final List<PatientDetails> _records;
  String? lastQuery;
  int listCalls = 0;

  List<PatientSummary> get _summaries => [
        for (final r in _records)
          PatientSummary(
            id: r.id,
            fullName: r.fullName,
            phone: r.phone,
            isActive: r.isActive,
          ),
      ];

  @override
  Future<List<PatientSummary>> list({
    String query = '',
    bool includeInactive = false,
    int offset = 0,
    int limit = 20,
  }) async {
    listCalls += 1;
    lastQuery = query;
    var items = _summaries
        .where((p) => includeInactive || p.isActive)
        .toList()
      ..sort((a, b) => a.fullName.compareTo(b.fullName));
    final q = query.trim();
    if (q.isNotEmpty) {
      items = items
          .where((p) => p.fullName.contains(q) || p.phone.contains(q))
          .toList();
    }
    return items.skip(offset).take(limit).toList();
  }

  @override
  Future<PatientDetails?> getById(String id) async {
    for (final r in _records) {
      if (r.id == id) return r;
    }
    return null;
  }

  @override
  Future<PatientSummary?> findByPhone(String phone, {String? excludeId}) async {
    for (final r in _records) {
      if (r.phone == phone && r.id != excludeId) {
        return PatientSummary(
          id: r.id,
          fullName: r.fullName,
          phone: r.phone,
          isActive: r.isActive,
        );
      }
    }
    return null;
  }

  @override
  Future<PatientSummary> save(PatientDraft draft) async {
    final normalized = draft.phone;
    if (draft.id == null) {
      final created = PatientDetails(
        id: 'new-${_records.length + 1}',
        fullName: draft.fullName.trim(),
        phone: normalized,
        isActive: true,
        dateOfBirth: draft.dateOfBirth,
        gender: draft.gender,
        address: draft.address,
        diseaseType: draft.diseaseType,
        diagnosisDate: draft.diagnosisDate,
        illnessDuration: draft.illnessDuration,
        notes: draft.notes,
      );
      _records.add(created);
      return PatientSummary(
        id: created.id,
        fullName: created.fullName,
        phone: created.phone,
        isActive: true,
      );
    }
    for (var i = 0; i < _records.length; i++) {
      if (_records[i].id == draft.id) {
        final old = _records[i];
        final updated = PatientDetails(
          id: old.id,
          fullName: draft.fullName.trim(),
          phone: normalized,
          isActive: old.isActive,
          dateOfBirth: draft.dateOfBirth,
          gender: draft.gender,
          address: draft.address,
          diseaseType: draft.diseaseType,
          diagnosisDate: draft.diagnosisDate,
          illnessDuration: draft.illnessDuration,
          firstVisitDate: old.firstVisitDate,
          lastVisitDate: old.lastVisitDate,
          notes: draft.notes,
        );
        _records[i] = updated;
        return PatientSummary(
          id: updated.id,
          fullName: updated.fullName,
          phone: updated.phone,
          isActive: updated.isActive,
        );
      }
    }
    throw StateError('patient not found');
  }

  @override
  Future<void> setActive(String id, {required bool active}) async {
    for (var i = 0; i < _records.length; i++) {
      if (_records[i].id == id) {
        final r = _records[i];
        _records[i] = PatientDetails(
          id: r.id,
          fullName: r.fullName,
          phone: r.phone,
          isActive: active,
          dateOfBirth: r.dateOfBirth,
          gender: r.gender,
          address: r.address,
          diseaseType: r.diseaseType,
          diagnosisDate: r.diagnosisDate,
          illnessDuration: r.illnessDuration,
          firstVisitDate: r.firstVisitDate,
          lastVisitDate: r.lastVisitDate,
          notes: r.notes,
        );
      }
    }
  }

  @override
  Future<void> delete(String id) async {
    _records.removeWhere((r) => r.id == id);
  }
}
