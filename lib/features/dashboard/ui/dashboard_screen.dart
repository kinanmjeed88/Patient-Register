import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import '../../../core/errors.dart';
import '../../../core/layout.dart';
import '../../../core/offline/offline_providers.dart';
import '../../../core/strings.dart';
import '../../../core/time.dart';
import '../../patients/providers/patients_providers.dart';
import '../data/dashboard_repository.dart';
import '../providers/dashboard_providers.dart';

/// Dashboard (spec section 8): four stats, today's reminder banner and list,
/// quick actions and a live patient search.
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  Timer? _debounce;
  String _query = '';
  bool _autoCloseRequested = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(accountPermissionsProvider).canManageAppointments) {
      _requestAutoClose();
    }
  }

  void _requestAutoClose() {
    if (_autoCloseRequested) return;
    _autoCloseRequested = true;
    // Only accounts with the full appointment grant may change appointment
    // statuses. Other secondary accounts remain read-only for this operation.
    Future.microtask(() async {
      await ref.read(autoCloseOverdueProvider.future);
      if (!mounted) return;
      ref.invalidate(todayAppointmentsProvider);
      ref.invalidate(dashboardStatusCountsProvider);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _query = value);
    });
  }

  Future<void> _refresh() async {
    ref.invalidate(dashboardStatsProvider);
    ref.invalidate(todayAppointmentsProvider);
    ref.invalidate(dashboardStatusCountsProvider);
    ref.invalidate(patientsSearchProvider);
  }

  Future<void> _acknowledge(TodayAppointment appointment) async {
    if (!ref.read(accountPermissionsProvider).canManageAppointments) return;
    try {
      await ref
          .read(dashboardRepositoryProvider)
          .acknowledgeReminder(appointment.id);
      ref.invalidate(todayAppointmentsProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  Future<void> _acknowledgeAll() async {
    if (!ref.read(accountPermissionsProvider).canManageAppointments) return;
    try {
      await ref.read(dashboardRepositoryProvider).acknowledgeAllReminders();
      ref.invalidate(todayAppointmentsProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  Future<void> _syncNow() async {
    final engine = ref.read(syncEngineProvider);
    if (engine.status.failedCount > 0) {
      // Rejected ops need an explicit user decision: retry them or let
      // them go («تجاهل») — they are never dropped silently.
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(failedOpTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_failedKindsSummary(engine.status.failedKinds)),
              if (engine.status.lastError != null) ...[
                const SizedBox(height: 8),
                Text(engine.status.lastError!),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'discard'),
              child: Text(discardFailedAction),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'retry'),
              child: Text(retryFailedAction),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: Text(cancel),
            ),
          ],
        ),
      );
      if (choice == 'discard') {
        await engine.discardFailed();
      } else if (choice == 'retry') {
        await engine.retryFailed();
      } else {
        return;
      }
    } else {
      await engine.flush();
    }
    ref.invalidate(dashboardStatsProvider);
    ref.invalidate(todayAppointmentsProvider);
    if (!mounted) return;
    final settled =
        engine.status.pendingCount == 0 && engine.status.failedCount == 0;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(settled ? syncDone : syncStillPending)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canManageAppointments =
        ref.watch(accountPermissionsProvider).canManageAppointments;
    ref.listen(accountPermissionsProvider, (previous, next) {
      if (next.canManageAppointments &&
          previous?.canManageAppointments != true) {
        _requestAutoClose();
      }
    });
    final statsAsync = ref.watch(dashboardStatsProvider);
    final todayAsync = ref.watch(todayAppointmentsProvider);

    final today = todayAsync.valueOrNull ?? const <TodayAppointment>[];
    final pendingCount = today
        .where((a) => a.countsAsVisitor && !a.reminderAcknowledged)
        .length;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _OfflineBanner(onSync: _syncNow),
          _StatsGrid(
            statsAsync: statsAsync,
            onRetry: () => ref.invalidate(dashboardStatsProvider),
          ),
          const SizedBox(height: 16),
          const _AppointmentStatusSection(),
          const SizedBox(height: 16),
          if (canManageAppointments && pendingCount > 0) ...[
            _ReminderBanner(
              count: pendingCount,
              onConfirmAll: _acknowledgeAll,
            ),
            const SizedBox(height: 16),
          ],
          _QuickActions(
            onNewPatient: () => context.push('/patients/new'),
            onBookAppointment: () => context.push('/appointments/new'),
          ),
          const SizedBox(height: 16),
          Text(
            todayAppointmentsTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          _TodayList(
            async: todayAsync,
            onRetry: () => ref.invalidate(todayAppointmentsProvider),
            onTap: (a) => context.go('/patients/${a.patientId}'),
            onAcknowledge:
                canManageAppointments ? _acknowledge : null,
          ),
          const SizedBox(height: 16),
          TextField(
            onChanged: _onQueryChanged,
            decoration: InputDecoration(
              hintText: searchPatientsHint,
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 8),
          _PatientResults(query: _query),
        ],
      ),
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.statsAsync, required this.onRetry});

  final AsyncValue<DashboardStats> statsAsync;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return statsAsync.when(
      loading: () => const SectionLoading(),
      error: (e, _) => SectionError(error: e, onRetry: onRetry),
      data: (stats) {
        final items = <(String, int)>[
          (statsTotalPatients, stats.totalPatients),
          (statsWeekPatients, stats.weekPatients),
          (statsMonthPatients, stats.monthPatients),
          (statsYearPatients, stats.yearPatients),
        ];
        return GridView.count(
          crossAxisCount: statsColumns(context),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.9,
          children: [
            for (final (label, value) in items)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$value',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ReminderBanner extends StatelessWidget {
  const _ReminderBanner({required this.count, required this.onConfirmAll});

  final int count;
  final VoidCallback onConfirmAll;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              todayBannerText(count),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonal(
                onPressed: onConfirmAll,
                child: Text(confirmAllReminders),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.onNewPatient,
    required this.onBookAppointment,
  });

  final VoidCallback onNewPatient;
  final VoidCallback onBookAppointment;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: onNewPatient,
            icon: const Icon(Icons.person_add),
            label: Text(newPatient),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: onBookAppointment,
            icon: const Icon(Icons.event),
            label: Text(bookAppointment),
          ),
        ),
      ],
    );
  }
}

