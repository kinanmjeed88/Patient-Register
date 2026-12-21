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
/// gradient letterhead → personal boxes → vitals boxes → English, left-aligned
/// section headings → numbered, English-first treatment rows → a prominent
/// review-after line → the Kufi closing band. All content is laid out in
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

  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(10),
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (context) => pw.Stack(
        children: [
          // Reserve a dedicated band for both the review line and footer.
          // Scaling the content column down when necessary prevents its final
          // rows from being clipped by the fixed bottom decorations.
          pw.Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: 85,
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
                      _letterhead(bold, latinBold, palette),
                      pw.SizedBox(height: 5),

                      // ── Personal + vitals: four-cell tables ────────────
                      // Table cells flow left-to-right; reverse the data list
                      // so the Arabic name card starts at the right edge.
                      _fourBoxTable(
                        personalFieldsInLtrTableOrder(personal),
                        bold,
                        ltr: false,
                        palette: palette,
                      ),
                      pw.SizedBox(height: 3),
                      _fourBoxTable(
                        [vitals4[0], vitals4[1], vitals4[2], vitals4[3]],
                        bold,
                        ltr: true,
                        palette: palette,
                      ),
                      pw.SizedBox(height: 5),

                      // ── التاريخ المرضي ────────────────────────────────
                      _sectionPill(sheetHistoryTitle, bold, palette),
                      _recordRow(sheetChiefComplaintLabel, record?.complaint, bold, palette),
                      _recordRow(sheetPmhLabel, record?.pmh, bold, palette),
                      _recordRow(sheetPshLabel, record?.ph, bold, palette),
                      pw.SizedBox(height: 5),

                      // ── Examinations & Investigations ──────────────────
                      _sectionPill(sheetFindingsTitle, bold, palette),
                      _recordRow(sheetEcgLabel, record?.ecg, bold, palette),
                      _recordRow(sheetEchoLabel, record?.echo, bold, palette),
                      _recordRow(sheetCathLabel, record?.cathReport, bold, palette),
                      _recordRow(sheetLabsLabel, record?.labTests, bold, palette),
                      pw.SizedBox(height: 5),

                      // ── العلاجات ──────────────────────────────────────
                      _sectionPill(sheetTreatmentLabel, bold, palette),
                      for (var i = 0; i < prescription.items.length; i++)
                        _treatmentRow(
                            i + 1, treatmentRuns(prescription.items[i]), bold, palette),
                      pw.SizedBox(height: 5),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Keep the review line in its own reserved band so treatment
          // growth can never push it behind the footer or off the page.
          pw.Positioned(
            left: 0,
            right: 0,
            bottom: 47,
            child: pw.Align(
              alignment: pw.Alignment.center,
              child: _reviewAfterPill(
                reviewAfterRuns(prescription.reviewAfter),
                bold,
                palette,
              ),
            ),
          ),

          // ── Closing band, pinned to the page bottom ───────────────
          pw.Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: _footer(kufi, palette),
            ),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

// ── Letterhead ──────────────────────────────────────────────────────────

pw.Widget _letterhead(pw.Font bold, pw.Font latinBold, _SheetPalette palette) =>
    pw.Container(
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
      child: pw.Column(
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
    );

// ── Grids and rows (tables keep every row inside the page width) ───────

/// Four equal-width, equal-height cells for either personal info or vitals.
pw.Widget _fourBoxTable(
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
                decoration: pw.BoxDecoration(
                  color: palette.boxFill,
                  borderRadius: pw.BorderRadius.circular(7),
                  border: pw.Border.all(color: palette.boxBorder, width: 0.7),
                ),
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
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: pw.BoxDecoration(
          color: palette.boxFill,
          borderRadius: pw.BorderRadius.circular(7),
          border: pw.Border.all(color: palette.boxBorder, width: 0.7),
        ),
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

/// Review line in a fixed band above the footer.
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

/// Treatment row: numbered circle at the left and left-aligned, English-first
/// 12pt text. Each direction-specific run stays separate because the PDF
/// engine reverses RTL runs inside mixed-direction text.
pw.Widget _treatmentRow(int n, List<(String, bool)> runs, pw.Font bold, _SheetPalette palette) =>
    pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: pw.BoxDecoration(
          color: palette.boxFill,
          borderRadius: pw.BorderRadius.circular(7),
          border: pw.Border.all(color: palette.boxBorder, width: 0.7),
        ),
        child: pw.Directionality(
          textDirection: pw.TextDirection.ltr,
          child: pw.Table(
            defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
            columnWidths: const {
              0: pw.FixedColumnWidth(22),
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
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Expanded(
                  flex: 4,
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.start,
                    children: [
                      pw.CustomPaint(
                        size: const PdfPoint(12, 14),
                        painter: (canvas, size) => _phonePainter(canvas, size, palette),
                      ),
                      pw.SizedBox(width: 3),
                      pw.Directionality(
                        textDirection: pw.TextDirection.ltr,
                        child: pw.Text(
                          sheetClinicPhone,
                          style: pw.TextStyle(
                            font: pw.Font.helveticaBold(),
                            fontSize: 8,
                            color: palette.footerForeground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                pw.Expanded(
                  flex: 7,
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.end,
                    children: [
                      pw.Expanded(
                        child: pw.Directionality(
                          textDirection: pw.TextDirection.rtl,
                          child: pw.Column(
                            // In RTL `start` is the right edge; `end` would
                            // push both lines left, to the middle of the page.
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            mainAxisSize: pw.MainAxisSize.min,
                            children: [
                              pw.Text(
                                sheetClinicAddressLine1,
                                textAlign: pw.TextAlign.right,
                                maxLines: 1,
                                style: pw.TextStyle(
                                  font: kufi,
                                  fontSize: 7,
                                  color: palette.footerForeground,
                                ),
                              ),
                              pw.SizedBox(height: 1),
                              pw.Text(
                                sheetClinicAddressLine2,
                                textAlign: pw.TextAlign.right,
                                maxLines: 1,
                                style: pw.TextStyle(
                                  font: kufi,
                                  fontSize: 7,
                                  color: palette.footerForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      pw.SizedBox(width: 3),
                      pw.CustomPaint(
                        size: const PdfPoint(12, 14),
                        painter: (canvas, size) => _locationPainter(canvas, size, palette),
                      ),
                    ],
                  ),
                ),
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

void _phonePainter(PdfGraphics canvas, PdfPoint size, _SheetPalette palette) {
  final w = size.x;
  final h = size.y;
  canvas
    ..setStrokeColor(palette.footerForeground)
    ..setLineWidth(1.8)
    ..moveTo(w * .2, h * .12)
    ..lineTo(w * .38, h * .03)
    ..lineTo(w * .52, h * .28)
    ..lineTo(w * .42, h * .42)
    ..moveTo(w * .42, h * .42)
    ..lineTo(w * .58, h * .62)
    ..lineTo(w * .72, h * .52)
    ..lineTo(w * .97, h * .66)
    ..lineTo(w * .88, h * .84)
    ..strokePath();
}

void _locationPainter(PdfGraphics canvas, PdfPoint size, _SheetPalette palette) {
  final w = size.x;
  final h = size.y;
  canvas
    ..setStrokeColor(palette.footerForeground)
    ..setLineWidth(1.2)
    ..moveTo(w * .5, h * .98)
    ..lineTo(w * .18, h * .48)
    ..lineTo(w * .12, h * .3)
    ..lineTo(w * .2, h * .12)
    ..lineTo(w * .5, h * .02)
    ..lineTo(w * .8, h * .12)
    ..lineTo(w * .88, h * .3)
    ..lineTo(w * .82, h * .48)
    ..closePath()
    ..strokePath()
    ..setFillColor(palette.footerForeground)
    ..drawEllipse(w * .38, h * .58, w * .24, h * .24)
    ..fillPath();
}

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
