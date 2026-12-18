import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/patients/data/fake_patients_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/patients/ui/patients_list_screen.dart';

void main() {
  FakePatientsRepository buildFake() => FakePatientsRepository(
        records: const [
          PatientDetails(
            id: 'p1',
            fullName: 'أحمد علي',
            phone: '+9647701112223',
            isActive: true,
          ),
          PatientDetails(
            id: 'p2',
            fullName: 'خالد ناصر',
            phone: '+9647704445556',
            isActive: true,
          ),
          PatientDetails(
            id: 'p3',
            fullName: 'مروان قديم',
            phone: '+9647707778889',
            isActive: false,
          ),
        ],
      );

  Future<void> pumpList(WidgetTester tester, FakePatientsRepository fake) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [patientsRepositoryProvider.overrideWithValue(fake)],
        child: const MaterialApp(home: PatientsListScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows active patients and the inactive filter chip',
      (tester) async {
    await pumpList(tester, buildFake());

    expect(find.text('أحمد علي'), findsOneWidget);
    expect(find.text('خالد ناصر'), findsOneWidget);
    expect(find.text('مروان قديم'), findsNothing);
    expect(find.text(showInactive), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
  });

  testWidgets('toggling the chip reveals inactive patients',
      (tester) async {
    await pumpList(tester, buildFake());

    await tester.tap(find.text(showInactive));
    await tester.pumpAndSettle();

    expect(find.text('مروان قديم'), findsOneWidget);
  });

  testWidgets('debounced search filters the list', (tester) async {
    await pumpList(tester, buildFake());

    await tester.enterText(find.byType(TextField), 'خالد');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    expect(find.text('خالد ناصر'), findsOneWidget);
    expect(find.text('أحمد علي'), findsNothing);
  });
}
