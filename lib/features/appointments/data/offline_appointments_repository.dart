import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:clinic_app/core/errors.dart' show isLikelyNetworkError;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/offline/uuid_gen.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/dashboard/data/dashboard_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';

/// Offline-first decorator for [AppointmentsRepository].
///
/// Offline creates replicate the database guards locally with the same error
/// codes (`P0001 appointment_in_past`, `23P01` overlap of `[start,end)` ranges
/// among scheduled/confirmed rows) so the Arabic messages match exactly; the
/// database still re-validates everything on sync.
class OfflineAppointmentsRepository implements AppointmentsRepository {
  OfflineAppointmentsRepository(
    this._remote,
    this._store,
    this._engine, {
    this.allowGuardBypass = false,
  });

  final AppointmentsRepository _remote;
  final OfflineStore _store;
  final SyncEngine _engine;

  /// Mirrors the explicitly granted secondary appointment path in the local
  /// past-time guard. This is only a local guard hint; the sync authorization
  /// and database still use the current server-side permissions.
  final bool allowGuardBypass;

  /// Manifest of cached day/patient list keys (for status patches).
  static const _manifestKey = 'appts.manifest';

  /// `yyyy-MM-dd` key of the Baghdad day containing [instant] (matches the
  /// `appointmentsDayProvider` family key).
  static String dayKeyOf(DateTime instant) {
    final d = todayInBaghdad(instant);
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  Future<List<Map<String, dynamic>>> _rows(String key) async {
    final raw = await _store.getJson(key);
    if (raw is List) {
      return [for (final e in raw) Map<String, dynamic>.from(e as Map)];
    }
    return [];
  }

  Future<void> _putRows(String key, List<Map<String, dynamic>> rows) async {
    await _store.putJson(key, rows);
    if (key.startsWith('appts.day.') || key.startsWith('appts.byPatient.')) {
      final raw = await _store.getJson(_manifestKey);
      final manifest = <String>{
        if (raw is List) ...[for (final e in raw) e as String],
        key,
      };
      await _store.putJson(_manifestKey, manifest.toList());
    }
  }

  Future<void> _upsertRow(String key, Map<String, dynamic> row) async {
    final rows = await _rows(key);
    rows.removeWhere((r) => r['id'] == row['id']);
    rows.add(row);
    await _putRows(key, rows);
  }

  Future<void> _removeRow(String key, String id) async {
    final rows = await _rows(key);
    final before = rows.length;
    rows.removeWhere((row) => row['id'] == id);
    if (rows.length != before) await _putRows(key, rows);
  }

  Future<void> _patchRow(String key, String id, Map<String, Object?> patch) async {
    final rows = await _rows(key);
    var changed = false;
    for (final row in rows) {
      if (row['id'] == id) {
        row.addAll(patch);
        changed = true;
      }
    }
    if (changed) await _putRows(key, rows);
  }

  // ---------------------------------------------------------------- reads

  @override
  Future<List<AppointmentSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    try {
      final rows = await _remote.listForPatient(patientId, limit: limit);
      await _putRows(OfflineCacheKeys.apptsByPatient(patientId), [
        for (final r in rows) {...r.toJson(), 'patient_id': patientId},
      ]);
      _engine.markOnline();
      return rows;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      final cached = await _rows(OfflineCacheKeys.apptsByPatient(patientId));
      return [for (final row in cached) AppointmentSummary.fromJson(row)]
          .take(limit)
          .toList();
    }
  }

  @override
  Future<List<AppointmentListItem>> listDay(DateTime day) async {
    final key = OfflineCacheKeys.apptDay(dayKeyOf(day));
    try {
      final rows = await _remote.listDay(day);
      await _putRows(key, [for (final r in rows) r.toJson()]);
      _engine.markOnline();
      return rows;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      return [for (final row in await _rows(key)) AppointmentListItem.fromJson(row)];
    }
  }

  @override
  Future<AppointmentDetails?> getById(String id) async {
    try {
      final details = await _remote.getById(id);
      if (details != null) {
        await _store.putJson(OfflineCacheKeys.apptById(id), details.toJson());
      }
      _engine.markOnline();
      return details;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      final raw = await _store.getJson(OfflineCacheKeys.apptById(id));
      if (raw is Map) {
        return AppointmentDetails.fromJson(Map<String, dynamic>.from(raw));
      }
      rethrow;
    }
  }

  // ---------------------------------------------------------------- writes

