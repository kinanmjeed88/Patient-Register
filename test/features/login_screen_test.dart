import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/auth/data/fake_auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/auth/ui/login_screen.dart';

void main() {
  Widget wrap(FakeAuthRepository fake) => ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(fake),
        ],
        child: const MaterialApp(home: LoginScreen()),
      );

  testWidgets('empty submit shows Arabic validation errors', (tester) async {
    await tester.pumpWidget(wrap(FakeAuthRepository()));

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
  });

  testWidgets('failed sign-in shows the mapped Arabic message',
      (tester) async {
    final fake = FakeAuthRepository()..failNextSignIn = true;
    await tester.pumpWidget(wrap(fake));

    await tester.enterText(find.byType(TextFormField).at(0), 'a@b.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret1');
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(find.text(errInvalidCredentials), findsOneWidget);
    expect(fake.lastEmail, 'a@b.com');
  });
}
