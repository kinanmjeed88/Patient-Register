import 'package:clinic_app/core/errors.dart' show isLikelyNetworkError;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';

/// Offline-first decorator for [PrescriptionsRepository] (read-only feature).
class OfflinePrescriptionsRepository implements PrescriptionsRepository {
  OfflinePrescriptionsRepository(this._remote, this._store, this._engine);

  final PrescriptionsRepository _remote;
  final OfflineStore _store;
  final SyncEngine _engine;

  @override
  Future<List<PrescriptionSummary>> listForPatient(String patientId) async {
    final key = OfflineCacheKeys.rxByPatient(patientId);
    try {
      final rows = await _remote.listForPatient(patientId);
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
            PrescriptionSummary.fromJson(Map<String, dynamic>.from(e as Map)),
        ];
      }
      return const [];
    }
  }
}
