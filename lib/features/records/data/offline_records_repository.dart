import 'package:clinic_app/core/errors.dart' show isLikelyNetworkError;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

/// Offline-first decorator for [RecordsRepository] (read-only feature).
class OfflineRecordsRepository implements RecordsRepository {
  OfflineRecordsRepository(this._remote, this._store, this._engine);

  final RecordsRepository _remote;
  final OfflineStore _store;
  final SyncEngine _engine;

  @override
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  }) async {
    final key = OfflineCacheKeys.recordsByPatient(patientId);
    try {
      final rows = await _remote.listForPatient(patientId, limit: limit);
      await _store.putJson(key, [for (final r in rows) r.toJson()]);
      _engine.markOnline();
      return rows;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      final raw = await _store.getJson(key);
      if (raw is List) {
        return [
          for (final e in raw)
            MedicalRecordSummary.fromJson(Map<String, dynamic>.from(e as Map)),
        ].take(limit).toList();
      }
      return const [];
    }
  }
}
