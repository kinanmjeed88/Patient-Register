import 'package:clinic_app/core/errors.dart' show isLikelyNetworkError;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/offline/uuid_gen.dart';
import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';

/// Offline-first decorator for [SuggestionsRepository]: suggestions come
/// from the cached dictionary when the network is down; new uses are applied
/// optimistically and queued for sync.
class OfflineSuggestionsRepository implements SuggestionsRepository {
  OfflineSuggestionsRepository(this._remote, this._store, this._engine);

  final SuggestionsRepository _remote;
  final OfflineStore _store;
  final SyncEngine _engine;

  String _key(String scope) => OfflineCacheKeys.sugs(scope);

  Future<Map<String, int>> _bucket(String scope) async {
    final raw = await _store.getJson(_key(scope));
    if (raw is Map) {
      return {
        for (final e in raw.entries) e.key as String: (e.value as num).toInt(),
      };
    }
    return {};
  }

  @override
  Future<List<String>> suggest(String scope, String prefix,
      {int limit = 8}) async {
    try {
      final values = await _remote.suggest(scope, prefix, limit: limit);
      final bucket = await _bucket(scope);
      for (final value in values) {
        bucket.putIfAbsent(value, () => 1);
      }
      await _store.putJson(_key(scope), bucket);
      _engine.markOnline();
      return values;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      final needle = prefix.toLowerCase();
      final matches = (await _bucket(scope)).entries
          .where((e) => e.key.toLowerCase().startsWith(needle))
          .toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return [for (final e in matches.take(limit)) e.key];
    }
  }

  @override
  Future<void> record(String scope, List<String> values) async {
    final bucket = await _bucket(scope);
    final cleaned = [
      for (final raw in values)
        if (raw.trim().isNotEmpty) raw.trim(),
    ];
    final before = await cacheSnapshot(_store, [_key(scope)]);
    for (final value in cleaned) {
      bucket[value] = (bucket[value] ?? 0) + 1;
    }
    await _store.putJson(_key(scope), bucket);

    if (cleaned.isEmpty) return;
    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.suggestionRecord,
      payload: {'scope': scope, 'values': cleaned},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }
}
