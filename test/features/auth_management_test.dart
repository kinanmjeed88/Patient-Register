import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/data/fake_auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/auth/ui/account_management_screen.dart';
import 'package:clinic_app/features/auth/ui/password_screens.dart';

void main() {
  Widget wrap(
    FakeAuthRepository fake,
    AccountRole role,
    Widget child,
  ) {
    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(fake),
        authUiStateProvider.overrideWithValue(
          AuthState(isSignedIn: true, role: role),
        ),
        accountRoleProvider.overrideWithValue(role),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    );
  }

  FakeAuthRepository adminWithAccount() {
    final fake = FakeAuthRepository(
      signedIn: true,
      role: AccountRole.admin,
    );
    fake.secondaryAccounts.add(
      const SecondaryAccount(
        id: 'secondary-test-id',
        email: 'secondary@example.com',
      ),
    );
    return fake;
  }

  test('secondary self-change is blocked but recovery remains available', () async {
    final fake = FakeAuthRepository(
      signedIn: true,
      role: AccountRole.secondary,
    );

    await expectLater(
      fake.changePassword(
        currentPassword: 'old-password',
        newPassword: 'new-password',
      ),
      throwsA(
        isA<AuthOperationException>().having(
          (error) => error.code,
          'code',
          'not_admin',
        ),
      ),
    );

    // ResetPasswordScreen uses a null current password for a recovery session.
    await fake.changePassword(newPassword: 'recovered-password');
    expect(fake.lastNewPassword, 'recovered-password');
    fake.dispose();
  });

  testWidgets('secondary cannot open the normal change-password screen',
      (tester) async {
    final fake = FakeAuthRepository(
      signedIn: true,
      role: AccountRole.secondary,
    );
    await tester.pumpWidget(
      wrap(fake, AccountRole.secondary, const ChangePasswordScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text(errNoPermission), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    fake.dispose();
  });

  testWidgets('admin can open the normal change-password screen',
      (tester) async {
    final fake = FakeAuthRepository(
      signedIn: true,
      role: AccountRole.admin,
    );
    await tester.pumpWidget(
      wrap(fake, AccountRole.admin, const ChangePasswordScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text(currentPasswordLabel), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(3));
    fake.dispose();
  });

  testWidgets('admin list resets a secondary password through the repository',
      (tester) async {
    final fake = adminWithAccount();
    await tester.pumpWidget(
      wrap(fake, AccountRole.admin, const AccountManagementScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('secondary@example.com'), findsOneWidget);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(accountActions).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(changePasswordTitle));
    await tester.pumpAndSettle();

    final dialogFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(dialogFields.at(0), 'new-secondary-password');
    await tester.enterText(dialogFields.at(1), 'new-secondary-password');
    await tester.tap(
      find.widgetWithText(FilledButton, changePasswordAction),
    );
    await tester.pumpAndSettle();

    expect(fake.lastManagedUserId, 'secondary-test-id');
    expect(fake.lastManagedNewPassword, 'new-secondary-password');
    fake.dispose();
  });

  testWidgets('admin must confirm deletion and the list refreshes',
      (tester) async {
    final fake = adminWithAccount();
    await tester.pumpWidget(
      wrap(fake, AccountRole.admin, const AccountManagementScreen()),
    );
    await tester.pumpAndSettle();

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(accountActions).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(deleteSecondaryAccount));
    await tester.pumpAndSettle();

    expect(find.textContaining(deleteSecondaryAccountConfirm), findsOneWidget);
    expect(fake.lastDeletedUserId, isNull);
    await tester.tap(
      find.widgetWithText(FilledButton, deleteSecondaryAccount),
    );
    await tester.pumpAndSettle();

    expect(fake.lastDeletedUserId, 'secondary-test-id');
    expect(fake.secondaryAccounts, isEmpty);
    expect(find.text('secondary@example.com'), findsNothing);
    fake.dispose();
  });
}