class _TodayList extends StatelessWidget {
  const _TodayList({
    required this.async,
    required this.onRetry,
    required this.onTap,
    this.onAcknowledge,
  });

  final AsyncValue<List<TodayAppointment>> async;
  final VoidCallback onRetry;
  final ValueChanged<TodayAppointment> onTap;
  final ValueChanged<TodayAppointment>? onAcknowledge;

  @override
  Widget build(BuildContext context) {
    return async.when(
      loading: () => const SectionLoading(),
      error: (e, _) => SectionError(error: e, onRetry: onRetry),
      data: (items) {
        if (items.isEmpty) {
          return EmptyBox(text: noAppointmentsToday);
        }
        return Column(
          children: [
            for (final a in items)
              ListTile(
                leading: Text(
                  formatTime12(a.appointmentTime),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                title: Text(a.patientName),
                subtitle: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(a.patientPhone),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(statusLabel(a.status)),
                    if (onAcknowledge != null && !a.reminderAcknowledged) ...[
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: confirmReminder,
                        icon: const Icon(Icons.notifications_active_outlined),
                        onPressed: () => onAcknowledge!(a),
                      ),
                    ],
                  ],
                ),
                onTap: () => onTap(a),
              ),
          ],
        );
      },
    );
  }
}

class _PatientResults extends ConsumerWidget {
  const _PatientResults({required this.query});

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(patientsSearchProvider(query));
    return async.when(
      loading: () => const SectionLoading(),
      error: (e, _) => SectionError(
        error: e,
        onRetry: () => ref.invalidate(patientsSearchProvider(query)),
      ),
      data: (patients) {
        if (patients.isEmpty) {
          return EmptyBox(text: emptyList);
        }
        return Column(
          children: [
            for (final p in patients)
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(p.fullName),
                subtitle: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(p.phone),
                ),
                onTap: () => context.push('/patients/${p.id}'),
              ),
          ],
        );
      },
    );
  }
}

