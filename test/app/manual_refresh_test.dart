import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/app/clinic_shell.dart';
import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/errors.dart' show errUnexpected;
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/patients/data/fake_patients_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/patients/ui/patients_list_screen.dart';

import '../core/offline/offline_stubs.dart';

void main() {
  ProviderScope shell({
    required String location,
    required Widget child,
    required List<Override> overrides,
  }) {
    return ProviderScope(
      overrides: [
        authUiStateProvider.overrideWithValue(
          const AuthState(isSignedIn: true, role: AccountRole.admin),
        ),
        ...overrides,
      ],
      child: MaterialApp(
        home: ClinicShell(location: location, child: child),
      ),
    );
  }

  testWidgets('manual refresh flushes writes and reloads visible data',
      (tester) async {
    final store = InMemoryOfflineStore();
    await store.enqueue(PendingOp(
      id: 'op-1',
      kind: 'test_write',
      payload: const {},
      createdAt: DateTime.utc(2026, 12, 24),
    ));
    var handled = 0;
    final engine = SyncEngine(
      store: store,
      handlers: {
        'test_write': (op) async {
          handled += 1;
        },
      },
    );
    addTearDown(engine.dispose);
    final patients = FakePatientsRepository(
      records: const [
        PatientDetails(
          id: 'p1',
          fullName: 'أحمد علي',
          phone: '+9647701112223',
          isActive: true,
        ),
      ],
    );

    await tester.pumpWidget(
      shell(
        location: '/',
        overrides: [
          syncEngineProvider.overrideWithValue(engine),
          patientsRepositoryProvider.overrideWithValue(patients),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final async = ref.watch(patientsSearchProvider(''));
            return async.when(
              loading: () => const Text('loading'),
              error: (e, _) => const Text('error'),
              data: (rows) => Text('patients:${rows.length}'),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final callsBeforeRefresh = patients.listCalls;
    expect(callsBeforeRefresh, greaterThan(0));

    await tester.tap(find.byKey(const Key('manual-refresh-button')));
    await tester.pumpAndSettle();

    expect(handled, 1);
    expect(store.ops, isEmpty);
    expect(patients.listCalls, greaterThan(callsBeforeRefresh));
  });

  testWidgets('manual refresh displays fresh server vitals',
      (tester) async {
    final store = InMemoryOfflineStore();
    final engine = SyncEngine(store: store, handlers: const {});
    addTearDown(engine.dispose);
    final vitals = _MutableVitalsRepository(
      VitalsSnapshot(
        patientId: 'p1',
        measuredAt: DateTime.utc(2026, 12, 24, 10),
        bpSys: 120,
        bpDia: 80,
      ),
    );

    await tester.pumpWidget(
      shell(
        location: '/',
        overrides: [
          syncEngineProvider.overrideWithValue(engine),
          vitalsRepositoryProvider.overrideWithValue(vitals),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final async = ref.watch(patientVitalsProvider('p1'));
            return async.when(
              loading: () => const Text('vitals loading'),
              error: (e, _) => const Text('vitals error'),
              data: (row) => Text('bp:${row?.bpSys ?? 0}'),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('bp:120'), findsOneWidget);

    vitals.row = VitalsSnapshot(
      patientId: 'p1',
      measuredAt: DateTime.utc(2026, 12, 24, 11),
      bpSys: 135,
      bpDia: 85,
    );
    await tester.tap(find.byKey(const Key('manual-refresh-button')));
    await tester.pumpAndSettle();

    expect(find.text('bp:135'), findsOneWidget);
    expect(vitals.fetchCalls, 2);
  });

  testWidgets('manual refresh reloads the paginated patients list',
      (tester) async {
    final store = InMemoryOfflineStore();
    final engine = SyncEngine(store: store, handlers: const {});
    addTearDown(engine.dispose);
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

    await tester.pumpWidget(
      shell(
        location: '/patients',
        overrides: [
          syncEngineProvider.overrideWithValue(engine),
          patientsRepositoryProvider.overrideWithValue(patients),
        ],
        child: const PatientsListScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('الاسم القديم'), findsOneWidget);

    await patients.save(PatientDraft(
      id: 'p1',
      fullName: 'الاسم الجديد',
      phone: '+9647701112223',
    ));
    await tester.tap(find.byKey(const Key('manual-refresh-button')));
    await tester.pumpAndSettle();

    expect(find.text('الاسم الجديد'), findsOneWidget);
    expect(find.text('الاسم القديم'), findsNothing);
  });

  testWidgets('manual refresh does not report success before server read',
      (tester) async {
    final store = InMemoryOfflineStore();
    final engine = SyncEngine(store: store, handlers: const {});
    addTearDown(engine.dispose);
    final vitals = _MutableVitalsRepository(
      VitalsSnapshot(
        patientId: 'p1',
        measuredAt: DateTime.utc(2026, 12, 24, 10),
        bpSys: 120,
      ),
    );

    await tester.pumpWidget(
      shell(
        location: '/',
        overrides: [
          syncEngineProvider.overrideWithValue(engine),
          vitalsRepositoryProvider.overrideWithValue(vitals),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final async = ref.watch(patientVitalsProvider('p1'));
            return async.when(
              loading: () => const Text('vitals loading'),
              error: (e, _) => const Text('vitals error'),
              data: (row) => Text('bp:${row?.bpSys ?? 0}'),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    vitals.delayNextFetch();
    vitals.row = VitalsSnapshot(
      patientId: 'p1',
      measuredAt: DateTime.utc(2026, 12, 24, 11),
      bpSys: 140,
    );
    await tester.tap(find.byKey(const Key('manual-refresh-button')));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(vitals.fetchCalls, 2);
    expect(find.text(syncDone), findsNothing);

    vitals.releaseFetch();
    await tester.pumpAndSettle();
    expect(find.text('bp:140'), findsOneWidget);
    expect(find.text(syncDone), findsOneWidget);
  });

  testWidgets('manual refresh does not hide a patients list read error',
      (tester) async {
    final store = InMemoryOfflineStore();
    final engine = SyncEngine(store: store, handlers: const {});
    addTearDown(engine.dispose);
    final patients = _FailOncePatientsRepository();

    await tester.pumpWidget(
      shell(
        location: '/patients',
        overrides: [
          syncEngineProvider.overrideWithValue(engine),
          patientsRepositoryProvider.overrideWithValue(patients),
        ],
        child: const PatientsListScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('manual-refresh-button')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));

    expect(find.text(syncDone), findsNothing);
    expect(find.text(errUnexpected), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const Key('manual-refresh-button')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
  });

  testWidgets('manual refresh is hidden on forms and Echo routes',
      (tester) async {
    for (final location in [
      '/patients/new',
      '/patients/p1/edit',
      '/patients/p1/records/new',
      '/patients/p1/echo-studio',
    ]) {
      await tester.pumpWidget(
        shell(
          location: location,
          overrides: const [],
          child: const SizedBox(),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('manual-refresh-button')),
        findsNothing,
        reason: 'refresh should not replace form/Echo content at $location',
      );
    }
  });
}

class _FailOncePatientsRepository extends FakePatientsRepository {
  _FailOncePatientsRepository()
      : super(
          records: const [
            PatientDetails(
              id: 'p1',
              fullName: 'مريض تجريبي',
              phone: '+9647701112223',
              isActive: true,
            ),
          ],
        );

  int _listAttempts = 0;

  @override
  Future<List<PatientSummary>> list({
    String query = '',
    bool includeInactive = false,
    int offset = 0,
    int limit = 20,
  }) async {
    _listAttempts += 1;
    if (_listAttempts == 2) throw StateError('server read failed');
    return super.list(
      query: query,
      includeInactive: includeInactive,
      offset: offset,
      limit: limit,
    );
  }
}

class _MutableVitalsRepository implements VitalsRepository {
  _MutableVitalsRepository(this.row);

  VitalsSnapshot? row;
  int fetchCalls = 0;
  Completer<void>? _fetchGate;

  void delayNextFetch() => _fetchGate = Completer<void>();

  void releaseFetch() {
    final gate = _fetchGate;
    _fetchGate = null;
    gate?.complete();
  }

  @override
  Future<VitalsSnapshot?> fetchForPatient(String patientId) async {
    fetchCalls += 1;
    final gate = _fetchGate;
    if (gate != null) await gate.future;
    return row;
  }

  @override
  Future<VitalsSnapshot> save(VitalsDraft draft) async {
    row = draft.toSnapshot();
    return row!;
  }
}
