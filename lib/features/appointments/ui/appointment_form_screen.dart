import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';
import 'package:clinic_app/features/dashboard/providers/dashboard_providers.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';

/// Booking form (spec section 8): pick an existing patient (search with
/// 400ms debounce), date + time, duration (default 15 minutes) and notes.
/// The DB rejects past times and overlapping slots; both are surfaced in
/// Arabic through [mapErrorToArabic].
class AppointmentFormScreen extends ConsumerStatefulWidget {
  const AppointmentFormScreen({super.key});

  @override
  ConsumerState<AppointmentFormScreen> createState() =>
      _AppointmentFormScreenState();
}

class _AppointmentFormScreenState extends ConsumerState<AppointmentFormScreen> {
  final _search = TextEditingController();
  final _duration = TextEditingController(text: '15');
  final _notes = TextEditingController();
  Timer? _debounce;

  PatientSummary? _patient;
  String _query = '';
  DateTime? _date;
  TimeOfDay? _time;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _duration.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() => _query = value);
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? TimeOfDay.now(),
    );
    if (picked == null || !mounted) return;
    setState(() => _time = picked);
  }

  Future<void> _save() async {
    setState(() => _error = null);

    if (_patient == null) {
      setState(() => _error = patientRequired);
      return;
    }
    if (_date == null || _time == null) {
      setState(() => _error = dateTimeRequired);
      return;
    }
    final duration = int.tryParse(_duration.text.trim()) ?? 0;
    if (duration < 1 || duration > 720) {
      setState(() => _error = durationInvalid);
      return;
    }

    final appointmentTime = DateTime(
      _date!.year,
      _date!.month,
      _date!.day,
      _time!.hour,
      _time!.minute,
    );
    if (appointmentTime
        .isBefore(DateTime.now().subtract(const Duration(minutes: 5)))) {
      setState(() => _error = errAppointmentInPast);
      return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(appointmentsRepositoryProvider).create(
            AppointmentDraft(
              patientId: _patient!.id,
              appointmentTime: appointmentTime,
              durationMinutes: duration,
              notes: _notes.text,
            ),
          );

      ref.read(appointmentsVersionProvider.notifier).state += 1;
      ref.invalidate(dashboardStatsProvider);
      ref.invalidate(todayAppointmentsProvider);

      if (!mounted) return;
      context.pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = mapErrorToArabic(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(16),
          shrinkWrap: true,
          children: [
            Text(
              newAppointment,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            if (_patient != null)
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  title: Text(_patient!.fullName),
                  subtitle: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(_patient!.phone),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _patient = null),
                  ),
                ),
              )
            else ...[
              TextField(
                controller: _search,
                onChanged: _onSearchChanged,
                decoration: const InputDecoration(
                  labelText: patientLabel,
                  hintText: selectPatientHint,
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: 8),
              _buildSearchResults(),
              TextButton.icon(
                onPressed: () => context.push('/patients/new'),
                icon: const Icon(Icons.person_add_alt),
                label: const Text(addFirstPatient),
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              readOnly: true,
              decoration: InputDecoration(
                labelText: dateAndTimeLabel,
                hintText:
                    _date == null ? pickDateLabel : formatDate(_date!),
                suffixIcon: const Icon(Icons.calendar_today),
              ),
              onTap: _pickDate,
            ),
            const SizedBox(height: 12),
            TextFormField(
              readOnly: true,
              decoration: InputDecoration(
                labelText: pickTimeLabel,
                hintText: _time == null
                    ? null
                    : formatClock(_time!.hour, _time!.minute),
                suffixIcon: const Icon(Icons.schedule),
              ),
              onTap: _pickTime,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _duration,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: durationMinutesLabel),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notes,
              maxLines: 3,
              decoration: const InputDecoration(labelText: notesLabel),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text(save),
                  ),
                ),
                const SizedBox(width: 12),
                TextButton(
                  onPressed: _saving ? null : () => context.pop(),
                  child: const Text(cancel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchResults() {
    final q = _query.trim();
    if (q.isEmpty) return const SizedBox.shrink();
    final results = ref.watch(patientsSearchProvider(q));
    return results.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      ),
      error: (e, _) => Text(
        mapErrorToArabic(e),
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
      data: (items) {
        if (items.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(emptyList),
          );
        }
        return Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (final p in items.take(5))
                ListTile(
                  dense: true,
                  title: Text(p.fullName),
                  subtitle: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(p.phone),
                  ),
                  onTap: () => setState(() {
                    _patient = p;
                    _query = '';
                    _search.clear();
                  }),
                ),
            ],
          ),
        );
      },
    );
  }
}
