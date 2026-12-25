// Test doubles for the offline layer: an in-memory OfflineStore and stub
// repositories with a switchable network failure.

import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/phone.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/dashboard/data/dashboard_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';

/// Throws a connectivity-looking error like a real network failure.
void throwNetwork() =>
    throw Exception('SocketException: connection refused');

class InMemoryOfflineStore implements OfflineStore {
  final Map<String, Object?> cache = {};
  final List<PendingOp> ops = [];

  @override
  Future<void> putJson(String key, Object? value) async {
    cache[key] = value;
  }

  @override
  Future<Object?> getJson(String key) async => cache[key];

  @override
  Future<void> enqueue(PendingOp op) async => ops.add(op);

  @override
  Future<void> removeOp(String opId) async =>
      ops.removeWhere((op) => op.id == opId);

  @override
  Future<void> updateOp(PendingOp op) async {
    final i = ops.indexWhere((o) => o.id == op.id);
    if (i >= 0) ops[i] = op;
  }

  @override
  Future<List<PendingOp>> pendingOps() async => List.of(ops);
}

class StubPatients implements PatientsRepository {
  bool failNetwork = false;
  final List<PatientSummary> listRows = [];
  final Map<String, PatientDetails> details = {};
  final List<PatientDraft> saved = [];
  final List<(String id, bool active)> activeChanges = [];
  int saveAttempts = 0;
  Object? saveError;

  @override
  Future<List<PatientSummary>> list({
    String query = '',
    bool includeInactive = false,
    int offset = 0,
    int limit = 20,
  }) async {
    if (failNetwork) throwNetwork();
    return listRows;
  }

  @override
  Future<PatientDetails?> getById(String id) async {
    if (failNetwork) throwNetwork();
    return details[id];
  }

  @override
  Future<PatientSummary?> findByPhone(String phone, {String? excludeId}) async {
    if (failNetwork) throwNetwork();
    final target = normalizePhone(phone);
    for (final row in listRows) {
      if (row.id == excludeId) continue;
      if (normalizePhone(row.phone) == target) return row;
    }
    return null;
  }

  @override
  Future<PatientSummary> save(PatientDraft draft) async {
    if (failNetwork) throwNetwork();
    saveAttempts += 1;
    if (saveError != null) throw saveError!;
    saved.add(draft);
    final row = PatientSummary(
      id: draft.assignedId ?? 'srv-${saved.length}',
      fullName: draft.fullName.trim(),
      phone: normalizePhone(draft.phone)!,
      isActive: true,
    );
    listRows.add(row);
    return row;
  }

  @override
  Future<void> setActive(String id, {required bool active}) async {
    if (failNetwork) throwNetwork();
    activeChanges.add((id, active));
  }

  @override
  Future<void> delete(String id) async {
    if (failNetwork) throwNetwork();
    listRows.removeWhere((row) => row.id == id);
    details.remove(id);
  }
}

class StubAppointments implements AppointmentsRepository {
  bool failNetwork = false;
  final List<AppointmentListItem> dayRows = [];
  final List<AppointmentDraft> created = [];
  final List<(String id, String status)> statusChanges = [];

  @override
  Future<List<AppointmentSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    if (failNetwork) throwNetwork();
    return const [];
  }

  @override
  Future<List<AppointmentListItem>> listDay(DateTime day) async {
    if (failNetwork) throwNetwork();
    return dayRows;
  }

  @override
  Future<AppointmentDetails?> getById(String id) async {
    if (failNetwork) throwNetwork();
    return null;
  }

  @override
  Future<void> create(AppointmentDraft draft) async {
    if (failNetwork) throwNetwork();
    created.add(draft);
  }

  @override
  Future<void> updateStatus(String id, {required String status}) async {
    if (failNetwork) throwNetwork();
    statusChanges.add((id, status));
  }

  final deletedIds = <String>[];
  final updatedDrafts = <AppointmentDraft>[];

  @override
  Future<void> update(AppointmentDraft draft) async {
    if (failNetwork) throwNetwork();
    updatedDrafts.add(draft);
  }

  @override
  Future<void> delete(String id) async {
    if (failNetwork) throwNetwork();
    deletedIds.add(id);
  }

  @override
  Future<void> closeOverdue() async {
    if (failNetwork) throwNetwork();
  }

  @override
  Future<List<AppointmentListItem>> listByStatus({
    required String status,
    required DateTime from,
    required DateTime to,
    int limit = 200,
  }) async {
    if (failNetwork) throwNetwork();
    return dayRows
        .where((r) =>
            r.status == status &&
            !r.appointmentTime.isBefore(from) &&
            r.appointmentTime.isBefore(to))
        .take(limit)
        .toList();
  }
}

