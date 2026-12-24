import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:printing/printing.dart';
// The plugin does not export the class its fakes must extend.
// ignore: implementation_imports
import 'package:printing/src/interface.dart' show PrintingPlatform;

import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/patients/data/fake_patients_repository.dart';
import 'package:clinic_app/features/patients/data/fake_vitals_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/ui/prescription_details_screen.dart';
import 'package:clinic_app/features/prescriptions/ui/sheet_preview_screen.dart';
import 'package:clinic_app/features/records/data/fake_records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';

void main() {
  /// Opens a prescription on a phone and taps its print button.
  Future<_FakePrinting> openPrintDialog(WidgetTester tester) async {
    final printing = _FakePrinting();
    PrintingPlatform.instance = printing;
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          patientsRepositoryProvider.overrideWithValue(
            FakePatientsRepository(
              records: const [
                PatientDetails(
                  id: 'p1',
                  fullName: 'أحمد علي',
                  phone: '+9647701112223',
                  isActive: true,
                ),
              ],
            ),
          ),
          recordsRepositoryProvider.overrideWithValue(FakeRecordsRepository()),
          vitalsRepositoryProvider.overrideWithValue(FakeVitalsRepository()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: PrescriptionDetailsScreen(
              patientId: 'p1',
              prescription: PrescriptionSummary(
                id: 'rx1',
                rxNumber: 1,
                visitDate: DateTime.utc(2026, 12, 20),
                items: const [DrugItem(name: 'Aspirin tab 100 mg')],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(printSheetLabel));
    await tester.pumpAndSettle();
    return printing;
  }

  testWidgets('the preview follows the style and prints the file it shows',
      (tester) async {
    final printing = await openPrintDialog(tester);
    await tester.tap(find.text(sheetPreviewLabel));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    final blackAndWhite = printing.shown.last;

    await tester.tap(find.text(sheetColorPrint));
    await tester.pumpAndSettle();
    final color = printing.shown.last;
    expect(color, isNot(blackAndWhite));
    expect(printing.printed, isEmpty);

    await tester.tap(find.text(printAction));
    await tester.pumpAndSettle();
    expect(printing.printed, [same(color)]);
    expect(find.byType(SheetPreviewScreen), findsNothing);
  });

  testWidgets('going back from the preview prints nothing', (tester) async {
    final printing = await openPrintDialog(tester);
    await tester.tap(find.text(sheetPreviewLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(PrescriptionDetailsScreen), findsOneWidget);
    expect(printing.shown, isNotEmpty);
    expect(printing.printed, isEmpty);
  });

  testWidgets('the back button returns from prescription details',
      (tester) async {
    final prescription = PrescriptionSummary(
      id: 'rx1',
      rxNumber: 1,
      visitDate: DateTime.utc(2026, 12, 20),
      items: const [DrugItem(name: 'Aspirin tab 100 mg')],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          patientsRepositoryProvider.overrideWithValue(
            FakePatientsRepository(
              records: const [
                PatientDetails(
                  id: 'p1',
                  fullName: 'أحمد علي',
                  phone: '+9647701112223',
                  isActive: true,
                ),
              ],
            ),
          ),
          recordsRepositoryProvider.overrideWithValue(FakeRecordsRepository()),
          vitalsRepositoryProvider.overrideWithValue(FakeVitalsRepository()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PrescriptionDetailsScreen(
                        patientId: 'p1',
                        prescription: prescription,
                      ),
                    ),
                  ),
                  child: const Text('open details'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open details'));
    await tester.pumpAndSettle();
    expect(find.byType(PrescriptionDetailsScreen), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(PrescriptionDetailsScreen), findsNothing);
    expect(find.text('open details'), findsOneWidget);
  });

  testWidgets('the style buttons still print at once', (tester) async {
    final printing = await openPrintDialog(tester);
    await tester.tap(find.text(sheetBlackAndWhite));
    await tester.pumpAndSettle();
    expect(printing.printed, hasLength(1));
    expect(printing.shown, isEmpty);
  });
}

/// Records the documents sent to the screen and to the printer. It answers
/// through [noSuchMethod] so new optional plugin parameters cannot break it.
class _FakePrinting extends PrintingPlatform {
  final shown = <Uint8List>[];
  final printed = <Uint8List>[];

  static final _pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
    '60e6kgAAAABJRU5ErkJggg==',
  );

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final arguments = invocation.positionalArguments;
    switch (invocation.memberName) {
      case #info:
        return Future.value(const PrintingInfo(canRaster: true));
      case #raster:
        shown.add(arguments[0] as Uint8List);
        return Stream<PdfRaster>.value(PngPdfRaster(1, 1, _pixel));
      case #layoutPdf:
        return _print(arguments[1] as LayoutCallback);
    }
    return super.noSuchMethod(invocation);
  }

  Future<bool> _print(LayoutCallback onLayout) async {
    printed.add(await onLayout(PdfPageFormat.a4));
    return true;
  }
}