  @override
  Future<void> create(AppointmentDraft draft) async {
    final effective = draft.assignedId == null
        ? draft.copyWith(assignedId: newUuidV4())
        : draft;
    await _guardCreate(effective);

    final id = effective.assignedId!;
    final summary = AppointmentSummary(
      id: id,
      appointmentTime: effective.appointmentTime,
      status: effective.status,
      notes: effective.notes,
    );

    // Patient name/phone for the denormalized rows (best effort offline).
    String patientName = '';
    String patientPhone = '';
    final rawPatients =
        await _store.getJson(OfflineCacheKeys.patientsIndex());
    if (rawPatients is List) {
      for (final e in rawPatients) {
        final row = Map<String, dynamic>.from(e as Map);
        if (row['id'] == effective.patientId) {
          final p = PatientDetails.fromJson(row);
          patientName = p.fullName;
          patientPhone = p.phone;
          break;
        }
      }
    }

    final item = AppointmentListItem(
      id: id,
      appointmentTime: effective.appointmentTime,
      endsAt: effective.endsAt,
      status: effective.status,
      patientId: effective.patientId,
      patientName: patientName,
      patientPhone: patientPhone,
      notes: effective.notes,
    );

    final before = await cacheSnapshot(_store, [
      OfflineCacheKeys.apptsByPatient(effective.patientId),
      OfflineCacheKeys.apptDay(dayKeyOf(effective.appointmentTime)),
      OfflineCacheKeys.dashToday(),
    ]);
    await _upsertRow(OfflineCacheKeys.apptsByPatient(effective.patientId), {
      ...summary.toJson(),
      'patient_id': effective.patientId,
    });
    await _upsertRow(
      OfflineCacheKeys.apptDay(dayKeyOf(effective.appointmentTime)),
      item.toJson(),
    );
    final todayKey = dayKeyOf(DateTime.now());
    if (dayKeyOf(effective.appointmentTime) == todayKey) {
      await _upsertRow(OfflineCacheKeys.dashToday(), TodayAppointment(
        id: id,
        appointmentTime: effective.appointmentTime,
        status: effective.status,
        reminderAcknowledged: false,
        patientId: effective.patientId,
        patientName: patientName,
        patientPhone: patientPhone,
      ).toJson());
    }

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.appointmentCreate,
      payload: {'draft': effective.toJson()},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }

  @override
  Future<void> updateStatus(String id, {required String status}) async {
    final patch = {'status': status};
    final raw = await _store.getJson(_manifestKey);
    final manifest = raw is List ? [for (final e in raw) e as String] : const <String>[];
    final before = await cacheSnapshot(_store, [
      OfflineCacheKeys.apptById(id),
      OfflineCacheKeys.dashToday(),
      ...manifest,
    ]);
    await _patchRow(OfflineCacheKeys.apptById(id), id, patch);
    await _patchRow(OfflineCacheKeys.dashToday(), id, patch);
    for (final key in manifest) {
      await _patchRow(key, id, patch);
    }

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.appointmentStatus,
      payload: {'id': id, 'status': status},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }

  @override
  Future<void> update(AppointmentDraft draft) async {
    // Optimistic: drop every old row, then upsert the rescheduled one.
    final raw = await _store.getJson(_manifestKey);
    final manifest =
        raw is List ? [for (final e in raw) e as String] : const <String>[];
    final before = await cacheSnapshot(_store, [
      OfflineCacheKeys.apptById(draft.id!),
      OfflineCacheKeys.dashToday(),
      ...manifest,
    ]);
    await _store.putJson(OfflineCacheKeys.apptById(draft.id!), null);
    await _removeRow(OfflineCacheKeys.dashToday(), draft.id!);
    for (final key in manifest) {
      await _removeRow(key, draft.id!);
    }

    final summary = AppointmentSummary(
      id: draft.id!,
      appointmentTime: draft.appointmentTime,
      status: draft.status,
      notes: draft.notes,
    );
    String patientName = '';
    String patientPhone = '';
    final rawPatients = await _store.getJson(OfflineCacheKeys.patientsIndex());
    if (rawPatients is List) {
      for (final e in rawPatients) {
        final row = Map<String, dynamic>.from(e as Map);
        if (row['id'] == draft.patientId) {
          final p = PatientDetails.fromJson(row);
          patientName = p.fullName;
          patientPhone = p.phone;
          break;
        }
      }
    }
    final item = AppointmentListItem(
      id: draft.id!,
      appointmentTime: draft.appointmentTime,
      endsAt: draft.endsAt,
      status: draft.status,
      patientId: draft.patientId,
      patientName: patientName,
      patientPhone: patientPhone,
      notes: draft.notes,
    );
    await _upsertRow(OfflineCacheKeys.apptsByPatient(draft.patientId), {
      ...summary.toJson(),
      'patient_id': draft.patientId,
    });
    await _upsertRow(
      OfflineCacheKeys.apptDay(dayKeyOf(draft.appointmentTime)),
      item.toJson(),
    );
    final todayKey = dayKeyOf(DateTime.now());
    if (dayKeyOf(draft.appointmentTime) == todayKey) {
      await _upsertRow(OfflineCacheKeys.dashToday(), TodayAppointment(
        id: draft.id!,
        appointmentTime: draft.appointmentTime,
        status: draft.status,
        reminderAcknowledged: false,
        patientId: draft.patientId,
        patientName: patientName,
        patientPhone: patientPhone,
      ).toJson());
    }

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.appointmentUpdate,
      payload: {'draft': draft.toJson()},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }

