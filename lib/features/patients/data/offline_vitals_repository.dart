import 'package:clinic_app/core/errors.dart' show isLikelyNetworkError;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/offline/uuid_gen.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';

/// Offline-first decorator for [VitalsRepository]: reads fall back to the
/// cache; saves are applied optimistically and queued for sync.
class OfflineVitalsRepository implements VitalsRepository {
  OfflineVitalsRepository(this._remote, this._store, this._engine);

  final VitalsRepository _remote;
  final OfflineStore _store;
  final SyncEngine _engine;

  String _key(String patientId) => OfflineCacheKeys.vitals(patientId);

  @override
  Future<VitalsSnapshot?> fetchForPatient(String patientId) async {
    try {
      final row = await _remote.fetchForPatient(patientId);
      if (row == null) {
        await _store.putJson(_key(patientId), null);
      } else {
        await _store.putJson(_key(patientId), row.toJson());
      }
      _engine.markOnline();
      return row;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      final raw = await _store.getJson(_key(patientId));
      if (raw is Map) {
        return VitalsSnapshot.fromJson(Map<String, dynamic>.from(raw));
      }
      return null;
    }
  }

  @override
  Future<VitalsSnapshot> save(VitalsDraft draft) async {
    final snapshot = draft.toSnapshot();
    final before = await cacheSnapshot(_store, [_key(draft.patientId)]);
    await _store.putJson(_key(draft.patientId), snapshot.toJson());

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.vitalsSave,
      payload: {'draft': draft.toJson()},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
    return snapshot;
  }
}
