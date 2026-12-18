/// Phone normalization (spec section 9) applied before saving and searching.
///
/// - Removes spaces, dashes, parentheses and any symbol except digits and a
///   single leading `+`.
/// - Converts Arabic-Indic (٠-٩) and Persian (۰-۹) digits to western (0-9).
/// - `07XXXXXXXXX` (11 digits)  -> `+9647XXXXXXXXX`
/// - `7XXXXXXXXX`  (10 digits)  -> `+9647XXXXXXXXX`
/// - `009647...` and `9647...`  -> `+9647...`
/// - Anything else is kept as cleaned, then validated with
///   `^\+?[0-9]{8,15}$`.
///
/// Returns `null` when the result is not a valid number.
String? normalizePhone(String raw) {
  var s = _toWesternDigits(raw.trim());
  final b = StringBuffer();
  var seenDigit = false;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    final code = c.codeUnitAt(0);
    if (code >= 0x30 && code <= 0x39) {
      b.write(c);
      seenDigit = true;
    } else if (c == '+' && !seenDigit && b.isEmpty) {
      b.write(c);
    }
    // Every other character (spaces, dashes, parentheses, symbols) is dropped.
  }
  s = b.toString();

  if (s.startsWith('00')) {
    s = '+${s.substring(2)}';
  } else if (s.startsWith('964')) {
    s = '+$s';
  } else if (s.startsWith('07') && s.length == 11) {
    s = '+964${s.substring(1)}';
  } else if (s.startsWith('7') && s.length == 10) {
    s = '+964$s';
  }

  return RegExp(r'^\+?[0-9]{8,15}$').hasMatch(s) ? s : null;
}

/// `true` when [raw] normalizes to a valid phone number.
bool isValidPhone(String raw) => normalizePhone(raw) != null;

/// Converts Arabic-Indic and Persian digits to western digits; other
/// characters are kept as-is.
String _toWesternDigits(String input) {
  final b = StringBuffer();
  for (final rune in input.runes) {
    if (rune >= 0x0660 && rune <= 0x0669) {
      // Arabic-Indic ٠-٩
      b.writeCharCode(0x0030 + (rune - 0x0660));
    } else if (rune >= 0x06F0 && rune <= 0x06F9) {
      // Extended Arabic-Indic (Persian) ۰-۹
      b.writeCharCode(0x0030 + (rune - 0x06F0));
    } else {
      b.writeCharCode(rune);
    }
  }
  return b.toString();
}
