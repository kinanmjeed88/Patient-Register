// Pure text builders of the A4 consultation sheet (image design,
// user 2026-12-20). Kept free of pdf/widget imports so the exact printed
// strings are unit-testable. The sheet is always Arabic RTL with the fixed
// labels defined in `core/clinic_info.dart`; body text prints at 12pt.

import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';

/// Personal strip: four `label: value` strings for the four RTL boxes,
/// in sheet order (name, age, phone, address). Each value prints on one
/// line — the box scales it down instead of wrapping.
List<String> personalFields({
  required String name,
  required int? age,
  required String phone,
  required String address,
}) =>
    [
      '$sheetNameLabel: $name',
      '$sheetAgeLabel: ${age == null ? '-' : '$age'}',
      '$sheetPhoneLabel: $phone',
      '$sheetAddressLabel: ${address.trim().isEmpty ? '-' : address.trim()}',
    ];

/// Vitals strip: four left-to-right `label: value unit` strings for the
/// four RTL boxes, in sheet order (BP, PR, SpO₂, Temperature).
/// [vitals] must already be passed through [VitalsSnapshot.effectiveAt]
/// (zeros after the 24h window).
List<String> vitalsFields(VitalsSnapshot vitals) =>
    [
      '$sheetBpLabel: ${vitals.bpSys ?? 0}/${vitals.bpDia ?? 0} $sheetBpUnit',
      '$sheetPrLabel: ${vitals.pr ?? 0} $sheetPrUnit',
      '$sheetSpo2Label: ${vitals.spo2 ?? 0}$sheetSpo2Unit',
      '$sheetTempLabel: ${formatTemp(vitals.temperature)}$sheetTempUnit',
    ];

/// `36` for whole numbers, `36.5` otherwise, `0` when missing.
String formatTemp(double? t) {
  if (t == null) return '0';
  return t == t.roundToDouble() ? t.toInt().toString() : '$t';
}

/// One treatment row, centered next to its numbered circle:
/// `Aspirin tab 100 mg — Once daily.` (legacy items merge into the note).
String treatmentRowText(DrugItem item) {
  final note = item.displayNote;
  return '${item.name}${note.isEmpty ? '' : ' — $note'}';
}

/// True when [s] contains Arabic script. The pdf engine reverses RTL runs
/// inside mixed-direction text, so every printed run must be single-
/// direction and carry its own text direction.
bool isArabicText(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

/// The treatment line split into single-direction runs, in RTL reading
/// order (name first — em dash — note), so the pdf renders each run with
/// its own direction instead of reversing the Arabic run.
List<(String, bool)> treatmentRuns(DrugItem item) {
  final note = item.displayNote;
  final runs = <(String, bool)>[
    (item.name, isArabicText(item.name)),
  ];
  if (note.isNotEmpty) {
    runs
      ..add((' — ', false))
      ..add((note, isArabicText(note)));
  }
  return runs;
}

/// `label: value` line of the record rows (empty value keeps the label).
String fieldLineText(String label, String? value) =>
    '$label: ${value == null ? '' : value.trim()}';

/// The centered review pill: `المراجعة بعد أسبوعين` (label alone when the
/// value is empty).
String reviewAfterText(String? value) {
  final v = (value ?? '').trim();
  return v.isEmpty ? sheetReviewAfterLabel : '$sheetReviewAfterLabel $v';
}
