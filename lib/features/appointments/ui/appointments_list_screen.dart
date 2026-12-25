import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';

/// Day list of appointments (spec section 8): prev/next day navigation,
/// «today» shortcut, status per row, and a booking action.
class AppointmentsListScreen extends ConsumerStatefulWidget {
  const AppointmentsListScreen({super.key});

  @override
  ConsumerState<AppointmentsListScreen> createState() =>
      _AppointmentsListScreenState();
}

class _AppointmentsListScreenState
    extends ConsumerState<AppointmentsListScreen> {
  late DateTime _day;
  bool _autoCloseRequested = false;

  @override
  void initState() {
    super.initState();
    final b = toBaghdad(DateTime.now().toUtc());
    _day = DateTime(b.year, b.month, b.day, 12);
    if (ref.read(accountPermissionsProvider).canManageAppointments) {
      _requestAutoClose();
    }
  }

  void _requestAutoClose() {
    if (_autoCloseRequested) return;
    _autoCloseRequested = true;
    Future.microtask(() async {
      await ref.read(autoCloseOverdueProvider.future);
      if (!mounted) return;
      ref.invalidate(appointmentsDayProvider(_dayKey));
    });
  }

  String get _dayKey {
    final m = _day.month.toString().padLeft(2, '0');
    final d = _day.day.toString().padLeft(2, '0');
    return '${_day.year}-$m-$d';
  }

  bool get _isToday {
    final b = toBaghdad(DateTime.now().toUtc());
    return b.year == _day.year && b.month == _day.month && b.day == _day.day;
  }

  void _goTo(DateTime day) => setState(() => _day = day);

  @override
  Widget build(BuildContext context) {
    ref.listen(accountPermissionsProvider, (previous, next) {
      if (next.canManageAppointments &&
          previous?.canManageAppointments != true) {
        _requestAutoClose();
      }
    });
    final dayAsync = ref.watch(appointmentsDayProvider(_dayKey));

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/appointments/new'),
        icon: const Icon(Icons.event_available),
        label: Text(newAppointment),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: prevDayTooltip,
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () =>
                      _goTo(_day.subtract(const Duration(days: 1))),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        weekdayName(_day),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        formatDate(_day.toUtc()),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                if (!_isToday)
                  TextButton(
                    onPressed: () {
                      final b = toBaghdad(DateTime.now().toUtc());
                      _goTo(DateTime(b.year, b.month, b.day, 12));
                    },
                    child: Text(todayAction),
                  ),
                IconButton(
                  tooltip: nextDayTooltip,
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => _goTo(_day.add(const Duration(days: 1))),
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody(dayAsync)),
        ],
      ),
    );
  }

  Widget _buildBody(AsyncValue<List<AppointmentListItem>> dayAsync) {
    return dayAsync.when(
      loading: () => const SectionLoading(),
      error: (e, _) => SectionError(
        error: e,
        onRetry: () => ref.invalidate(appointmentsDayProvider(_dayKey)),
      ),
      data: (items) {
        if (items.isEmpty) return EmptyBox(text: noAppointmentsDay);
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(appointmentsDayProvider(_dayKey)),
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: items.length,
            separatorBuilder: (BuildContext context, int index) =>
                const Divider(height: 1),
            itemBuilder: (context, index) {
              final a = items[index];
              return ListTile(
                leading: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      formatTime12(a.appointmentTime),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ],
                ),
                title: Text(a.patientName),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${statusLabel(a.status)} · '
                      '${durationMinutesText(a.durationMinutes)}',
                    ),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        a.patientPhone,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/appointments/${a.id}'),
              );
            },
          ),
        );
      },
    );
  }
}
