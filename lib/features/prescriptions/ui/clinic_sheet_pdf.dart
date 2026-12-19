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

/// Builds the A4 consultation sheet (user 2026-12-19): clinic letterhead,
/// personal info on one line, vitals on one line (LTR), the medical-record
/// fields, the numbered treatments, "المراجعة بعد", and the Kufi closing
/// line. Always Arabic RTL; sheet labels are fixed constants.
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
  final effective = (vitals ?? VitalsSnapshot(
        patientId: patient.id,
        measuredAt: at.subtract(VitalsSnapshot.freshness * 2),
      ))
      .effectiveAt(at);

  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(18),
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (context) => pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            // ── Letterhead ────────────────────────────────────────────
            pw.Text(
              sheetClinicLine,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: bold, fontSize: 11),
            ),
            pw.Text(
              sheetDoctorName,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: bold, fontSize: 17),
            ),
            for (final line in sheetSpecialtyLines)
              pw.Text(
                line,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: regular, fontSize: 10),
              ),
            pw.Text(
              sheetCredentials,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: regular, fontSize: 9),
            ),
            pw.SizedBox(height: 6),
            pw.Divider(thickness: 1),
            pw.SizedBox(height: 6),

            // ── Personal strip: one line ──────────────────────────────
            pw.FittedBox(
              fit: pw.BoxFit.scaleDown,
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                personalLineText(
                  name: patient.fullName,
                  age: yearsBetween(patient.dateOfBirth, today: at),
                  phone: patient.phone,
                  address: patient.address ?? '',
                ),
                style: pw.TextStyle(font: bold, fontSize: 10),
              ),
            ),
            pw.SizedBox(height: 3),

            // ── Vitals strip: one line, left to right ────────────────
            pw.FittedBox(
              fit: pw.BoxFit.scaleDown,
              alignment: pw.Alignment.centerLeft,
              child: pw.Directionality(
                textDirection: pw.TextDirection.ltr,
                child: pw.Text(
                  vitalsLineText(effective),
                  style: pw.TextStyle(font: regular, fontSize: 10),
                ),
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Divider(thickness: 0.7),
            pw.SizedBox(height: 6),

            // ── Medical record ───────────────────────────────────────
            _field(sheetPmhLabel, record?.pmh, bold),
            _field(sheetPhLabel, record?.ph, bold),
            _field(sheetChiefComplaintLabel, record?.complaint, bold),
            pw.SizedBox(height: 4),
            pw.Text(
              '$sheetInvestigationLabel:',
              style: pw.TextStyle(font: bold, fontSize: 10),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.only(right: 12),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _field(sheetEcgLabel, record?.ecg, bold),
                  _field(sheetEchoLabel, record?.echo, bold),
                  _field(sheetCathLabel, record?.cathReport, bold),
                  _field(sheetLabsLabel, record?.labTests, bold),
                ],
              ),
            ),
            pw.SizedBox(height: 8),

            // ── Treatments ───────────────────────────────────────────
            if (prescription.items.isNotEmpty) ...[
              pw.Text(
                '$sheetTreatmentLabel:',
                style: pw.TextStyle(font: bold, fontSize: 10),
              ),
              pw.SizedBox(height: 2),
              for (var i = 0; i < prescription.items.length; i++)
                pw.Directionality(
                  textDirection: pw.TextDirection.ltr,
                  child: pw.Align(
                    alignment: pw.Alignment.centerLeft,
                    child: pw.Text(
                      treatmentLineText(i + 1, prescription.items[i]),
                      style: pw.TextStyle(font: regular, fontSize: 10),
                    ),
                  ),
                ),
            ],
            pw.SizedBox(height: 6),

            // ── Review after ─────────────────────────────────────────
            pw.Text(
              fieldLineText(sheetReviewAfterLabel, prescription.reviewAfter),
              style: pw.TextStyle(font: bold, fontSize: 10),
            ),

            pw.Spacer(),

            // ── Kufi closing line ────────────────────────────────────
            pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Text(
                sheetFooter,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: kufi, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return doc.save();
}

/// `Label: value` line: the label is bold, the value regular; empty values
/// keep the label with nothing after it.
pw.Widget _field(String label, String? value, pw.Font bold) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.RichText(
        text: pw.TextSpan(
          style: const pw.TextStyle(fontSize: 10),
          children: [
            pw.TextSpan(
              text: '$label:',
              style: pw.TextStyle(font: bold, fontSize: 10),
            ),
            if (value != null && value.trim().isNotEmpty)
              pw.TextSpan(text: ' ${value.trim()}'),
          ],
        ),
      ),
    );
