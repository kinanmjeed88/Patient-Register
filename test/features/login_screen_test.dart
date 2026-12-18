import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/auth/data/fake_auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/auth/ui/login_screen.dart';

void main() {
  // Register Cairo before any test runs: google_fonts' system-fonts change
  // notification must not land after a test disposes its widget tree
  // ("An animation is still running even after the widget tree was disposed").
  setUpAll(() async {
    final loader = ui.FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/google_fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/google_fonts/Cairo-Bold.ttf'));
    await loader.load();
  });

  Widget wrap(FakeAuthRepository fake) => ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(fake),
        ],
        child: const MaterialApp(home: LoginScreen()),
      );

  testWidgets('empty submit shows Arabic validation errors', (tester) async {
    await tester.pumpWidget(wrap(FakeAuthRepository()));
    // Let the font-load notification fire while the tree is alive.
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.widgetWithText(FilledButton, signInAction));
    await tester.pumpAndSettle();

    String allTexts() => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .join(' | ');

    expect(find.text(emailRequired), findsOneWidget,
        reason: 'visible texts: ${allTexts()}');
    expect(find.text(passwordRequired), findsOneWidget,
        reason: 'visible texts: ${allTexts()}');

    // Drain any late system-fonts callback onto this live tree.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('failed sign-in shows the mapped Arabic message',
      (tester) async {
    final fake = FakeAuthRepository()..failNextSignIn = true;
    await tester.pumpWidget(wrap(fake));
    await tester.pump(const Duration(seconds: 1));

    await tester.enterText(find.byType(TextFormField).at(0), 'a@b.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret1');
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(find.text(errInvalidCredentials), findsOneWidget);
    expect(fake.lastEmail, 'a@b.com');

    await tester.pump(const Duration(seconds: 1));
  });
}
