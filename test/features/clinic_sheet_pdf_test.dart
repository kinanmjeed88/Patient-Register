import 'dart:convert';
import 'dart:io' show zlib;

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat, PdfPoint, PdfRect;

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

    // The footer band must not cover the review box. The review line is the
    // only 14pt text; the clinic address in the footer is the only 7pt text.
    final page = _PaintedPage(pdf);
    expect(page.boxAround(14).bottom, greaterThan(page.boxAround(7).top));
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
    final addressXs = _PaintedPage(pdf).textStarts(7).map((p) => p.x);
    expect(addressXs, isNotEmpty);
    expect(
      addressXs,
      everyElement(greaterThan(PdfPageFormat.a4.width * 2 / 3)),
    );
  });
}

/// Where the finished PDF really prints things, read from its own drawing
/// commands. Coordinates are points from the paper's bottom-left corner.
class _PaintedPage {
  _PaintedPage(List<int> pdf) {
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

    final saved = <(double, double, double, double)>[];
    var (scaleX, scaleY, dx, dy) = (1.0, 1.0, 0.0, 0.0);
    var fontSize = 0.0;
    var textStart = PdfPoint.zero;
    final path = <PdfPoint>[];

    for (var i = 0; i < commands.length; i++) {
      double operand(int back) => double.parse(commands[i - back]);
      PdfPoint point(int back) => PdfPoint(
            dx + scaleX * operand(back),
            dy + scaleY * operand(back - 1),
          );
      switch (commands[i]) {
        case 'q':
          saved.add((scaleX, scaleY, dx, dy));
        case 'Q':
          (scaleX, scaleY, dx, dy) = saved.removeLast();
        case 'cm':
          final origin = point(2);
          (dx, dy) = (origin.x, origin.y);
          scaleX *= operand(6);
          scaleY *= operand(3);
        case 'm' || 'l':
          path.add(point(2));
        case 'c':
          path.addAll([point(6), point(4), point(2)]);
        case 'f' || 'S':
          if (path.isNotEmpty) _shapes.add(_boundsOf(path));
          path.clear();
        case 'n':
          path.clear();
        case 'Tf':
          fontSize = operand(1);
        case 'Td':
          textStart = point(2);
        case 'ET':
          _texts.add((fontSize, textStart));
      }
    }
  }

  final _texts = <(double, PdfPoint)>[];
  final _shapes = <PdfRect>[];

  /// Start of every piece of text printed at [fontSize].
  List<PdfPoint> textStarts(double fontSize) =>
      [for (final (size, start) in _texts) if (size == fontSize) start];

  /// The smallest painted shape around the first text of [fontSize].
  PdfRect boxAround(double fontSize) {
    final p = textStarts(fontSize).first;
    return _shapes
        .where((s) =>
            s.left <= p.x && p.x <= s.right && s.bottom <= p.y && p.y <= s.top)
        .reduce((a, b) => a.width * a.height <= b.width * b.height ? a : b);
  }

  static PdfRect _boundsOf(List<PdfPoint> path) {
    final xs = [for (final p in path) p.x]..sort();
    final ys = [for (final p in path) p.y]..sort();
    return PdfRect.fromLBRT(xs.first, ys.first, xs.last, ys.last);
  }
}
