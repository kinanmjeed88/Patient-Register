import 'package:flutter/services.dart';

/// Converts text typed with an Arabic (101) keyboard layout into the
/// English (US) characters on the same physical keys.
///
/// Drug names must stay in English, but on a clinic PC the Windows (or
/// phone) keyboard is often left on Arabic, so pressing the R key types
/// ق and the medicine comes out garbled. Fields that opt in (the
/// prescription drug-name field) run their editing value through
/// [convertArabicKeyboardValue] on every change: Arabic-layout letters,
/// Arabic-Indic digits, and punctuation become the English character on
/// the same key, the لا ligature (the B key) becomes `b`, and Arabic
/// diacritics/tatweel are dropped. Text already in English — including
/// values picked from suggestions and loaded prescriptions — passes
/// through byte-for-byte, so the conversion is a no-op in the normal
/// typing flow.
const Map<String, String> _arabicKeyToEnglish = {
  '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4',
  '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
  '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4',
  '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
  'ذ': '`',
  'ض': 'q', 'ص': 'w', 'ث': 'e', 'ق': 'r', 'ف': 't',
  'غ': 'y', 'ع': 'u', 'ه': 'i', 'خ': 'o', 'ح': 'p',
  'ج': '[', 'د': ']',
  'ش': 'a', 'س': 's', 'ي': 'd', 'ب': 'f', 'ل': 'g',
  'ا': 'h', 'ت': 'j', 'ن': 'k', 'م': 'l', 'ك': ';',
  'ط': "'",
  'ئ': 'z', 'ء': 'x', 'ؤ': 'c', 'ر': 'v', 'ى': 'n',
  'ة': 'm', 'و': ',', 'ز': '.', 'ظ': '/',
  'آ': 'h', 'أ': 'j', 'إ': 'k',
  '،': ',', '؛': ';', '؟': '?',
};

/// Arabic diacritics (harakat/tanwin) and tatweel: typed by Shift+letter
/// on an Arabic keyboard, never part of a drug name; dropped entirely.
bool _isDroppedArabicMark(int codeUnit) =>
    codeUnit == 0x0640 || // tatweel
    (codeUnit >= 0x064B && codeUnit <= 0x065F) ||
    codeUnit == 0x0670;

/// Converts [input] key-by-key and maps [cursor] (a UTF-16 offset into
/// [input]) to the matching offset in the converted text. A cursor
/// inside the two-unit لا ligature maps to just after its `b`.
({String text, int cursor}) convertArabicKeyboardText(
  String input,
  int cursor,
) {
  final clamped = cursor.clamp(0, input.length);
  final segments = <({int start, int end, String out})>[];
  var i = 0;
  while (i < input.length) {
    if (input.startsWith('لا', i)) {
      segments.add((start: i, end: i + 2, out: 'b'));
      i += 2;
      continue;
    }
    final char = input[i];
    final out = _isDroppedArabicMark(char.codeUnitAt(0))
        ? ''
        : (_arabicKeyToEnglish[char] ?? char);
    segments.add((start: i, end: i + 1, out: out));
    i++;
  }

  final text = segments.map((segment) => segment.out).join();
  var cursorOut = text.length;
  var accumulated = 0;
  for (final segment in segments) {
    if (clamped <= segment.start) {
      cursorOut = accumulated;
      break;
    }
    accumulated += segment.out.length;
    if (clamped <= segment.end) {
      // Boundary end or inside the لا ligature: land after the output.
      cursorOut = accumulated;
      break;
    }
  }
  return (text: text, cursor: cursorOut);
}

/// [convertArabicKeyboardText] for a full editing value: converts the
/// text and maps both selection endpoints through the same walk.
TextEditingValue convertArabicKeyboardValue(TextEditingValue value) {
  final selection = value.selection;
  if (!selection.isValid) {
    final converted = convertArabicKeyboardText(value.text, value.text.length);
    return value.copyWith(
      text: converted.text,
      selection: TextSelection.collapsed(offset: converted.cursor),
    );
  }
  final start = convertArabicKeyboardText(value.text, selection.start);
  final end = convertArabicKeyboardText(value.text, selection.end);
  return value.copyWith(
    text: start.text,
    selection: TextSelection(
      baseOffset: start.cursor,
      extentOffset: end.cursor,
    ),
  );
}

/// The reverse direction, for fields that always hold Arabic text (the
/// prescription note) on Windows: converts text typed with an English
/// (US) keyboard layout into the Arabic (101) character on the same
/// physical keys.
///
/// On a clinic PC notes are written in Arabic, but the Windows keyboard
/// is often left on English, so pressing the H key types `h` instead of
/// ا. Fields that opt in run their editing value through
/// [convertEnglishKeyboardValue] on every change: Latin letters become
/// the Arabic letter on the same key (the B key becomes the لا
/// ligature, mirroring the forward map above), upper-case letters map
/// like their lower-case keys (Arabic has no case), and everything else
/// — Arabic text from suggestions, digits, punctuation, spaces — passes
/// through untouched. Only Latin-letter keystrokes convert, so a note
/// that already contains Arabic stays byte-for-byte identical apart from
/// the newly typed letters.
const Map<String, String> _englishKeyToArabic = {
  'q': 'ض', 'w': 'ص', 'e': 'ث', 'r': 'ق', 't': 'ف',
  'y': 'غ', 'u': 'ع', 'i': 'ه', 'o': 'خ', 'p': 'ح',
  'a': 'ش', 's': 'س', 'd': 'ي', 'f': 'ب', 'g': 'ل',
  'h': 'ا', 'j': 'ت', 'k': 'ن', 'l': 'م',
  'z': 'ئ', 'x': 'ء', 'c': 'ؤ', 'v': 'ر', 'n': 'ى', 'm': 'ة',
};

/// [convertArabicKeyboardText] in the other direction: converts
/// [input] key-by-key and maps [cursor] (a UTF-16 offset into [input])
/// to the matching offset in the converted text. A cursor after an
/// English `b` maps to just after the two-unit لا ligature it became.
({String text, int cursor}) convertEnglishKeyboardText(
  String input,
  int cursor,
) {
  final clamped = cursor.clamp(0, input.length);
  final segments = <({int start, int end, String out})>[];
  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    final lower = char.toLowerCase();
    final String out;
    if (lower == 'b') {
      out = 'لا';
    } else {
      out = _englishKeyToArabic[lower] ?? char;
    }
    segments.add((start: i, end: i + 1, out: out));
  }

  final text = segments.map((segment) => segment.out).join();
  var cursorOut = text.length;
  var accumulated = 0;
  for (final segment in segments) {
    if (clamped <= segment.start) {
      cursorOut = accumulated;
      break;
    }
    accumulated += segment.out.length;
    if (clamped <= segment.end) {
      cursorOut = accumulated;
      break;
    }
  }
  return (text: text, cursor: cursorOut);
}

/// [convertEnglishKeyboardText] for a full editing value: converts the
/// text and maps both selection endpoints through the same walk.
TextEditingValue convertEnglishKeyboardValue(TextEditingValue value) {
  final selection = value.selection;
  if (!selection.isValid) {
    final converted =
        convertEnglishKeyboardText(value.text, value.text.length);
    return value.copyWith(
      text: converted.text,
      selection: TextSelection.collapsed(offset: converted.cursor),
    );
  }
  final start = convertEnglishKeyboardText(value.text, selection.start);
  final end = convertEnglishKeyboardText(value.text, selection.end);
  return value.copyWith(
    text: start.text,
    selection: TextSelection(
      baseOffset: start.cursor,
      extentOffset: end.cursor,
    ),
  );
}
