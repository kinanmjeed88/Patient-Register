import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';

/// Builds the A5 prescription PDF (spec section 6): RTL, embedded Cairo,
/// western digits, `dd/MM/yyyy` dates and 12-hour ص/م times.
/// The diagnosis is intentionally NOT printed (spec decision).
Future<Uint8List> buildPrescriptionPdf({
  required PrescriptionSummary prescription,
  required PatientDetails patient,
}) async {
  final regular = pw.Font.ttf(
    await rootBundle.load('assets/google_fonts/Cairo-Regular.ttf'),
  );
  final bold = pw.Font.ttf(
    await rootBundle.load('assets/google_fonts/Cairo-Bold.ttf'),
  );

  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (context) => pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Padding(
          padding: const pw.EdgeInsets.all(16),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // Clinic header.
              pw.Text(
                clinicName,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: bold, fontSize: 16),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                '$clinicDoctor — $clinicSpecialty',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: regular, fontSize: 10),
              ),
              pw.Text(
                '$clinicPhone · $clinicAddress',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: regular, fontSize: 9),
              ),
              pw.SizedBox(height: 8),
              pw.Divider(thickness: 1),
              pw.SizedBox(height: 8),

              // Patient + visit + prescription number.
              pw.Text(
                '$patientLabel: ${patient.fullName}',
                style: pw.TextStyle(font: bold, fontSize: 11),
              ),
              pw.Text(
                '${formatAge(patient.dateOfBirth)}',
                style: pw.TextStyle(font: regular, fontSize: 10),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                '$visitDateLabel: ${formatDate(prescription.visitDate)} — '
                '${formatTime12(prescription.visitDate)}',
                style: pw.TextStyle(font: regular, fontSize: 10),
              ),
              pw.SizedBox(height: 6),
              pw.Text(
                prescriptionTitle(prescription.rxNumber),
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: bold, fontSize: 13),
              ),
              pw.SizedBox(height: 8),

              // Numbered drug list.
              for (var i = 0; i < prescription.items.length; i++)
                _drugBlock(prescription.items[i], i + 1, regular, bold),

              if (prescription.notes != null &&
                  prescription.notes!.trim().isNotEmpty) ...[
                pw.SizedBox(height: 8),
                pw.Text(
                  '$notesLabel: ${prescription.notes}',
                  style: pw.TextStyle(font: regular, fontSize: 10),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
  return doc.save();
}

pw.Widget _drugBlock(
  DrugItem item,
  int index,
  pw.Font regular,
  pw.Font bold,
) {
  final lines = <String>[
    if (item.dose != null && item.dose!.trim().isNotEmpty)
      '$doseLabel: ${item.dose}',
    if (item.frequency != null && item.frequency!.trim().isNotEmpty)
      '$frequencyLabel: ${item.frequency}',
    if (item.duration != null && item.duration!.trim().isNotEmpty)
      '$durationLabel: ${item.duration}',
    if (item.instructions != null && item.instructions!.trim().isNotEmpty)
      '$instructionsLabel: ${item.instructions}',
  ];
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 8),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          '$index. ${item.name}',
          style: pw.TextStyle(font: bold, fontSize: 11),
        ),
        for (final line in lines)
          pw.Text(
            line,
            style: pw.TextStyle(font: regular, fontSize: 9.5),
          ),
      ],
    ),
  );
}
