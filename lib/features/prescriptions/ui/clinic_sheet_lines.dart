// Pure text builders of the A4 consultation sheet (user 2026-12-19).
// Kept free of pdf/widget imports so the exact printed lines are unit-
// testable. The sheet is always Arabic RTL with the fixed labels defined in
// `core/clinic_info.dart`.

import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';

/// The two-space separator of the one-line strips.
const String sheetSep = '   ';

/// Personal strip: exactly one line with the four user-defined fields.
String personalLineText({
  required String name,
  required int? age,
  required String phone,
  required String address,
}) =>
    '$sheetNameLabel: $name'
    '$sheetSep$sheetAgeLabel: ${age == null ? '-' : '$age'}'
    '$sheetSep$sheetPhoneLabel: $phone'
    '$sheetSep$sheetAddressLabel: ${address.trim().isEmpty ? '-' : address.trim()}';

/// Vitals strip: exactly one line, left to right, fixed labels/units.
/// [vitals] must already be passed through [VitalsSnapshot.effectiveAt]
/// (zeros after the 24h window).
String vitalsLineText(VitalsSnapshot vitals) =>
    '$sheetBpLabel: ${vitals.bpSys ?? 0}/${vitals.bpDia ?? 0} $sheetBpUnit'
    '$sheetSep$sheetPrLabel: ${vitals.pr ?? 0} $sheetPrUnit'
    '$sheetSep$sheetSpo2Label: ${vitals.spo2 ?? 0}$sheetSpo2Unit'
    '$sheetSep$sheetTempLabel: ${formatTemp(vitals.temperature)}$sheetTempUnit';

/// `36` for whole numbers, `36.5` otherwise, `0` when missing.
String formatTemp(double? t) {
  if (t == null) return '0';
  return t == t.roundToDouble() ? t.toInt().toString() : '$t';
}

/// One treatment line: `1- Aspirin tab 100m 1x1  بعد الطعام لمدة شهر`.
String treatmentLineText(int index, DrugItem item) {
  final note = item.displayNote;
  return '$index- ${item.name}${note.isEmpty ? '' : '$sheetSep$note'}';
}

/// `label: value` line of the record section (empty value keeps the label).
String fieldLineText(String label, String? value) =>
    '$label: ${value == null ? '' : value.trim()}';
