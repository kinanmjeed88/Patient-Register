/// Authentication use-cases behind an interface so tests can inject
/// [FakeAuthRepository] instead of the Supabase implementation.

/// The role is stored in Supabase's private account_roles table. It is never
/// accepted from the client as a role-assignment value.
enum AccountRole { admin, secondary, unknown }

extension AccountRoleX on AccountRole {
  String get value => switch (this) {
        AccountRole.admin => 'admin',
        AccountRole.secondary => 'secondary',
        AccountRole.unknown => 'unknown',
      };

  static AccountRole fromValue(Object? value) => switch (value) {
        'admin' => AccountRole.admin,
        'secondary' => AccountRole.secondary,
        _ => AccountRole.unknown,
      };

  bool get isAdmin => this == AccountRole.admin;
  bool get isSecondary => this == AccountRole.secondary;
  bool get canReadClinicData =>
      this == AccountRole.admin || this == AccountRole.secondary;

  /// Both roles may register a new patient/appointment. Existing rows remain
  /// admin-only because the secondary role is create-only for those tables.
  bool get canCreatePatients => canReadClinicData;
  bool get canCreateAppointments => canReadClinicData;
  bool get canCreateVitals => canReadClinicData;
  bool get canManageClinicData => isAdmin;
  bool get canManageAccounts => isAdmin;
  bool get canUseEchoStudio => isAdmin;
}

abstract interface class AuthRepository {
  Future<void> signIn({required String email, required String password});
  Future<void> signOut();

  /// Reads the role through a security-definer RPC. The table itself is not
  /// exposed to authenticated clients, and a missing role fails closed.
  Future<AccountRole> getCurrentRole();

  /// Changes the signed-in user's password. When [currentPassword] is supplied
  /// it is verified before [newPassword] is applied. A null current password is
  /// used only after Supabase's password-recovery flow establishes a session.
  /// [reauthenticationCode] is the nonce from Supabase's reauthentication email;
  /// it is empty until the server asks for one.
  Future<void> changePassword({
    String? currentPassword,
    String? reauthenticationCode,
    required String newPassword,
  });

  /// Sends the one-time reauthentication nonce to the signed-in user's email.
  Future<void> requestPasswordReauthentication();

  /// Sends Supabase's password-recovery email.
  Future<void> sendPasswordReset(String email);

  /// Creates a secondary account through the admin-only Edge Function. The
  /// client cannot create users directly because public signup is disabled.
  Future<void> createSecondaryAccount({
    required String email,
    required String password,
  });

  /// Emits when Supabase session/auth state changes so the UI role can refresh.
  Stream<void> get authChanges;

  bool get isSignedIn;
}