class StubRecords implements RecordsRepository {
  bool failNetwork = false;
  final List<MedicalRecordSummary> rows = [];
  final List<MedicalRecordDraft> saved = [];
  final List<String> deleted = [];

  @override
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    if (failNetwork) throwNetwork();
    return rows;
  }

  @override
  Future<MedicalRecordSummary> save(MedicalRecordDraft draft) async {
    if (failNetwork) throwNetwork();
    saved.add(draft);
    return MedicalRecordSummary(
      id: draft.id ?? draft.assignedId ?? 'srv-rec',
      visitDate: draft.visitDate,
      patientId: draft.patientId,
    );
  }

  @override
  Future<void> delete(String id) async {
    if (failNetwork) throwNetwork();
    deleted.add(id);
  }
}

class StubPrescriptions implements PrescriptionsRepository {
  bool failNetwork = false;
  final List<PrescriptionSummary> rows = [];
  final List<PrescriptionDraft> created = [];
  final List<PrescriptionDraft> updated = [];
  final List<String> deletedIds = [];

  @override
  Future<List<PrescriptionSummary>> listForPatient(String patientId) async {
    if (failNetwork) throwNetwork();
    return rows;
  }

  @override
  Future<PrescriptionSummary> create(PrescriptionDraft draft) async {
    if (failNetwork) throwNetwork();
    created.add(draft);
    return PrescriptionSummary(
      id: draft.assignedId ?? 'srv-rx',
      rxNumber: rows.length + 1,
      items: draft.items,
      visitDate: draft.visitDate,
      medicalRecordId: draft.medicalRecordId,
      reviewAfter: draft.reviewAfter,
    );
  }

  @override
  Future<PrescriptionSummary> update(PrescriptionDraft draft) async {
    if (failNetwork) throwNetwork();
    updated.add(draft);
    return PrescriptionSummary(
      id: draft.id!,
      rxNumber: 1,
      items: draft.items,
      visitDate: draft.visitDate,
      medicalRecordId: draft.medicalRecordId,
      notes: draft.notes,
      reviewAfter: draft.reviewAfter,
    );
  }

  @override
  Future<void> delete(String id, {required String patientId}) async {
    if (failNetwork) throwNetwork();
    deletedIds.add(id);
    rows.removeWhere((row) => row.id == id);
  }
}

class StubDashboard implements DashboardRepository {
  bool failNetwork = false;
  DashboardStats? stats;
  Map<String, AppointmentStatusCounts> statusCounts = {
    statusPeriodMonth: const AppointmentStatusCounts(),
    statusPeriodYear: const AppointmentStatusCounts(),
  };
  List<TodayAppointment> today = [];
  final List<String> acked = [];
  bool ackedAll = false;

  @override
  Future<Map<String, AppointmentStatusCounts>> fetchStatusCounts() async {
    if (failNetwork) throwNetwork();
    return statusCounts;
  }

  @override
  Future<DashboardStats> fetchStats() async {
    if (failNetwork) throwNetwork();
    return stats!;
  }

  @override
  Future<List<TodayAppointment>> fetchTodayAppointments() async {
    if (failNetwork) throwNetwork();
    return today;
  }

  @override
  Future<void> acknowledgeReminder(String appointmentId) async {
    if (failNetwork) throwNetwork();
    acked.add(appointmentId);
  }

  @override
  Future<void> acknowledgeAllReminders() async {
    if (failNetwork) throwNetwork();
    ackedAll = true;
  }
}

class StubVitals implements VitalsRepository {
  bool failNetwork = false;
  VitalsSnapshot? row;
  final List<VitalsDraft> saved = [];

  @override
  Future<VitalsSnapshot?> fetchForPatient(String patientId) async {
    if (failNetwork) throwNetwork();
    return row;
  }

  @override
  Future<VitalsSnapshot> save(VitalsDraft draft) async {
    if (failNetwork) throwNetwork();
    saved.add(draft);
    row = draft.toSnapshot();
    return row!;
  }
}

class StubSuggestions implements SuggestionsRepository {
  bool failNetwork = false;
  final Map<String, Map<String, int>> scopes = {};
  final List<String> recordedScopes = [];

  @override
  Future<List<String>> suggest(String scope, String prefix,
      {int limit = 8}) async {
    if (failNetwork) throwNetwork();
    final needle = prefix.toLowerCase();
    final matches = (scopes[scope] ?? const {}).entries
        .where((e) => e.key.toLowerCase().startsWith(needle))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in matches.take(limit)) e.key];
  }

  @override
  Future<void> record(String scope, List<String> values) async {
    if (failNetwork) throwNetwork();
    recordedScopes.add(scope);
    final bucket = scopes.putIfAbsent(scope, () => {});
    for (final raw in values) {
      final value = raw.trim();
      if (value.isEmpty) continue;
      bucket[value] = (bucket[value] ?? 0) + 1;
    }
  }
}
