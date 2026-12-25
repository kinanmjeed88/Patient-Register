// Authentication use-cases behind an interface so tests can inject
// [FakeAuthRepository] instead of the Supabase implementation.

/// A safe, admin-visible representation of a secondary Auth account.
/// Passwords and other Auth credentials are never included.
class SecondaryAccount {
  const SecondaryAccount({
    required this.id,
    required this.email,
    this.createdAt,
    this.permissions = const AccountPermissions.none,
  });

  final String id;
  final String email;
  final DateTime? createdAt;
  final AccountPermissions permissions;

  SecondaryAccount copyWith({AccountPermissions? permissions}) =>
      SecondaryAccount(
        id: id,
        email: email,
        createdAt: createdAt,
        permissions: permissions ?? this.permissions,
      );
}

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

  /// Both roles may register a new patient/appointment. Existing-row
  /// mutations are controlled separately by [AccountPermissions] and the
  /// database grants; the baseline role never grants them implicitly.
  bool get canCreatePatients => canReadClinicData;
  bool get canCreateAppointments => canReadClinicData;
  bool get canCreateVitals => canReadClinicData;
  bool get canManageClinicData => isAdmin;
  bool get canManageAccounts => isAdmin;
  bool get canUseEchoStudio => isAdmin;
}

/// Independent, server-backed permissions granted to a secondary account.
/// The values are effective permissions: administrators always have all of
/// them, while unknown roles have none.
class AccountPermissions {
  const AccountPermissions({
    this.canEditPatients = false,
    this.canDeletePatients = false,
    this.canManageAppointments = false,
  });

  static const none = AccountPermissions();
  static const full = AccountPermissions(
    canEditPatients: true,
    canDeletePatients: true,
    canManageAppointments: true,
  );

  /// User-confirmed default for a newly created secondary account. Existing
  /// rows and fail-closed responses still use [none].
  static const defaultForNewSecondary = AccountPermissions(
    canEditPatients: true,
  );

  final bool canEditPatients;
  final bool canDeletePatients;
  final bool canManageAppointments;

  factory AccountPermissions.fromJson(Object? value) {
    if (value is! Map) return none;
    bool read(String snakeCase, String camelCase) {
      final raw = value.containsKey(snakeCase)
          ? value[snakeCase]
          : value[camelCase];
      // A malformed server response must never grant a permission.
      return raw is bool ? raw : false;
    }

    return AccountPermissions(
      canEditPatients: read('can_edit_patients', 'canEditPatients'),
      canDeletePatients: read('can_delete_patients', 'canDeletePatients'),
      canManageAppointments: read(
        'can_manage_appointments',
        'canManageAppointments',
      ),
    );
  }

  static AccountPermissions forRole(
    AccountRole role,
    AccountPermissions stored,
  ) {
    if (role.isAdmin) return full;
    return role.isSecondary ? stored : none;
  }

  Map<String, Object?> toJson() => {
        'can_edit_patients': canEditPatients,
        'can_delete_patients': canDeletePatients,
        'can_manage_appointments': canManageAppointments,
      };

  AccountPermissions copyWith({
    bool? canEditPatients,
    bool? canDeletePatients,
    bool? canManageAppointments,
  }) =>
      AccountPermissions(
        canEditPatients: canEditPatients ?? this.canEditPatients,
        canDeletePatients: canDeletePatients ?? this.canDeletePatients,
        canManageAppointments:
            canManageAppointments ?? this.canManageAppointments,
      );

  bool get isEmpty =>
      !canEditPatients && !canDeletePatients && !canManageAppointments;

  @override
  bool operator ==(Object other) =>
      other is AccountPermissions &&
      other.canEditPatients == canEditPatients &&
      other.canDeletePatients == canDeletePatients &&
      other.canManageAppointments == canManageAppointments;

  @override
  int get hashCode => Object.hash(
        canEditPatients,
        canDeletePatients,
        canManageAppointments,
      );
}

abstract interface class AuthRepository {
  Future<void> signIn({required String email, required String password});
  Future<void> signOut();

  /// Reads the role through a security-definer RPC. The table itself is not
  /// exposed to authenticated clients, and a missing role fails closed.
  Future<AccountRole> getCurrentRole();

  /// Reads only the signed-in user's secondary permissions through a
  /// security-definer RPC. Missing or malformed values fail closed.
  Future<AccountPermissions> getCurrentPermissions();

  /// Changes the signed-in admin's password. When [currentPassword] is supplied
  /// it is verified before [newPassword] is applied. Secondary accounts are
  /// rejected for this normal self-service path. A null current password is
  /// used only after Supabase's password-recovery flow establishes a session,
  /// so secondary recovery remains available.
  /// [reauthenticationCode] is the nonce from Supabase's reauthentication email;
  /// it is empty until the server asks for one.
  ///
  /// This is application-level authorization, not a replacement for Auth's
  /// server-side authorization if direct Auth API access must also be blocked.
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
    AccountPermissions permissions = AccountPermissions.defaultForNewSecondary,
  });

  /// Lists only secondary accounts. Authorization is enforced by the
  /// admin-only Edge Function; no Auth credentials are returned to Flutter.
  Future<List<SecondaryAccount>> listSecondaryAccounts();

  /// Resets a secondary account's password through the admin-only server path.
  Future<void> updateSecondaryAccountPassword({
    required String userId,
    required String newPassword,
  });

  /// Replaces the three independent permissions of a secondary account.
  /// Authorization and validation are enforced by the server function.
  Future<void> updateSecondaryAccountPermissions({
    required String userId,
    required AccountPermissions permissions,
  });

  /// Deletes a secondary Auth user through the admin-only server path.
  Future<void> deleteSecondaryAccount(String userId);

  /// Emits when Supabase session/auth state changes so the UI role can refresh.
  Stream<void> get authChanges;

  bool get isSignedIn;
}
