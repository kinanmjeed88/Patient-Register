import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:clinic_app/app/clinic_shell.dart';
import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/settings.dart';
import 'package:clinic_app/core/sheet_image_picker.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/appointments/data/fake_appointments_repository.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/appointments/ui/status_appointments_screen.dart';
import 'package:clinic_app/features/patients/data/fake_patients_repository.dart';
import 'package:clinic_app/features/patients/data/offline_patients_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/patients/ui/patient_form_screen.dart';
import 'package:clinic_app/features/prescriptions/data/fake_prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/data/offline_prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/records/data/fake_records_repository.dart';
import 'package:clinic_app/features/records/data/offline_records_repository.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';
import 'package:clinic_app/features/records/ui/record_form_screen.dart';
import 'package:clinic_app/features/prescriptions/providers/prescriptions_providers.dart';
import 'package:clinic_app/features/prescriptions/ui/prescription_form_screen.dart';
import 'package:clinic_app/features/suggestions/data/fake_suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/providers/suggestions_providers.dart';
import 'package:clinic_app/features/suggestions/ui/suggestion_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/offline/offline_stubs.dart';

void main() {
  final visitDate = DateTime.utc(2026, 12, 1, 12);

  group('age entry helpers (approved: numeric age, no DOB picker)', () {
    test('yearsBetween counts full years from the birth date', () {
      expect(
          yearsBetween(DateTime.utc(2000, 5, 10),
              today: DateTime.utc(2026, 5, 9)),
          25);
      expect(
          yearsBetween(DateTime.utc(2000, 5, 10),
              today: DateTime.utc(2026, 5, 10)),
          26);
    });

    test('dateOfBirthFromAge stores Jan 1 of the birth year (app convention)',
        () {
      expect(dateOfBirthFromAge(30, today: DateTime.utc(2026, 12, 19)),
          DateTime.utc(1996, 1, 1));
    });
  });

  group('record entry contract (fake)', () {
    test('save creates, edits and delete removes', () async {
      final repo = FakeRecordsRepository();
      final created = await repo.save(
        MedicalRecordDraft(
          patientId: 'p1',
          visitDate: visitDate,
          complaint: 'ألم',
          diagnosis: 'التهاب',
        ),
      );
      expect(created.id, isNotEmpty);
      expect((await repo.listForPatient('p1')).single.complaint, 'ألم');

      await repo.save(
        MedicalRecordDraft(
          id: created.id,
          patientId: 'p1',
          visitDate: visitDate,
          complaint: 'محدّث',
        ),
      );
      expect((await repo.listForPatient('p1')).single.complaint, 'محدّث');

      await repo.delete(created.id);
      expect(await repo.listForPatient('p1'), isEmpty);
    });
  });

  group('prescription numbering contract (fake)', () {
    test('rx numbers are per patient, growing from 1', () async {
      final repo = FakePrescriptionsRepository();
      PrescriptionDraft draft(String patientId) => PrescriptionDraft(
            patientId: patientId,
            medicalRecordId: 'r-$patientId',
            visitDate: visitDate,
            items: const [DrugItem(name: 'باراسيتامول')],
          );

      final a1 = await repo.create(draft('p1'));
      final a2 = await repo.create(draft('p1'));
      final b1 = await repo.create(draft('p2'));
      expect([a1.rxNumber, a2.rxNumber, b1.rxNumber], [1, 2, 1]);
    });
  });

  group('auto no-show roll (approved: after the day fully ends)', () {
    test('closeOverdue flips yesterday\'s unhandled rows to no_show', () async {
      final repo = FakeAppointmentsRepository(
        items: [
          AppointmentListItem(
            id: 'old',
            appointmentTime: DateTime.utc(2026, 12, 1, 10),
            endsAt: DateTime.utc(2026, 12, 1, 10, 15),
            status: 'scheduled',
            patientId: 'p1',
            patientName: 'أحمد',
            patientPhone: '07701112223',
          ),
          AppointmentListItem(
            id: 'handled',
            appointmentTime: DateTime.utc(2026, 12, 1, 11),
            endsAt: DateTime.utc(2026, 12, 1, 11, 15),
            status: 'completed',
            patientId: 'p1',
            patientName: 'أحمد',
            patientPhone: '07701112223',
          ),
        ],
      );

      await repo.closeOverdue();

      final missed = await repo.listByStatus(
        status: 'no_show',
        from: DateTime.utc(2026, 11, 30),
        to: DateTime.utc(2026, 12, 3),
      );
      expect(missed.map((a) => a.id), ['old']);
    });
  });

  group('offline queueing for the entry-screen writes', () {
    late InMemoryOfflineStore store;

    setUp(() => store = InMemoryOfflineStore());

    test('record save and delete are queued and optimistic', () async {
      final stub = StubRecords()..failNetwork = true;
      final engine = SyncEngine(store: store, handlers: {
        OfflineOpKinds.recordSave: (op) async => stub.save(
              MedicalRecordDraft.fromJson(
                  Map<String, dynamic>.from(op.payload['draft'] as Map)),
            ),
        OfflineOpKinds.recordDelete: (op) async =>
            stub.delete(op.payload['id'] as String),
      });
      final repo = OfflineRecordsRepository(stub, store, engine);

      final saved = await repo.save(
        MedicalRecordDraft(patientId: 'p1', visitDate: visitDate, complaint: 'س'),
      );
      expect((await repo.listForPatient('p1')).map((r) => r.id), [saved.id]);
      expect(store.ops.map((o) => o.kind), [OfflineOpKinds.recordSave]);

      await repo.delete(saved.id);
      expect(await repo.listForPatient('p1'), isEmpty);
      expect(store.ops.map((o) => o.kind),
          [OfflineOpKinds.recordSave, OfflineOpKinds.recordDelete]);
    });

    test('prescription create is queued with a provisional number', () async {
      final stub = StubPrescriptions()..failNetwork = true;
      final engine = SyncEngine(store: store, handlers: {
        OfflineOpKinds.prescriptionCreate: (op) async => stub.create(
              PrescriptionDraft.fromJson(
                  Map<String, dynamic>.from(op.payload['draft'] as Map)),
            ),
      });
      final repo = OfflinePrescriptionsRepository(stub, store, engine);

      final created = await repo.create(
        PrescriptionDraft(
          patientId: 'p1',
          medicalRecordId: 'r1',
          visitDate: visitDate,
          items: const [DrugItem(name: 'باراسيتامول')],
        ),
      );
      expect(created.rxNumber, 1);
      expect((await repo.listForPatient('p1')).single.rxNumber, 1);
      expect(store.ops.single.kind, OfflineOpKinds.prescriptionCreate);
    });

    test('patient delete is queued and hides the row optimistically', () async {
      final stub = StubPatients()..failNetwork = true;
      final engine = SyncEngine(store: store, handlers: {
        OfflineOpKinds.patientDelete: (op) async =>
            stub.delete(op.payload['id'] as String),
      });
      final repo = OfflinePatientsRepository(stub, store, engine);

      await repo.delete('p1');
      expect(store.ops.single.kind, OfflineOpKinds.patientDelete);
    });
  });

  group('settings + fixed error list', () {
    test('loadFrom and applySetting persist language and theme', () async {
      SharedPreferences.setMockInitialValues(
          {'app_locale': 'en', 'theme_mode': 'dark'});
      final prefs = await SharedPreferences.getInstance();
      AppSettings.loadFrom(prefs);
      expect(AppSettings.localeCode, 'en');
      expect(AppSettings.themeMode, ThemeMode.dark);

      await applySetting(localeCode: 'ar', themeMode: ThemeMode.light);
      expect(AppSettings.localeCode, 'ar');
      expect(
          (await SharedPreferences.getInstance()).getString('app_locale'), 'ar');
    });

    test('sheet image persists and validates by magic bytes', () async {
      SharedPreferences.setMockInitialValues({});
      final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1]);
      expect(isSupportedSheetImage(png), isTrue);
      expect(isSupportedSheetImage(jpeg), isTrue);
      expect(isSupportedSheetImage(Uint8List.fromList([1, 2, 3, 4])), isFalse);
      expect(isSupportedSheetImage(Uint8List(0)), isFalse);

      await applySheetImage(png);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(sheetImagePreferenceKey), isNotNull);
      AppSettings.loadFrom(prefs);
      expect(AppSettings.sheetImageBytes, png);

      await applySheetImage(null);
      expect(AppSettings.sheetImageBytes, isNull);
      expect(prefs.getString(sheetImagePreferenceKey), isNull);
    });

    test('sheet image placement persists clamped', () async {
      SharedPreferences.setMockInitialValues({});
      await applySheetImagePlacement(scale: 2, posX: 0.5, posY: 0.25);
      final prefs = await SharedPreferences.getInstance();
      expect(AppSettings.sheetImageScale, 2.0);
      expect(prefs.getDouble(sheetImageScaleKey), 2.0);
      expect(prefs.getDouble(sheetImagePosXKey), 0.5);
      expect(prefs.getDouble(sheetImagePosYKey), 0.25);

      AppSettings.loadFrom(prefs);
      expect(AppSettings.sheetImageScale, 2.0);
      expect(AppSettings.sheetImagePosX, 0.5);
      expect(AppSettings.sheetImagePosY, 0.25);

      await applySheetImagePlacement(scale: 99, posX: -1, posY: 2);
      expect(AppSettings.sheetImageScale, maxSheetImageScale);
      expect(AppSettings.sheetImagePosX, 0.0);
      expect(AppSettings.sheetImagePosY, 1.0);
      expect(clampSheetImageScale(double.nan), 1.0);
      expect(clampSheetImagePosition(double.nan), 0.0);

      // Restore defaults so later tests in this file stay deterministic.
      await applySheetImagePlacement(scale: 1, posX: 0, posY: 0);
      AppSettings.loadFrom(await SharedPreferences.getInstance());
    });

    testWidgets('settings sheet chooses and removes the sheet image',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
      );
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
            sheetImagePickerProvider.overrideWithValue(() async => png),
            sheetImageProvider.overrideWith((ref) => null),
            sheetImageScaleProvider.overrideWith((ref) => 1.0),
            sheetImagePosXProvider.overrideWith((ref) => 0.0),
            sheetImagePosYProvider.overrideWith((ref) => 0.0),
          ],
          child: MaterialApp(
            home: ClinicShell(location: '/', child: Container()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      expect(find.text(sheetImageSettingsTitle), findsOneWidget);
      expect(find.text(removeSheetImage), findsNothing);
      expect(find.text(sheetImageSizeLabel), findsNothing);

      await tester.tap(find.text(chooseSheetImage));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(removeSheetImage), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(sheetImagePreferenceKey), isNotNull);

      // Placement controls appear with the image and persist on change.
      expect(find.text(sheetImageSizeLabel), findsOneWidget);
      expect(find.text(sheetImagePosXLabel), findsOneWidget);
      expect(find.text(sheetImagePosYLabel), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(3));
      await tester.ensureVisible(find.byType(Slider).first);
      await tester.drag(find.byType(Slider).first, const Offset(120, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        (await SharedPreferences.getInstance())
            .getDouble(sheetImageScaleKey),
        greaterThan(1.0),
      );
      await tester.ensureVisible(find.text(removeSheetImage));

      await tester.tap(find.text(removeSheetImage));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(removeSheetImage), findsNothing);
      expect(prefs.getString(sheetImagePreferenceKey), isNull);

      // The sheet is swipe-dismiss-proof (so mouse drags on the sliders
      // are never stolen), so the explicit close button closes it.
      expect(find.byIcon(Icons.close), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text(sheetImageSettingsTitle), findsNothing);
    });

    test('FK and uniqueness errors map to the approved Arabic strings', () {
      expect(mapErrorToArabic(PostgrestException(code: '23503', message: 'x')),
          errHasRelatedData);
      expect(mapErrorToArabic(PostgrestException(code: '23505', message: 'x')),
          errAlreadyRegistered);
    });
  });

  group('entry screens smoke', () {
    testWidgets('record fields convert Arabic-layout typing to English',
        (tester) async {
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => context.push('/form'),
                child: const Text('open'),
              ),
            ),
          ),
          GoRoute(
            path: '/form',
            builder: (context, state) =>
                const Scaffold(body: RecordFormScreen(patientId: 'p1')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
            recordsRepositoryProvider
                .overrideWithValue(FakeRecordsRepository()),
            suggestionsRepositoryProvider
                .overrideWithValue(FakeSuggestionsRepository()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final chief = find.descendant(
        of: find.widgetWithText(SuggestionField, sheetChiefComplaintLabel),
        matching: find.byType(TextFormField),
      );
      expect(chief, findsOneWidget);
      // Arabic (101) layout keys for "Pan": ح ش ى sit on the P/a/n keys.
      // The record form accepts English input only, whatever the
      // keyboard language, so the text converts on the fly.
      await tester.enterText(chief, 'حشى');
      await tester.pump();
      expect(
        tester.widget<TextFormField>(chief).controller!.text,
        'Pan',
      );
    });

    testWidgets('record form saves through the repository', (tester) async {
      final fake = FakeRecordsRepository();
      final suggestions = FakeSuggestionsRepository();
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => context.push('/form'),
                child: const Text('open'),
              ),
            ),
          ),
          GoRoute(
            path: '/form',
            // The app renders forms inside the clinic shell's Scaffold;
            // mirror that ancestor here.
            builder: (context, state) =>
                const Scaffold(body: RecordFormScreen(patientId: 'p1')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
            recordsRepositoryProvider.overrideWithValue(fake),
            suggestionsRepositoryProvider.overrideWithValue(suggestions),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // Surface any build exception as a short message (full dumps truncate).
      void check(Object? error, String stage) {
        if (error == null) return;
        final text = '$error';
        final line = text
            .split('\n')
            .firstWhere(
              (l) =>
                  l.contains('Failed assertion') ||
                  l.contains('Exception') ||
                  l.contains('Error'),
              orElse: () => text.substring(
                  0, text.length < 200 ? text.length : 200),
            );
        fail('form $stage: $line');
      }

      check(tester.takeException(), 'build');

      // Chief complaint / PMH / PSH / examination / labs render one line
      // tall, exactly like ECG (they used to be three-line boxes). Fields
      // below the fold are scrolled into view so they get built first.
      Future<void> scrollField(String label) async {
        await tester.scrollUntilVisible(
          find.widgetWithText(SuggestionField, label),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      }

      for (final label in [
        sheetChiefComplaintLabel,
        sheetPmhLabel,
        sheetPshLabel,
        sheetExaminationLabel,
        sheetEcgLabel,
        sheetLabsLabel,
      ]) {
        await scrollField(label);
        expect(
          tester
              .widget<SuggestionField>(
                  find.widgetWithText(SuggestionField, label))
              .maxLines,
          1,
          reason: label,
        );
      }

      Future<void> scrollTo(Finder finder) async {
        await tester.scrollUntilVisible(
          finder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      }

      final examination =
          find.widgetWithText(SuggestionField, sheetExaminationLabel);
      await scrollTo(examination);
      await tester.enterText(examination, 'Chest clear');
      await scrollTo(find.text(save));
      await tester.tap(find.text(save));
      await tester.pumpAndSettle();
      check(tester.takeException(), 'save');

      expect(find.text(visitDateLabel), findsNothing); // form popped
      final saved = await fake.listForPatient('p1');
      expect(saved.single.examination, 'Chest clear');
      expect(await suggestions.suggest(SuggestionScopes.examination, 'chest'),
          ['Chest clear']);
    });

    testWidgets('status list shows the cancelled names', (tester) async {
      final fake = FakeAppointmentsRepository(
        items: [
          AppointmentListItem(
            id: 'a1',
            appointmentTime: DateTime.utc(2026, 12, 2, 10),
            endsAt: DateTime.utc(2026, 12, 2, 10, 15),
            status: 'cancelled',
            patientId: 'p1',
            patientName: 'أحمد علي',
            patientPhone: '07701112223',
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
            appointmentsRepositoryProvider.overrideWithValue(fake),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: StatusAppointmentsScreen(
                status: 'cancelled',
                period: 'month',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('أحمد علي'), findsOneWidget);
    });

    testWidgets('one written drug plus a blank line saves fine',
        (tester) async {
      final records = FakeRecordsRepository(
        byPatient: {
          'p1': [
            MedicalRecordSummary(
              id: 'r1',
              visitDate: DateTime.utc(2026, 12, 20),
            ),
          ],
        },
      );
      final prescriptions = FakePrescriptionsRepository();
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => context.push('/form'),
                child: const Text('open'),
              ),
            ),
          ),
          GoRoute(
            path: '/form',
            builder: (context, state) =>
                const Scaffold(body: PrescriptionFormScreen(patientId: 'p1')),
          ),
          GoRoute(
            path: '/patients/:pid/prescriptions/:id',
            builder: (context, state) => const Text('rx-details'),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
            recordsRepositoryProvider.overrideWithValue(records),
            prescriptionsRepositoryProvider.overrideWithValue(prescriptions),
            suggestionsRepositoryProvider
                .overrideWithValue(FakeSuggestionsRepository()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final nameField = find.descendant(
        of: find.widgetWithText(SuggestionField, drugNameLabel),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(nameField, 'panadol');
      await tester.pump();

      // The extra blank treatment line must not block the save.
      await tester.ensureVisible(find.text(addTreatment));
      await tester.tap(find.text(addTreatment));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text(save));
      await tester.tap(find.text(save));
      await tester.pumpAndSettle();

      expect(find.text(atLeastOneDrug), findsNothing);
      final saved = await prescriptions.listForPatient('p1');
      expect(saved, hasLength(1));
      expect(saved.single.items, hasLength(1));
      expect(saved.single.items.single.name, 'Panadol');
    });

    testWidgets('prescription note is one line and Arabic on Windows',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final records = FakeRecordsRepository(
          byPatient: {
            'p1': [
              MedicalRecordSummary(
                id: 'r1',
                visitDate: DateTime.utc(2026, 12, 20),
              ),
            ],
          },
        );
        final router = GoRouter(
          initialLocation: '/home',
          routes: [
            GoRoute(
              path: '/home',
              builder: (context, state) => Scaffold(
                body: TextButton(
                  onPressed: () => context.push('/form'),
                  child: const Text('open'),
                ),
              ),
            ),
            GoRoute(
              path: '/form',
              builder: (context, state) => const Scaffold(
                  body: PrescriptionFormScreen(patientId: 'p1')),
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authUiStateProvider.overrideWithValue(
                const AuthState(isSignedIn: true, role: AccountRole.admin),
              ),
              recordsRepositoryProvider.overrideWithValue(records),
              prescriptionsRepositoryProvider
                  .overrideWithValue(FakePrescriptionsRepository()),
              suggestionsRepositoryProvider
                  .overrideWithValue(FakeSuggestionsRepository()),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        final noteFieldWidget =
            find.widgetWithText(SuggestionField, drugNoteLabel);
        await tester.scrollUntilVisible(
          noteFieldWidget,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // Same one-line rectangle as the drug-name field.
        expect(tester.widget<SuggestionField>(noteFieldWidget).maxLines, 1);
        final noteTextField = find.descendant(
          of: noteFieldWidget,
          matching: find.byType(TextFormField),
        );

        // On Windows the note is always Arabic: English-layout keys
        // h (ا) + g (ل) land as Arabic letters.
        await tester.enterText(noteTextField, 'hg');
        await tester.pump();
        expect(
          tester.widget<TextFormField>(noteTextField).controller!.text,
          'ال',
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    // ---- Audit: patient form carries vitals under personal info ----

    Finder vitalField(int index) => find.byType(TextField).at(4 + index);

    Future<void> enterVital(
        WidgetTester tester, int index, String value) async {
      await tester.ensureVisible(vitalField(index));
      await tester.enterText(vitalField(index), value);
      await tester.pump();
    }

    Future<void> pumpPatientForm(
      WidgetTester tester, {
      required FakePatientsRepository patients,
      required _FakeVitalsRepository vitals,
      String? patientId,
      AuthState? authState,
    }) async {
      // Tall surface: the whole form (personal info + vitals + save)
      // fits without scrolling, like the real phone/desktop windows.
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => context.push('/form'),
                child: const Text('open'),
              ),
            ),
          ),
          GoRoute(
            path: '/form',
            builder: (context, state) => Scaffold(
              body: PatientFormScreen(patientId: patientId),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              authState ??
                  const AuthState(
                    isSignedIn: true,
                    role: AccountRole.admin,
                  ),
            ),
            patientsRepositoryProvider.overrideWithValue(patients),
            vitalsRepositoryProvider.overrideWithValue(vitals),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('new patient saves vitals entered under personal info',
        (tester) async {
      final patients = FakePatientsRepository();
      final vitals = _FakeVitalsRepository();
      await pumpPatientForm(tester, patients: patients, vitals: vitals);

      await tester.enterText(
          find.widgetWithText(TextFormField, fullNameLabel), 'Test Patient');
      await tester.enterText(
          find.widgetWithText(TextFormField, phoneLabel), '07701112223');
      await enterVital(tester, 0, '120');
      await enterVital(tester, 1, '80');
      await enterVital(tester, 2, '72');
      await enterVital(tester, 3, '98');
      await enterVital(tester, 4, '36.5');

      await tester.ensureVisible(find.text(save));
      await tester.tap(find.text(save));
      await tester.pumpAndSettle();

      expect(await patients.list(), hasLength(1));
      expect(vitals.savedDrafts, hasLength(1));
      final draft = vitals.savedDrafts.single;
      expect(draft.bpSys, 120);
      expect(draft.bpDia, 80);
      expect(draft.pr, 72);
      expect(draft.spo2, 98);
      expect(draft.temperature, 36.5);
      expect(draft.patientId, isNotEmpty);
    });

    testWidgets('edited patient seeds vitals and only resaves on change',
        (tester) async {
      final patients = FakePatientsRepository(
        records: const [
          PatientDetails(
            id: 'p1',
            fullName: 'Test Patient',
            phone: '+9647701112223',
            isActive: true,
          ),
        ],
      );
      final vitals = _FakeVitalsRepository({
        'p1': VitalsSnapshot(
          patientId: 'p1',
          measuredAt: DateTime.now().toUtc(),
          bpSys: 120,
          bpDia: 80,
          pr: 70,
          spo2: 98,
          temperature: 36.5,
        ),
      });
      await pumpPatientForm(tester,
          patients: patients, vitals: vitals, patientId: 'p1');

      String fieldText(int index) =>
          tester.widget<TextField>(vitalField(index)).controller!.text;
      expect(fieldText(0), '120');
      expect(fieldText(1), '80');
      expect(fieldText(4), '36.5');

      // Saving without touching vitals must not refresh the measurement.
      await tester.scrollUntilVisible(
        find.text(save),
        200,
        scrollable: find
            .ancestor(of: find.text(save), matching: find.byType(Scrollable))
            .first,
      );
      await tester.tap(find.text(save));
      await tester.pumpAndSettle();
      expect(vitals.savedDrafts, isEmpty);

      // Reopen, change PR only, save: exactly one vitals write.
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await enterVital(tester, 2, '72');
      await tester.scrollUntilVisible(
        find.text(save),
        200,
        scrollable: find
            .ancestor(of: find.text(save), matching: find.byType(Scrollable))
            .first,
      );
      await tester.tap(find.text(save));
      await tester.pumpAndSettle();
      expect(vitals.savedDrafts, hasLength(1));
      expect(vitals.savedDrafts.single.pr, 72);
      expect(vitals.savedDrafts.single.bpSys, 120);
    });

    testWidgets('secondary patient edit grant saves vitals in patient form',
        (tester) async {
      final patients = FakePatientsRepository(
        records: const [
          PatientDetails(
            id: 'p1',
            fullName: 'Test Patient',
            phone: '+9647701112223',
            isActive: true,
          ),
        ],
      );
      final vitals = _FakeVitalsRepository({
        'p1': VitalsSnapshot(
          patientId: 'p1',
          measuredAt: DateTime.now().toUtc(),
          bpSys: 120,
          bpDia: 80,
          pr: 70,
          spo2: 98,
          temperature: 36.5,
        ),
      });
      await pumpPatientForm(
        tester,
        patients: patients,
        vitals: vitals,
        patientId: 'p1',
        authState: const AuthState(
          isSignedIn: true,
          role: AccountRole.secondary,
          permissions: AccountPermissions(canEditPatients: true),
        ),
      );

      expect(tester.widget<TextField>(vitalField(0)).readOnly, isFalse);
      await enterVital(tester, 2, '72');
      await tester.scrollUntilVisible(
        find.text(save),
        200,
        scrollable: find
            .ancestor(of: find.text(save), matching: find.byType(Scrollable))
            .first,
      );
      await tester.tap(find.text(save));
      await tester.pumpAndSettle();

      expect(vitals.savedDrafts, hasLength(1));
      expect(vitals.savedDrafts.single.pr, 72);
    });

    // ---- Audit: prescription save scenarios ----

    Future<FakePrescriptionsRepository> pumpRxForm(
      WidgetTester tester, {
      FakePrescriptionsRepository? prescriptions,
      PrescriptionSummary? existing,
    }) async {
      final fake = prescriptions ?? FakePrescriptionsRepository();
      final records = FakeRecordsRepository(
        byPatient: {
          'p1': [
            MedicalRecordSummary(
              id: 'r1',
              visitDate: DateTime.utc(2026, 12, 20),
            ),
          ],
        },
      );
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => context.push('/form'),
                child: const Text('open'),
              ),
            ),
          ),
          GoRoute(
            path: '/form',
            builder: (context, state) => Scaffold(
              body: PrescriptionFormScreen(
                  patientId: 'p1', existing: existing),
            ),
          ),
          GoRoute(
            path: '/patients/:pid/prescriptions/:id',
            builder: (context, state) => const Text('rx-details'),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
            recordsRepositoryProvider.overrideWithValue(records),
            prescriptionsRepositoryProvider.overrideWithValue(fake),
            suggestionsRepositoryProvider
                .overrideWithValue(FakeSuggestionsRepository()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return fake;
    }

    Finder drugNameField(int line) => find.descendant(
          of: find.widgetWithText(SuggestionField, drugNameLabel).at(line),
          matching: find.byType(TextFormField),
        );

    Future<void> saveRx(WidgetTester tester) async {
      await tester.ensureVisible(find.text(save));
      await tester.tap(find.text(save));
      await tester.pumpAndSettle();
    }

    testWidgets('two written drugs save together', (tester) async {
      final fake = await pumpRxForm(tester);
      await tester.enterText(drugNameField(0), 'panadol');
      await tester.ensureVisible(find.text(addTreatment));
      await tester.tap(find.text(addTreatment));
      await tester.pumpAndSettle();
      await tester.enterText(drugNameField(1), 'aspirin 100');
      await saveRx(tester);

      final saved = await fake.listForPatient('p1');
      expect(saved.single.items.map((i) => i.name), ['Panadol', 'Aspirin 100']);
    });

    testWidgets('editing an existing drug saves the change', (tester) async {
      final existing = PrescriptionSummary(
        id: 'rx1',
        rxNumber: 1,
        visitDate: DateTime.utc(2026, 12, 20),
        medicalRecordId: 'r1',
        items: const [DrugItem(name: 'Oldname')],
      );
      final fake = await pumpRxForm(
        tester,
        prescriptions: FakePrescriptionsRepository(byPatient: {
          'p1': [existing],
        }),
        existing: existing,
      );
      await tester.enterText(drugNameField(0), 'newname');
      await saveRx(tester);

      final saved = await fake.listForPatient('p1');
      expect(saved, hasLength(1));
      expect(saved.single.items.single.name, 'Newname');
      expect(find.text(atLeastOneDrug), findsNothing);
    });

    testWidgets('deleting one of two drugs saves the remaining one',
        (tester) async {
      final fake = await pumpRxForm(tester);
      await tester.enterText(drugNameField(0), 'panadol');
      await tester.ensureVisible(find.text(addTreatment));
      await tester.tap(find.text(addTreatment));
      await tester.pumpAndSettle();
      await tester.enterText(drugNameField(1), 'aspirin');
      await tester.pump();

      await tester.ensureVisible(
          find.byIcon(Icons.remove_circle_outline).last);
      await tester.tap(find.byIcon(Icons.remove_circle_outline).last);
      await tester.pumpAndSettle();

      await saveRx(tester);
      final saved = await fake.listForPatient('p1');
      expect(saved.single.items, hasLength(1));
      expect(saved.single.items.single.name, 'Panadol');
    });
  });
}

/// Storing vitals fake for the audit tests (records every saved draft).
class _FakeVitalsRepository implements VitalsRepository {
  _FakeVitalsRepository([Map<String, VitalsSnapshot>? seed])
      : _rows = {...?seed};

  final Map<String, VitalsSnapshot> _rows;
  final List<VitalsDraft> savedDrafts = [];

  @override
  Future<VitalsSnapshot?> fetchForPatient(String patientId) async =>
      _rows[patientId];

  @override
  Future<VitalsSnapshot> save(VitalsDraft draft) async {
    savedDrafts.add(draft);
    final snapshot = draft.toSnapshot();
    _rows[draft.patientId] = snapshot;
    return snapshot;
  }
}
