import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';
import 'package:clinic_app/features/dashboard/providers/dashboard_providers.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/prescriptions/providers/prescriptions_providers.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';

/// Flushes this device's queued writes, then asks every remote-backed data
/// provider to fetch fresh rows. Blocked operations remain blocked: this
/// manual action never retries or discards them without an explicit user
/// decision in the existing recovery UI.
Future<void> refreshLatestData(WidgetRef ref) async {
  try {
    await ref.read(syncEngineProvider).flush();
  } finally {
    // PatientsListScreen reads its repository directly rather than through a
    // FutureProvider, so bump its existing reload version as well.
    ref.read(patientsListVersionProvider.notifier).state += 1;

    ref.invalidate(dashboardStatsProvider);
    ref.invalidate(todayAppointmentsProvider);
    ref.invalidate(dashboardStatusCountsProvider);

    ref.invalidate(patientsSearchProvider);
    ref.invalidate(patientDetailsProvider);
    ref.invalidate(patientVitalsProvider);

    ref.invalidate(appointmentsDayProvider);
    ref.invalidate(appointmentDetailsProvider);
    ref.invalidate(patientAppointmentsProvider);
    ref.invalidate(statusAppointmentsProvider);

    ref.invalidate(patientRecordsProvider);
    ref.invalidate(patientRecordsForEchoImportProvider);
    ref.invalidate(patientPrescriptionsProvider);
  }
}

/// A manual, floating refresh action for screens where refreshing cannot
/// overwrite an in-progress form. The shell decides where this is safe to show.
class ManualRefreshButton extends ConsumerStatefulWidget {
  const ManualRefreshButton({super.key});

  @override
  ConsumerState<ManualRefreshButton> createState() =>
      _ManualRefreshButtonState();
}

class _ManualRefreshButtonState extends ConsumerState<ManualRefreshButton> {
  bool _refreshing = false;

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    Object? error;
    try {
      await refreshLatestData(ref);
    } catch (e) {
      error = e;
    }
    if (!mounted) return;
    setState(() => _refreshing = false);

    final status = ref.read(syncStatusProvider);
    final settled = status.isOnline &&
        status.pendingCount == 0 &&
        status.failedCount == 0;
    final message = error != null
        ? mapErrorToArabic(error!)
        : settled
            ? syncDone
            : syncStillPending;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      key: const Key('manual-refresh-button'),
      heroTag: 'manual-refresh-button',
      tooltip: _refreshing ? refreshingData : refreshDataTooltip,
      onPressed: _refreshing ? null : _refresh,
      child: _refreshing
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.refresh),
    );
  }
}
