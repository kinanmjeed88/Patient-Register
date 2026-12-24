import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/appointments/ui/appointment_details_screen.dart';
import 'package:clinic_app/features/appointments/ui/appointment_form_screen.dart';
import 'package:clinic_app/features/appointments/ui/appointments_list_screen.dart';
import 'package:clinic_app/features/auth/ui/account_management_screen.dart';
import 'package:clinic_app/features/auth/ui/login_screen.dart';
import 'package:clinic_app/features/auth/ui/password_screens.dart';
import 'package:clinic_app/features/dashboard/ui/dashboard_screen.dart';
import 'package:clinic_app/features/echo_import/ui/echo_studio_import_screen.dart';
import 'package:clinic_app/features/echo_import/ui/echo_studio_standalone_screen.dart';
import 'package:clinic_app/features/patients/ui/patient_file_screen.dart';
import 'package:clinic_app/features/patients/ui/patient_form_screen.dart';
import 'package:clinic_app/features/patients/ui/patients_list_screen.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/ui/prescription_details_screen.dart';
import 'package:clinic_app/features/prescriptions/ui/prescription_form_screen.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/ui/record_form_screen.dart';
import 'package:clinic_app/features/appointments/ui/status_appointments_screen.dart';
import 'package:clinic_app/app/clinic_shell.dart';

/// Re-evaluates go_router redirects whenever the Supabase session changes.
class AuthSessionNotifier extends ChangeNotifier {
  AuthSessionNotifier(SupabaseClient client) {
    passwordRecovery = ClinicSupabase.passwordRecoveryPending;
    _subscription = client.auth.onAuthStateChange.listen((event) {
      if (event.event == AuthChangeEvent.passwordRecovery) {
        passwordRecovery = true;
      }
      notifyListeners();
    });
    _recoverySubscription = ClinicSupabase.recoveryEvents.listen((recovery) {
      passwordRecovery = recovery;
      notifyListeners();
    });
  }

  StreamSubscription<AuthState>? _subscription;
  StreamSubscription<bool>? _recoverySubscription;
  bool passwordRecovery = false;

  void markPasswordRecoveryHandled() {
    passwordRecovery = false;
    ClinicSupabase.markPasswordRecoveryHandled();
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _recoverySubscription?.cancel();
    super.dispose();
  }
}

/// Builds the app router: session-driven redirect (login <-> shell) with
/// three tabs: home, patients, appointments (spec section 8).
GoRouter buildRouter(SupabaseClient client) {
  final authNotifier = AuthSessionNotifier(client);
  return GoRouter(
    initialLocation: ClinicSupabase.passwordRecoveryPending
        ? '/reset-password'
        : '/login',
    refreshListenable: authNotifier,
    redirect: (context, state) {
      final signedIn = client.auth.currentSession != null;
      final location = state.matchedLocation;
      final onLogin = location == '/login';
      final onForgotPassword = location == '/forgot-password';
      final onResetPassword = location == '/reset-password';
      final onStandaloneEcho = location == '/echo-studio';

      // A recovery link establishes a session, but must not be treated as a
      // normal sign-in that sends the user straight to the dashboard.
      if (authNotifier.passwordRecovery && !onResetPassword) {
        return '/reset-password';
      }
      if (!signedIn &&
          !onLogin &&
          !onForgotPassword &&
          !onResetPassword &&
          !onStandaloneEcho) {
        return '/login';
      }
      if (signedIn && onLogin && !authNotifier.passwordRecovery) return '/';
      if (signedIn && onForgotPassword && !authNotifier.passwordRecovery) {
        return '/';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/reset-password',
        builder: (context, state) => const ResetPasswordScreen(),
      ),
      GoRoute(
        path: '/change-password',
        builder: (context, state) => const ChangePasswordScreen(),
      ),
      GoRoute(
        path: '/echo-studio',
        builder: (context, state) => const EchoStudioStandaloneScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) =>
            ClinicShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(
            path: '/accounts',
            builder: (context, state) => const AccountManagementScreen(),
          ),
          GoRoute(
            path: '/',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/patients',
            builder: (context, state) => const PatientsListScreen(),
          ),
          GoRoute(
            path: '/patients/new',
            builder: (context, state) => const PatientFormScreen(),
          ),
          GoRoute(
            path: '/patients/:id',
            builder: (context, state) => PatientFileScreen(
              patientId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/patients/:id/edit',
            builder: (context, state) => PatientFormScreen(
              patientId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/patients/:id/records/new',
            builder: (context, state) => RecordFormScreen(
              patientId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/patients/:id/echo-studio',
            builder: (context, state) => EchoStudioImportScreen(
              patientId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/patients/:id/records/import-echo',
            builder: (context, state) => EchoStudioImportScreen(
              patientId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/patients/:id/records/:recordId',
            builder: (context, state) {
              final record = state.extra;
              return RecordFormScreen(
                patientId: state.pathParameters['id']!,
                recordId: state.pathParameters['recordId']!,
                existing: record is MedicalRecordSummary ? record : null,
              );
            },
          ),
          GoRoute(
            path: '/patients/:id/prescriptions/new',
            builder: (context, state) => PrescriptionFormScreen(
              patientId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/patients/:id/prescriptions/:rxId/edit',
            builder: (context, state) {
              final prescription = state.extra;
              return PrescriptionFormScreen(
                patientId: state.pathParameters['id']!,
                existing:
                    prescription is PrescriptionSummary ? prescription : null,
              );
            },
          ),
          GoRoute(
            path: '/patients/:id/prescriptions/:rxId',
            builder: (context, state) {
              final prescription = state.extra;
              if (prescription is PrescriptionSummary) {
                return PrescriptionDetailsScreen(
                  prescription: prescription,
                  patientId: state.pathParameters['id']!,
                );
              }
              return Center(child: Text(notFound));
            },
          ),
          GoRoute(
            path: '/appointments',
            builder: (context, state) => const AppointmentsListScreen(),
          ),
          GoRoute(
            path: '/appointments/status',
            builder: (context, state) => StatusAppointmentsScreen(
              status: state.uri.queryParameters['status'] ?? 'cancelled',
              period: state.uri.queryParameters['period'] ?? 'month',
            ),
          ),
          GoRoute(
            path: '/appointments/new',
            builder: (context, state) => const AppointmentFormScreen(),
          ),
          GoRoute(
            path: '/appointments/:id/edit',
            builder: (context, state) {
              final appointment = state.extra;
              return AppointmentFormScreen(
                existing:
                    appointment is AppointmentDetails ? appointment : null,
              );
            },
          ),
          GoRoute(
            path: '/appointments/:id',
            builder: (context, state) => AppointmentDetailsScreen(
              appointmentId: state.pathParameters['id']!,
            ),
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
