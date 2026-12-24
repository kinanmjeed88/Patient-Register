import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/ui/clinic_sheet_lines.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

// ── Sheet typography (user 2026-12-20: body 12, bigger bold headings) ─────
const double _body = 12;
const double _stripBody = 10.5;
const double _doctorSize = 26;
const double _clinicSize = 16;
const double _sectionSize = 13;
const double _reviewSize = 14;

// Tight enough for eight record rows and five treatments to fill the page
// without scaling the content down.
const _rowPadding = pw.EdgeInsets.symmetric(horizontal: 6, vertical: 1.5);

// Extra left inset for the Medical History / Examinations / Treatments
// sections (headings, rows and the treatments box together), so they
// sit clear of the sheet's left edge instead of flush against it.
const double _sectionLeftInset = 20;

// ── Palette (image design 2026-12-20) ────────────────────────────────────
class _SheetPalette {
  const _SheetPalette(this.colorVersion);
  final bool colorVersion;
  PdfColor get dark => colorVersion ? PdfColor.fromHex('#0D47A1') : PdfColors.black;
  PdfColor get mid => colorVersion ? PdfColor.fromHex('#1565C0') : PdfColors.black;
  PdfColor get accent => colorVersion ? PdfColor.fromHex('#42A5F5') : PdfColors.grey600;
  PdfColor get boxFill => colorVersion ? PdfColor.fromHex('#F3F9FE') : PdfColors.white;
  PdfColor get boxBorder => colorVersion ? PdfColor.fromHex('#B9D4EA') : PdfColors.grey600;
  PdfColor get softFill => colorVersion ? PdfColor.fromHex('#E3F0FB') : PdfColors.white;
  PdfColor get foregroundOnDark => PdfColors.white;
  PdfColor get footerBackground => colorVersion ? PdfColor.fromHex('#0D47A1') : PdfColors.white;
  PdfColor get footerForeground => colorVersion ? PdfColors.white : PdfColors.black;
}


