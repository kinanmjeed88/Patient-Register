import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/app/clinic_shell.dart';
import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/patients/data/fake_patients_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';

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
