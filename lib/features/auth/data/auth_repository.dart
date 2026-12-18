/// Authentication use-cases behind an interface so tests can inject
/// [FakeAuthRepository] instead of the Supabase implementation.
abstract interface class AuthRepository {
  Future<void> signIn({required String email, required String password});
  Future<void> signOut();
  bool get isSignedIn;
}
