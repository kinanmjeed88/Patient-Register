import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';

/// Supabase implementation of [SuggestionsRepository]: prefix lookup ordered
/// by usage, and a count-bumping upsert on save.
class SupabaseSuggestionsRepository implements SuggestionsRepository {
  SupabaseSuggestionsRepository(this._db);

  final SupabaseClient _db;

  /// Escapes PostgREST `ilike` wildcards in the user-typed prefix.
  static String _escapeLike(String raw) =>
      raw.replaceAll(RegExp(r'([%_\\])'), r'\$1');

  @override
  Future<List<String>> suggest(String scope, String prefix,
      {int limit = 8}) async {
    var builder = _db.from('suggestions').select('value').eq('scope', scope);
    if (prefix.isNotEmpty) {
      builder = builder.ilike('value', '${_escapeLike(prefix)}%');
    }
    final rows = await builder
        .order('use_count', ascending: false)
        .order('last_used_at', ascending: false)
        .limit(limit);
    return [for (final row in rows) row['value'] as String];
  }

  @override
  Future<void> record(String scope, List<String> values) async {
    final now = DateTime.now().toUtc().toIso8601String();
    for (final raw in values) {
      final value = raw.trim();
      if (value.isEmpty) continue;
      final existing = await _db
          .from('suggestions')
          .select('id, use_count')
          .eq('scope', scope)
          .eq('value', value)
          .limit(1);
      if (existing.isEmpty) {
        await _db.from('suggestions').insert({
          'scope': scope,
          'value': value,
          'use_count': 1,
          'last_used_at': now,
        });
      } else {
        await _db
            .from('suggestions')
            .update({
              'use_count': ((existing.first['use_count'] as num?) ?? 0).toInt() + 1,
              'last_used_at': now,
            })
            .eq('id', existing.first['id'] as String);
      }
    }
  }
}
