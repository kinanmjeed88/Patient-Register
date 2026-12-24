import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/dashboard/data/dashboard_repository.dart';
import 'package:clinic_app/features/dashboard/providers/dashboard_providers.dart';
import 'package:clinic_app/features/dashboard/ui/dashboard_screen.dart';
import 'package:clinic_app/features/patients/data/fake_patients_repository.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';

void main() {
  testWidgets('renders the four stats and the reminder banner',
      (tester) async {
    final now = DateTime.now().toUtc();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authUiStateProvider.overrideWithValue(
            const AuthState(isSignedIn: true, role: AccountRole.admin),
          ),
          autoCloseOverdueProvider.overrideWith((ref) async {}),
          dashboardStatsProvider.overrideWith(
            (ref) async => const DashboardStats(
              totalPatients: 10,
              weekPatients: 3,
              monthPatients: 5,
              yearPatients: 7,
            ),
          ),
          todayAppointmentsProvider.overrideWith(
            (ref) async => [
              TodayAppointment(
                id: 'a1',
                appointmentTime: now,
                status: 'scheduled',
                reminderAcknowledged: false,
                patientId: 'p1',
                patientName: 'أحمد علي',
                patientPhone: '+9647701112223',
              ),
            ],
          ),
          dashboardStatusCountsProvider.overrideWith(
            (ref) async => const {
              statusPeriodMonth: AppointmentStatusCounts(),
              statusPeriodYear: AppointmentStatusCounts(),
            },
          ),
          patientsRepositoryProvider.overrideWithValue(
            FakePatientsRepository(
              records: const [
                PatientDetails(
                  id: 'p1',
                  fullName: 'أحمد علي',
                  phone: '+9647701112223',
                  isActive: true,
                ),
              ],
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: DashboardScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('10'), findsWidgets);
    expect(find.text(todayBannerText(1)), findsOneWidget);

    // The today rows sit below the fold in the dashboard ListView; scroll
    // them into the mount window before asserting.
    await tester.scrollUntilVisible(
      find.text(formatTime12(now)),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    String allTexts() => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .join(' | ');

    expect(find.text('أحمد علي'), findsWidgets,
        reason: 'visible texts: ${allTexts()}');
    expect(find.text(formatTime12(now)), findsWidgets,
        reason: 'visible texts: ${allTexts()}');
  });

  testWidgets('appointment statistics start collapsed and expand on tap',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authUiStateProvider.overrideWithValue(
            const AuthState(isSignedIn: true, role: AccountRole.admin),
          ),
          autoCloseOverdueProvider.overrideWith((ref) async {}),
          dashboardStatsProvider.overrideWith(
            (ref) async => const DashboardStats(
              totalPatients: 10,
              weekPatients: 3,
              monthPatients: 5,
              yearPatients: 7,
            ),
          ),
          todayAppointmentsProvider.overrideWith((ref) async => const []),
          dashboardStatusCountsProvider.overrideWith(
            (ref) async => const {
              statusPeriodMonth:
                  AppointmentStatusCounts(cancelled: 2, noShow: 1, total: 20),
              statusPeriodYear:
                  AppointmentStatusCounts(cancelled: 3, noShow: 4, total: 100),
            },
          ),
          patientsRepositoryProvider.overrideWithValue(
            FakePatientsRepository(records: const []),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: DashboardScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(appointmentStatsTitle), findsOneWidget);
    expect(
      find.text(statusRatioText(cancelledLabel, monthPeriod, 2, 20)),
      findsNothing,
      reason: 'details stay hidden until the title is tapped',
    );

    await tester.tap(find.text(appointmentStatsTitle));
    await tester.pumpAndSettle();
    expect(
      find.text(statusRatioText(cancelledLabel, monthPeriod, 2, 20)),
      findsOneWidget,
    );
    expect(
      find.text(statusRatioText(noShowLabel, monthPeriod, 1, 20)),
      findsOneWidget,
    );
    expect(
      find.text(statusRatioText(cancelledLabel, yearPeriod, 3, 100)),
      findsOneWidget,
    );
    expect(
      find.text(statusRatioText(noShowLabel, yearPeriod, 4, 100)),
      findsOneWidget,
    );

    await tester.tap(find.text(appointmentStatsTitle));
    await tester.pumpAndSettle();
    expect(
      find.text(statusRatioText(cancelledLabel, monthPeriod, 2, 20)),
      findsNothing,
    );
  });
}
