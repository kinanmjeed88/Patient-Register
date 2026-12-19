import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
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
      find.text('أحمد علي'),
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
}
