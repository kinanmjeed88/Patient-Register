import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show PdfPoint, PdfRect;

import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/ui/clinic_sheet_pdf.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Uint8List> populatedSheet({
    Uint8List? sheetImage,
    double sheetImageScale = 1.0,
    double sheetImagePosX = 0.0,
    double sheetImagePosY = 0.0,
  }) =>
      buildClinicSheetPdf(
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
          examination: 'Chest clear, no murmurs, no leg oedema',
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
        sheetImage: sheetImage,
        sheetImageScale: sheetImageScale,
        sheetImagePosX: sheetImagePosX,
        sheetImagePosY: sheetImagePosY,
      );

  test('A4 PDF lays out the review line after a populated treatment list',
      () async {
    final pdf = await populatedSheet();

    final pdfText = latin1.decode(pdf);
    expect(pdfText.substring(0, 5), '%PDF-');
    expect(pdf.length, greaterThan(1000));
    // A single pw.Page must stay a single physical PDF page, even with
    // populated history, investigations, treatments, and a review line.
    expect(RegExp(r'/Type\s*/Page\b').allMatches(pdfText), hasLength(1));

    // The footer band must not cover the review box. The review line is the
    // only 14pt text; the closing wish in the footer is the only 8pt text.
    final page = _PaintedPage(pdf);
    final footer = page.boxAround(8);
    expect(page.boxAround(14).bottom, greaterThan(footer.top));
    // Eight record rows and five treatments still fit without scaling down:
    // the letterhead (the only 26pt text) stays as wide as the footer.
    expect(page.boxAround(26).width, closeTo(footer.width, 0.5));
  });

  test('the treatments share one box and the rest of the content has none',
      () async {
    final page = _PaintedPage(await populatedSheet());
    // The section titles are the only 13pt text, personal info and vitals the
    // only 10.5pt text. Record rows and treatments print at 12pt.
    final titles = page.textStarts(13);
    final strips = page.textStarts(10.5);
    final rows = page
        .textStarts(12)
        .where((p) => p.y < titles.first.y && p.y > titles.last.y)
        .toList();
    expect(strips.length, greaterThanOrEqualTo(8));
    expect(rows.length, greaterThanOrEqualTo(8));
    expect([...strips, ...rows].expand(page.shapesAround), isEmpty);

    final footer = page.boxAround(8);
    final treatments = page
        .textStarts(12)
        .where((p) => p.y < titles.last.y && p.y > footer.top);
    final shapes = {
      for (final p in treatments)
        for (final shape in page.shapesAround(p)) '$shape',
    };
    expect(shapes, hasLength(1 + 5), reason: 'one box and five numbers');

    // The number column is 30pt wide inside the box (page margin 10 +
    // row padding 6 + column 30), so treatment text starts well right of
    // the digits instead of touching the numbered circles.
    final drugStarts = treatments
        .where((p) => p.x >= footer.left + 34 && p.x < footer.left + 60)
        .toList();
    expect(drugStarts.length, greaterThanOrEqualTo(5));
  });

  test('sheet image embeds at the top-left without moving the text',
      () async {
    // 1x1 transparent PNG.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    );
    final withImage = await populatedSheet(sheetImage: png);
    expect(RegExp(r'/Subtype\s*/Image').hasMatch(latin1.decode(withImage)),
        isTrue,
        reason: 'the sheet image must be embedded as a PDF image');

    final page = _PaintedPage(withImage);
    final plain = _PaintedPage(await populatedSheet());
    // The 26pt doctor name is the letterhead anchor: same place with and
    // without the image, and clear of the 84pt image box on the left.
    final doctor = page.textStarts(26).first;
    final plainDoctor = plain.textStarts(26).first;
    expect(doctor.x, closeTo(plainDoctor.x, 0.5));
    expect(doctor.y, closeTo(plainDoctor.y, 0.5));
    expect(doctor.x, greaterThan(120));
  });

  test('sheet image scale and position place the drawn image, text unmoved',
      () async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    );
    final plain = _PaintedPage(await populatedSheet(sheetImage: png));
    PdfRect sheetImageRect(_PaintedPage page, double boxWidth) =>
        page.images.firstWhere((r) => (r.width - boxWidth).abs() < 2);
    // The 1x1 test PNG drawn with BoxFit.contain inside the 84x72 box
    // occupies a 72x72 rect anchored at the box's top-left corner.
    final defaultRect = sheetImageRect(plain, 72);
    expect(defaultRect.height, closeTo(72, 1.5));
    expect(defaultRect.left, closeTo(22, 2));

    final placed = _PaintedPage(await populatedSheet(
      sheetImage: png,
      sheetImageScale: 2,
      sheetImagePosX: 1,
    ));
    final rect = sheetImageRect(placed, 144);
    expect(rect.height, closeTo(144, 2));
    // The 168-wide box is flush with the letterhead's right inset (margin
    // 10 + padding 10 + stack 555.3 - inset 2 = 573.3) and the drawn image
    // ends exactly there; still at the top, and the doctor name anchor is
    // where it was without any placement.
    expect(rect.right, closeTo(573.3, 3));
    expect(rect.top, closeTo(defaultRect.top, 2));
    final doctor = placed.textStarts(26).first;
    final plainDoctor = plain.textStarts(26).first;
    expect(doctor.x, closeTo(plainDoctor.x, 0.5));
    expect(doctor.y, closeTo(plainDoctor.y, 0.5));
  });

  test('review box is hidden unless a review was written', () async {
    Future<List<PdfPoint>> reviewStarts(String? reviewAfter) async {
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
          reviewAfter: reviewAfter,
          items: const [DrugItem(name: 'Aspirin tab 100 mg')],
        ),
        now: DateTime.utc(2026, 12, 20),
      );
      // The review line is the only 14pt text on the sheet.
      return _PaintedPage(pdf).textStarts(14);
    }

    expect(await reviewStarts(null), isEmpty);
    expect(await reviewStarts('   '), isEmpty);
    expect(await reviewStarts('بعد أسبوعين'), isNotEmpty);
  });

  test('section headings and rows sit inset from the left sheet edge', () async {
    final page = _PaintedPage(await populatedSheet());
    final footer = page.boxAround(8);

    // Every 13pt section pill (Medical History, Examinations &
    // Investigations, Treatments) starts well right of the content edge.
    // Each title paints as several text runs, so group by line and check
    // the first run of each (the pill's gradient fill is not recorded as
    // a closed shape, so measure the text starts directly).
    final titles = page.textStarts(13);
    final titlesByLine = <double, List<PdfPoint>>{};
    for (final title in titles) {
      (titlesByLine[title.y] ??= []).add(title);
    }
    expect(titlesByLine, hasLength(3));
    for (final line in titlesByLine.values) {
      final leftmost =
          line.map((p) => p.x).reduce((a, b) => a < b ? a : b);
      expect(leftmost, greaterThan(footer.left + 30));
    }

    // Record-row labels (Labs included) start after the same inset:
    // nothing in the sections block touches the content's left edge.
    final rows = page
        .textStarts(12)
        .where((p) => p.y < titles.first.y && p.y > titles.last.y)
        .toList();
    final leftmost = rows.map((p) => p.x).reduce((a, b) => a < b ? a : b);
    expect(leftmost, greaterThan(footer.left + 18));
  });

  test('phone and clinic address share one line of the footer', () async {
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

    final page = _PaintedPage(pdf);
    final footer = page.boxAround(8);
    final line = page.textStarts(12).where((p) => p.y < footer.top);
    final xs = [for (final p in line) p.x]..sort();
    final ys = [for (final p in line) p.y]..sort();
    expect(ys.last - ys.first, lessThan(2));
    // The phone starts at the left end, the address at the right end.
    expect(xs.first, lessThan(footer.left + 30));
    expect(xs.last, greaterThan(footer.right - 60));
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
        case 're':
          final corner = point(4);
          path.add(corner);
          path.add(PdfPoint(
            corner.x + scaleX * operand(2),
            corner.y + scaleY * operand(1),
          ));
        case 'f' || 'S':
          if (path.isNotEmpty) _shapes.add(_boundsOf(path));
          path.clear();
        case 'n':
          path.clear();
        case 'Tf':
          fontSize = operand(1);
        case 'Td':
          textStart = point(2);
        case 'Do':
          _images.add(
              PdfRect.fromLBRT(dx, dy, dx + scaleX, dy + scaleY));
        case 'ET':
          _texts.add((fontSize, textStart));
      }
    }
  }

  final _texts = <(double, PdfPoint)>[];
  final _shapes = <PdfRect>[];
  final _images = <PdfRect>[];

  /// Every image actually drawn (unit-square XObject under the current
  /// transform), in painted order.
  List<PdfRect> get images => _images;

  /// Start of every piece of text printed at [fontSize].
  List<PdfPoint> textStarts(double fontSize) =>
      [for (final (size, start) in _texts) if (size == fontSize) start];

  /// Every painted shape that contains [p].
  Iterable<PdfRect> shapesAround(PdfPoint p) => _shapes.where((s) =>
      s.left <= p.x && p.x <= s.right && s.bottom <= p.y && p.y <= s.top);

  /// The smallest painted shape around the first text of [fontSize].
  PdfRect boxAround(double fontSize) =>
      shapesAround(textStarts(fontSize).first)
          .reduce((a, b) => a.width * a.height <= b.width * b.height ? a : b);

  static PdfRect _boundsOf(List<PdfPoint> path) {
    final xs = [for (final p in path) p.x]..sort();
    final ys = [for (final p in path) p.y]..sort();
    return PdfRect.fromLBRT(xs.first, ys.first, xs.last, ys.last);
  }
}
