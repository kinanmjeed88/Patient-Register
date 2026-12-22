// Per-field autocomplete dictionaries (approved scope extension, user
// 2026-12-19): the first time a value is typed into a box it is saved in
// that box's dictionary; later typing suggests the complete stored values
// (most-used first). Each text field has an independent scope.

/// Field scopes of the suggestion dictionary. Each entry box has its own.
abstract final class SuggestionScopes {
  static const String pmh = 'record.pmh';
  static const String ph = 'record.ph';
  static const String chiefComplaint = 'record.chief';
  static const String examination = 'record.exam';
  static const String ecg = 'record.ecg';
  static const String echo = 'record.echo';
  static const String cathReport = 'record.cath';
  static const String labTests = 'record.lab';
  static const String drugName = 'rx.drug';
  static const String drugNote = 'rx.drug_note';
  static const String reviewAfter = 'rx.review_after';
}

abstract interface class SuggestionsRepository {
  /// Stored values of [scope] starting with [prefix] (case-insensitive),
  /// most-used first, capped at [limit].
  Future<List<String>> suggest(String scope, String prefix, {int limit = 8});

  /// Records complete field values on save (upsert + count bump).
  Future<void> record(String scope, List<String> values);
}
