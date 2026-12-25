import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/layout.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/dashboard/providers/dashboard_providers.dart';

/// Appointment details (spec section 8): time, duration, status, patient
/// link and status actions. Normal transitions are validated again by the DB;
/// an explicitly granted secondary account bypasses guard_appointment only.
class AppointmentDetailsScreen extends ConsumerWidget {
  const AppointmentDetailsScreen({super.key, required this.appointmentId});

  final String appointmentId;

  static final _scheduledActions = <String, String>{
    'confirmed': confirmStatusAction,
    'completed': completeAction,
    'cancelled': cancelAction,
    'no_show': noShowAction,
  };
  static final _confirmedActions = <String, String>{
    'completed': completeAction,
    'cancelled': cancelAction,
    'no_show': noShowAction,
  };
  static final _allActions = <String, String>{
    'scheduled': statusLabel('scheduled'),
    'confirmed': confirmStatusAction,
    'completed': completeAction,
    'cancelled': cancelAction,
    'no_show': noShowAction,
  };

  Future<void> _changeStatus(
    BuildContext context,
    WidgetRef ref,
    String current,
    String next,
    String label,
  ) async {
    if (!ref.read(accountPermissionsProvider).canManageAppointments) return;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(label),
        content: Text(areYouSure),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    );
    if (proceed != true) return;
    try {
      await ref
          .read(appointmentsRepositoryProvider)
          .updateStatus(appointmentId, status: next);
      ref.read(appointmentsVersionProvider.notifier).state += 1;
      ref.invalidate(dashboardStatsProvider);
      ref.invalidate(todayAppointmentsProvider);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    if (!ref.read(accountPermissionsProvider).canManageAppointments) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(deleteAppointment),
        content: Text(deleteAppointmentConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(appointmentsRepositoryProvider).delete(appointmentId);
      ref.read(appointmentsVersionProvider.notifier).state += 1;
      ref.invalidate(dashboardStatsProvider);
      ref.invalidate(todayAppointmentsProvider);
      if (!context.mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(appointmentDetailsProvider(appointmentId));

    return async.when(
      loading: () => const SectionLoading(),
      error: (e, _) => SectionError(
        error: e,
        onRetry: () =>
            ref.invalidate(appointmentDetailsProvider(appointmentId)),
      ),
      data: (details) {
        if (details == null) return EmptyBox(text: notFound);
        final canManage =
            ref.watch(accountPermissionsProvider).canManageAppointments;
        final unrestricted = ref.watch(accountRoleProvider).isSecondary &&
            canManage;

        final actions = unrestricted
            ? {
                for (final entry in _allActions.entries)
                  if (entry.key != details.status)
                    entry.key: entry.value,
              }
            : details.status == 'scheduled'
                ? _scheduledActions
                : details.status == 'confirmed'
                    ? _confirmedActions
                    : const <String, String>{};

        return CenteredContent(
          maxWidth: kDetailMaxWidth,
          child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              formatDateTime(details.appointmentTime),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              '${weekdayName(toBaghdad(details.appointmentTime))} — ${durationMinutesText(details.durationMinutes)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Chip(label: Text(statusLabel(details.status))),
            ),
            const SizedBox(height: 12),
            if (canManage &&
                (unrestricted ||
                    (!details.isClosed &&
                        details.appointmentTime.isAfter(DateTime.now())))) ...[
              OutlinedButton.icon(
                onPressed: () => context.push(
                  '/appointments/${details.id}/edit',
                  extra: details,
                ),
                icon: const Icon(Icons.edit_outlined),
                label: Text(editAction),
              ),
              const SizedBox(height: 8),
            ],
            if (canManage) ...[
              OutlinedButton.icon(
                onPressed: () => _delete(context, ref),
                icon: const Icon(Icons.delete_outline),
                label: Text(deleteAppointment),
              ),
              const SizedBox(height: 8),
            ],
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(details.patientName),
                subtitle: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(details.patientPhone),
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/patients/${details.patientId}'),
              ),
            ),
            if (details.notes != null && details.notes!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '$notesLabel: ${details.notes}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
            const SizedBox(height: 20),
            if (!canManage)
              Text(
                readOnlyLabel,
                style: Theme.of(context).textTheme.bodySmall,
              )
            else if (details.isClosed && !unrestricted)
              Text(
                closedAppointment,
                style: Theme.of(context).textTheme.bodySmall,
              )
            else ...[
              Text(
                statusHeading,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in actions.entries)
                    FilledButton.tonal(
                      onPressed: () => _changeStatus(
                        context,
                        ref,
                        details.status,
                        entry.key,
                        entry.value,
                      ),
                      child: Text(entry.value),
                    ),
                ],
              ),
            ],
          ],
        ),
        );
      },
    );
  }
}
