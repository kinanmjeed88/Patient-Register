// Per-field autocomplete dictionaries (approved scope extension, user
// 2026-12-19): the first time a value is typed into a box it is saved in
// that box's dictionary; later typing suggests stored values (most-used
// first). The "المراجعة بعد" field suggests individual words instead of
// full values.

/// Field scopes of the suggestion dictionary. Each entry box has its own.
abstract final class SuggestionScopes {
  static const String pmh = 'record.pmh';
  static const String ph = 'record.ph';
  static const String chiefComplaint = 'record.chief';
  static const String ecg = 'record.ecg';
  static const String echo = 'record.echo';
  static const String cathReport = 'record.cath';
  static const String labTests = 'record.lab';
  static const String drugName = 'rx.drug';
  static const String reviewWord = 'rx.review_word';
}

abstract interface class SuggestionsRepository {
  /// Stored values of [scope] starting with [prefix] (case-insensitive),
  /// most-used first, capped at [limit].
  Future<List<String>> suggest(String scope, String prefix, {int limit = 8});

  /// Records the values used on save (upsert + count bump). For the review
  /// field the caller splits the text into words first.
  Future<void> record(String scope, List<String> values);
}
