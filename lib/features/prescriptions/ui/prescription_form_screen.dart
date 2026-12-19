import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/providers/prescriptions_providers.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';

/// New numbered prescription (approved scope extension): pick a medical
/// record without a prescription, enter 1..30 drug lines, save. The DB
/// trigger assigns the next per-patient rx_number.
class PrescriptionFormScreen extends ConsumerStatefulWidget {
  const PrescriptionFormScreen({super.key, required this.patientId});

  final String patientId;

  @override
  ConsumerState<PrescriptionFormScreen> createState() =>
      _PrescriptionFormScreenState();
}

class _DrugLineControllers {
  final name = TextEditingController();
  final dose = TextEditingController();
  final frequency = TextEditingController();
  final duration = TextEditingController();
  final instructions = TextEditingController();

  void dispose() {
    name.dispose();
    dose.dispose();
    frequency.dispose();
    duration.dispose();
    instructions.dispose();
  }
}

class _PrescriptionFormScreenState
    extends ConsumerState<PrescriptionFormScreen> {
  final _notes = TextEditingController();
  final _lines = <_DrugLineControllers>[_DrugLineControllers()];

  MedicalRecordSummary? _record;
  List<MedicalRecordSummary> _eligible = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _notes.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final recordsRepo = ref.read(recordsRepositoryProvider);
      final rxRepo = ref.read(prescriptionsRepositoryProvider);
      final results = await Future.wait([
        recordsRepo.listForPatient(widget.patientId),
        rxRepo.listForPatient(widget.patientId),
      ]);
      final records = results[0] as List<MedicalRecordSummary>;
      final prescriptions = results[1] as List<PrescriptionSummary>;
      final taken = {
        for (final rx in prescriptions)
          if (rx.medicalRecordId != null) rx.medicalRecordId!,
      };
      if (!mounted) return;
      setState(() {
        _eligible = [
          for (final r in records)
            if (!taken.contains(r.id)) r,
        ];
        if (_eligible.isNotEmpty) _record = _eligible.first;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = mapErrorToArabic(e);
      });
    }
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (_record == null) {
      setState(() => _error = selectRecordHint);
      return;
    }
    final items = <DrugItem>[];
    for (final line in _lines) {
      final name = line.name.text.trim();
      if (name.isEmpty) {
        setState(() => _error = atLeastOneDrug);
        return;
      }
      items.add(DrugItem(
        name: name,
        dose: line.dose.text.trim().isEmpty ? null : line.dose.text.trim(),
        frequency: line.frequency.text.trim().isEmpty
            ? null
            : line.frequency.text.trim(),
        duration:
            line.duration.text.trim().isEmpty ? null : line.duration.text.trim(),
        instructions: line.instructions.text.trim().isEmpty
            ? null
            : line.instructions.text.trim(),
      ));
    }
    if (items.isEmpty) {
      setState(() => _error = atLeastOneDrug);
      return;
    }
    if (items.length > 30) {
      setState(() => _error = maxDrugs);
      return;
    }

    setState(() => _saving = true);
    try {
      final created = await ref.read(prescriptionsRepositoryProvider).create(
            PrescriptionDraft(
              patientId: widget.patientId,
              medicalRecordId: _record!.id,
              visitDate: _record!.visitDate,
              items: items,
              notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
            ),
          );
      ref.invalidate(patientPrescriptionsProvider(widget.patientId));
      if (!mounted) return;
      context.pushReplacement(
        '/patients/${widget.patientId}/prescriptions/${created.id}',
        extra: created,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = mapErrorToArabic(e);
      });
    }
  }

  Widget _lineEditor(int index) {
    final line = _lines[index];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            TextFormField(
              controller: line.name,
              decoration: InputDecoration(labelText: drugNameLabel),
              validator: (value) =>
                  (value == null || value.trim().isEmpty) ? requiredField : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: line.dose,
              decoration: InputDecoration(labelText: doseLabel),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: line.frequency,
              decoration: InputDecoration(labelText: frequencyLabel),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: line.duration,
              decoration: InputDecoration(labelText: durationLabel),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: line.instructions,
              decoration: InputDecoration(labelText: instructionsLabel),
            ),
            if (_lines.length > 1)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    line.dispose();
                    _lines.removeAt(index);
                  }),
                  icon: const Icon(Icons.remove_circle_outline),
                  label: Text(removeDrug),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SectionLoading();
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Form(
          child: ListView(
            padding: const EdgeInsets.all(16),
            shrinkWrap: true,
            children: [
              Text(
                prescriptionNewTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              if (_eligible.isEmpty)
                Text(noRecordForRx)
              else ...[
                DropdownButtonFormField<MedicalRecordSummary>(
                  initialValue: _record,
                  decoration: InputDecoration(labelText: recordLabel),
                  items: [
                    for (final r in _eligible)
                      DropdownMenuItem(
                        value: r,
                        child: Text(
                          '${formatDate(r.visitDate)}'
                          '${r.complaint == null ? '' : ' — ${r.complaint}'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => _record = value),
                ),
                const SizedBox(height: 16),
                for (var i = 0; i < _lines.length; i++) _lineEditor(i),
                if (_lines.length < 30)
                  OutlinedButton.icon(
                    onPressed: () =>
                        setState(() => _lines.add(_DrugLineControllers())),
                    icon: const Icon(Icons.add),
                    label: Text(addDrug),
                  ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notes,
                  maxLines: 3,
                  decoration: InputDecoration(labelText: notesLabel),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 20),
              if (_eligible.isNotEmpty)
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(save),
                ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => context.pop(),
                child: Text(cancel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
