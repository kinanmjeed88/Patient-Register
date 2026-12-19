import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';

/// Add/edit medical record (approved scope extension). `recordId == null`
/// creates a new record; otherwise the row is loaded and edited. Deletion is
/// available in edit mode (FK-restricted when a prescription references it).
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
  final _complaint = TextEditingController();
  final _diagnosis = TextEditingController();
  final _diseaseType = TextEditingController();
  final _illnessDuration = TextEditingController();
  final _notes = TextEditingController();
  final _visitDateText = TextEditingController();
  final _diagnosisDateText = TextEditingController();
  final _followUpDateText = TextEditingController();

  DateTime? _visitDate;
  DateTime? _diagnosisDate;
  DateTime? _followUpDate;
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
    _complaint.dispose();
    _diagnosis.dispose();
    _diseaseType.dispose();
    _illnessDuration.dispose();
    _notes.dispose();
    _visitDateText.dispose();
    _diagnosisDateText.dispose();
    _followUpDateText.dispose();
    super.dispose();
  }

  void _fillFrom(MedicalRecordSummary record) {
    _visitDate = record.visitDate;
    _setText(_visitDateText, formatDate(record.visitDate));
    _complaint.text = record.complaint ?? '';
    _diagnosis.text = record.diagnosis ?? '';
    _diseaseType.text = record.diseaseType ?? '';
    _illnessDuration.text = record.illnessDuration ?? '';
    _notes.text = record.notes ?? '';
    _diagnosisDate = record.diagnosisDate;
    _setText(
        _diagnosisDateText,
        record.diagnosisDate == null
            ? ''
            : formatDate(record.diagnosisDate!));
    _followUpDate = record.followUpDate;
    _setText(_followUpDateText,
        record.followUpDate == null ? '' : formatDate(record.followUpDate!));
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

  Future<void> _pickDate({
    required DateTime? current,
    required void Function(DateTime) onPicked,
    required TextEditingController controller,
  }) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime(2000),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      onPicked(picked);
      _setText(controller, formatDate(picked));
    });
  }

  /// Seeds a read-only date field (selection at the end keeps the controller
  /// value fully valid).
  void _setText(TextEditingController controller, String text) {
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// Stored instant for a picked calendar date: UTC noon keeps the same
  /// Baghdad calendar day regardless of the machine time zone.
  DateTime _storedDay(DateTime picked) =>
      DateTime.utc(picked.year, picked.month, picked.day, 12);

  Future<void> _save() async {
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _saving = true);
    try {
      final saved = await ref.read(recordsRepositoryProvider).save(
            MedicalRecordDraft(
              id: widget.recordId,
              patientId: widget.patientId,
              visitDate: _storedDay(_visitDate ?? todayInBaghdad()),
              complaint:
                  _complaint.text.trim().isEmpty ? null : _complaint.text.trim(),
              diagnosis:
                  _diagnosis.text.trim().isEmpty ? null : _diagnosis.text.trim(),
              diseaseType: _diseaseType.text.trim().isEmpty
                  ? null
                  : _diseaseType.text.trim(),
              diagnosisDate: _diagnosisDate,
              illnessDuration: _illnessDuration.text.trim().isEmpty
                  ? null
                  : _illnessDuration.text.trim(),
              notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
              followUpDate: _followUpDate,
            ),
          );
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(deleteRecord),
        content: Text(deleteRecordConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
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
    if (_seeding) {
      return const SectionLoading();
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
                _isEdit ? recordEditTitle : recordNewTitle,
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
                onTap: () => _pickDate(
                  current: _visitDate,
                  onPicked: (d) => _visitDate = d,
                  controller: _visitDateText,
                ),
                validator: (_) => _visitDate == null ? dateTimeRequired : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _complaint,
                maxLines: 3,
                decoration: InputDecoration(labelText: complaintLabel),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _diagnosis,
                maxLines: 3,
                decoration: InputDecoration(labelText: diagnosisLabel),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _diseaseType,
                decoration: InputDecoration(labelText: diseaseTypeLabel),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _diagnosisDateText,
                readOnly: true,
                decoration: InputDecoration(
                  labelText: diagnosisDateLabel,
                  suffixIcon: const Icon(Icons.event),
                ),
                onTap: () => _pickDate(
                  current: _diagnosisDate,
                  onPicked: (d) => _diagnosisDate = d,
                  controller: _diagnosisDateText,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _illnessDuration,
                decoration: InputDecoration(labelText: illnessDurationLabel),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _followUpDateText,
                readOnly: true,
                decoration: InputDecoration(
                  labelText: followUpDateLabel,
                  suffixIcon: const Icon(Icons.event),
                ),
                onTap: () => _pickDate(
                  current: _followUpDate,
                  onPicked: (d) => _followUpDate = d,
                  controller: _followUpDateText,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                maxLines: 3,
                decoration: InputDecoration(labelText: notesLabel),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(save),
              ),
              if (_isEdit) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _saving ? null : _delete,
                  child: Text(deleteRecord),
                ),
              ],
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
