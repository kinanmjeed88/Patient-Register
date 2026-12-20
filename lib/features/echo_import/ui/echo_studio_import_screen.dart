import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/echo_import/data/echo_record_mapper.dart';
import 'package:clinic_app/features/echo_import/data/echo_studio_backup.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';

class EchoStudioImportScreen extends ConsumerStatefulWidget {
  const EchoStudioImportScreen({
    super.key,
    required this.patientId,
  });

  final String patientId;

  @override
  ConsumerState<EchoStudioImportScreen> createState() =>
      _EchoStudioImportScreenState();
}

class _EchoStudioImportScreenState
    extends ConsumerState<EchoStudioImportScreen> {
  List<EchoStudioReport> _reports = const [];
  final Set<String> _selectedIds = {};
  final Set<String> _locallyImportedIds = {};
  String? _fileName;
  String? _errorCode;
  bool _readingFile = false;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadLocalImportMarkers());
  }

  Future<void> _loadLocalImportMarkers() async {
    try {
      final raw = await ref.read(offlineStoreProvider).getJson(
            OfflineCacheKeys.echoImportsByPatient(widget.patientId),
          );
      if (!mounted || raw is! List) return;
      setState(() {
        _locallyImportedIds.addAll(raw.whereType<String>());
      });
    } catch (_) {
      // The medical-record cache remains the secondary duplicate check.
    }
  }

  Future<void> _rememberLocalImport(String reportId) async {
    final store = ref.read(offlineStoreProvider);
    final key = OfflineCacheKeys.echoImportsByPatient(widget.patientId);
    final raw = await store.getJson(key);
    final ids = <String>{
      ..._locallyImportedIds,
      if (raw is List) ...raw.whereType<String>(),
      reportId,
    };
    await store.putJson(key, ids.toList());
    if (mounted) setState(() => _locallyImportedIds.add(reportId));
  }

  Future<void> _chooseFile() async {
    setState(() {
      _readingFile = true;
      _errorCode = null;
      _reports = const [];
      _selectedIds.clear();
      _fileName = null;
    });
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['zip', 'json'],
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null) {
        throw const EchoStudioImportException('invalid_json');
      }
      final parsed = parseEchoStudioImport(bytes, fileName: file.name);
      if (!mounted) return;
      setState(() {
        _fileName = file.name;
        _reports = parsed;
        if (parsed.isEmpty) _errorCode = 'no_reports';
      });
    } on EchoStudioImportException catch (error) {
      if (!mounted) return;
      setState(() => _errorCode = error.code);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorCode = 'read_failed');
    } finally {
      if (mounted) setState(() => _readingFile = false);
    }
  }

  List<EchoStudioReport> _sameNameReports(PatientDetails patient) {
    final target = normalizeEchoPatientName(patient.fullName);
    if (target.isEmpty) return const [];
    return _reports
        .where((report) =>
            normalizeEchoPatientName(report.patientName) == target)
        .toList()
      ..sort((a, b) => b.studyDate.compareTo(a.studyDate));
  }

  bool _wasImported(List<MedicalRecordSummary> records, String reportId) =>
      _locallyImportedIds.contains(reportId) ||
      records.any((record) =>
          recordHasEchoStudioImport(record.notes, reportId));

  Future<bool> _confirmImport({
    required PatientDetails patient,
    required List<EchoStudioReport> reports,
  }) async {
    var verified = false;
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(echoImportConfirmTitle),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    echoTargetPatient,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(patient.fullName),
                  Text('$phoneLabel: ${patient.phone}'),
                  const SizedBox(height: 4),
                  Text(
                    '$echoStablePatientId: ${patient.id}',
                    style: Theme.of(context).textTheme.bodySmall,
                    textDirection: TextDirection.ltr,
                  ),
                  const Divider(height: 24),
                  for (final report in reports) ...[
                    Text(
                      '${formatDate(report.studyDate)} · $echoSourcePatient: ${report.patientName}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (report.age.isNotEmpty)
                      Text('$echoSourceAge: ${report.age}'),
                    if (report.fileNumber.isNotEmpty)
                      Text('$echoSourceFileNumber: ${report.fileNumber}'),
                    const SizedBox(height: 4),
                    Text('$echoConclusionLabel: ${report.conclusion}'),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    echoIdentityNotice,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: verified,
                    title: Text(echoConfirmIdentity),
                    onChanged: (value) =>
                        setDialogState(() => verified = value ?? false),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(cancel),
            ),
            FilledButton(
              onPressed: verified
                  ? () => Navigator.of(dialogContext).pop(true)
                  : null,
              child: Text(echoImportConfirmAction),
            ),
          ],
        ),
      ),
    );
    return accepted == true;
  }

  Future<void> _importSelected(
    PatientDetails patient,
    List<EchoStudioReport> selected,
    List<MedicalRecordSummary> existingRecords,
  ) async {
    if (selected.isEmpty || _importing) return;
    final fresh = selected
        .where((report) => !_wasImported(existingRecords, report.id))
        .toList();
    if (fresh.isEmpty) {
      setState(() => _errorCode = 'all_already_imported');
      return;
    }

    final confirmed = await _confirmImport(
      patient: patient,
      reports: fresh,
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _importing = true;
      _errorCode = null;
    });
    var imported = 0;
    try {
      for (final report in fresh) {
        await ref.read(recordsRepositoryProvider).save(
              echoReportToMedicalRecordDraft(
                report: report,
                patientId: patient.id,
              ),
            );
        imported++;
        await _rememberLocalImport(report.id);
      }
      ref.invalidate(patientRecordsProvider(patient.id));
      ref.invalidate(patientRecordsForEchoImportProvider(patient.id));
      if (!mounted) return;
      setState(() => _selectedIds.clear());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(echoImportSuccess(imported))),
      );
      context.pop();
    } catch (_) {
      ref.invalidate(patientRecordsProvider(patient.id));
      ref.invalidate(patientRecordsForEchoImportProvider(patient.id));
      if (!mounted) return;
      setState(() => _errorCode = 'save_failed');
      if (imported > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(echoImportSuccess(imported))),
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final patientAsync = ref.watch(patientDetailsProvider(widget.patientId));
    final recordsAsync =
        ref.watch(patientRecordsForEchoImportProvider(widget.patientId));

    return patientAsync.when(
      loading: () => const SectionLoading(),
      error: (error, _) => SectionError(
        error: error,
        onRetry: () => ref.invalidate(patientDetailsProvider(widget.patientId)),
      ),
      data: (patient) {
        if (patient == null) return EmptyBox(text: notFound);
        final records = recordsAsync.whenOrNull(data: (value) => value) ??
            const <MedicalRecordSummary>[];
        final recordsReady = recordsAsync.hasValue && !recordsAsync.isLoading;
        final sameNameReports = _sameNameReports(patient);
        final matching = sameNameReports
            .where((report) => report.hasConclusion)
            .toList();
        final selectable = matching
            .where((report) => !_wasImported(records, report.id))
            .toList();
        final selected = selectable
            .where((report) => _selectedIds.contains(report.id))
            .toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const BackButton(),
                      Expanded(
                        child: Text(
                          echoImportTitle,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(echoImportHelp),
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text(patient.fullName),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$phoneLabel: ${patient.phone}'),
                          Text(
                            '$echoStablePatientId: ${patient.id}',
                            textDirection: TextDirection.ltr,
                          ),
                        ],
                      ),
                      isThreeLine: true,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _readingFile || _importing ? null : _chooseFile,
                    icon: _readingFile
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.file_open_outlined),
                    label: Text(echoChooseFile),
                  ),
                  if (_fileName != null) ...[
                    const SizedBox(height: 6),
                    Text('$_fileName · ${echoReportCount(_reports.length)}'),
                  ],
                  if (_errorCode != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _errorCode == 'all_already_imported'
                          ? echoImportDuplicate
                          : echoImportFileError(_errorCode!),
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: _fileName == null
                  ? EmptyBox(text: echoChooseFile)
                  : matching.isEmpty
                      ? EmptyBox(
                          text: _reports.isEmpty
                              ? echoNoReports
                              : sameNameReports.isNotEmpty
                                  ? echoNoConclusion
                                  : echoNoMatchingName,
                        )
                      : recordsAsync.hasError
                          ? SectionError(
                              error: recordsAsync.error!,
                              onRetry: () => ref.invalidate(
                                patientRecordsForEchoImportProvider(
                                  widget.patientId,
                                ),
                              ),
                            )
                          : !recordsReady
                              ? const SectionLoading()
                              : ListView(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              children: [
                                for (final report in matching)
                                  _reportTile(
                                    report,
                                    alreadyImported:
                                        _wasImported(records, report.id),
                                    selected:
                                        _selectedIds.contains(report.id),
                                    onChanged: report.hasConclusion &&
                                            !_wasImported(records, report.id) &&
                                            !_importing
                                        ? (value) => setState(() {
                                              if (value == true) {
                                                _selectedIds.add(report.id);
                                              } else {
                                                _selectedIds.remove(report.id);
                                              }
                                            })
                                        : null,
                                  ),
                              ],
                            ),
            ),
            if (selected.isNotEmpty)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _importing
                          ? null
                          : () => _importSelected(patient, selected, records),
                      icon: _importing
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.move_to_inbox_outlined),
                      label: Text(echoImportSelectedCount(selected.length)),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _reportTile(
    EchoStudioReport report, {
    required bool alreadyImported,
    required bool selected,
    required ValueChanged<bool?>? onChanged,
  }) {
    final meta = <String>[
      '$echoSourcePatient: ${report.patientName}',
      if (report.age.isNotEmpty) '$echoSourceAge: ${report.age}',
      if (report.fileNumber.isNotEmpty)
        '$echoSourceFileNumber: ${report.fileNumber}',
    ].join(' · ');
    return Card(
      child: CheckboxListTile(
        value: selected,
        onChanged: onChanged,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(formatDate(report.studyDate)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(meta),
            const SizedBox(height: 4),
            Text(
              report.hasConclusion
                  ? '$echoConclusionLabel: ${report.conclusion}'
                  : echoNoConclusion,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        secondary: alreadyImported
            ? Tooltip(
                message: echoAlreadyImported,
                child: const Icon(Icons.check_circle, color: Colors.green),
              )
            : const Icon(Icons.description_outlined),
      ),
    );
  }
}
