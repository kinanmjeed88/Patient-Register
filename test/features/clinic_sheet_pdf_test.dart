import 'dart:convert';
import 'dart:io' show zlib;

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;

import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/ui/clinic_sheet_pdf.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('A4 PDF lays out the review line after a populated treatment list',
      () async {
    final pdf = await buildClinicSheetPdf(
      patient: PatientDetails(
        id: 'p1',
        fullName: 'أحمد محمد علي',
        phone: '07700000000',
        isActive: true,
        dateOfBirth: DateTime(1968, 1, 1),
        address: 'بابل - الحلة',
      ),
      record: MedicalRecordSummary(
        id: 'r1',
        patientId: 'p1',
        visitDate: DateTime.utc(2026, 12, 20),
        pmh: 'Hypertension and Type 2 Diabetes Mellitus',
        ph: 'No previous surgical history',
        complaint: 'Cough with shortness of breath on exertion',
        ecg: 'Normal sinus rhythm',
        echo: 'Preserved LV systolic function, EF 55%',
        cathReport: 'No previous cardiac catheterization',
        labTests: 'CBC, RBS, HbA1c, Lipid Profile, Renal Function',
      ),
      prescription: PrescriptionSummary(
        id: 'rx1',
        rxNumber: 1,
        visitDate: DateTime.utc(2026, 12, 20),
        medicalRecordId: 'r1',
        reviewAfter: 'بعد أسبوعين من بدء العلاج',
        items: const [
          DrugItem(name: 'Aspirin tab 100 mg', note: 'مرة واحدة يومياً'),
          DrugItem(name: 'Plavix tab 75 mg', note: 'مرة واحدة يومياً'),
          DrugItem(name: 'Metoprolol tab 50 mg', note: 'نصف قرص يومياً'),
          DrugItem(name: 'Rosuvastatin tab 40 mg', note: 'مرة يومياً'),
          DrugItem(
            name: 'Pantoprazole tab 40 mg',
            note: 'مرة واحدة يومياً قبل تناول الطعام',
          ),
        ],
      ),
      now: DateTime.utc(2026, 12, 20),
    );

    final pdfText = latin1.decode(pdf);
    expect(pdfText.substring(0, 5), '%PDF-');
    expect(pdf.length, greaterThan(1000));
    // A single pw.Page must stay a single physical PDF page, even with
    // populated history, investigations, treatments, and a review line.
    expect(RegExp(r'/Type\s*/Page\b').allMatches(pdfText), hasLength(1));
  });

  test('clinic address prints at the right end of the footer', () async {
    final pdf = await buildClinicSheetPdf(
      patient: const PatientDetails(
        id: 'p1',
        fullName: 'أحمد محمد علي',
        phone: '07700000000',
        isActive: true,
      ),
      prescription: PrescriptionSummary(
        id: 'rx1',
        rxNumber: 1,
        visitDate: DateTime.utc(2026, 12, 20),
        items: const [DrugItem(name: 'Aspirin tab 100 mg')],
      ),
      now: DateTime.utc(2026, 12, 20),
    );

    // Only the two address lines print at 7pt.
    final addressXs = _textXs(pdf, fontSize: 7);
    expect(addressXs, isNotEmpty);
    expect(
      addressXs,
      everyElement(greaterThan(PdfPageFormat.a4.width * 2 / 3)),
    );
  });
}

/// Page-space x (from the paper's left edge) where each piece of text of
/// [fontSize] starts, read from the drawing commands of the finished PDF.
List<double> _textXs(List<int> pdf, {required double fontSize}) {
  final commands = RegExp(r'stream\n(.*?)\nendstream', dotAll: true)
      .allMatches(latin1.decode(pdf))
      .map((m) {
        try {
          return latin1.decode(zlib.decode(latin1.encode(m[1]!)));
        } on FormatException {
          return ''; // Not a compressed stream.
        }
      })
      .firstWhere((stream) => stream.contains(' Tf '))
      .split(RegExp(r'\s+'));

  final xs = <double>[];
  final saved = <(double, double)>[];
  var (scale, dx) = (1.0, 0.0);
  var (size, x) = (0.0, 0.0);
  double operand(int i) => double.parse(commands[i]);
  for (var i = 0; i < commands.length; i++) {
    switch (commands[i]) {
      case 'q':
        saved.add((scale, dx));
      case 'Q':
        (scale, dx) = saved.removeLast();
      case 'cm':
        dx += scale * operand(i - 2);
        scale *= operand(i - 6);
      case 'Tf':
        size = operand(i - 1);
      case 'Td':
        x = operand(i - 2);
      case 'ET':
        if (size == fontSize) xs.add(dx + scale * x);
    }
  }
  return xs;
}
