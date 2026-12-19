import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';

/// Names list behind the dashboard cancellation / no-show counters
/// (approved scope extension). Query args: `status` + `period`.
class StatusAppointmentsScreen extends ConsumerWidget {
  const StatusAppointmentsScreen({
    super.key,
    required this.status,
    required this.period,
  });

  final String status; // cancelled | no_show
  final String period; // month | year

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(statusAppointmentsProvider((status: status, period: period)));
    final periodName = period == 'year' ? yearPeriod : monthPeriod;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                statusListTitle(statusLabel(status), periodName),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Expanded(
              child: async.when(
                loading: () => const SectionLoading(),
                error: (e, _) => SectionError(
                  error: e,
                  onRetry: () => ref.invalidate(
                    statusAppointmentsProvider((status: status, period: period)),
                  ),
                ),
                data: (items) {
                  if (items.isEmpty) {
                    return EmptyBox(text: emptyList);
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return ListTile(
                        leading: const Icon(Icons.event_busy),
                        title: Text(item.patientName),
                        subtitle: Text(
                          '${formatDateTime(item.appointmentTime)}'
                          ' — ${statusLabel(item.status)}',
                        ),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => context.push('/appointments/${item.id}'),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
