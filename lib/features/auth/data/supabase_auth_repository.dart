import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';

/// Supabase-backed implementation of [AuthRepository].
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<void> signIn({required String email, required String password}) async {
    await _client.auth.signInWithPassword(email: email, password: password);
    // A normal sign-in is not a recovery session and must cancel any pending
    // recovery redirect left by an earlier link.
    ClinicSupabase.markPasswordRecoveryHandled();
  }

  @override
  Future<void> signOut() async {
    await _client.auth.signOut();
    ClinicSupabase.markPasswordRecoveryHandled();
  }

  @override
  bool get isSignedIn => _client.auth.currentSession != null;

  @override
  Stream<void> get authChanges =>
      _client.auth.onAuthStateChange.map<void>((_) {});

  @override
  Future<AccountRole> getCurrentRole() async {
    if (!isSignedIn) return AccountRole.unknown;
    final data = await _client.rpc('current_account_role');
    return AccountRoleX.fromValue(_scalarRole(data));
  }

  @override
  Future<AccountPermissions> getCurrentPermissions() async {
    if (!isSignedIn) return AccountPermissions.none;
    final data = await _client.rpc('current_account_permissions');
    return AccountPermissions.fromJson(_unwrapRpc(data));
  }

  Object? _unwrapRpc(Object? data) {
    if (data is List && data.isNotEmpty) return _unwrapRpc(data.first);
    if (data is Map && data.containsKey('current_account_permissions')) {
      return _unwrapRpc(data['current_account_permissions']);
    }
    return data;
  }

  Object? _scalarRole(Object? data) {
    if (data is String) return data;
    if (data is List && data.isNotEmpty) return _scalarRole(data.first);
    if (data is Map) {
      if (data.containsKey('current_account_role')) {
        return _scalarRole(data['current_account_role']);
      }
      return data.isEmpty ? null : _scalarRole(data.values.first);
    }
    return null;
  }

  @override
  Future<void> changePassword({
    String? currentPassword,
    String? reauthenticationCode,
    required String newPassword,
  }) async {
    if (currentPassword != null) {
      // Normal self-service password changes are admin-only. Recovery calls
      // deliberately omit currentPassword and remain available to secondary.
      final role = await getCurrentRole();
      if (!role.isAdmin) {
        throw const AuthOperationException('not_admin');
      }
      // Verify the current password with a fresh password sign-in before
      // updating. A wrong password never reaches the update endpoint. The
      // current password is also sent to updateUser because the live project
      // enables Supabase's current-password security setting.
      final email = _client.auth.currentUser?.email;
      if (email == null) {
        throw const AuthOperationException('not_signed_in');
      }
      await _client.auth.signInWithPassword(
        email: email,
        password: currentPassword,
      );
    }
    try {
      await _client.auth.updateUser(
        UserAttributes(
          password: newPassword,
          currentPassword: currentPassword,
          nonce: reauthenticationCode,
        ),
      );
    } on AuthException catch (error) {
      switch (error.code) {
        case 'reauthentication_needed':
        case 'reauth_nonce_missing':
          throw const AuthOperationException('reauthentication_required');
        case 'reauthentication_not_valid':
        case 'otp_expired':
          throw const AuthOperationException('reauthentication_invalid');
        case 'weak_password':
          throw const AuthOperationException('weak_password');
        case 'same_password':
          throw const AuthOperationException('password_same');
        default:
          rethrow;
      }
    }
  }

  @override
  Future<void> requestPasswordReauthentication() {
    return _client.auth.reauthenticate();
  }

  @override
  Future<void> sendPasswordReset(String email) {
    return _client.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: ClinicSupabase.authRedirectUrl,
    );
  }

  @override
  Future<void> createSecondaryAccount({
    required String email,
    required String password,
    AccountPermissions permissions = AccountPermissions.defaultForNewSecondary,
  }) async {
    try {
      final response = await _client.functions.invoke(
        'create-secondary-user',
        body: {
          'email': email.trim(),
          'password': password,
          'permissions': permissions.toJson(),
        },
      );
      _throwIfErrorResponse(response.data, response.status);
    } on FunctionException catch (error) {
      // functions_client throws for non-2xx responses instead of returning a
      // FunctionResponse with an error field (in the 2.x SDK).
      throw AuthOperationException(
        _errorCode(error.status, error.details),
      );
    }
  }

  @override
  Future<List<SecondaryAccount>> listSecondaryAccounts() async {
    final data = await _invokeManageSecondaryUsers(const {});
    final rawAccounts = data is Map ? data['accounts'] : data;
    final accounts = rawAccounts is List ? rawAccounts : const [];
    return accounts.map((entry) {
      if (entry is! Map) {
        throw const AuthOperationException('unexpected');
      }
      final id = entry['id'];
      final email = entry['email'];
      final createdAt = entry['created_at'];
      if (id is! String || email is! String) {
        throw const AuthOperationException('unexpected');
      }
      return SecondaryAccount(
        id: id,
        email: email,
        createdAt: createdAt is String ? DateTime.tryParse(createdAt) : null,
        permissions: AccountPermissions.fromJson(
          entry['permissions'] ?? entry,
        ),
      );
    }).toList(growable: false);
  }

  @override
  Future<void> updateSecondaryAccountPassword({
    required String userId,
    required String newPassword,
  }) async {
    await _invokeManageSecondaryUsers({
      'action': 'update_password',
      'userId': userId,
      'password': newPassword,
    });
  }

  @override
  Future<void> updateSecondaryAccountPermissions({
    required String userId,
    required AccountPermissions permissions,
  }) async {
    await _invokeManageSecondaryUsers({
      'action': 'update_permissions',
      'userId': userId,
      'permissions': permissions.toJson(),
    });
  }

  @override
  Future<void> deleteSecondaryAccount(String userId) async {
    await _invokeManageSecondaryUsers({
      'action': 'delete',
      'userId': userId,
    });
  }

  Future<Object?> _invokeManageSecondaryUsers(
    Map<String, Object?> body,
  ) async {
    try {
      final response = await _client.functions.invoke(
        'manage-secondary-users',
        body: body,
      );
      _throwIfErrorResponse(response.data, response.status);
      return response.data;
    } on FunctionException catch (error) {
      // functions_client throws for non-2xx responses in the 2.x SDK.
      throw AuthOperationException(
        _errorCode(error.status, error.details),
      );
    }
  }

  void _throwIfErrorResponse(Object? data, int status) {
    if (data is Map && data['ok'] == false) {
      throw AuthOperationException(data['code']?.toString() ?? 'unexpected');
    }
    if (status < 200 || status >= 300) {
      throw AuthOperationException(_errorCode(status, data));
    }
  }

  String _errorCode(int status, Object? details) {
    if (details is Map && details['code'] is String) {
      return details['code'] as String;
    }
    if (status == 401) return 'not_signed_in';
    if (status == 403) return 'not_admin';
    if (status == 409) return 'email_exists';
    if (status == 400) return 'invalid_email';
    return 'unexpected';
  }
}
