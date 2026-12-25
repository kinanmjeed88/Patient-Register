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
    Widget child, [
    AccountPermissions permissions = const AccountPermissions.none,
  ]) {
    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(fake),
        authUiStateProvider.overrideWithValue(
          AuthState(
            isSignedIn: true,
            role: role,
            permissions: permissions,
          ),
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
    await tester.ensureVisible(find.byTooltip(accountActions).first);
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

  test('permission JSON is independent and malformed values fail closed', () {
    final permissions = AccountPermissions.fromJson({
      'can_edit_patients': true,
      'can_delete_patients': false,
      'can_manage_appointments': true,
    });
    expect(permissions.canEditPatients, isTrue);
    expect(permissions.canDeletePatients, isFalse);
    expect(permissions.canManageAppointments, isTrue);

    expect(
      AccountPermissions.fromJson({
        'can_edit_patients': 'true',
        'can_delete_patients': 1,
        'can_manage_appointments': null,
      }),
      AccountPermissions.none,
    );
    expect(
      AccountPermissions.forRole(AccountRole.admin, AccountPermissions.none),
      AccountPermissions.full,
    );
    expect(
      AccountPermissions.forRole(AccountRole.unknown, AccountPermissions.full),
      AccountPermissions.none,
    );
  });

  test('permission RPC failure fails closed on every refresh', () async {
    final fake = FakeAuthRepository(
      signedIn: true,
      role: AccountRole.secondary,
      currentPermissions: AccountPermissions.full,
      failPermissionsFetch: true,
    );
    final controller = AuthController(fake);
    await controller.refresh();

    expect(controller.state.role, AccountRole.secondary);
    expect(controller.state.effectivePermissions, AccountPermissions.none);
    controller.dispose();
    fake.dispose();
  });

  testWidgets('new secondary form defaults to edit patient only',
      (tester) async {
    final fake = FakeAuthRepository(
      signedIn: true,
      role: AccountRole.admin,
    );
    await tester.pumpWidget(
      wrap(fake, AccountRole.admin, const AccountManagementScreen()),
    );
    await tester.pumpAndSettle();

    final tiles = tester
        .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
        .toList();
    expect(tiles, hasLength(3));
    expect(tiles[0].value, isTrue);
    expect(tiles[1].value, isFalse);
    expect(tiles[2].value, isFalse);
    fake.dispose();
  });

  testWidgets('permission editor keeps the three switches independent',
      (tester) async {
    var value = AccountPermissions.none;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SecondaryPermissionsEditor(
              value: value,
              onChanged: (next) => setState(() => value = next),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text(permissionEditPatient));
    await tester.pump();
    expect(value.canEditPatients, isTrue);
    expect(value.canDeletePatients, isFalse);
    expect(value.canManageAppointments, isFalse);

    await tester.tap(find.text(permissionDeletePatient));
    await tester.pump();
    expect(value.canEditPatients, isTrue);
    expect(value.canDeletePatients, isTrue);
    expect(value.canManageAppointments, isFalse);

    await tester.tap(find.text(permissionManageAppointments));
    await tester.pump();
    expect(value.canManageAppointments, isTrue);

    await tester.tap(find.text(permissionEditPatient));
    await tester.pump();
    expect(value.canEditPatients, isFalse);
    expect(value.canDeletePatients, isTrue);
    expect(value.canManageAppointments, isTrue);
  });

  testWidgets('admin can edit only the selected account permissions',
      (tester) async {
    final fake = adminWithAccount();
    await tester.pumpWidget(
      wrap(fake, AccountRole.admin, const AccountManagementScreen()),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byTooltip(accountActions).first);
    await tester.tap(find.byTooltip(accountActions).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(editAccountPermissions));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(permissionDeletePatient),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.widgetWithText(FilledButton, savePermissionsAction),
    );
    await tester.pumpAndSettle();

    expect(fake.lastManagedUserId, 'secondary-test-id');
    expect(fake.lastManagedPermissions?.canEditPatients, isFalse);
    expect(fake.lastManagedPermissions?.canDeletePatients, isTrue);
    expect(fake.lastManagedPermissions?.canManageAppointments, isFalse);
    fake.dispose();
  });

  testWidgets('admin must confirm deletion and the list refreshes',
      (tester) async {
    final fake = adminWithAccount();
    await tester.pumpWidget(
      wrap(fake, AccountRole.admin, const AccountManagementScreen()),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byTooltip(accountActions).first);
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
