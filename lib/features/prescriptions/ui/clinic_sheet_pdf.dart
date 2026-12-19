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
const double _doctorSize = 21;
const double _clinicSize = 13;
const double _sectionSize = 14;
const double _reviewSize = 15;
const double _footerSize = 14;

// ── Palette (image design 2026-12-20) ────────────────────────────────────
final PdfColor _deepBlue = PdfColor.fromHex('#0D47A1');
final PdfColor _midBlue = PdfColor.fromHex('#1565C0');
final PdfColor _accent = PdfColor.fromHex('#42A5F5');
final PdfColor _boxFill = PdfColor.fromHex('#F3F9FE');
final PdfColor _boxBorder = PdfColor.fromHex('#B9D4EA');
final PdfColor _softFill = PdfColor.fromHex('#E3F0FB');

/// Builds the A4 consultation sheet matching the 2026-12-20 design image:
/// gradient letterhead → personal boxes → vitals boxes → «التاريخ المرضي» →
/// «الفحوصات والاستقصاءات» → numbered «العلاجات» → centered
/// «المراجعة بعد …» → the Kufi closing band. Body text prints at 12pt with
/// bigger bold headings; always Arabic RTL with LTR data rows.
Future<Uint8List> buildClinicSheetPdf({
  required PatientDetails patient,
  required PrescriptionSummary prescription,
  MedicalRecordSummary? record,
  VitalsSnapshot? vitals,
  DateTime? now,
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
    phone: patient.phone,
    address: patient.address ?? '',
  );
  final vitals4 = vitalsFields(effective);

  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(12),
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (context) => pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _letterhead(bold, regular, kufi),
            pw.SizedBox(height: 8),

            // ── Personal info: four RTL boxes, one line each ──────────
            pw.Row(
              children: [
                _infoBox(personal[0], bold, flex: 3),
                _gap(),
                _infoBox(personal[1], bold, flex: 2),
                _gap(),
                _infoBox(personal[2], bold, flex: 2),
                _gap(),
                _infoBox(personal[3], bold, flex: 3),
              ],
            ),
            pw.SizedBox(height: 5),

            // ── Vitals: four RTL boxes, LTR text each ────────────────
            pw.Row(
              children: [
                _infoBox(vitals4[0], bold, flex: 3, ltr: true),
                _gap(),
                _infoBox(vitals4[1], bold, flex: 2, ltr: true),
                _gap(),
                _infoBox(vitals4[2], bold, flex: 2, ltr: true),
                _gap(),
                _infoBox(vitals4[3], bold, flex: 3, ltr: true),
              ],
            ),
            pw.SizedBox(height: 8),

            // ── التاريخ المرضي ──────────────────────────────────────
            _sectionPill(sheetHistoryTitle, bold),
            pw.SizedBox(height: 3),
            _recordRow(sheetPmhLabel, record?.pmh, bold),
            _recordRow(sheetPhLabel, record?.ph, bold),
            pw.SizedBox(height: 8),

            // ── الفحوصات والاستقصاءات ───────────────────────────────
            _sectionPill(sheetFindingsTitle, bold),
            pw.SizedBox(height: 3),
            _recordRow(sheetChiefComplaintLabel, record?.complaint, bold),
            _recordRow(sheetInvestigationLabel, null, bold),
            pw.Padding(
              padding: const pw.EdgeInsets.only(right: 14),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _recordRow(sheetEcgLabel, record?.ecg, bold),
                  _recordRow(sheetEchoLabel, record?.echo, bold),
                  _recordRow(sheetCathLabel, record?.cathReport, bold),
                  _recordRow(sheetLabsLabel, record?.labTests, bold),
                ],
              ),
            ),
            pw.SizedBox(height: 8),

            // ── العلاجات ────────────────────────────────────────────
            _sectionPill(sheetTreatmentLabel, bold),
            pw.SizedBox(height: 3),
            for (var i = 0; i < prescription.items.length; i++)
              _treatmentRow(i + 1, treatmentRowText(prescription.items[i]), bold),
            pw.SizedBox(height: 10),

            // ── المراجعة بعد — centered ─────────────────────────────
            pw.Center(
              child: pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 26,
                  vertical: 6,
                ),
                decoration: pw.BoxDecoration(
                  color: _softFill,
                  borderRadius: pw.BorderRadius.circular(18),
                  border: pw.Border.all(color: _accent, width: 0.8),
                ),
                child: pw.Text(
                  reviewAfterText(prescription.reviewAfter),
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: _reviewSize,
                    color: _deepBlue,
                  ),
                ),
              ),
            ),

            pw.Spacer(),

            // ── Closing band ────────────────────────────────────────
            _footer(kufi),
          ],
        ),
      ),
    ),
  );
  return doc.save();
}

// ── Letterhead ──────────────────────────────────────────────────────────

