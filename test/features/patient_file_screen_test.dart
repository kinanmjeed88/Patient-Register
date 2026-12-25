import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/app/clinic_shell.dart';
import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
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

import '../core/offline/offline_stubs.dart';

void main() {
  final visitDate = DateTime.utc(2026, 12, 10);
  final appointmentTime = DateTime.utc(2026, 12, 18, 9);

  Future<void> pumpFile(
    WidgetTester tester, {
    AuthState? authState,
    VitalsRepository? vitals,
    PatientsRepository? patients,
    SyncEngine? engine,
    bool withManualRefresh = false,
  }) async {
    // Wide surface: the scrollable TabBar's fifth tab (الوصفات، آخر قسم)
    // must be tappable without dragging.
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authUiStateProvider.overrideWithValue(
            authState ??
                const AuthState(isSignedIn: true, role: AccountRole.admin),
          ),
          patientsRepositoryProvider.overrideWithValue(
            patients ??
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
          if (engine != null) syncEngineProvider.overrideWithValue(engine),
          vitalsRepositoryProvider.overrideWithValue(
            vitals ?? _FakeVitalsRepository(),
          ),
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
        child: MaterialApp(
          home: withManualRefresh
              ? const ClinicShell(
                  location: '/patients/p1',
                  child: PatientFileScreen(patientId: 'p1'),
                )
              : const Scaffold(body: PatientFileScreen(patientId: 'p1')),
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

  testWidgets('vitals fields follow a fresh server snapshot',
      (tester) async {
    final vitals = _FakeVitalsRepository(
      initial: VitalsSnapshot(
        patientId: 'p1',
        measuredAt: DateTime.now().toUtc(),
        bpSys: 120,
        bpDia: 80,
      ),
    );
    await pumpFile(tester, vitals: vitals);

    String valueAt(int index) => tester
        .widget<TextField>(find.byType(TextField).at(index))
        .controller!
        .text;
    expect(valueAt(0), '120');

    vitals.setRow(VitalsSnapshot(
      patientId: 'p1',
      measuredAt: DateTime.now().toUtc().add(const Duration(minutes: 1)),
      bpSys: 135,
      bpDia: 85,
    ));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PatientFileScreen)),
      listen: false,
    );
    container.invalidate(patientVitalsProvider('p1'));
    await tester.pumpAndSettle();

    expect(valueAt(0), '135');
    expect(valueAt(1), '85');
  });

  testWidgets('manual refresh updates the open patient and vitals in place',
      (tester) async {
    final patients = FakePatientsRepository(
      records: const [
        PatientDetails(
          id: 'p1',
          fullName: 'الاسم القديم',
          phone: '+9647701112223',
          isActive: true,
        ),
      ],
    );
    final vitals = _FakeVitalsRepository(
      initial: VitalsSnapshot(
        patientId: 'p1',
        measuredAt: DateTime.now().toUtc(),
        bpSys: 120,
        bpDia: 80,
      ),
    );
    final engine = SyncEngine(
      store: InMemoryOfflineStore(),
      handlers: const {},
    );
    addTearDown(engine.dispose);
    await pumpFile(
      tester,
      authState: const AuthState(
        isSignedIn: true,
        role: AccountRole.secondary,
        permissions: AccountPermissions(canEditPatients: true),
      ),
      patients: patients,
      vitals: vitals,
      engine: engine,
      withManualRefresh: true,
    );

    await patients.save(PatientDraft(
      id: 'p1',
      fullName: 'الاسم الجديد',
      phone: '+9647701112223',
    ));
    vitals.setRow(VitalsSnapshot(
      patientId: 'p1',
      measuredAt: DateTime.now().toUtc().add(const Duration(minutes: 1)),
      bpSys: 135,
      bpDia: 85,
    ));

    await tester.tap(find.byKey(const Key('manual-refresh-button')));
    await tester.pumpAndSettle();

    expect(find.text('الاسم الجديد'), findsOneWidget);
    expect(find.text('الاسم القديم'), findsNothing);
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.at(0)).controller!.text, '135');
    expect(tester.widget<TextField>(fields.at(1)).controller!.text, '85');
  });

  testWidgets('secondary patient edit grant allows existing vitals updates',
      (tester) async {
    final vitals = _FakeVitalsRepository(
      initial: VitalsSnapshot(
        patientId: 'p1',
        measuredAt: DateTime.now().toUtc(),
        bpSys: 120,
        bpDia: 80,
        pr: 70,
        spo2: 98,
        temperature: 36.5,
      ),
    );
    await pumpFile(
      tester,
      authState: const AuthState(
        isSignedIn: true,
        role: AccountRole.secondary,
        permissions: AccountPermissions(canEditPatients: true),
      ),
      vitals: vitals,
    );

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(5));
    expect(tester.widget<TextField>(fields.at(0)).readOnly, isFalse);
    await tester.enterText(fields.at(2), '72');
    await tester.ensureVisible(find.text(save));
    await tester.tap(find.text(save));
    await tester.pumpAndSettle();

    expect(vitals.savedDrafts, hasLength(1));
    expect(vitals.savedDrafts.single.pr, 72);
  });

  testWidgets('secondary without patient edit grant keeps vitals read-only',
      (tester) async {
    final vitals = _FakeVitalsRepository(
      initial: VitalsSnapshot(
        patientId: 'p1',
        measuredAt: DateTime.now().toUtc(),
        bpSys: 120,
      ),
    );
    await pumpFile(
      tester,
      authState: const AuthState(
        isSignedIn: true,
        role: AccountRole.secondary,
      ),
      vitals: vitals,
    );

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(5));
    expect(
      tester
          .widgetList<TextField>(fields)
          .every((field) => field.readOnly),
      isTrue,
    );
    expect(find.text(save), findsNothing);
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

/// In-memory vitals fake with an optional existing measurement.
class _FakeVitalsRepository implements VitalsRepository {
  _FakeVitalsRepository({VitalsSnapshot? initial}) : _row = initial;

  VitalsSnapshot? _row;
  final List<VitalsDraft> savedDrafts = <VitalsDraft>[];

  void setRow(VitalsSnapshot? row) => _row = row;

  @override
  Future<VitalsSnapshot?> fetchForPatient(String patientId) async => _row;

  @override
  Future<VitalsSnapshot> save(VitalsDraft draft) async {
    savedDrafts.add(draft);
    _row = draft.toSnapshot();
    return _row!;
  }
}
