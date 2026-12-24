import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/core/arabic_text.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';
import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/providers/suggestions_providers.dart';
import 'package:clinic_app/features/suggestions/ui/suggestion_field.dart';

/// Add/edit medical record (approved scope extension). `recordId == null`
/// creates a new record; otherwise the row is loaded and edited. Deletion
/// is available in edit mode (FK-restricted when a prescription references
/// the record).
///
/// Entry fields follow the consultation sheet (user 2026-12-19): PMH, P&H,
/// Chief Complaint and the findings boxes Examination / ECG / Echo / Cath
/// report / Lab tests. Each box suggests its own stored values as the user
/// types.
class RecordFormScreen extends ConsumerStatefulWidget {
  const RecordFormScreen({
    super.key,
    required this.patientId,
    this.recordId,
    this.existing,
  });

  final String patientId;
  final String? recordId;
  final MedicalRecordSummary? existing;

  @override
  ConsumerState<RecordFormScreen> createState() => _RecordFormScreenState();
}

class _RecordFormScreenState extends ConsumerState<RecordFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _visitDateText = TextEditingController();
  final _chief = TextEditingController();
  final _pmh = TextEditingController();
  final _ph = TextEditingController();
  final _examination = TextEditingController();
  final _ecg = TextEditingController();
  final _echo = TextEditingController();
  final _cath = TextEditingController();
  final _labs = TextEditingController();

  DateTime? _visitDate;
  MedicalRecordSummary? _legacy;
  bool _saving = false;
  bool _seeding = false;
  String? _error;

  bool get _isEdit => widget.recordId != null;

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      _seeding = widget.existing == null;
      if (widget.existing != null) {
        _fillFrom(widget.existing!);
      } else {
        _seed();
      }
    } else {
      _visitDate = todayInBaghdad();
      _setText(_visitDateText, formatDate(_visitDate!));
    }
  }

  @override
  void dispose() {
    _visitDateText.dispose();
    _chief.dispose();
    _pmh.dispose();
    _ph.dispose();
    _examination.dispose();
    _ecg.dispose();
    _echo.dispose();
    _cath.dispose();
    _labs.dispose();
    super.dispose();
  }

  void _fillFrom(MedicalRecordSummary record) {
    _legacy = record;
    _visitDate = record.visitDate;
    _setText(_visitDateText, formatDate(record.visitDate));
    _chief.text = record.complaint ?? '';
    _pmh.text = record.pmh ?? '';
    _ph.text = record.ph ?? '';
    _examination.text = record.examination ?? '';
    _ecg.text = record.ecg ?? '';
    _echo.text = record.echo ?? '';
    _cath.text = record.cathReport ?? '';
    _labs.text = record.labTests ?? '';
    _seeding = false;
  }

  Future<void> _seed() async {
    try {
      final rows = await ref
          .read(recordsRepositoryProvider)
          .listForPatient(widget.patientId);
      if (!mounted) return;
      MedicalRecordSummary? found;
      for (final row in rows) {
        if (row.id == widget.recordId) {
          found = row;
          break;
        }
      }
      if (found == null) {
        setState(() {
          _seeding = false;
          _error = notFound;
        });
        return;
      }
      final resolved = found;
      setState(() => _fillFrom(resolved));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _seeding = false;
        _error = mapErrorToArabic(e);
      });
    }
  }

  void _setText(TextEditingController controller, String text) {
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _visitDate ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _visitDate = picked;
      _setText(_visitDateText, formatDate(picked));
    });
  }

  /// Records every non-empty box value in its own suggestion dictionary
  /// (best-effort — never blocks the saved record).
  Future<void> _recordSuggestions() async {
    Future<void> keep(String scope, String value) async {
      if (value.trim().isEmpty) return;
      try {
        await ref
            .read(suggestionsRepositoryProvider)
            .record(scope, [capitalizeFirstLetter(value.trim())]);
      } catch (_) {
        // Dictionary upkeep is an enhancement; the record itself is saved.
      }
    }

    await keep(SuggestionScopes.chiefComplaint, _chief.text);
    await keep(SuggestionScopes.pmh, _pmh.text);
    await keep(SuggestionScopes.ph, _ph.text);
    await keep(SuggestionScopes.examination, _examination.text);
    await keep(SuggestionScopes.ecg, _ecg.text);
    await keep(SuggestionScopes.echo, _echo.text);
    await keep(SuggestionScopes.cathReport, _cath.text);
    await keep(SuggestionScopes.labTests, _labs.text);
  }

  /// Trimmed field value with a capital first letter, or null when empty.
  String? _cleanField(String text) {
    final trimmed = text.trim();
    return trimmed.isEmpty ? null : capitalizeFirstLetter(trimmed);
  }

  Future<void> _save() async {
    if (!ref.read(accountRoleProvider).isAdmin) {
      setState(() => _error = errNoPermission);
      return;
    }
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final visitDate = _visitDate;
    if (visitDate == null) {
      setState(() => _error = dateTimeRequired);
      return;
    }

    setState(() => _saving = true);
    try {
      final saved = await ref.read(recordsRepositoryProvider).save(
            MedicalRecordDraft(
              id: widget.recordId,
              patientId: widget.patientId,
              visitDate: DateTime.utc(
                  visitDate.year, visitDate.month, visitDate.day, 12),
              complaint: _cleanField(_chief.text),
              pmh: _cleanField(_pmh.text),
              ph: _cleanField(_ph.text),
              examination: _cleanField(_examination.text),
              ecg: _cleanField(_ecg.text),
              echo: _cleanField(_echo.text),
              cathReport: _cleanField(_cath.text),
              labTests: _cleanField(_labs.text),
              // Legacy clinical columns are preserved as loaded.
              diagnosis: _legacy?.diagnosis,
              followUpDate: _legacy?.followUpDate,
              diseaseType: _legacy?.diseaseType,
              diagnosisDate: _legacy?.diagnosisDate,
              illnessDuration: _legacy?.illnessDuration,
              notes: _legacy?.notes,
            ),
          );
      await _recordSuggestions();
      ref.invalidate(patientRecordsProvider(widget.patientId));
      if (!mounted) return;
      context.pop(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = mapErrorToArabic(e);
      });
    }
  }

  Future<void> _delete() async {
    if (!ref.read(accountRoleProvider).isAdmin) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(deleteRecord),
        content: Text(deleteRecordConfirm),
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
      await ref.read(recordsRepositoryProvider).delete(widget.recordId!);
      ref.invalidate(patientRecordsProvider(widget.patientId));
      if (!mounted) return;
      context.pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = mapErrorToArabic(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final readOnly = !ref.watch(accountRoleProvider).isAdmin;
    if (_seeding) {
      return const SectionLoading();
    }
    if (readOnly && !_isEdit) {
      return Center(child: Text(errNoPermission));
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            shrinkWrap: true,
            children: [
              Text(
                readOnly
                    ? recordViewTitle
                    : _isEdit
                        ? recordEditTitle
                        : recordNewTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _visitDateText,
                readOnly: true,
                decoration: InputDecoration(
                  labelText: visitDateLabel,
                  suffixIcon: const Icon(Icons.event),
                ),
                onTap: readOnly ? null : _pickDate,
                validator: (_) => _visitDate == null ? dateTimeRequired : null,
              ),
              const SizedBox(height: 12),
              SuggestionField(
                controller: _chief,
                capitalizeFirst: true,
                scope: SuggestionScopes.chiefComplaint,
                label: sheetChiefComplaintLabel,
                convertArabicKeyboard: true,
                readOnly: readOnly,
              ),
              const SizedBox(height: 12),
              SuggestionField(
                controller: _pmh,
                capitalizeFirst: true,
                scope: SuggestionScopes.pmh,
                label: sheetPmhLabel,
                convertArabicKeyboard: true,
                readOnly: readOnly,
              ),
              const SizedBox(height: 12),
              SuggestionField(
                controller: _ph,
                capitalizeFirst: true,
                scope: SuggestionScopes.ph,
                label: sheetPshLabel,
                convertArabicKeyboard: true,
                readOnly: readOnly,
              ),
              const SizedBox(height: 12),
              Text(
                '$sheetFindingsTitle:',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              SuggestionField(
                controller: _examination,
                capitalizeFirst: true,
                scope: SuggestionScopes.examination,
                label: sheetExaminationLabel,
                convertArabicKeyboard: true,
                readOnly: readOnly,
              ),
              const SizedBox(height: 12),
              SuggestionField(
                controller: _ecg,
                capitalizeFirst: true,
                scope: SuggestionScopes.ecg,
                label: sheetEcgLabel,
                convertArabicKeyboard: true,
                readOnly: readOnly,
              ),
              const SizedBox(height: 12),
              SuggestionField(
                controller: _echo,
                capitalizeFirst: true,
                scope: SuggestionScopes.echo,
                label: sheetEchoLabel,
                convertArabicKeyboard: true,
                readOnly: readOnly,
              ),
              const SizedBox(height: 12),
              SuggestionField(
                controller: _cath,
                capitalizeFirst: true,
                scope: SuggestionScopes.cathReport,
                label: sheetCathLabel,
                convertArabicKeyboard: true,
                readOnly: readOnly,
              ),
              const SizedBox(height: 12),
              SuggestionField(
                controller: _labs,
                scope: SuggestionScopes.labTests,
                label: sheetLabsLabel,
                convertArabicKeyboard: true,
                readOnly: readOnly,
                capitalizeFirst: true,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 20),
              if (!readOnly)
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(save),
                ),
              if (_isEdit && !readOnly) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _saving ? null : _delete,
                  child: Text(deleteRecord),
                ),
              ],
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => context.pop(),
                child: Text(readOnly ? back : cancel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
