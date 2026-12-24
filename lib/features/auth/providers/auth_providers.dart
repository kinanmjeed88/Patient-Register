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
    this.roleLoading = false,
    this.roleError = false,
  });

  final bool isSignedIn;
  final AccountRole role;
  final bool roleLoading;
  final bool roleError;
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
      state = AuthState(isSignedIn: true, role: role);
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

/// Retries role loading without requiring a configured Supabase client in
/// isolated widget tests. Production uses the same controller as the shell.
final refreshAuthStateProvider = Provider<void>((ref) {
  if (!ClinicSupabase.isConfigured) return;
  unawaited(ref.read(authControllerProvider.notifier).refresh());
});
