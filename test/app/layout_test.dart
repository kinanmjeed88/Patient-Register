import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/app/clinic_shell.dart';
import 'package:clinic_app/core/layout.dart';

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
              child: Container(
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
              child: Container(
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
              child: Container(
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
}
