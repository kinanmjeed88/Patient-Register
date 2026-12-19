import 'package:clinic_app/core/errors.dart' show isLikelyNetworkError;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/offline/uuid_gen.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

/// Offline-first decorator for [RecordsRepository]: reads fall back to the
/// cache; saves/deletes are applied optimistically and queued for sync.
class OfflineRecordsRepository implements RecordsRepository {
  OfflineRecordsRepository(this._remote, this._store, this._engine);

  final RecordsRepository _remote;
  final OfflineStore _store;
  final SyncEngine _engine;

  Future<List<Map<String, dynamic>>> _rows(String patientId) async {
    final raw = await _store.getJson(OfflineCacheKeys.recordsByPatient(patientId));
    if (raw is List) {
      return [for (final e in raw) Map<String, dynamic>.from(e as Map)];
    }
    return [];
  }

  Future<void> _putRows(String patientId, List<Map<String, dynamic>> rows) =>
      _store.putJson(OfflineCacheKeys.recordsByPatient(patientId), rows);

  /// record id -> patient id, so a delete can patch the right cache list.
  Future<void> _indexRow(String recordId, String patientId) async {
    final raw = await _store.getJson(OfflineCacheKeys.recordsIndex());
    final index = <String, String>{
      if (raw is Map)
        for (final e in raw.entries) e.key as String: e.value as String,
      recordId: patientId,
    };
    await _store.putJson(OfflineCacheKeys.recordsIndex(), index);
  }

  @override
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    try {
      final rows = await _remote.listForPatient(patientId, limit: limit);
      await _putRows(patientId, [for (final r in rows) r.toJson()]);
      for (final r in rows) {
        await _indexRow(r.id, patientId);
      }
      _engine.markOnline();
      return rows;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      return [
        for (final row in await _rows(patientId))
          MedicalRecordSummary.fromJson(row),
      ].take(limit).toList();
    }
  }

  @override
  Future<MedicalRecordSummary> save(MedicalRecordDraft draft) async {
    final isCreate = draft.id == null;
    final effective = isCreate
        ? draft.copyWith(assignedId: draft.assignedId ?? newUuidV4())
        : draft;
    // Validates before queueing (FormatException(errInvalidValue)).
    final row = effective.toRow();

    final id = isCreate ? effective.assignedId! : draft.id!;
    final saved = MedicalRecordSummary.fromJson({
      ...row,
      'id': id,
    });
    final rows = await _rows(effective.patientId);
    final before = await cacheSnapshot(_store, [
      OfflineCacheKeys.recordsByPatient(effective.patientId),
      OfflineCacheKeys.recordsIndex(),
    ]);
    rows.removeWhere((r) => r['id'] == id);
    rows.add(saved.toJson());
    rows.sort((a, b) => (b['visit_date'] as String).compareTo(a['visit_date'] as String));
    await _putRows(effective.patientId, rows);
    await _indexRow(id, effective.patientId);

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.recordSave,
      payload: {'draft': effective.toJson()},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
    return saved;
  }

  @override
  Future<void> delete(String id) async {
    final raw = await _store.getJson(OfflineCacheKeys.recordsIndex());
    String? patientId;
    if (raw is Map) {
      patientId = raw[id] as String?;
    }
    final before = await cacheSnapshot(_store, [
      if (patientId != null) OfflineCacheKeys.recordsByPatient(patientId),
      OfflineCacheKeys.recordsIndex(),
    ]);
    if (patientId != null) {
      final rows = await _rows(patientId);
      rows.removeWhere((r) => r['id'] == id);
      await _putRows(patientId, rows);
    }

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.recordDelete,
      payload: {'id': id},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }
}
