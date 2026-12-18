import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/phone.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';

/// Add/edit patient form (spec section 8). `patientId == null` creates a new
/// patient; otherwise the record is loaded and edited.
class PatientFormScreen extends ConsumerStatefulWidget {
  const PatientFormScreen({super.key, this.patientId});

  final String? patientId;

  @override
  ConsumerState<PatientFormScreen> createState() => _PatientFormScreenState();
}

class _PatientFormScreenState extends ConsumerState<PatientFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullName = TextEditingController();
  final _phone = TextEditingController();
  final _dobText = TextEditingController();
  final _diagnosisText = TextEditingController();
  final _address = TextEditingController();
  final _diseaseType = TextEditingController();
  final _illnessDuration = TextEditingController();
  final _notes = TextEditingController();

  DateTime? _dateOfBirth;
  DateTime? _diagnosisDate;
  String? _gender;
  bool _saving = false;
  bool _seeding = false;
  String? _error;

  bool get _isEdit => widget.patientId != null;

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      _seeding = true;
      _seed();
    }
  }

  @override
  void dispose() {
    _fullName.dispose();
    _phone.dispose();
    _dobText.dispose();
    _diagnosisText.dispose();
    _address.dispose();
    _diseaseType.dispose();
    _illnessDuration.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _seed() async {
    try {
      final details =
          await ref.read(patientsRepositoryProvider).getById(widget.patientId!);
      if (!mounted) return;
      if (details == null) {
        setState(() {
          _seeding = false;
          _error = notFound;
        });
        return;
      }
      setState(() {
        _fullName.text = details.fullName;
        _phone.text = details.phone;
        _dateOfBirth = details.dateOfBirth;
        _dobText.text =
            details.dateOfBirth == null ? '' : formatDate(details.dateOfBirth!);
        _diagnosisDate = details.diagnosisDate;
        _diagnosisText.text = details.diagnosisDate == null
            ? ''
            : formatDate(details.diagnosisDate!);
        _gender = details.gender;
        _address.text = details.address ?? '';
        _diseaseType.text = details.diseaseType ?? '';
        _illnessDuration.text = details.illnessDuration ?? '';
        _notes.text = details.notes ?? '';
        _seeding = false;
      });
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
      controller.text = formatDate(picked);
    });
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final phone = normalizePhone(_phone.text);
    if (phone == null) {
      setState(() => _error = errPhoneInvalid);
      return;
    }

    setState(() => _saving = true);
    try {
      final repository = ref.read(patientsRepositoryProvider);

      // Non-blocking duplicate-phone warning (spec section 8).
      final existing =
          await repository.findByPhone(phone, excludeId: widget.patientId);
      if (!mounted) return;
      if (existing != null) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text(phoneLabel),
            content: Text(duplicatePhoneWarning(existing.fullName)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text(cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text(continueAction),
              ),
            ],
          ),
        );
        if (proceed != true) {
          if (mounted) setState(() => _saving = false);
          return;
        }
      }

      await repository.save(PatientDraft(
        id: widget.patientId,
        fullName: _fullName.text,
        phone: phone,
        dateOfBirth: _dateOfBirth,
        gender: _gender,
        address: _address.text.trim().isEmpty ? null : _address.text.trim(),
        diseaseType: _diseaseType.text.trim().isEmpty
            ? null
            : _diseaseType.text.trim(),
        diagnosisDate: _diagnosisDate,
        illnessDuration: _illnessDuration.text.trim().isEmpty
            ? null
            : _illnessDuration.text.trim(),
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      ));

      ref.read(patientsListVersionProvider.notifier).state += 1;
      ref.invalidate(patientDetailsProvider);
      ref.invalidate(patientsSearchProvider);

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
                _isEdit ? editPatient : newPatient,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _fullName,
                decoration: const InputDecoration(labelText: fullNameLabel),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return requiredField;
                  if (text.length < 2) return fullNameTooShort;
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: phoneLabel),
                validator: (value) =>
                    normalizePhone(value ?? '') == null ? errPhoneInvalid : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _dobText,
                readOnly: true,
                decoration: InputDecoration(
                  labelText: dateOfBirthLabel,
                  suffixIcon: const Icon(Icons.calendar_today),
                ),
                onTap: () => _pickDate(
                  current: _dateOfBirth,
                  onPicked: (date) => _dateOfBirth = date,
                  controller: _dobText,
                ),
              ),
              if (_dateOfBirth != null) ...[
                const SizedBox(height: 4),
                Text(
                  formatAge(_dateOfBirth),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 12),
              _GenderField(
                value: _gender,
                onChanged: (value) => setState(() => _gender = value),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _address,
                decoration: const InputDecoration(labelText: addressLabel),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _diseaseType,
                decoration: const InputDecoration(labelText: diseaseTypeLabel),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _diagnosisText,
                readOnly: true,
                decoration: InputDecoration(
                  labelText: diagnosisDateLabel,
                  suffixIcon: const Icon(Icons.calendar_today),
                ),
                onTap: () => _pickDate(
                  current: _diagnosisDate,
                  onPicked: (date) => _diagnosisDate = date,
                  controller: _diagnosisText,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _illnessDuration,
                decoration:
                    const InputDecoration(labelText: illnessDurationLabel),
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
      ),
    );
  }
}

class _GenderField extends StatelessWidget {
  const _GenderField({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(genderLabel, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text(genderMale),
              selected: value == 'male',
              onSelected: (selected) =>
                  onChanged(selected ? 'male' : null),
            ),
            ChoiceChip(
              label: const Text(genderFemale),
              selected: value == 'female',
              onSelected: (selected) =>
                  onChanged(selected ? 'female' : null),
            ),
          ],
        ),
      ],
    );
  }
}
