import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/appointments/providers/appointments_providers.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/data/vitals_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/prescriptions/providers/prescriptions_providers.dart';
import 'package:clinic_app/features/prescriptions/ui/clinic_sheet_lines.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';

/// Patient file (spec section 8): fixed summary header + four tabs —
/// full data, appointments, medical records, prescriptions (last).
class PatientFileScreen extends ConsumerWidget {
  const PatientFileScreen({super.key, required this.patientId});

  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(accountRoleProvider);
    final permissions = ref.watch(accountPermissionsProvider);
    final canManage = role.isAdmin;
    final patientAsync = ref.watch(patientDetailsProvider(patientId));

    return patientAsync.when(
      loading: () => const SectionLoading(),
      error: (e, _) => SectionError(
        error: e,
        onRetry: () => ref.invalidate(patientDetailsProvider(patientId)),
      ),
      data: (patient) {
        if (patient == null) {
          return EmptyBox(text: notFound);
        }
        return DefaultTabController(
          length: 4,
          child: Column(
            children: [
              _PatientHeader(
                patient: patient,
                canEdit: permissions.canEditPatients,
                canDelete: permissions.canDeletePatients,
                canManage: canManage,
              ),
              Material(
                child: TabBar(
                  isScrollable: true,
                  tabs: [
                    Tab(text: tabFullData),
                    Tab(text: navAppointments),
                    Tab(text: tabRecords),
                    Tab(text: tabPrescriptions),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _FullDataPanel(patient: patient),
                    _AppointmentsPanel(patientId: patientId),
                    _RecordsPanel(patientId: patientId, canManage: canManage),
                    _PrescriptionsPanel(
                      patientId: patientId,
                      canManage: canManage,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PatientHeader extends ConsumerWidget {
  const _PatientHeader({
    required this.patient,
    this.canEdit = false,
    this.canDelete = false,
    this.canManage = false,
  });

  final PatientDetails patient;
  final bool canEdit;
  final bool canDelete;
  final bool canManage;

  /// Hard delete (approved scope extension). FKs reject when the patient has
  /// appointments or medical records -> errHasRelatedData.
  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    if (!ref.read(accountPermissionsProvider).canDeletePatients) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(deletePatient),
        content: Text(deletePatientConfirm),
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
      await ref.read(patientsRepositoryProvider).delete(patient.id);
      ref.read(patientsListVersionProvider.notifier).state += 1;
      ref.invalidate(patientsSearchProvider);
      if (!context.mounted) return;
      context.go('/patients');
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  Future<void> _toggleActive(BuildContext context, WidgetRef ref) async {
    if (!ref.read(accountRoleProvider).isAdmin) return;
    final active = patient.isActive;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(active ? disableAction : enableAction),
        content: Text(active ? disableConfirm : enableConfirm),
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
      await ref
          .read(patientsRepositoryProvider)
          .setActive(patient.id, active: !active);
      ref.read(patientsListVersionProvider.notifier).state += 1;
      ref.invalidate(patientDetailsProvider(patient.id));
      ref.invalidate(patientsSearchProvider);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasVisits =
        patient.firstVisitDate != null || patient.lastVisitDate != null;

    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      patient.fullName,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatAge(patient.dateOfBirth),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              if (canEdit)
                IconButton(
                  tooltip: editPatient,
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () =>
                      context.push('/patients/${patient.id}/edit'),
                ),
              if (canDelete)
                IconButton(
                  tooltip: deletePatient,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _delete(context, ref),
                ),
              if (canManage)
                FilledButton.tonal(
                  onPressed: () => _toggleActive(context, ref),
                  child: Text(patient.isActive ? disableAction : enableAction),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (hasVisits)
            Text(
              '$firstVisitLabel: ${patient.firstVisitDate != null ? formatDate(patient.firstVisitDate!) : dash}'
              '  ·  '
              '$lastVisitLabel: ${patient.lastVisitDate != null ? formatDate(patient.lastVisitDate!) : dash}',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            Text(
              noVisits,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

class _FullDataPanel extends StatelessWidget {
  const _FullDataPanel({required this.patient});

  final PatientDetails patient;

  Widget _row(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(value, style: Theme.of(context).textTheme.bodyLarge),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Personal information contains only the user-defined fields (name and
    // age are in the header): phone + address here. The vitals used to be
    // a separate tab; they now live in this same scrollable page, under
    // their own title below the personal information.
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _row(context, phoneLabel, patient.phone),
        _row(context, addressLabel, patient.address ?? dash),
        const SizedBox(height: 24),
        Text(
          vitalsTitle,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        _VitalsPanel(patientId: patient.id, embedded: true),
      ],
    );
  }
}

class _AppointmentsPanel extends ConsumerWidget {
  const _AppointmentsPanel({required this.patientId});

  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(patientAppointmentsProvider(patientId));
    return async.when(
      loading: () => const SectionLoading(),
      error: (e, _) => SectionError(
        error: e,
        onRetry: () => ref.invalidate(patientAppointmentsProvider(patientId)),
      ),
      data: (items) {
        if (items.isEmpty) return EmptyBox(text: emptyList);
        return ListView(
          children: [
            for (final a in items)
              ListTile(
                title: Text(formatDateTime(a.appointmentTime)),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(statusLabel(a.status)),
                    if (a.notes != null && a.notes!.isNotEmpty)
                      Text(a.notes!),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _RecordsPanel extends ConsumerWidget {
  const _RecordsPanel({required this.patientId, this.canManage = false});

  final String patientId;
  final bool canManage;

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    MedicalRecordSummary record,
  ) async {
    if (!ref.read(accountRoleProvider).isAdmin) return;
    final ok = await showDialog<bool>(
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
    if (ok != true) return;
    try {
      await ref.read(recordsRepositoryProvider).delete(record.id);
      ref.invalidate(patientRecordsProvider(patientId));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(patientRecordsProvider(patientId));
    return Column(
      children: [
        if (canManage) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () =>
                    context.push('/patients/$patientId/records/new'),
                icon: const Icon(Icons.add),
                label: Text(addRecord),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () =>
                    context.push('/patients/$patientId/echo-studio'),
                icon: const Icon(Icons.monitor_heart_outlined),
                label: Text(echoEmbeddedSection),
              ),
            ),
          ),
        ],
        Expanded(
          child: async.when(
            loading: () => const SectionLoading(),
            error: (e, _) => SectionError(
              error: e,
              onRetry: () => ref.invalidate(patientRecordsProvider(patientId)),
            ),
            data: (items) {
              if (items.isEmpty) return EmptyBox(text: emptyList);
              return ListView(
                children: [
                  for (final r in items)
                    ListTile(
                      title: Text(formatDate(r.visitDate)),
                      subtitle: Text(
                        [
                          if (r.complaint != null && r.complaint!.isNotEmpty)
                            '$complaintLabel: ${r.complaint}',
                          if (r.diagnosis != null && r.diagnosis!.isNotEmpty)
                            '$diagnosisLabel: ${r.diagnosis}',
                          if (r.echo != null && r.echo!.isNotEmpty)
                            '$sheetEchoLabel: ${r.echo}',
                        ].join('\n'),
                      ),
                      trailing: canManage
                          ? IconButton(
                              tooltip: deleteRecord,
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _confirmDelete(context, ref, r),
                            )
                          : null,
                      onTap: () => context.push(
                        '/patients/$patientId/records/${r.id}',
                        extra: r,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PrescriptionsPanel extends ConsumerWidget {
  const _PrescriptionsPanel({required this.patientId, this.canManage = false});

  final String patientId;
  final bool canManage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(patientPrescriptionsProvider(patientId));
    return Column(
      children: [
        if (canManage)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () =>
                    context.push('/patients/$patientId/prescriptions/new'),
                icon: const Icon(Icons.add),
                label: Text(addPrescription),
              ),
            ),
          ),
        Expanded(
          child: async.when(
            loading: () => const SectionLoading(),
            error: (e, _) => SectionError(
              error: e,
              onRetry: () =>
                  ref.invalidate(patientPrescriptionsProvider(patientId)),
            ),
            data: (items) {
              if (items.isEmpty) return EmptyBox(text: emptyList);
              return ListView(
                children: [
                  for (final p in items)
                    ListTile(
                      title: Text(prescriptionTitle(p.rxNumber)),
                      subtitle: Text(
                        [
                          formatDate(p.visitDate),
                          medicationsCount(p.items.length),
                          if (p.items.isNotEmpty)
                            p.items
                                .take(2)
                                .map((item) => item.name)
                                .join('، '),
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => context.push(
                        '/patients/$patientId/prescriptions/${p.id}',
                        extra: p,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Vitals section (approved scope extension): the four fixed vital points
/// with number-only entry, shown under the personal information in the
/// full-data page. The values live for 24 hours and then read as zeros.
/// [embedded] drops the panel's own scrolling/padding so it can sit
/// inside the full-data page's ListView.
class _VitalsPanel extends ConsumerStatefulWidget {
  const _VitalsPanel({required this.patientId, this.embedded = false});

  final String patientId;
  final bool embedded;

  @override
  ConsumerState<_VitalsPanel> createState() => _VitalsPanelState();
}

class _VitalsPanelState extends ConsumerState<_VitalsPanel> {
  final _sys = TextEditingController();
  final _dia = TextEditingController();
  final _pr = TextEditingController();
  final _spo2 = TextEditingController();
  final _temp = TextEditingController();
  bool _saving = false;
  bool _seeded = false;
  String _seededRowSignature = '';
  String _seededVitalsSignature = '';

  String get _vitalsSignature =>
      [_sys.text, _dia.text, _pr.text, _spo2.text, _temp.text].join('|');

  String _rowSignature(VitalsSnapshot? row) {
    if (row == null) return 'none';
    return [
      row.patientId,
      row.measuredAt.toUtc().toIso8601String(),
      row.bpSys,
      row.bpDia,
      row.pr,
      row.spo2,
      row.temperature,
    ].join('|');
  }

  @override
  void dispose() {
    _sys.dispose();
    _dia.dispose();
    _pr.dispose();
    _spo2.dispose();
    _temp.dispose();
    super.dispose();
  }

  void _seedFrom(VitalsSnapshot? row) {
    final rowSignature = _rowSignature(row);
    if (_seeded && rowSignature == _seededRowSignature) return;
    // Do not overwrite numbers the user is currently typing. A genuinely new
    // server snapshot is applied when the fields are not dirty; after a save
    // `_seeded` is reset so the confirmed server row is loaded as well.
    if (_seeded && _vitalsSignature != _seededVitalsSignature) return;
    _seeded = true;
    _seededRowSignature = rowSignature;
    final fresh = row == null || !row.isFresh(DateTime.now().toUtc())
        ? null
        : row;
    _sys.text = fresh?.bpSys?.toString() ?? '';
    _dia.text = fresh?.bpDia?.toString() ?? '';
    _pr.text = fresh?.pr?.toString() ?? '';
    _spo2.text = fresh?.spo2?.toString() ?? '';
    _temp.text = fresh == null ? '' : formatTemp(fresh.temperature);
    _seededVitalsSignature = _vitalsSignature;
  }

  Future<void> _save() async {
    final role = ref.read(accountRoleProvider);
    final permissions = ref.read(accountPermissionsProvider);
    final existing =
        ref.read(patientVitalsProvider(widget.patientId)).valueOrNull;
    if (!role.canCreateVitals ||
        (!role.isAdmin && existing != null && !permissions.canEditPatients)) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errNoPermission)));
      }
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(vitalsRepositoryProvider).save(VitalsDraft(
            patientId: widget.patientId,
            bpSys: int.tryParse(_sys.text.trim()),
            bpDia: int.tryParse(_dia.text.trim()),
            pr: int.tryParse(_pr.text.trim()),
            spo2: int.tryParse(_spo2.text.trim()),
            temperature: double.tryParse(_temp.text.trim()),
          ));
      ref.invalidate(patientVitalsProvider(widget.patientId));
      if (!mounted) return;
      setState(() => _seeded = false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(patientVitalsProvider(widget.patientId));
    return async.when(
      loading: () => const SectionLoading(),
      error: (e, _) => SectionError(
        error: e,
        onRetry: () =>
            ref.invalidate(patientVitalsProvider(widget.patientId)),
      ),
      data: (row) {
        final role = ref.watch(accountRoleProvider);
        final permissions = ref.watch(accountPermissionsProvider);
        // The first measurement remains available to secondary accounts.
        // Updating an existing measurement requires the patient-edit grant.
        final canSave = role.isAdmin ||
            (role.canCreateVitals &&
                (row == null || permissions.canEditPatients));
        _seedFrom(row);
        final now = DateTime.now().toUtc();
        final effective = (row ??
                VitalsSnapshot(
                  patientId: widget.patientId,
                  measuredAt: now.subtract(VitalsSnapshot.freshness * 2),
                ))
            .effectiveAt(now);
        final content = <Widget>[
            // The exact one-line strip of the printed sheet, left to right.
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                vitalsFields(effective).join('   '),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              row == null
                  ? vitalsNone
                  : '$vitalsLastMeasuredLabel: ${formatDateTime(row.measuredAt)}'
                      '${row.isFresh(now) ? '' : ' — $vitalsExpired'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            VitalNumberRow(
              label: '$sheetBpLabel ($sheetBpUnit)',
              trailing: sheetBpUnit,
              fields: [_sys, _dia],
              divider: '/',
              readOnly: !canSave,
            ),
            VitalNumberRow(
              label: '$sheetPrLabel ($sheetPrUnit)',
              trailing: sheetPrUnit,
              fields: [_pr],
              readOnly: !canSave,
            ),
            VitalNumberRow(
              label: '$sheetSpo2Label ($sheetSpo2Unit)',
              trailing: sheetSpo2Unit,
              fields: [_spo2],
              readOnly: !canSave,
            ),
            VitalNumberRow(
              label: '$sheetTempLabel ($sheetTempUnit)',
              trailing: sheetTempUnit,
              fields: [_temp],
              readOnly: !canSave,
            ),
            const SizedBox(height: 8),
            Text(
              canSave ? vitalsNumbersHint : readOnlyLabel,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (canSave) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(save),
              ),
            ],
        ];
        if (widget.embedded) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: content,
          );
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: content,
        );
      },
    );
  }

}
