import 'package:clinic_app/core/errors.dart' show isLikelyNetworkError;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/offline/uuid_gen.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';

/// Offline-first decorator for [PrescriptionsRepository]: reads fall back to
/// the cache; creation is applied optimistically (with a provisional
/// rx_number) and queued — the DB trigger assigns the definitive number.
class OfflinePrescriptionsRepository implements PrescriptionsRepository {
  OfflinePrescriptionsRepository(this._remote, this._store, this._engine);

  final PrescriptionsRepository _remote;
  final OfflineStore _store;
  final SyncEngine _engine;

  Future<List<Map<String, dynamic>>> _rows(String patientId) async {
    final raw = await _store.getJson(OfflineCacheKeys.rxByPatient(patientId));
    if (raw is List) {
      return [for (final e in raw) Map<String, dynamic>.from(e as Map)];
    }
    return [];
  }

  @override
  Future<List<PrescriptionSummary>> listForPatient(String patientId) async {
    try {
      final rows = await _remote.listForPatient(patientId);
      await _store.putJson(
        OfflineCacheKeys.rxByPatient(patientId),
        [for (final r in rows) r.toJson()],
      );
      _engine.markOnline();
      return rows;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      return [
        for (final row in await _rows(patientId))
          PrescriptionSummary.fromJson(row),
      ];
    }
  }

  @override
  Future<PrescriptionSummary> create(PrescriptionDraft draft) async {
    final effective = draft.assignedId == null
        ? draft.copyWith(assignedId: newUuidV4())
        : draft;

    // Optimistic row with the provisional number (max cached + 1), like the
    // DB trigger would assign. The sync re-inserts and the definitive number
    // is corrected on the next online fetch.
    final cached = await _rows(effective.patientId);
    var provisional = 1;
    for (final row in cached) {
      final n = ((row['rx_number'] as num?) ?? 0).toInt();
      if (n >= provisional) provisional = n + 1;
    }
    final optimistic = PrescriptionSummary(
      id: effective.assignedId!,
      rxNumber: provisional,
      items: effective.items,
      visitDate: effective.visitDate,
      medicalRecordId: effective.medicalRecordId,
      notes: effective.notes,
      reviewAfter: effective.reviewAfter,
    );
    final before = await cacheSnapshot(
        _store, [OfflineCacheKeys.rxByPatient(effective.patientId)]);
    cached.add(optimistic.toJson());
    await _store.putJson(OfflineCacheKeys.rxByPatient(effective.patientId), cached);

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.prescriptionCreate,
      payload: {'draft': effective.toJson()},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
    return optimistic;
  }

  @override
  Future<PrescriptionSummary> update(PrescriptionDraft draft) async {
    final before = await cacheSnapshot(
        _store, [OfflineCacheKeys.rxByPatient(draft.patientId)]);
    final rows = await _rows(draft.patientId);
    var rxNumber = 1;
    for (final row in rows) {
      if (row['id'] == draft.id) {
        rxNumber = (row['rx_number'] as num?)?.toInt() ?? 1;
      }
    }
    final updated = PrescriptionSummary(
      id: draft.id!,
      rxNumber: rxNumber,
      items: draft.items,
      visitDate: draft.visitDate,
      medicalRecordId: draft.medicalRecordId,
      notes: draft.notes,
      reviewAfter: draft.reviewAfter,
    );
    rows.removeWhere((row) => row['id'] == draft.id);
    rows.add(updated.toJson());
    await _store.putJson(OfflineCacheKeys.rxByPatient(draft.patientId), rows);

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.prescriptionUpdate,
      payload: {'draft': draft.toJson()},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
    return updated;
  }

  @override
  Future<void> delete(String id, {required String patientId}) async {
    final before =
        await cacheSnapshot(_store, [OfflineCacheKeys.rxByPatient(patientId)]);
    final rows = await _rows(patientId);
    rows.removeWhere((row) => row['id'] == id);
    await _store.putJson(OfflineCacheKeys.rxByPatient(patientId), rows);

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.prescriptionDelete,
      payload: {'id': id, 'patientId': patientId},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }
}
