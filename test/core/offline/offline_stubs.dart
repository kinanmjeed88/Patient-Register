// Test doubles for the offline layer: an in-memory OfflineStore and stub
// repositories with a switchable network failure.

import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/phone.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/dashboard/data/dashboard_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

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
}

class StubRecords implements RecordsRepository {
  bool failNetwork = false;
  final List<MedicalRecordSummary> rows = [];

  @override
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    if (failNetwork) throwNetwork();
    return rows;
  }
}

class StubPrescriptions implements PrescriptionsRepository {
  bool failNetwork = false;
  final List<PrescriptionSummary> rows = [];

  @override
  Future<List<PrescriptionSummary>> listForPatient(String patientId) async {
    if (failNetwork) throwNetwork();
    return rows;
  }
}

class StubDashboard implements DashboardRepository {
  bool failNetwork = false;
  DashboardStats? stats;
  List<TodayAppointment> today = [];
  final List<String> acked = [];
  bool ackedAll = false;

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
