import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';

/// In-memory fake mirroring the DB guards of `guard_appointment()`:
/// past times, overlapping scheduled/confirmed slots and the status
/// state machine all raise [FormatException] with the same messages.
class FakeAppointmentsRepository implements AppointmentsRepository {
  FakeAppointmentsRepository({List<AppointmentListItem>? items})
      : _rows = [
          for (final item in items ?? const <AppointmentListItem>[])
            _Row(
              id: item.id,
              patientId: item.patientId,
              patientName: item.patientName,
              patientPhone: item.patientPhone,
              time: item.appointmentTime,
              ends: item.endsAt,
              status: item.status,
              notes: item.notes,
            ),
        ];

  final List<_Row> _rows;
  int _nextId = 1;

  static const _transitions = <String, Set<String>>{
    'scheduled': {'confirmed', 'completed', 'cancelled', 'no_show'},
    'confirmed': {'completed', 'cancelled', 'no_show'},
  };

  @override
  Future<List<AppointmentSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    final matches = _rows.where((r) => r.patientId == patientId).toList()
      ..sort((a, b) => b.time.compareTo(a.time));
    return [
      for (final r in matches.take(limit))
        AppointmentSummary(
          id: r.id,
          appointmentTime: r.time,
          status: r.status,
          notes: r.notes,
        ),
    ];
  }

  @override
  Future<List<AppointmentListItem>> listDay(DateTime day) async {
    final start = startOfDayUtc(day);
    final end = endOfDayUtc(day);
    final matches = _rows
        .where((r) => !r.time.isBefore(start) && r.time.isBefore(end))
        .toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    return [for (final r in matches) r.toListItem()];
  }

  @override
  Future<AppointmentDetails?> getById(String id) async {
    for (final r in _rows) {
      if (r.id == id) return r.toDetails();
    }
    return null;
  }

  @override
  Future<void> create(AppointmentDraft draft) async {
    if (draft.appointmentTime
        .isBefore(DateTime.now().subtract(const Duration(minutes: 5)))) {
      throw const FormatException('appointment_in_past');
    }
    if (draft.status != 'scheduled' && draft.status != 'confirmed') {
      throw const FormatException('invalid_initial_status');
    }
    for (final r in _rows) {
      final active = r.status == 'scheduled' || r.status == 'confirmed';
      if (active && r.time.isBefore(draft.endsAt) && draft.appointmentTime.isBefore(r.ends)) {
        throw const FormatException('conflict');
      }
    }
    _rows.add(_Row(
      id: 'fake-${_nextId++}',
      patientId: draft.patientId,
      patientName: 'مريض ${draft.patientId}',
      patientPhone: '+9647700000000',
      time: draft.appointmentTime,
      ends: draft.endsAt,
      status: draft.status,
      notes: draft.notes,
    ));
  }

  @override
  Future<void> updateStatus(String id, {required String status}) async {
    for (final r in _rows) {
      if (r.id == id) {
        final allowed = _transitions[r.status];
        if (allowed == null || !allowed.contains(status)) {
          throw const FormatException('invalid_status_transition');
        }
        r.status = status;
        return;
      }
    }
    throw const FormatException('not_found');
  }

  @override
  Future<void> update(AppointmentDraft draft) async {
    if (draft.appointmentTime
        .isBefore(DateTime.now().subtract(const Duration(minutes: 5)))) {
      throw const FormatException('appointment_in_past');
    }
    for (final r in _rows) {
      if (r.id == draft.id) continue;
      final active = r.status == 'scheduled' || r.status == 'confirmed';
      if (active &&
          r.time.isBefore(draft.endsAt) &&
          draft.appointmentTime.isBefore(r.ends)) {
        throw const FormatException('conflict');
      }
    }
    final index = _rows.indexWhere((r) => r.id == draft.id);
    if (index < 0) throw const FormatException('not_found');
    _rows[index] = _Row(
      id: draft.id!,
      patientId: _rows[index].patientId,
      patientName: _rows[index].patientName,
      patientPhone: _rows[index].patientPhone,
      time: draft.appointmentTime,
      ends: draft.endsAt,
      status: _rows[index].status,
      notes: draft.notes,
    );
  }

  @override
  Future<void> delete(String id) async {
    _rows.removeWhere((row) => row.id == id);
  }

  @override
  Future<void> closeOverdue() async {
    final todayStart = startOfDayUtc(DateTime.now());
    for (final r in _rows) {
      final active = r.status == 'scheduled' || r.status == 'confirmed';
      if (active && r.time.isBefore(todayStart)) {
        r.status = 'no_show';
      }
    }
  }

  @override
  Future<List<AppointmentListItem>> listByStatus({
    required String status,
    required DateTime from,
    required DateTime to,
    int limit = 200,
  }) async {
    final matches = _rows
        .where((r) =>
            r.status == status && !r.time.isBefore(from) && r.time.isBefore(to))
        .toList()
      ..sort((a, b) => b.time.compareTo(a.time));
    return [for (final r in matches.take(limit)) r.toListItem()];
  }
}

class _Row {
  _Row({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.patientPhone,
    required this.time,
    required this.ends,
    required this.status,
    this.notes,
  });

  final String id;
  final String patientId;
  final String patientName;
  final String patientPhone;
  final DateTime time;
  final DateTime ends;
  String status;
  final String? notes;

  AppointmentListItem toListItem() => AppointmentListItem(
        id: id,
        appointmentTime: time,
        endsAt: ends,
        status: status,
        patientId: patientId,
        patientName: patientName,
        patientPhone: patientPhone,
        notes: notes,
      );

  AppointmentDetails toDetails() => AppointmentDetails(
        id: id,
        appointmentTime: time,
        endsAt: ends,
        status: status,
        reminderAcknowledged: false,
        patientId: patientId,
        patientName: patientName,
        patientPhone: patientPhone,
        notes: notes,
      );
}