/// Builds the one-page A4 consultation sheet (2026-12-20 design image):
/// gradient letterhead → personal info → vitals → English, left-aligned
/// section headings → one box of numbered, English-first treatment rows → a
/// prominent review-after line → the Kufi closing band. All content is laid out in
/// [pw.Table] grids (guaranteed page width) with tight vertical rhythm so
/// every section stays on the page; the closing band is pinned to the
/// bottom edge. Body text prints at 12pt with bigger bold headings.
Future<Uint8List> buildClinicSheetPdf({
  required PatientDetails patient,
  required PrescriptionSummary prescription,
  MedicalRecordSummary? record,
  VitalsSnapshot? vitals,
  DateTime? now,
  bool colorVersion = false,

  /// Optional user image (PNG/JPEG bytes from Settings) drawn on the
  /// letterhead; null leaves the sheet unchanged. [sheetImageScale] is
  /// relative to the default 84x72pt box and [sheetImagePosX] /
  /// [sheetImagePosY] are position fractions (0 = left/top, 1 = right/bottom),
  /// all chosen in Settings.
  Uint8List? sheetImage,
  double sheetImageScale = 1.0,
  double sheetImagePosX = 0.0,
  double sheetImagePosY = 0.0,
}) async {
  final regular = pw.Font.ttf(
    await rootBundle.load('assets/google_fonts/Cairo-Regular.ttf'),
  );
  final bold = pw.Font.ttf(
    await rootBundle.load('assets/google_fonts/Cairo-Bold.ttf'),
  );
  final kufi = pw.Font.ttf(
    await rootBundle.load('assets/google_fonts/NotoKufiArabic-Medium.ttf'),
  );
  final latinBold = pw.Font.helveticaBold();
  final palette = _SheetPalette(colorVersion);

  final at = now ?? DateTime.now().toUtc();
  final effective = (vitals ??
          VitalsSnapshot(
            patientId: patient.id,
            measuredAt: at.subtract(VitalsSnapshot.freshness * 2),
          ))
      .effectiveAt(at);

  final personal = personalFields(
    name: patient.fullName,
    age: yearsBetween(patient.dateOfBirth, today: at),
    date: '${at.day}/${at.month}/${at.year}',
    phone: patient.phone,
  );
  final vitals4 = vitalsFields(effective);
  final reviewRuns = reviewAfterRuns(prescription.reviewAfter);

  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(10),
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // The content takes whatever height the review box and the closing
          // band leave, scaling down when necessary, so no part of the page
          // can cover or clip another.
          pw.Expanded(
            child: pw.FittedBox(
              fit: pw.BoxFit.scaleDown,
              alignment: pw.Alignment.topCenter,
              child: pw.SizedBox(
                width: PdfPageFormat.a4.width - 20,
                child: pw.Directionality(
                  textDirection: pw.TextDirection.rtl,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      _letterhead(bold, latinBold, palette, sheetImage,
                          sheetImageScale, sheetImagePosX, sheetImagePosY),
                      pw.SizedBox(height: 5),

                      // ── Personal + vitals: four cells each ─────────────
                      // Table cells flow left-to-right; reverse the data list
                      // so the Arabic name starts at the right edge.
                      _fourCellRow(
                        personalFieldsInLtrTableOrder(personal),
                        bold,
                        ltr: false,
                        palette: palette,
                      ),
                      pw.SizedBox(height: 3),
                      _fourCellRow(
                        [vitals4[0], vitals4[1], vitals4[2], vitals4[3]],
                        bold,
                        ltr: true,
                        palette: palette,
                      ),
                      pw.SizedBox(height: 5),

                      // ── التاريخ المرضي + الفحوصات + العلاجات ─────────
                      // One inset block: the three section pills, their
                      // record rows (Labs included) and the treatments
                      // box all move together, clear of the left edge.
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(left: _sectionLeftInset),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                          children: [
                            _sectionPill(sheetHistoryTitle, bold, palette),
                            _recordRow(sheetChiefComplaintLabel, record?.complaint, bold, palette),
                            _recordRow(sheetPmhLabel, record?.pmh, bold, palette),
                            _recordRow(sheetPshLabel, record?.ph, bold, palette),
                            pw.SizedBox(height: 5),

                            // ── Examinations & Investigations ──────────
                            _sectionPill(sheetFindingsTitle, bold, palette),
                            for (final (label, value) in findingsFields(record))
                              _recordRow(label, value, bold, palette),
                            pw.SizedBox(height: 5),

                            // ── العلاجات ───────────────────────────────
                            _sectionPill(sheetTreatmentLabel, bold, palette),
                            if (prescription.items.isNotEmpty)
                              _treatmentsBox(prescription.items, bold, palette),
                            pw.SizedBox(height: 5),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // The review box prints only when a review was actually
          // entered; an empty field leaves no trace on the sheet.
          if (reviewRuns.isNotEmpty) ...[
            pw.Center(child: _reviewAfterPill(reviewRuns, bold, palette)),
            pw.SizedBox(height: 5),
          ],

          // ── Closing band, pinned to the page bottom ───────────────
          pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: _footer(kufi, palette),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

// ── Letterhead ──────────────────────────────────────────────────────────

/// Letterhead: centered clinic/doctor lines. When [sheetImage] is given it
/// is drawn over the letterhead in an 84x72pt box scaled by [sheetImageScale]
/// and positioned by the [sheetImagePosX]/[sheetImagePosY] fractions
/// (defaults: top-left at 100%, exactly as before). The column underneath is
/// untouched, so no text moves; only the user's chosen overlay can cover it.
pw.Widget _letterhead(
  pw.Font bold,
  pw.Font latinBold,
  _SheetPalette palette,
  Uint8List? sheetImage,
  double sheetImageScale,
  double sheetImagePosX,
  double sheetImagePosY,
) {
  final scale = !sheetImageScale.isFinite
      ? 1.0
      : sheetImageScale.clamp(0.25, 3.0).toDouble();
  final posX = !sheetImagePosX.isFinite
      ? 0.0
      : sheetImagePosX.clamp(0.0, 1.0).toDouble();
  final posY = !sheetImagePosY.isFinite
      ? 0.0
      : sheetImagePosY.clamp(0.0, 1.0).toDouble();
  return pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 10),
      decoration: pw.BoxDecoration(
        gradient: pw.LinearGradient(
          colors: [palette.softFill, PdfColor.fromHex('#FFFFFF')],
          begin: pw.Alignment.topCenter,
          end: pw.Alignment.bottomCenter,
        ),
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: palette.accent, width: 0.8),
      ),
      child: pw.Stack(
        alignment: pw.Alignment.topCenter,
        children: [
          pw.Column(
        children: [
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 2,
            ),
            decoration: pw.BoxDecoration(
              color: palette.mid,
              borderRadius: pw.BorderRadius.circular(10),
            ),
            child: pw.Text(
              sheetClinicLine,
              style: pw.TextStyle(
                font: bold,
                fontSize: _clinicSize,
                color: palette.foregroundOnDark,
              ),
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            sheetDoctorName,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              font: bold,
              fontSize: _doctorSize,
              color: palette.dark,
            ),
          ),
          for (final line in sheetSpecialtyLines)
            pw.Text(
              line,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                font: bold,
                fontSize: _body,
                color: palette.dark,
              ),
            ),
          pw.SizedBox(height: 2),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.CustomPaint(
                size: const PdfPoint(50, 14),
                painter: (canvas, size) => _ecgPainter(canvas, size, palette),
              ),
              pw.SizedBox(width: 6),
              // Latin credentials on a guaranteed Latin font (no tofu).
              pw.Directionality(
                textDirection: pw.TextDirection.ltr,
                child: pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  decoration: pw.BoxDecoration(
                    color: palette.dark,
                    borderRadius: pw.BorderRadius.circular(8),
                  ),
                  child: pw.Text(
                    sheetCredentials,
                    style: pw.TextStyle(
                      font: latinBold,
                      fontSize: _body,
                      color: palette.foregroundOnDark,
                    ),
                  ),
                ),
              ),
              pw.SizedBox(width: 6),
              pw.CustomPaint(
                size: const PdfPoint(50, 14),
                painter: (canvas, size) => _ecgPainter(canvas, size, palette),
              ),
            ],
          ),
        ],
          ),
          if (sheetImage != null)
            pw.Positioned.fill(
              left: 2,
              top: 2,
              right: 2,
              bottom: 2,
              child: pw.Align(
                alignment: pw.Alignment(posX * 2 - 1, 1 - posY * 2),
                child: pw.SizedBox(
                  width: 84 * scale,
                  height: 72 * scale,
                  child: pw.Image(
                    pw.MemoryImage(sheetImage),
                    fit: pw.BoxFit.contain,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
}

// ── Grids and rows (tables keep every row inside the page width) ───────

/// Four equal-width, equal-height cells for either personal info or vitals.
pw.Widget _fourCellRow(
  List<String> texts,
  pw.Font bold, {
  required bool ltr,
  required _SheetPalette palette,
}) =>
    pw.Directionality(
      textDirection: pw.TextDirection.ltr,
      child: pw.Row(
        children: [
          for (var i = 0; i < texts.length; i++) ...[
            pw.Expanded(
              child: pw.Container(
                height: 34,
                padding: const pw.EdgeInsets.symmetric(horizontal: 4),
                child: pw.Center(
                  child: pw.Directionality(
                    textDirection:
                        ltr ? pw.TextDirection.ltr : pw.TextDirection.rtl,
                    child: pw.FittedBox(
                      fit: pw.BoxFit.scaleDown,
                      child: pw.Text(
                        texts[i],
                        maxLines: 1,
                        style: pw.TextStyle(font: bold, fontSize: _stripBody),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (i < texts.length - 1) pw.SizedBox(width: 4),
          ],
        ],
      ),
    );

/// Section pill: dark blue rounded English label anchored to the left edge.
pw.Widget _sectionPill(String title, pw.Font bold, _SheetPalette palette) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 2, bottom: 1),
      child: pw.Align(
        alignment: pw.Alignment.centerLeft,
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 2),
          decoration: pw.BoxDecoration(
            gradient: pw.LinearGradient(
              colors: [palette.mid, palette.accent],
              begin: pw.Alignment.centerRight,
              end: pw.Alignment.centerLeft,
            ),
            borderRadius: pw.BorderRadius.circular(12),
          ),
          child: pw.Directionality(
            textDirection: pw.TextDirection.ltr,
            child: pw.Text(
              title,
              textAlign: pw.TextAlign.left,
              style: pw.TextStyle(
                font: bold,
                fontSize: _sectionSize,
                color: palette.foregroundOnDark,
              ),
            ),
          ),
        ),
      ),
    );

/// Record row: fixed label cell (bold blue, LTR) + flexible value cell.
pw.Widget _recordRow(String label, String? value, pw.Font bold, _SheetPalette palette) =>
    pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Container(
        padding: _rowPadding,
        child: pw.Directionality(
          textDirection: pw.TextDirection.ltr,
          child: pw.Table(
            defaultVerticalAlignment: pw.TableCellVerticalAlignment.top,
            columnWidths: const {
              0: pw.FixedColumnWidth(88),
              1: pw.FlexColumnWidth(1),
            },
            children: [
              pw.TableRow(
                children: [
                  pw.Text(
                    '$label:',
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: _body,
                      color: palette.dark,
                    ),
                  ),
                  pw.Directionality(
                    textDirection: isArabicText(value ?? '')
                        ? pw.TextDirection.rtl
                        : pw.TextDirection.ltr,
                    child: pw.Text(
                      value == null ? '' : value.trim(),
                      style: pw.TextStyle(font: bold, fontSize: _body),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

/// Review line in its own box above the footer.
pw.Widget _reviewAfterPill(List<(String, bool)> runs, pw.Font bold, _SheetPalette palette) =>
    pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      decoration: pw.BoxDecoration(
        color: palette.softFill,
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: palette.accent, width: 0.8),
      ),
      child: pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Row(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            for (final (text, arabic) in runs)
              pw.Directionality(
                textDirection:
                    arabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
                child: pw.Text(
                  text,
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: _reviewSize,
                    color: palette.dark,
                  ),
                ),
              ),
          ],
        ),
      ),
    );

/// One box around all the treatments.
pw.Widget _treatmentsBox(List<DrugItem> items, pw.Font bold, _SheetPalette palette) =>
    pw.Container(
      margin: const pw.EdgeInsets.symmetric(vertical: 1),
      decoration: pw.BoxDecoration(
        color: palette.boxFill,
        borderRadius: pw.BorderRadius.circular(7),
        border: pw.Border.all(color: palette.boxBorder, width: 0.7),
      ),
      child: pw.Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) pw.SizedBox(height: 2),
            _treatmentRow(i + 1, treatmentRuns(items[i]), bold, palette),
          ],
        ],
      ),
    );

/// Treatment row: numbered circle at the left and left-aligned, English-first
/// 12pt text. Each direction-specific run stays separate because the PDF
/// engine reverses RTL runs inside mixed-direction text.
pw.Widget _treatmentRow(int n, List<(String, bool)> runs, pw.Font bold, _SheetPalette palette) =>
    pw.Padding(
      padding: _rowPadding,
      child: pw.Directionality(
        textDirection: pw.TextDirection.ltr,
        child: pw.Table(
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          // The 20pt circle sits in a 30pt column, leaving a small clear
          // gap between the number and the treatment text.
          columnWidths: const {
            0: pw.FixedColumnWidth(30),
            1: pw.FlexColumnWidth(1),
          },
          children: [
            pw.TableRow(
              children: [
                pw.Container(
                  width: 20,
                  height: 20,
                  decoration: pw.BoxDecoration(
                    shape: pw.BoxShape.circle,
                    color: palette.mid,
                  ),
                  child: pw.Center(
                    child: pw.Directionality(
                      textDirection: pw.TextDirection.ltr,
                      child: pw.Text(
                        '$n',
                        style: pw.TextStyle(
                          font: bold,
                          fontSize: _body,
                          color: palette.foregroundOnDark,
                        ),
                      ),
                    ),
                  ),
                ),
                pw.Directionality(
                  textDirection: pw.TextDirection.ltr,
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.start,
                    children: [
                      for (final (text, arabic) in runs)
                        pw.Directionality(
                          textDirection: arabic
                              ? pw.TextDirection.rtl
                              : pw.TextDirection.ltr,
                          child: pw.Text(
                            text,
                            style: pw.TextStyle(font: bold, fontSize: _body),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

// ── Closing band ───────────────────────────────────────────────────────

pw.Widget _footer(pw.Font kufi, _SheetPalette palette) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      decoration: pw.BoxDecoration(
        color: palette.footerBackground,
        border: pw.Border.all(color: palette.boxBorder, width: 0.6),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          pw.Directionality(
            textDirection: pw.TextDirection.ltr,
            child: pw.Row(
              children: [
                _footerIcon(_phoneIcon, palette),
                pw.SizedBox(width: 3),
                pw.Text(
                  sheetClinicPhone,
                  style: pw.TextStyle(
                    font: pw.Font.helveticaBold(),
                    fontSize: _body,
                    color: palette.footerForeground,
                  ),
                ),
                pw.Spacer(),
                pw.Text(
                  sheetClinicAddress,
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(
                    font: kufi,
                    fontSize: _body,
                    color: palette.footerForeground,
                  ),
                ),
                pw.SizedBox(width: 3),
                _footerIcon(_locationIcon, palette),
              ],
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Center(
            child: pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Text(
                sheetFooter,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  font: kufi,
                  fontSize: 8,
                  color: palette.footerForeground,
                ),
              ),
            ),
          ),
        ],
      ),
    );

// ── Footer icons ────────────────────────────────────────────────────────

// Material Design "phone" and "place" glyphs, cropped to their outlines.
const String _phoneIcon =
    '<svg viewBox="3 3 18 18"><path d="M6.62 10.79c1.44 2.83 3.76 5.14 6.59 '
    '6.59l2.2-2.2c.27-.27.67-.36 1.02-.24 1.12.37 2.33.57 3.57.57.55 0 1 .45 '
    '1 1V20c0 .55-.45 1-1 1-9.39 0-17-7.61-17-17 0-.55.45-1 1-1h3.5c.55 0 1 '
    '.45 1 1 0 1.25.2 2.45.57 3.57.11.35.03.74-.25 1.02l-2.2 2.2z"/></svg>';
const String _locationIcon =
    '<svg viewBox="5 2 14 20"><path d="M12 2C8.13 2 5 5.13 5 9c0 5.25 7 13 7 '
    '13s7-7.75 7-13c0-3.87-3.13-7-7-7zm0 9.5a2.5 2.5 0 0 1 0-5 2.5 2.5 0 0 1 '
    '0 5z"/></svg>';

pw.Widget _footerIcon(String svg, _SheetPalette palette) => pw.SvgImage(
      svg: svg,
      width: 12,
      height: 14,
      colorFilter: palette.footerForeground,
    );

// ── Decorative ECG polyline (orientation-safe) ─────────────────────────

void _ecgPainter(PdfGraphics canvas, PdfPoint size, _SheetPalette palette) {
  final w = size.x;
  final h = size.y;
  canvas
    ..setStrokeColor(palette.accent)
    ..setLineWidth(1.0)
    ..moveTo(0, h * 0.55)
    ..lineTo(w * 0.18, h * 0.55)
    ..lineTo(w * 0.28, h * 0.15)
    ..lineTo(w * 0.38, h * 0.9)
    ..lineTo(w * 0.48, h * 0.55)
    ..lineTo(w * 0.62, h * 0.55)
    ..lineTo(w * 0.72, h * 0.25)
    ..lineTo(w * 0.82, h * 0.55)
    ..lineTo(w, h * 0.55)
    ..strokePath();
}
