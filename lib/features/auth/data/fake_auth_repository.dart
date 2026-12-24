import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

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
  }

  void dispose() {
    unawaited(_authChanges.close());
  }
}
