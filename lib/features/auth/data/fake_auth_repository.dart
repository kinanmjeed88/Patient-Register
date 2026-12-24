import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';

/// In-memory fake for unit/widget tests (no network, no Supabase).
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.signedIn = false, this.role = AccountRole.unknown});

  bool signedIn;
  AccountRole role;
  String? lastEmail;
  String? lastPassword;
  String? lastCurrentPassword;
  String? lastReauthenticationCode;
  String? lastNewPassword;
  int reauthenticationRequests = 0;
  String? lastResetEmail;
  String? lastCreatedEmail;
  String? lastCreatedPassword;
  final List<SecondaryAccount> secondaryAccounts = [];
  String? lastManagedUserId;
  String? lastManagedNewPassword;
  String? lastDeletedUserId;
  bool failNextAccountList = false;
  bool failNextManagedAccountUpdate = false;
  bool failNextAccountDeletion = false;

  /// When `true`, the next [signIn] throws like Supabase does for bad
  /// credentials, then resets itself.
  bool failNextSignIn = false;
  bool failNextRoleFetch = false;
  bool failNextPasswordChange = false;
  bool failNextReauthenticationRequest = false;
  bool failNextAccountCreation = false;

  final _authChanges = StreamController<void>.broadcast();

  @override
  Stream<void> get authChanges => _authChanges.stream;

  @override
  Future<void> signIn({required String email, required String password}) async {
    lastEmail = email;
    lastPassword = password;
    if (failNextSignIn) {
      failNextSignIn = false;
      throw AuthException('Invalid login credentials');
    }
    signedIn = true;
    _authChanges.add(null);
  }

  @override
  Future<void> signOut() async {
    signedIn = false;
    _authChanges.add(null);
  }

  @override
  bool get isSignedIn => signedIn;

  @override
  Future<AccountRole> getCurrentRole() async {
    if (failNextRoleFetch) {
      failNextRoleFetch = false;
      throw AuthException('role lookup failed');
    }
    return signedIn ? role : AccountRole.unknown;
  }

  @override
  Future<void> changePassword({
    String? currentPassword,
    String? reauthenticationCode,
    required String newPassword,
  }) async {
    // Normal self-service password changes are admin-only. A null current
    // password denotes the recovery flow and remains available to secondary.
    if (currentPassword != null && (!signedIn || !role.isAdmin)) {
      throw AuthOperationException('not_admin');
    }
    if (failNextPasswordChange) {
      failNextPasswordChange = false;
      throw AuthException('password update failed');
    }
    lastCurrentPassword = currentPassword;
    lastReauthenticationCode = reauthenticationCode;
    lastNewPassword = newPassword;
  }

  @override
  Future<void> requestPasswordReauthentication() async {
    if (failNextReauthenticationRequest) {
      failNextReauthenticationRequest = false;
      throw AuthException('reauthentication email failed');
    }
    reauthenticationRequests += 1;
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    lastResetEmail = email.trim();
  }

  @override
  Future<void> createSecondaryAccount({
    required String email,
    required String password,
  }) async {
    if (failNextAccountCreation) {
      failNextAccountCreation = false;
      throw AuthException('account creation failed');
    }
    lastCreatedEmail = email.trim();
    lastCreatedPassword = password;
    secondaryAccounts.add(
      SecondaryAccount(
        id: 'fake-secondary-${secondaryAccounts.length + 1}',
        email: lastCreatedEmail!,
        createdAt: DateTime.utc(2026),
      ),
    );
  }

  @override
  Future<List<SecondaryAccount>> listSecondaryAccounts() async {
    _requireAdmin();
    if (failNextAccountList) {
      failNextAccountList = false;
      throw AuthOperationException('unexpected');
    }
    return List<SecondaryAccount>.unmodifiable(secondaryAccounts);
  }

  @override
  Future<void> updateSecondaryAccountPassword({
    required String userId,
    required String newPassword,
  }) async {
    _requireAdmin();
    if (failNextManagedAccountUpdate) {
      failNextManagedAccountUpdate = false;
      throw AuthOperationException('unexpected');
    }
    lastManagedUserId = userId;
    lastManagedNewPassword = newPassword;
  }

  @override
  Future<void> deleteSecondaryAccount(String userId) async {
    _requireAdmin();
    if (failNextAccountDeletion) {
      failNextAccountDeletion = false;
      throw AuthOperationException('unexpected');
    }
    lastDeletedUserId = userId;
    secondaryAccounts.removeWhere((account) => account.id == userId);
  }

  void _requireAdmin() {
    if (!signedIn || !role.isAdmin) {
      throw AuthOperationException('not_admin');
    }
  }

  void dispose() {
    unawaited(_authChanges.close());
  }
}
