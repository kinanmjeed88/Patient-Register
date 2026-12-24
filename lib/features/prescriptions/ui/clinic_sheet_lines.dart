// Pure text builders of the A4 consultation sheet (image design,
// user 2026-12-20). Kept free of pdf/widget imports so the exact printed
// strings are unit-testable. The sheet is always Arabic RTL with the fixed
// labels defined in `core/clinic_info.dart`; body text prints at 12pt.

import 'package:clinic_app/core/arabic_text.dart';
import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

/// Personal strip: four fields in the requested order (name, age, date, phone).
List<String> personalFields({
  required String name,
  required int? age,
  required String date,
  required String phone,
}) =>
    [
      '$sheetNameLabel: $name',
      '$sheetAgeLabel: ${age == null ? '-' : '$age'}',
      '$sheetDateLabel: ${date.trim().isEmpty ? '-' : date.trim()}',
      '$sheetPhoneLabel: $phone',
    ];

/// The PDF table paints cells left-to-right, so reverse the logical Arabic
/// reading order to place the name card at the right edge.
List<String> personalFieldsInLtrTableOrder(List<String> fields) =>
    fields.reversed.toList();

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

/// The five rows of the `Examinations & Investigations` section, in sheet
/// order. A missing value keeps its label.
List<(String, String?)> findingsFields(MedicalRecordSummary? record) => [
      (
        sheetExaminationLabel,
        _capitalizedValue(record?.examination)
      ),
      (sheetEcgLabel, _capitalizedValue(record?.ecg)),
      (sheetEchoLabel, _capitalizedValue(record?.echo)),
      (sheetCathLabel, _capitalizedValue(record?.cathReport)),
      (sheetLabsLabel, _capitalizedValue(record?.labTests)),
    ];

/// Sheet values always start with a capital letter, whatever source
/// (form, legacy data, Echo import) wrote them.
String? _capitalizedValue(String? value) =>
    value == null ? null : capitalizeFirstLetter(value.trim());

/// One treatment row, shown English-first with the note beside it:
/// `Aspirin tab 100 mg — Once daily.` (legacy items merge into the note).
String treatmentRowText(DrugItem item) =>
    treatmentRuns(item).map((run) => run.$1).join();

/// True when [s] contains Arabic script. The pdf engine reverses RTL runs
/// inside mixed-direction text, so every printed run must be single-
/// direction and carry its own text direction.
bool isArabicText(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

/// The treatment line split into single-direction runs, in RTL reading
/// order (name first — em dash — note), so the pdf renders each run with
/// its own direction instead of reversing the Arabic run.
List<(String, bool)> treatmentRuns(DrugItem item) {
  final name = capitalizeFirstLetter(item.name.trim());
  final note = capitalizeFirstLetter(item.displayNote.trim());
  final nameIsArabic = isArabicText(name);
  final noteIsArabic = isArabicText(note);

  // When both languages are present, always print the English part first,
  // independent of which input field it was entered in.
  if (note.isEmpty) return [(name, nameIsArabic)];
  final nameRun = (name, nameIsArabic);
  final noteRun = (note, noteIsArabic);
  final ordered = nameIsArabic && !noteIsArabic
      ? [noteRun, nameRun]
      : [nameRun, noteRun];
  return [ordered.first, (' — ', false), ordered.last];
}

/// `label: value` line of the record rows (empty value keeps the label).
String fieldLineText(String label, String? value) =>
    '$label: ${value == null ? '' : capitalizeFirstLetter(value.trim())}';

/// The review line printed directly below the treatment rows, before the
/// closing footer. The user-entered duration is retained verbatim. An
/// empty value produces no line at all (the review box stays hidden).
String reviewAfterText(String? value) {
  final v = capitalizeFirstLetter((value ?? '').trim());
  return v.isEmpty ? '' : '$sheetReviewAfterLabel: $v';
}

/// Arabic label for the PDF-only review band; keep the app-wide label intact.
const String sheetReviewAfterArabicLabel = 'المراجعة بعد';

/// Keep the Arabic label and entered duration in separate direction runs for
/// reliable centered rendering in the PDF (including English durations).
/// Returns no runs when nothing was entered, so the sheet hides the
/// review box entirely instead of printing its bare label.
List<(String, bool)> reviewAfterRuns(String? value) {
  final v = capitalizeFirstLetter((value ?? '').trim());
  if (v.isEmpty) return const [];
  return [
    ('$sheetReviewAfterArabicLabel: ', true),
    (v, isArabicText(v)),
  ];
}
