import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/app/clinic_shell.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/layout.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';

void main() {
  group('adaptive layout (Windows/desktop polish 2026-12-20)', () {
    testWidgets('CenteredContent caps the content width on wide windows',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CenteredContent(
              maxWidth: 600,
              child: SizedBox(
                key: const Key('probe'),
                width: 1200,
                height: 10,
              ),
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byKey(const Key('probe'))).width, 600);
    });

    testWidgets('CenteredContent passes phone widths through', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CenteredContent(
              maxWidth: 600,
              child: SizedBox(
                key: const Key('probe'),
                width: 360,
                height: 10,
              ),
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byKey(const Key('probe'))).width, 360);
    });

    testWidgets('wide windows use the navigation rail', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
          ],
          child: MaterialApp(
            home: ClinicShell(
              location: '/',
              child: Container(key: const Key('page')),
            ),
          ),
        ),
      );

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    });

    testWidgets('phones use the bottom navigation bar', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
          ],
          child: MaterialApp(
            home: ClinicShell(
              location: '/',
              child: Container(key: const Key('page')),
            ),
          ),
        ),
      );

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
    });

    testWidgets('detail content is capped at the detail max width',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CenteredContent(
              maxWidth: kDetailMaxWidth,
              child: SizedBox(
                key: const Key('probe'),
                width: 1300,
                height: 10,
              ),
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byKey(const Key('probe'))).width,
          kDetailMaxWidth);
    });
  });

    testWidgets('the shell keeps screen actions and adds a separate refresh button',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var tapped = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
          ],
          child: MaterialApp(
            home: ClinicShell(
              location: '/patients',
              child: Scaffold(
                floatingActionButton: FloatingActionButton.extended(
                  onPressed: () => tapped = true,
                  label: const Text('screen action'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The screen action remains available beside the shell's refresh FAB.
      expect(find.byType(FloatingActionButton), findsNWidgets(2));
      expect(find.byKey(const Key('manual-refresh-button')), findsOneWidget);
      final screenActionFab = find.ancestor(
        of: find.text('screen action'),
        matching: find.byType(FloatingActionButton),
      );
      expect(screenActionFab, findsOneWidget);
      expect(
        tester
            .getRect(find.byKey(const Key('manual-refresh-button')))
            .overlaps(tester.getRect(screenActionFab)),
        isFalse,
      );
      await tester.tap(find.text('screen action'));
      expect(tapped, isTrue);
    });

    testWidgets('admin retains the account management route', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
          ],
          child: MaterialApp(
            home: ClinicShell(
              location: '/accounts',
              child: const Text('account page'),
            ),
          ),
        ),
      );

      expect(find.text('account page'), findsOneWidget);
      expect(find.text(errNoPermission), findsNothing);
    });

    testWidgets('Echo destination pushes over the shell so back returns',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/echo-studio',
            builder: (ctx, st) => const Scaffold(body: Text('echo page')),
          ),
          ShellRoute(
            builder: (context, state, child) =>
                ClinicShell(location: state.matchedLocation, child: child),
            routes: [
              GoRoute(
                path: '/',
                builder: (ctx, st) => const Text('home page'),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUiStateProvider.overrideWithValue(
              const AuthState(isSignedIn: true, role: AccountRole.admin),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('home page'), findsOneWidget);

      await tester.tap(find.text(navEcho));
      await tester.pumpAndSettle();
      expect(find.text('echo page'), findsOneWidget);
      expect(find.text('home page'), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('echo page'), findsNothing);
      expect(find.text('home page'), findsOneWidget);
    });
}