  @override
  Future<void> delete(String id) async {
    // Optimistic: drop the row from every cached list; the remote delete
    // syncs immediately when online, and the snapshot restores on rejection.
    final raw = await _store.getJson(_manifestKey);
    final manifest =
        raw is List ? [for (final e in raw) e as String] : const <String>[];
    final before = await cacheSnapshot(_store, [
      OfflineCacheKeys.apptById(id),
      OfflineCacheKeys.dashToday(),
      ...manifest,
    ]);
    await _store.putJson(OfflineCacheKeys.apptById(id), null);
    await _removeRow(OfflineCacheKeys.dashToday(), id);
    for (final key in manifest) {
      await _removeRow(key, id);
    }

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.appointmentDelete,
      payload: {'id': id},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }

  @override
  Future<void> closeOverdue() async {
    // System maintenance write: online only. Offline views keep their cached
    // statuses until the next successful sync runs the roll server-side.
    if (!_engine.status.isOnline) return;
    try {
      await _remote.closeOverdue();
      _engine.markOnline();
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
    }
  }

  @override
  Future<List<AppointmentListItem>> listByStatus({
    required String status,
    required DateTime from,
    required DateTime to,
    int limit = 200,
  }) async {
    final key = OfflineCacheKeys.apptsStatus(
      status,
      from.toUtc().toIso8601String(),
      to.toUtc().toIso8601String(),
    );
    try {
      final rows = await _remote.listByStatus(
        status: status,
        from: from,
        to: to,
        limit: limit,
      );
      await _putRows(key, [for (final r in rows) r.toJson()]);
      _engine.markOnline();
      return rows;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      return [
        for (final row in await _rows(key)) AppointmentListItem.fromJson(row),
      ];
    }
  }

  /// Local mirror of the `appointments_no_overlap` exclusion constraint and
  /// the `appointment_in_past` trigger, evaluated against cached rows and
  /// queued creates.
  Future<void> _guardCreate(AppointmentDraft draft) async {
    final nowUtc = DateTime.now().toUtc();
    if (!allowGuardBypass && !draft.appointmentTime.toUtc().isAfter(nowUtc)) {
      throw PostgrestException(message: 'appointment_in_past', code: 'P0001');
    }
    if (draft.status != 'scheduled' && draft.status != 'confirmed') {
      return;
    }
    final start = draft.appointmentTime.toUtc();
    final end = draft.endsAt.toUtc();
    final dayKey = dayKeyOf(draft.appointmentTime);

    bool overlaps(DateTime s, DateTime e, String status) {
      if (status != 'scheduled' && status != 'confirmed') return false;
      return start.isBefore(e) && s.isBefore(end);
    }

    for (final row in await _rows(OfflineCacheKeys.apptDay(dayKey))) {
      final item = AppointmentListItem.fromJson(row);
      if (overlaps(item.appointmentTime.toUtc(), item.endsAt.toUtc(), item.status)) {
        throw PostgrestException(message: 'conflict_appointment', code: '23P01');
      }
    }
    for (final op in await _store.pendingOps()) {
      if (op.kind != OfflineOpKinds.appointmentCreate) continue;
      final queued =
          AppointmentDraft.fromJson(Map<String, dynamic>.from(op.payload['draft'] as Map));
      if (dayKeyOf(queued.appointmentTime) != dayKey) continue;
      if (overlaps(queued.appointmentTime.toUtc(), queued.endsAt.toUtc(), queued.status)) {
        throw PostgrestException(message: 'conflict_appointment', code: '23P01');
      }
    }
  }
}
