import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/data/supabase_auth_repository.dart';

/// The app-wide auth repository (Supabase implementation).
/// Widget tests override it with `FakeAuthRepository`.
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => SupabaseAuthRepository(ClinicSupabase.client),
);

/// Immutable auth/role state consumed by the shell and permission-aware screens.
class AuthState {
  const AuthState({
    this.isSignedIn = false,
    this.role = AccountRole.unknown,
    this.permissions = const AccountPermissions.none,
    this.roleLoading = false,
    this.roleError = false,
  });

  final bool isSignedIn;
  final AccountRole role;
  final AccountPermissions permissions;
  final bool roleLoading;
  final bool roleError;

  AccountPermissions get effectivePermissions =>
      AccountPermissions.forRole(role, permissions);
}

/// Keeps the database-backed role in sync with Supabase auth events.
/// Unknown is deliberately fail-closed while a role is being loaded.
class AuthController extends StateNotifier<AuthState> {
  AuthController(this._repository)
      : super(AuthState(isSignedIn: _repository.isSignedIn)) {
    _subscription = _repository.authChanges.listen((_) => unawaited(refresh()));
    unawaited(refresh());
  }

  final AuthRepository _repository;
  StreamSubscription<void>? _subscription;
  int _generation = 0;

  Future<void> refresh() async {
    final generation = ++_generation;
    if (!_repository.isSignedIn) {
      state = const AuthState();
      return;
    }
    state = const AuthState(
      isSignedIn: true,
      role: AccountRole.unknown,
      roleLoading: true,
    );
    try {
      final role = await _repository.getCurrentRole();
      if (generation != _generation) return;
      var permissions = AccountPermissions.none;
      if (role.isAdmin) {
        permissions = AccountPermissions.full;
      } else if (role.isSecondary) {
        try {
          permissions = AccountPermissions.forRole(
            role,
            await _repository.getCurrentPermissions(),
          );
        } catch (_) {
          // Before migration 0009 is applied, older secondary accounts keep
          // their existing baseline and receive no new permissions. Once the
          // RPC exists, malformed/missing values still fail closed here.
          permissions = AccountPermissions.none;
        }
      }
      if (generation != _generation) return;
      state = AuthState(
        isSignedIn: true,
        role: role,
        permissions: permissions,
      );
    } catch (_) {
      if (generation != _generation) return;
      state = const AuthState(
        isSignedIn: true,
        role: AccountRole.unknown,
        roleError: true,
      );
    }
  }

  @override
  void dispose() {
    _generation++;
    _subscription?.cancel();
    super.dispose();
  }
}

final authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((ref) {
  // StateNotifierProvider disposes its notifier automatically.
  return AuthController(ref.watch(authRepositoryProvider));
});

/// Role state is fail-closed. Widget tests must explicitly override this
/// provider (or [accountRoleProvider]) instead of receiving implicit admin
/// access when Supabase is not configured.
final authUiStateProvider = Provider<AuthState>((ref) {
  if (!ClinicSupabase.isConfigured) {
    return const AuthState();
  }
  return ref.watch(authControllerProvider);
});

final accountRoleProvider = Provider<AccountRole>(
  (ref) => ref.watch(authUiStateProvider).role,
);

/// Effective permissions for the signed-in account. Administrators receive
/// all permissions; secondary accounts receive only their stored grants.
final accountPermissionsProvider = Provider<AccountPermissions>(
  (ref) => ref.watch(authUiStateProvider).effectivePermissions,
);

/// Retries role loading without requiring a configured Supabase client in
/// isolated widget tests. Production uses the same controller as the shell.
final refreshAuthStateProvider = Provider<void>((ref) {
  if (!ClinicSupabase.isConfigured) return;
  unawaited(ref.read(authControllerProvider.notifier).refresh());
});
