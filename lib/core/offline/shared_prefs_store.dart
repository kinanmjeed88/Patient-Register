import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:clinic_app/core/offline/offline_store.dart';

/// [OfflineStore] backed by `shared_preferences`.
///
/// Chosen because `supabase_flutter` already ships it (zero new native
/// dependencies), it works on both Android and Windows, and the clinic's data
/// volume is small. Values are JSON-encoded strings; the op queue is keyed by
/// a zero-padded sequence number so lexical order equals FIFO order.
class SharedPrefsOfflineStore implements OfflineStore {
  SharedPrefsOfflineStore(this._prefsFuture);

  /// Singleton access through the platform plugin.
  factory SharedPrefsOfflineStore.defaults() =>
      SharedPrefsOfflineStore(SharedPreferences.getInstance());

  static const String _cachePrefix = 'offline_cache.';
  static const String _opPrefix = 'offline_op.';
  static const String _seqKey = 'offline_op_seq';

  final Future<SharedPreferences> _prefsFuture;

  @override
  Future<void> putJson(String key, Object? value) async {
    final prefs = await _prefsFuture;
    await prefs.setString('$_cachePrefix$key', jsonEncode(value));
  }

  @override
  Future<Object?> getJson(String key) async {
    final prefs = await _prefsFuture;
    final raw = prefs.getString('$_cachePrefix$key');
    return raw == null ? null : jsonDecode(raw);
  }

  @override
  Future<void> enqueue(PendingOp op) async {
    final prefs = await _prefsFuture;
    final seq = (prefs.getInt(_seqKey) ?? 0) + 1;
    await prefs.setInt(_seqKey, seq);
    await prefs.setString(
      '$_opPrefix${seq.toString().padLeft(12, '0')}.${op.id}',
      jsonEncode(op.toJson()),
    );
  }

  @override
  Future<void> removeOp(String opId) async {
    final prefs = await _prefsFuture;
    for (final key in _opKeys(prefs)) {
      if (key.endsWith('.$opId')) {
        await prefs.remove(key);
      }
    }
  }

  @override
  Future<void> updateOp(PendingOp op) async {
    final prefs = await _prefsFuture;
    for (final key in _opKeys(prefs)) {
      if (key.endsWith('.${op.id}')) {
        await prefs.setString(key, jsonEncode(op.toJson()));
      }
    }
  }

  @override
  Future<List<PendingOp>> pendingOps() async {
    final prefs = await _prefsFuture;
    final keys = _opKeys(prefs).toList()..sort();
    return [
      for (final key in keys)
        PendingOp.fromJson(
          jsonDecode(prefs.getString(key)!) as Map<String, dynamic>,
        ),
    ];
  }

  Iterable<String> _opKeys(SharedPreferences prefs) =>
      prefs.getKeys().where((k) => k.startsWith(_opPrefix));
}
