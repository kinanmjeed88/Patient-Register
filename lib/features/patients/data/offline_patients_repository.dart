import 'package:clinic_app/core/arabic_text.dart';
import 'package:clinic_app/core/errors.dart' show isLikelyNetworkError;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/offline/uuid_gen.dart';
import 'package:clinic_app/core/phone.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';

/// Offline-first decorator for [PatientsRepository]:
///  * reads fall back to the local cache when the network is down,
///  * writes are applied optimistically, queued, and replayed by [SyncEngine].
class OfflinePatientsRepository implements PatientsRepository {
  OfflinePatientsRepository(this._remote, this._store, this._engine);

  final PatientsRepository _remote;
  final OfflineStore _store;
  final SyncEngine _engine;

  Future<List<Map<String, dynamic>>> _index() async {
    final raw = await _store.getJson(OfflineCacheKeys.patientsIndex());
    if (raw is List) {
      return [for (final e in raw) Map<String, dynamic>.from(e as Map)];
    }
    return [];
  }

  Future<void> _writeIndex(List<Map<String, dynamic>> rows) =>
      _store.putJson(OfflineCacheKeys.patientsIndex(), rows);

  Future<void> _mergeRow(Map<String, dynamic> row) async {
    final rows = await _index();
    final old = rows.where((r) => r['id'] == row['id']).toList();
    rows.removeWhere((r) => r['id'] == row['id']);
    rows.add(old.isEmpty ? row : {...old.first, ...row});
    await _writeIndex(rows);
  }

  Future<Map<String, dynamic>?> _rowById(String id) async {
    for (final row in await _index()) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  @override
  Future<List<PatientSummary>> list({
    String query = '',
    bool includeInactive = false,
    int offset = 0,
    int limit = 20,
  }) async {
    try {
      final rows = await _remote.list(
        query: query,
        includeInactive: includeInactive,
        offset: offset,
        limit: limit,
      );
      for (final summary in rows) {
        await _mergeRow(summary.toJson());
      }
      _engine.markOnline();
      return rows;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      return _listFromCache(
        query: query,
        includeInactive: includeInactive,
        offset: offset,
        limit: limit,
      );
    }
  }

  Future<List<PatientSummary>> _listFromCache({
    required String query,
    required bool includeInactive,
    required int offset,
    required int limit,
  }) async {
    var patients = [for (final row in await _index()) PatientSummary.fromJson(row)];
    if (!includeInactive) {
      patients = patients.where((p) => p.isActive).toList();
    }
    final parsed = parsePatientSearch(query);
    if (!parsed.isEmpty) {
      patients = patients.where((p) {
        if (parsed.nameTerm.isNotEmpty &&
            normalizeArabic(p.fullName).contains(parsed.nameTerm)) {
          return true;
        }
        if (parsed.phoneTerm.isNotEmpty && p.phone.contains(parsed.phoneTerm)) {
          return true;
        }
        return false;
      }).toList();
    }
    patients.sort((a, b) {
      final byName = a.fullName.compareTo(b.fullName);
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
    return patients.skip(offset).take(limit).toList();
  }

  @override
  Future<PatientDetails?> getById(String id) async {
    try {
      final details = await _remote.getById(id);
      if (details != null) {
        await _mergeRow(details.toJson());
      }
      _engine.markOnline();
      return details;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      final row = await _rowById(id);
      if (row != null) return PatientDetails.fromJson(row);
      // Never fabricate a "missing" patient from an empty cache.
      rethrow;
    }
  }

  @override
  Future<PatientSummary?> findByPhone(String phone, {String? excludeId}) async {
    try {
      final found = await _remote.findByPhone(phone, excludeId: excludeId);
      if (found != null) {
        await _mergeRow(found.toJson());
      }
      _engine.markOnline();
      return found;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      final target = normalizePhone(phone);
      if (target == null) return null;
      for (final row in await _index()) {
        if (row['id'] == excludeId) continue;
        final summary = PatientSummary.fromJson(row);
        if (normalizePhone(summary.phone) == target) return summary;
      }
      return null;
    }
  }

  @override
  Future<PatientSummary> save(PatientDraft draft) async {
    final isCreate = draft.id == null;
    final effective = isCreate
        ? draft.copyWith(assignedId: draft.assignedId ?? newUuidV4())
        : draft;

    // Validates the phone exactly like the remote (throws
    // FormatException(errPhoneInvalid)) before anything is queued.
    final row = effective.toRow();

    final id = isCreate ? effective.assignedId! : draft.id!;
    final existing = await _rowById(id);
    final optimistic = <String, dynamic>{
      if (existing != null) ...existing,
      ...row,
      'id': id,
      'is_active':
          isCreate ? true : ((existing?['is_active'] as bool?) ?? true),
      'first_visit_date': existing?['first_visit_date'],
      'last_visit_date': existing?['last_visit_date'],
    };
    final before =
        await cacheSnapshot(_store, [OfflineCacheKeys.patientsIndex()]);
    await _mergeRow(optimistic);

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.patientSave,
      payload: {'draft': effective.toJson()},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
    return PatientSummary.fromJson(optimistic);
  }

  @override
  Future<void> setActive(String id, {required bool active}) async {
    final rows = await _index();
    final before =
        await cacheSnapshot(_store, [OfflineCacheKeys.patientsIndex()]);
    for (final row in rows) {
      if (row['id'] == id) {
        row['is_active'] = active;
      }
    }
    await _writeIndex(rows);

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.patientSetActive,
      payload: {'id': id, 'active': active},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }

  @override
  Future<void> delete(String id) async {
    // Optimistic: hide the row immediately; the FK restrict (23503) is
    // re-checked by the database (immediately when online) and the optimistic
    // hide is rolled back when the delete is rejected.
    final rows = await _index();
    final before =
        await cacheSnapshot(_store, [OfflineCacheKeys.patientsIndex()]);
    rows.removeWhere((row) => row['id'] == id);
    await _writeIndex(rows);

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.patientDelete,
      payload: {'id': id},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }
}
