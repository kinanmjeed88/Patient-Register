import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/auth/ui/login_screen.dart';
import 'package:clinic_app/features/dashboard/ui/dashboard_screen.dart';
import 'package:clinic_app/app/clinic_shell.dart';

/// Re-evaluates go_router redirects whenever the Supabase session changes.
class AuthSessionNotifier extends ChangeNotifier {
  AuthSessionNotifier(SupabaseClient client) {
    _subscription =
        client.auth.onAuthStateChange.listen((_) => notifyListeners());
  }

  StreamSubscription<AuthState>? _subscription;

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

/// Builds the app router: session-driven redirect (login <-> shell) with
/// three tabs: home, patients, appointments (spec section 8).
GoRouter buildRouter(SupabaseClient client) {
  return GoRouter(
    initialLocation: '/login',
    refreshListenable: AuthSessionNotifier(client),
    redirect: (context, state) {
      final signedIn = client.auth.currentSession != null;
      final onLogin = state.matchedLocation == '/login';
      if (!signedIn && !onLogin) return '/login';
      if (signedIn && onLogin) return '/';
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) =>
            ClinicShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/patients',
            builder: (context, state) =>
                const Center(child: Text(patientsTab)),
          ),
          GoRoute(
            path: '/patients/new',
            builder: (context, state) =>
                const Center(child: Text(stubNewPatient)),
          ),
          GoRoute(
            path: '/patients/:id',
            builder: (context, state) =>
                const Center(child: Text(stubPatientFile)),
          ),
          GoRoute(
            path: '/appointments',
            builder: (context, state) =>
                const Center(child: Text(appointmentsTab)),
          ),
          GoRoute(
            path: '/appointments/new',
            builder: (context, state) =>
                const Center(child: Text(stubNewAppointment)),
          ),
        ],
      ),
    ],
  );
}

/// One GoRouter for the app lifetime (only used when Supabase is configured).
final routerProvider = Provider<GoRouter>((ref) {
  final router = buildRouter(ClinicSupabase.client);
  ref.onDispose(router.dispose);
  return router;
});
