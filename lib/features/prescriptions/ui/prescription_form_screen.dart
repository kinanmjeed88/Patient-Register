import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/arabic_text.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/providers/prescriptions_providers.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';
import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/providers/suggestions_providers.dart';
import 'package:clinic_app/features/suggestions/ui/suggestion_field.dart';

/// New numbered prescription (approved scope extension): pick a medical
/// record without a prescription, enter 1..30 treatments — one line each
/// (`drug name` + `note`) — then "المراجعة بعد". Each text box suggests
/// complete saved values from its own dictionary.
/// The DB trigger assigns the next per-patient rx_number.
class PrescriptionFormScreen extends ConsumerStatefulWidget {
  const PrescriptionFormScreen({
    super.key,
    required this.patientId,
    this.existing,
  });

  final String patientId;

  /// Non-null when editing an existing prescription (items + review-after).
  final PrescriptionSummary? existing;

  @override
  ConsumerState<PrescriptionFormScreen> createState() =>
      _PrescriptionFormScreenState();
}

class _DrugLineControllers {
  final name = TextEditingController();
  final note = TextEditingController();

  void dispose() {
    name.dispose();
    note.dispose();
  }
}

class _PrescriptionFormScreenState
    extends ConsumerState<PrescriptionFormScreen> {
  final _review = TextEditingController();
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
    _review.dispose();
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
      if (!mounted) return;
      setState(() {
        final existing = widget.existing;
        if (existing != null) {
          // Editing: the record link is fixed; prefill the drug lines.
          final linked = [
            for (final r in records)
              if (r.id == existing.medicalRecordId) r,
          ];
          _eligible = linked;
          if (linked.isNotEmpty) _record = linked.first;
          for (final line in _lines) {
            line.dispose();
          }
          _lines
            ..clear()
            ..addAll([
              for (final item in existing.items)
                _DrugLineControllers()
                  ..name.text = item.name
                  ..note.text = item.displayNote,
            ]);
          if (_lines.isEmpty) _lines.add(_DrugLineControllers());
          _review.text = existing.reviewAfter ?? '';
        } else {
          final taken = {
            for (final rx in prescriptions)
              if (rx.medicalRecordId != null) rx.medicalRecordId!,
          };
          _eligible = [
            for (final r in records)
              if (!taken.contains(r.id)) r,
          ];
          if (_eligible.isNotEmpty) _record = _eligible.first;
        }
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

  /// Complete values for every prescription text box enter their own
  /// dictionaries after the prescription save succeeds.
  Future<void> _recordSuggestions(List<DrugItem> items) async {
    final repository = ref.read(suggestionsRepositoryProvider);
    Future<void> keep(String scope, Iterable<String> values) async {
      try {
        await repository.record(scope, values.toList());
      } catch (_) {
        // Dictionary upkeep is an enhancement and never blocks the rx save.
      }
    }

    await keep(
      SuggestionScopes.drugName,
      [for (final item in items) item.name],
    );
    await keep(
      SuggestionScopes.drugNote,
      [
        for (final item in items)
          if ((item.note ?? '').trim().isNotEmpty) item.note!.trim(),
      ],
    );
    await keep(
      SuggestionScopes.reviewAfter,
      _review.text.trim().isEmpty
          ? const []
          : [capitalizeFirstLetter(_review.text.trim())],
    );
  }

  Future<void> _save() async {
    if (!ref.read(accountRoleProvider).isAdmin) {
      setState(() => _error = errNoPermission);
      return;
    }
    setState(() => _error = null);
    if (_record == null) {
      setState(() => _error = selectRecordHint);
      return;
    }
    final items = <DrugItem>[];
    for (final line in _lines) {
      final name = capitalizeFirstLetter(line.name.text.trim());
      // Blank lines (the extra row offered for the next drug) are
      // ignored; only a prescription with no drug at all is rejected.
      if (name.isEmpty) continue;
      items.add(DrugItem(
        name: name,
        note: line.note.text.trim().isEmpty
            ? null
            : capitalizeFirstLetter(line.note.text.trim()),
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
      final existing = widget.existing;
      if (existing != null) {
        final updated = await ref.read(prescriptionsRepositoryProvider).update(
              PrescriptionDraft(
                id: existing.id,
                patientId: widget.patientId,
                medicalRecordId: _record!.id,
                visitDate: _record!.visitDate,
                items: items,
                // The form edits items + review-after only; notes stay.
                notes: existing.notes,
                reviewAfter: _review.text.trim().isEmpty
                    ? null
                    : capitalizeFirstLetter(_review.text.trim()),
              ),
            );
        await _recordSuggestions(items);
        ref.invalidate(patientPrescriptionsProvider(widget.patientId));
        if (!mounted) return;
        context.pushReplacement(
          '/patients/${widget.patientId}/prescriptions/${updated.id}',
          extra: updated,
        );
        return;
      }
      final created = await ref.read(prescriptionsRepositoryProvider).create(
            PrescriptionDraft(
              patientId: widget.patientId,
              medicalRecordId: _record!.id,
              visitDate: _record!.visitDate,
              items: items,
              reviewAfter: _review.text.trim().isEmpty
                  ? null
                  : capitalizeFirstLetter(_review.text.trim()),
            ),
          );
      await _recordSuggestions(items);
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

  /// One treatment per line: `N- [drug name] [note]`.
  Widget _lineEditor(int index) {
    final line = _lines[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text('${index + 1}-'),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: SuggestionField(
              controller: line.name,
              scope: SuggestionScopes.drugName,
              label: drugNameLabel,
              textDirection: TextDirection.ltr,
              // Drug names stay English even when the keyboard is left
              // on Arabic: Arabic-layout keystrokes convert on the fly.
              convertArabicKeyboard: true,
              capitalizeFirst: true,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: SuggestionField(
              controller: line.note,
              scope: SuggestionScopes.drugNote,
              label: drugNoteLabel,
              // Notes always hold Arabic text: on Windows, English
              // keyboard-layout keystrokes convert to the Arabic
              // letters on the same keys as they are typed.
              convertToArabicKeyboard: true,
              capitalizeFirst: true,
            ),
          ),
          if (_lines.length > 1)
            IconButton(
              tooltip: removeTreatment,
              onPressed: () => setState(() {
                line.dispose();
                _lines.removeAt(index);
              }),
              icon: const Icon(Icons.remove_circle_outline),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SectionLoading();
    }
    if (!ref.watch(accountRoleProvider).isAdmin) {
      return Center(child: Text(errNoPermission));
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Form(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                widget.existing == null
                    ? prescriptionNewTitle
                    : prescriptionEditTitle,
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
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          setState(() => _lines.add(_DrugLineControllers())),
                      icon: const Icon(Icons.add),
                      label: Text(addTreatment),
                    ),
                  ),
                const SizedBox(height: 12),
                SuggestionField(
                  controller: _review,
                  scope: SuggestionScopes.reviewAfter,
                  label: reviewAfterLabel,
                  hint: reviewAfterHint,
                  capitalizeFirst: true,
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
