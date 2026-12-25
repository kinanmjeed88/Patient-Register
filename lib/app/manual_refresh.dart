import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';
import 'package:clinic_app/features/dashboard/providers/dashboard_providers.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/prescriptions/providers/prescriptions_providers.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';

/// Flushes this device's queued writes, then reloads the data providers that
/// are actually in use and waits for their server reads to finish.
///
/// A pending or rejected write is not silently discarded. In that case the
/// refresh leaves the optimistic cache untouched and the button reports that
/// synchronization is still pending instead of claiming success.
Future<void> refreshLatestData(WidgetRef ref) async {
  // Capture the container and callbacks before the first async gap. Riverpod
  // refs must not be used after their widget has been unmounted.
  final context = ref.context;
  final container = ProviderScope.containerOf(context, listen: false);
  final engine = ref.read(syncEngineProvider);
  final listReload = ref.read(patientsListReloadControllerProvider);

  await engine.flush();
  if (!context.mounted) return;
  _publishSyncStatus(container, engine);

  // Reading remote rows now could overwrite an optimistic row whose write is
  // still queued or blocked. Keep that cache until the user resolves it.
  if (engine.status.pendingCount > 0 || engine.status.failedCount > 0) return;

  // Both paths start before either is awaited, so a visible list and the
  // active detail/providers refresh concurrently.
  await Future.wait<void>([
    listReload.reload(),
    _reloadVisibleProviders(container),
  ]);
  if (!context.mounted) return;
  _publishSyncStatus(container, engine);
}

void _publishSyncStatus(ProviderContainer container, SyncEngine engine) {
  container.read(syncStatusProvider.notifier).state = engine.status;
}

/// Invalidates and immediately reads each initialized target provider. For a
/// family, `origin.from` identifies every active parameter combination; this
/// works with Riverpod 2.6 without initializing providers that are not in use.
Future<void> _reloadVisibleProviders(ProviderContainer container) async {
  final targets = <ProviderOrFamily>{
    dashboardStatsProvider,
    todayAppointmentsProvider,
    dashboardStatusCountsProvider,
    patientsSearchProvider,
    patientDetailsProvider,
    patientVitalsProvider,
    appointmentsDayProvider,
    appointmentDetailsProvider,
    patientAppointmentsProvider,
    statusAppointmentsProvider,
    patientRecordsProvider,
    patientRecordsForEchoImportProvider,
    patientPrescriptionsProvider,
  };
  final requests = <Future<void>>[];
  for (final element in container.getAllProviderElements().toList()) {
    final origin = element.origin;
    if (targets.contains(origin) || targets.contains(origin.from)) {
      requests.add(_refreshProvider(container, element.provider));
    }
  }
  await Future.wait(requests);
}

Future<void> _refreshProvider(
  ProviderContainer container,
  ProviderBase<Object?> provider,
) async {
  // invalidate + immediate read is equivalent to refresh, but also lets us
  // inspect the AsyncValue and await the actual remote request.
  container.invalidate(provider);
  final value = container.read(provider);
  if (value is! AsyncValue<Object?>) return;

  // Riverpod 2.6 exposes the request future on FutureProvider.future, not on
  // AsyncValue. Listening to the provider works for every initialized target
  // and also handles a refresh that retains its previous data while loading.
  final completer = Completer<void>();
  final subscription = container.listen<Object?>(
    provider,
    (_, next) {
      if (next is! AsyncValue<Object?> ||
          next.isLoading ||
          completer.isCompleted) {
        return;
      }
      next.when(
        data: (_) => completer.complete(),
        error: (error, stack) => completer.completeError(error, stack),
        loading: () {},
      );
    },
    fireImmediately: true,
  );
  try {
    await completer.future;
  } finally {
    subscription.close();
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
    final engine = ref.read(syncEngineProvider);
    setState(() => _refreshing = true);
    Object? error;
    try {
      await refreshLatestData(ref);
    } catch (e) {
      error = e;
    }
    if (!mounted) return;
    setState(() => _refreshing = false);

    // Use the engine itself, not a possibly stale mirrored provider value.
    final status = engine.status;
    final settled = status.isOnline &&
        status.pendingCount == 0 &&
        status.failedCount == 0;
    final message = error != null
        ? mapErrorToArabic(error)
        : settled
            ? syncDone
            : !status.isOnline
                ? offlineBanner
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