/// Connectivity banner (approved offline scope): visible while the app is
/// offline or writes are queued, with a manual "sync now" action.
/// «حذف مريض ×2، حذف سجل طبي» — counts each stuck op kind once.
String _failedKindsSummary(List<String> kinds) {
  final counts = <String, int>{};
  for (final kind in kinds) {
    counts[kind] = (counts[kind] ?? 0) + 1;
  }
  return [
    for (final entry in counts.entries)
      entry.value > 1
          ? '${opKindLabel(entry.key)} ×${entry.value}'
          : opKindLabel(entry.key),
  ].join('، ');
}

class _OfflineBanner extends ConsumerWidget {
  const _OfflineBanner({required this.onSync});

  final VoidCallback onSync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider);
    if (!status.showBanner) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final lines = <String>[
      if (!status.isOnline) offlineBanner,
      if (status.pendingCount > 0) pendingOpsText(status.pendingCount),
      if (status.failedCount > 0) failedOpsText(status.failedCount),
      if (status.lastError != null) status.lastError!,
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            status.isOnline
                ? (status.failedCount > 0
                    ? Icons.sync_problem
                    : Icons.cloud_queue)
                : Icons.cloud_off,
            color: theme.colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in lines)
                  Text(
                    line,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onErrorContainer),
                  ),
              ],
            ),
          ),
          TextButton(onPressed: onSync, child: Text(syncNowAction)),
        ],
      ),
    );
  }
}

/// Cancellation / no-show counters under the month and year visitor stats;
/// each counter opens the names list (approved scope extension).
///
/// The details start hidden: only the section title is shown, and tapping
/// it expands the four counters (same layout as before) or collapses them
/// again.
class _AppointmentStatusSection extends ConsumerStatefulWidget {
  const _AppointmentStatusSection();

  @override
  ConsumerState<_AppointmentStatusSection> createState() =>
      _AppointmentStatusSectionState();
}

class _AppointmentStatusSectionState
    extends ConsumerState<_AppointmentStatusSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(dashboardStatusCountsProvider);

    Widget counter(
      String label,
      String periodKey,
      String periodName,
      int count,
      int total,
      String status,
    ) {
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.push(
          '/appointments/status?status=$status&period=$periodKey',
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.event_busy, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(statusRatioText(label, periodName, count, total)),
              ),
              const Icon(Icons.chevron_left),
            ],
          ),
        ),
      );
    }

    Widget details() {
      return async.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (e, _) => SectionError(
          error: e,
          onRetry: () => ref.invalidate(dashboardStatusCountsProvider),
        ),
        data: (counts) {
          final month =
              counts[statusPeriodMonth] ?? const AppointmentStatusCounts();
          final year =
              counts[statusPeriodYear] ?? const AppointmentStatusCounts();
          return Column(
            children: [
              counter(cancelledLabel, 'month', monthPeriod, month.cancelled,
                  month.total, 'cancelled'),
              counter(noShowLabel, 'month', monthPeriod, month.noShow,
                  month.total, 'no_show'),
              const Divider(height: 4),
              counter(cancelledLabel, 'year', yearPeriod, year.cancelled,
                  year.total, 'cancelled'),
              counter(noShowLabel, 'year', yearPeriod, year.noShow,
                  year.total, 'no_show'),
            ],
          );
        },
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      appointmentStatsTitle,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
          if (_expanded) details(),
        ],
      ),
    );
  }
}
