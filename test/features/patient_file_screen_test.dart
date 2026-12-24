import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/appointments/data/fake_appointments_repository.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/patients/data/fake_patients_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/patients/ui/patient_file_screen.dart';
import 'package:clinic_app/features/prescriptions/data/fake_prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/providers/prescriptions_providers.dart';
import 'package:clinic_app/features/records/data/fake_records_repository.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';

void main() {
  final visitDate = DateTime.utc(2026, 12, 10);
  final appointmentTime = DateTime.utc(2026, 12, 18, 9);

  Future<void> pumpFile(WidgetTester tester) async {
    // Wide surface: the scrollable TabBar's fifth tab (الوصفات، آخر قسم)
    // must be tappable without dragging.
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authUiStateProvider.overrideWithValue(
            const AuthState(isSignedIn: true, role: AccountRole.admin),
          ),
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
          vitalsRepositoryProvider.overrideWithValue(_FakeVitalsRepository()),
          appointmentsRepositoryProvider.overrideWithValue(
            FakeAppointmentsRepository(
              items: [
                AppointmentListItem(
                  id: 'a1',
                  appointmentTime: appointmentTime,
                  endsAt: appointmentTime.add(const Duration(minutes: 15)),
                  status: 'scheduled',
                  patientId: 'p1',
                  patientName: 'أحمد علي',
                  patientPhone: '+9647701112223',
                ),
              ],
            ),
          ),
          recordsRepositoryProvider.overrideWithValue(
            FakeRecordsRepository(
              byPatient: {
                'p1': [
                  MedicalRecordSummary(
                    id: 'r1',
                    visitDate: visitDate,
                    complaint: 'صداع مستمر',
                    diagnosis: 'التهاب',
                  ),
                ],
              },
            ),
          ),
          prescriptionsRepositoryProvider.overrideWithValue(
            FakePrescriptionsRepository(
              byPatient: {
                'p1': [
                  PrescriptionSummary(
                    id: 'rx1',
                    rxNumber: 1,
                    visitDate: visitDate,
                    items: const [DrugItem(name: 'باراسيتامول')],
                  ),
                ],
              },
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: PatientFileScreen(patientId: 'p1')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('header shows the patient and the full-data tab',
      (tester) async {
    await pumpFile(tester);

    expect(find.text('أحمد علي'), findsWidgets);
    expect(find.text(tabFullData), findsOneWidget);
    expect(find.text(phoneLabel), findsOneWidget);
    expect(find.text('+9647701112223'), findsWidgets);
  });

  testWidgets('vitals live inside the full-data tab under their title',
      (tester) async {
    await pumpFile(tester);

    // No vitals tab anymore: the section sits in the first tab below the
    // personal information, with its five number fields ready to write.
    expect(find.text(vitalsTitle), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(5));
  });

  testWidgets('appointments tab lists the patient rows', (tester) async {
    await pumpFile(tester);

    await tester.tap(find.text(navAppointments));
    await tester.pumpAndSettle();

    expect(find.text(formatDateTime(appointmentTime)), findsOneWidget);
    expect(find.text(statusLabel('scheduled')), findsWidgets);
  });

  testWidgets('records tab shows the visit date', (tester) async {
    await pumpFile(tester);

    await tester.tap(find.text(tabRecords));
    await tester.pumpAndSettle();

    expect(find.text(formatDate(visitDate)), findsOneWidget);
  });

  testWidgets('prescriptions tab shows the ordinal title', (tester) async {
    await pumpFile(tester);

    await tester.tap(find.text(tabPrescriptions));
    await tester.pumpAndSettle();

    expect(find.text(prescriptionTitle(1)), findsOneWidget);
  });
}

/// Minimal in-memory vitals fake: no measurement stored for the patient.
class _FakeVitalsRepository implements VitalsRepository {
  @override
  Future<VitalsSnapshot?> fetchForPatient(String patientId) async => null;

  @override
  Future<VitalsSnapshot> save(VitalsDraft draft) async => draft.toSnapshot();
}
