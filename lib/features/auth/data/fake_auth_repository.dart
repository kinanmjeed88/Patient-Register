import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/features/auth/data/auth_repository.dart';

/// In-memory fake for unit/widget tests (no network, no Supabase).
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.signedIn = false});

  bool signedIn;
  String? lastEmail;
  String? lastPassword;

  /// When `true`, the next [signIn] throws like Supabase does for bad
  /// credentials, then resets itself.
  bool failNextSignIn = false;

  @override
  Future<void> signIn({required String email, required String password}) async {
    lastEmail = email;
    lastPassword = password;
    if (failNextSignIn) {
      failNextSignIn = false;
      throw AuthException('Invalid login credentials');
    }
    signedIn = true;
  }

  @override
  Future<void> signOut() async {
    signedIn = false;
  }

  @override
  bool get isSignedIn => signedIn;
}
