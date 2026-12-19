import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';

/// In-memory [SuggestionsRepository] for widget tests.
class FakeSuggestionsRepository implements SuggestionsRepository {
  final Map<String, Map<String, int>> _scopes = {};

  @override
  Future<List<String>> suggest(String scope, String prefix,
      {int limit = 8}) async {
    final values = _scopes[scope] ?? const {};
    final needle = prefix.toLowerCase();
    final matches = values.entries
        .where((e) => e.key.toLowerCase().startsWith(needle))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in matches.take(limit)) e.key];
  }

  @override
  Future<void> record(String scope, List<String> values) async {
    final bucket = _scopes.putIfAbsent(scope, () => {});
    for (final raw in values) {
      final value = raw.trim();
      if (value.isEmpty) continue;
      bucket[value] = (bucket[value] ?? 0) + 1;
    }
  }
}
