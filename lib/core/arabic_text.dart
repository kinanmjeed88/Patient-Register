/// Uppercases the first character of [value] (Arabic letters and other
/// caseless characters pass through unchanged). Applied to medical-record
/// and prescription field values so the first letter is always capital —
/// while typing, at save time, and on the printed sheet.
String capitalizeFirstLetter(String value) {
  if (value.isEmpty) return value;
  final first = String.fromCharCode(value.runes.first);
  final upper = first.toUpperCase();
  if (upper == first) return value;
  return upper + value.substring(first.length);
}

/// Arabic text normalization for search (spec section 9).
///
/// Mirrors the database generated column `patients.search_name` exactly:
/// alef variants (أ إ آ) -> ا, ى -> ي, ة -> ه, tashkeel (U+064B..U+0652)
/// and tatweel (U+0640) removed, then lowercased.
String normalizeArabic(String input) {
  var s = input.replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '');
  s = s.replaceAll('أ', 'ا').replaceAll('إ', 'ا').replaceAll('آ', 'ا');
  s = s.replaceAll('ى', 'ي');
  s = s.replaceAll('ة', 'ه');
  return s.toLowerCase();
}

/// Cleans a raw search term: keeps only letters, digits and single spaces
/// (drops `%`, `_`, `,`, `(`, `)`, dots etc. that would break the PostgREST
/// filter syntax), collapses whitespace and applies [normalizeArabic].
String cleanSearchTerm(String input) {
  final stripped = input.replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), '');
  final collapsed = stripped.replaceAll(RegExp(r'\s+'), ' ').trim();
  return normalizeArabic(collapsed);
}

/// Result of parsing the patients search box: the normalized name term for
/// `search_name.ilike` and the western-digit term for `phone.ilike`.
class PatientSearchQuery {
  const PatientSearchQuery({required this.nameTerm, required this.phoneTerm});

  final String nameTerm;
  final String phoneTerm;

  /// `true` when the query carries no usable term.
  bool get isEmpty => nameTerm.isEmpty && phoneTerm.isEmpty;

  /// PostgREST `.or()` filter parts, e.g.
  /// `search_name.ilike.%Ahmed%,phone.ilike.%7701234567%`.
  /// Empty parts are omitted; returns `null` when there is nothing to filter.
  String? toOrFilter() {
    final parts = <String>[];
    if (nameTerm.isNotEmpty) parts.add('search_name.ilike.%$nameTerm%');
    if (phoneTerm.isNotEmpty) parts.add('phone.ilike.%$phoneTerm%');
    if (parts.isEmpty) return null;
    return parts.join(',');
  }
}

/// Parses the raw search box content (spec section 9): if it contains any
/// digit it is a phone search (leading `0` or `964` stripped), otherwise a
/// name search (normalized like `search_name`).
PatientSearchQuery parsePatientSearch(String raw) {
  final digits = _extractDigits(raw);
  final nameTerm = cleanSearchTerm(raw);

  var phoneTerm = '';
  if (digits.isNotEmpty) {
    phoneTerm = digits.replaceFirst(RegExp(r'^0+'), '');
    if (phoneTerm.startsWith('964')) {
      phoneTerm = phoneTerm.substring(3);
    }
  }

  return PatientSearchQuery(nameTerm: nameTerm, phoneTerm: phoneTerm);
}

/// Extracts western digits only (Arabic-Indic/Persian converted).
String _extractDigits(String input) {
  final b = StringBuffer();
  for (final rune in input.runes) {
    if (rune >= 0x0030 && rune <= 0x0039) {
      b.writeCharCode(rune);
    } else if (rune >= 0x0660 && rune <= 0x0669) {
      b.writeCharCode(0x0030 + (rune - 0x0660));
    } else if (rune >= 0x06F0 && rune <= 0x06F9) {
      b.writeCharCode(0x0030 + (rune - 0x06F0));
    }
  }
  return b.toString();
}
