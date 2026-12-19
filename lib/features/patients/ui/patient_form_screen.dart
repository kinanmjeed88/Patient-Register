import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/phone.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';

/// Add/edit patient form (spec section 8). `patientId == null` creates a new
/// patient; otherwise the record is loaded and edited.
///
/// Personal information contains only the four user-defined fields (name —
/// required, age, phone — required, address). Legacy clinical columns of an
/// edited patient are preserved untouched.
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
  final _ageText = TextEditingController();
  final _address = TextEditingController();

  PatientDetails? _loaded;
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
    _ageText.dispose();
    _address.dispose();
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
        _loaded = details;
        _fullName.text = details.fullName;
        _phone.text = details.phone;
        final age = yearsBetween(details.dateOfBirth);
        _ageText.text = age == null ? '' : age.toString();
        _address.text = details.address ?? '';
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
            title: Text(phoneLabel),
            content: Text(duplicatePhoneWarning(existing.fullName)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(continueAction),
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
        dateOfBirth: _ageText.text.trim().isEmpty
            ? null
            : dateOfBirthFromAge(int.parse(_ageText.text.trim())),
        address: _address.text.trim().isEmpty ? null : _address.text.trim(),
        // Legacy columns are preserved as loaded (no longer in the form).
        gender: _loaded?.gender,
        diseaseType: _loaded?.diseaseType,
        diagnosisDate: _loaded?.diagnosisDate,
        illnessDuration: _loaded?.illnessDuration,
        notes: _loaded?.notes,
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
                decoration: InputDecoration(labelText: fullNameLabel),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return requiredField;
                  if (text.length < 2) return fullNameTooShort;
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _ageText,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: ageLabel),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return null;
                  final age = int.tryParse(text);
                  if (age == null || age < 0 || age > 150) return ageInvalid;
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: phoneLabel),
                validator: (value) =>
                    normalizePhone(value ?? '') == null ? errPhoneInvalid : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _address,
                decoration: InputDecoration(labelText: addressLabel),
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
                          : Text(save),
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: _saving ? null : () => context.pop(),
                    child: Text(cancel),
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
