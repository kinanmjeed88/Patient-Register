import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/phone.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/prescriptions/ui/clinic_sheet_lines.dart';

/// Add/edit patient form (spec section 8). `patientId == null` creates a new
/// patient; otherwise the record is loaded and edited.
///
/// Personal information contains the four user-defined fields (name —
/// required, age, phone — required, address) with the vital-sign numbers
/// directly underneath them, one line each and no separate vitals title.
/// Legacy clinical columns of an edited patient are preserved untouched.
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
  final _sys = TextEditingController();
  final _dia = TextEditingController();
  final _pr = TextEditingController();
  final _spo2 = TextEditingController();
  final _temp = TextEditingController();
  String _seededVitalsSignature = '';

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
    _sys.dispose();
    _dia.dispose();
    _pr.dispose();
    _spo2.dispose();
    _temp.dispose();
    super.dispose();
  }

  String get _vitalsSignature =>
      [_sys.text, _dia.text, _pr.text, _spo2.text, _temp.text].join('|');

  bool get _hasAnyVitals => [
        _sys.text,
        _dia.text,
        _pr.text,
        _spo2.text,
        _temp.text,
      ].any((text) => text.trim().isNotEmpty);

  Future<void> _saveVitals(String patientId) async {
    await ref.read(vitalsRepositoryProvider).save(VitalsDraft(
          patientId: patientId,
          bpSys: int.tryParse(_sys.text.trim()),
          bpDia: int.tryParse(_dia.text.trim()),
          pr: int.tryParse(_pr.text.trim()),
          spo2: int.tryParse(_spo2.text.trim()),
          temperature: double.tryParse(_temp.text.trim()),
        ));
    ref.invalidate(patientVitalsProvider(patientId));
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
      final vitals = await ref
          .read(vitalsRepositoryProvider)
          .fetchForPatient(widget.patientId!)
          .catchError((_) => null);
      if (!mounted) return;
      setState(() {
        _loaded = details;
        _fullName.text = details.fullName;
        _phone.text = details.phone;
        final age = yearsBetween(details.dateOfBirth);
        _ageText.text = age == null ? '' : age.toString();
        _address.text = details.address ?? '';
        final fresh =
            (vitals == null || !vitals.isFresh(DateTime.now().toUtc()))
                ? null
                : vitals;
        _sys.text = fresh?.bpSys?.toString() ?? '';
        _dia.text = fresh?.bpDia?.toString() ?? '';
        _pr.text = fresh?.pr?.toString() ?? '';
        _spo2.text = fresh?.spo2?.toString() ?? '';
        _temp.text = fresh == null ? '' : formatTemp(fresh.temperature);
        _seededVitalsSignature = _vitalsSignature;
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
    final role = ref.read(accountRoleProvider);
    final permissions = ref.read(accountPermissionsProvider);
    if (!role.canCreatePatients ||
        (_isEdit && !permissions.canEditPatients)) {
      setState(() => _error = errNoPermission);
      return;
    }
    final canEditVitals =
        !_isEdit || role.isAdmin || permissions.canEditPatients;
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

      final savedPatient = await repository.save(PatientDraft(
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

      // Vitals typed under the personal information save with the
      // patient: on create when anything was entered, and on edit only
      // when the numbers changed (so editing the name alone does not
      // refresh the measurement time).
      if (canEditVitals &&
          (_isEdit
              ? _vitalsSignature != _seededVitalsSignature
              : _hasAnyVitals)) {
        await _saveVitals(savedPatient.id);
      }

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
    final role = ref.watch(accountRoleProvider);
    final permissions = ref.watch(accountPermissionsProvider);
    if (_seeding) {
      return const SectionLoading();
    }
    if (_isEdit && !permissions.canEditPatients) {
      return Center(child: Text(errNoPermission));
    }
    final canEditVitals =
        !_isEdit || role.isAdmin || permissions.canEditPatients;

    // Bounded-height scrollable: a shrinkWrap list inside Center cannot
    // scroll when the content is taller than the window (small Windows
    // windows, landscape phones), which hid the vitals rows and Save.
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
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
              const SizedBox(height: 12),
              // Vitals directly under the personal information, one line
              // per point and with no separate vitals heading.
              VitalNumberRow(
                label: '$sheetBpLabel ($sheetBpUnit)',
                trailing: sheetBpUnit,
                fields: [_sys, _dia],
                divider: '/',
                readOnly: !canEditVitals,
              ),
              VitalNumberRow(
                label: '$sheetPrLabel ($sheetPrUnit)',
                trailing: sheetPrUnit,
                fields: [_pr],
                readOnly: !canEditVitals,
              ),
              VitalNumberRow(
                label: '$sheetSpo2Label ($sheetSpo2Unit)',
                trailing: sheetSpo2Unit,
                fields: [_spo2],
                readOnly: !canEditVitals,
              ),
              VitalNumberRow(
                label: '$sheetTempLabel ($sheetTempUnit)',
                trailing: sheetTempUnit,
                fields: [_temp],
                readOnly: !canEditVitals,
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