pw.Widget _letterhead(pw.Font bold, pw.Font regular, pw.Font kufi) =>
    pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: pw.BoxDecoration(
        gradient: pw.LinearGradient(
          colors: [_softFill, PdfColor.fromHex('#FFFFFF')],
          begin: pw.Alignment.topCenter,
          end: pw.Alignment.bottomCenter,
        ),
        borderRadius: pw.BorderRadius.circular(12),
        border: pw.Border.all(color: _accent, width: 0.8),
      ),
      child: pw.Column(
        children: [
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 3,
            ),
            decoration: pw.BoxDecoration(
              color: _midBlue,
              borderRadius: pw.BorderRadius.circular(12),
            ),
            child: pw.Text(
              sheetClinicLine,
              style: pw.TextStyle(
                font: bold,
                fontSize: _clinicSize,
                color: PdfColors.white,
              ),
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            sheetDoctorName,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              font: bold,
              fontSize: _doctorSize,
              color: _deepBlue,
            ),
          ),
          for (final line in sheetSpecialtyLines)
            pw.Text(
              line,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                font: regular,
                fontSize: _body,
                color: _deepBlue,
              ),
            ),
          pw.SizedBox(height: 4),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.CustomPaint(
                size: const PdfPoint(54, 16),
                painter: _ecgPainter,
              ),
              pw.SizedBox(width: 8),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 2,
                ),
                decoration: pw.BoxDecoration(
                  color: _deepBlue,
                  borderRadius: pw.BorderRadius.circular(10),
                ),
                child: pw.Directionality(
                  textDirection: pw.TextDirection.ltr,
                  child: pw.Text(
                    sheetCredentials,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: _body,
                      color: PdfColors.white,
                    ),
                  ),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.CustomPaint(
                size: const PdfPoint(54, 16),
                painter: _ecgPainter,
              ),
            ],
          ),
        ],
      ),
    );

// ── Rows and boxes ─────────────────────────────────────────────────────

pw.Widget _gap() => pw.SizedBox(width: 5);

/// One personal/vitals box: rounded, single line, scaled down if long.
pw.Widget _infoBox(
  String text,
  pw.Font bold, {
  required int flex,
  bool ltr = false,
}) =>
    pw.Expanded(
      flex: flex,
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: pw.BoxDecoration(
          color: _boxFill,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: _boxBorder, width: 0.7),
        ),
        child: pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          child: pw.Directionality(
            textDirection: ltr ? pw.TextDirection.ltr : pw.TextDirection.rtl,
            child: pw.Text(
              text,
              maxLines: 1,
              style: pw.TextStyle(font: bold, fontSize: _body),
            ),
          ),
        ),
      ),
    );

/// Section pill: dark blue rounded label anchored to the right edge.
pw.Widget _sectionPill(String title, pw.Font bold) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 3),
        decoration: pw.BoxDecoration(
          gradient: pw.LinearGradient(
            colors: [_midBlue, _accent],
            begin: pw.Alignment.centerRight,
            end: pw.Alignment.centerLeft,
          ),
          borderRadius: pw.BorderRadius.circular(14),
        ),
        child: pw.Text(
          title,
          style: pw.TextStyle(
            font: bold,
            fontSize: _sectionSize,
            color: PdfColors.white,
          ),
        ),
      ),
    );

/// Record row: light rounded box, bold blue label at the left (LTR),
/// regular 12pt value after it.
pw.Widget _recordRow(String label, String? value, pw.Font bold) =>
    pw.Container(
      margin: const pw.EdgeInsets.symmetric(vertical: 2),
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: pw.BoxDecoration(
        color: _boxFill,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: _boxBorder, width: 0.7),
      ),
      child: pw.Directionality(
        textDirection: pw.TextDirection.ltr,
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
              width: 92,
              child: pw.Text(
                '$label:',
                style: pw.TextStyle(
                  font: bold,
                  fontSize: _body,
                  color: _deepBlue,
                ),
              ),
            ),
            pw.Expanded(
              child: pw.Text(
                value == null ? '' : value.trim(),
                style: pw.TextStyle(font: bold, fontSize: _body),
              ),
            ),
          ],
        ),
      ),
    );

/// Treatment row: numbered dark circle at the right, centered 12pt text.
pw.Widget _treatmentRow(int n, String text, pw.Font bold) => pw.Container(
      margin: const pw.EdgeInsets.symmetric(vertical: 2),
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: pw.BoxDecoration(
        color: _boxFill,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: _boxBorder, width: 0.7),
      ),
      child: pw.Row(
        children: [
          pw.Container(
            width: 22,
            height: 22,
            decoration: pw.BoxDecoration(
              shape: pw.BoxShape.circle,
              color: _midBlue,
            ),
            child: pw.Center(
              child: pw.Directionality(
                textDirection: pw.TextDirection.ltr,
                child: pw.Text(
                  '$n',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: _body,
                    color: PdfColors.white,
                  ),
                ),
              ),
            ),
          ),
          pw.SizedBox(width: 8),
          pw.Expanded(
            child: pw.Directionality(
              textDirection: pw.TextDirection.ltr,
              child: pw.Text(
                text,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: bold, fontSize: _body),
              ),
            ),
          ),
          pw.SizedBox(width: 22), // balances the circle so text stays centered
        ],
      ),
    );

// ── Closing band ───────────────────────────────────────────────────────

pw.Widget _footer(pw.Font kufi) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: pw.BoxDecoration(
        gradient: pw.LinearGradient(
          colors: [_deepBlue, _midBlue],
          begin: pw.Alignment.centerRight,
          end: pw.Alignment.centerLeft,
        ),
        borderRadius: pw.BorderRadius.circular(12),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.CustomPaint(
            size: const PdfPoint(54, 16),
            painter: _ecgPainter,
          ),
          pw.SizedBox(width: 10),
          pw.Text(
            sheetFooter,
            style: pw.TextStyle(
              font: kufi,
              fontSize: _footerSize,
              color: PdfColors.white,
            ),
          ),
          pw.SizedBox(width: 10),
          pw.CustomPaint(
            size: const PdfPoint(54, 16),
            painter: _ecgPainter,
          ),
        ],
      ),
    );

// ── Decorative ECG polyline (orientation-safe) ─────────────────────────

void _ecgPainter(PdfGraphics canvas, PdfPoint size) {
  final w = size.x;
  final h = size.y;
  canvas
    ..setStrokeColor(PdfColor.fromHex('#90CAF9'))
    ..setLineWidth(1.1)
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
