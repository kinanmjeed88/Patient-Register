import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/arabic_text.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/echo_import/data/echo_external_browser.dart';
import 'package:clinic_app/features/echo_import/data/echo_record_mapper.dart';
import 'package:clinic_app/features/echo_import/data/echo_report_payload.dart';
import 'package:clinic_app/features/echo_import/data/echo_studio_asset_interceptor.dart';
import 'package:clinic_app/features/echo_import/data/echo_studio_local_server.dart';
import 'package:clinic_app/features/echo_import/data/echo_webview_environment.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';

/// Full, locally bundled Echo Report Studio embedded in Patient Register.
/// Reports live in the WebView's persistent IndexedDB; approved conclusions
/// are written to the selected patient's offline-first medical record.
class EchoStudioImportScreen extends ConsumerStatefulWidget {
  const EchoStudioImportScreen({super.key, this.patientId});

  final String? patientId;

  @override
  ConsumerState<EchoStudioImportScreen> createState() =>
      _EchoStudioImportScreenState();
}

class _EchoStudioImportScreenState
    extends ConsumerState<EchoStudioImportScreen> {
  String? _selectedPatientId;
  String _patientQuery = '';
  double _progress = 0;
  bool _patientSeedSent = false;
  InAppWebViewController? _webViewController;

  // Resolved once: the interceptor's virtual host on most platforms, the
  // loopback server URL on Windows (see EchoStudioLocalServer), plus the
  // explicit Windows WebView2 environment (see EchoWebViewEnvironment).
  final Future<EchoWebViewLaunch> _launch = EchoWebViewEnvironment.load();

  // Windows opens Echo in the system browser instead of any in-app
  // WebView (both WebView2 surfaces stayed blank white on the user's
  // machine); see EchoExternalBrowser. The page's bridge calls then
  // arrive through the loopback server shim, so this screen registers
  // its report handlers there (see [_bridgeHandler]) and saving a
  // report from the browser still imports into the patient file.
  bool _browserOpenFailed = false;
  String? _autoOpenPatientId;
  EchoWebViewLaunch? _lastLaunch;

  late final EchoBridgeHandler _bridgeHandler = _handleBridgeCall;

  Future<Object?> _handleBridgeCall(String name, Object? payload) async {
    if (name == 'echoReportFound') return _onReportFound([payload]);
    if (name == 'echoReportSaved') return _onReportSaved([payload]);
    return const {'ok': false, 'reason': 'unknown_handler'};
  }

  @override
  void dispose() {
    if (EchoStudioLocalServer.bridgeHandler == _bridgeHandler) {
      EchoStudioLocalServer.bridgeHandler = null;
      EchoStudioLocalServer.bridgeContextJson = null;
    }
    super.dispose();
  }

  void _scheduleAutoOpen(EchoWebViewLaunch launch, PatientDetails patient) {
    _lastLaunch = launch;
    // The system-browser page cannot be scripted by Flutter, so the
    // patient context rides along in the server-injected bridge shim.
    EchoStudioLocalServer.bridgeContextJson =
        jsonEncode(_contextDetail(patient));
    if (_autoOpenPatientId == patient.id) return;
    _autoOpenPatientId = patient.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openEchoInBrowser());
    });
  }

  Future<void> _openEchoInBrowser() async {
    final launch = _lastLaunch;
    if (launch == null) return;
    final opened = await EchoExternalBrowser.open(launch.documentUri);
    if (!mounted) return;
    setState(() => _browserOpenFailed = !opened);
  }

  Widget _windowsPlaceholder(PatientDetails patient) {
    final uri = _lastLaunch?.documentUri;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.medical_services_outlined, size: 48),
            const SizedBox(height: 12),
            Text(echoWindowsOpensInBrowser, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(echoImportReturnHint, textAlign: TextAlign.center),
            if (_browserOpenFailed) ...[
              const SizedBox(height: 8),
              Text(echoBrowserOpenFailed, textAlign: TextAlign.center),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _openEchoInBrowser,
              icon: const Icon(Icons.open_in_new),
              label: Text(echoOpenInBrowser),
            ),
            if (uri != null) ...[
              const SizedBox(height: 12),
              SelectableText(
                uri.toString(),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _selectedPatientId = widget.patientId;
    // Windows system-browser bridge receiver (see _bridgeHandler).
    EchoStudioLocalServer.bridgeHandler = _bridgeHandler;
  }

  String _nameKey(String value) =>
      normalizeArabic(value).replaceAll(RegExp(r'\s+'), ' ').trim();

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Map<String, dynamic>? _reportFromBridge(List<dynamic> args) {
    if (args.isEmpty) return null;
    final value = args.first;
    if (value is Map) {
      try {
        return Map<String, dynamic>.from(value);
      } catch (_) {
        return null;
      }
    }
    if (value is String) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<dynamic> _onReportFound(List<dynamic> args) async {
    final raw = _reportFromBridge(args);
    if (raw == null) return {'ok': false, 'reason': 'invalid_report'};
    await _reviewAndSave(EchoReportPayload.tryParse(raw), raw, existingArchive: true);
    return {'ok': true};
  }

  Future<dynamic> _onReportSaved(List<dynamic> args) async {
    final raw = _reportFromBridge(args);
    if (raw == null) return {'ok': false, 'reason': 'invalid_report'};
    await _reviewAndSave(EchoReportPayload.tryParse(raw), raw, existingArchive: false);
    return {'ok': true};
  }

  Future<void> _reviewAndSave(
    EchoReportPayload? payload,
    Map<String, dynamic> raw, {
    required bool existingArchive,
  }) async {
    final patientId = _selectedPatientId;
    if (payload == null || patientId == null) {
      _showMessage(echoImportFailure);
      return;
    }

    final patient = await ref.read(patientDetailsProvider(patientId).future);
    if (!mounted || patient == null) return;
    if (_nameKey(payload.patientName) != _nameKey(patient.fullName)) {
      _showMessage(echoNoMatchingName);
      return;
    }
    if (payload.conclusion.isEmpty) {
      if (!existingArchive) _showMessage(echoNoConclusion);
      return;
    }

    final records = await ref.read(patientRecordsForEchoImportProvider(patientId).future);
    MedicalRecordSummary? existing;
    final marker = echoStudioImportMarker(payload.id);
    for (final record in records) {
      if (record.notes?.split('\n').any((line) => line.trim() == marker) ?? false) {
        existing = record;
        break;
      }
    }
    if (!mounted) return;

    final choice = await showDialog<_EchoReportChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(existingArchive ? echoImportTitle : echoImportConfirmTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$echoTargetPatient: ${patient.fullName}'),
              const SizedBox(height: 6),
              Text('$echoStablePatientId: ${patient.id}'),
              const SizedBox(height: 6),
              Text('$echoSourcePatient: ${payload.patientName}'),
              Text('$echoSourceAge: ${payload.age.isEmpty ? '—' : payload.age}'),
              Text('$echoSourceFileNumber: ${payload.fileNumber.isEmpty ? '—' : payload.fileNumber}'),
              Text('$echoStudyDateLabel: ${formatDate(payload.studyDate)}'),
              const SizedBox(height: 12),
              Text('$echoConclusionLabel:'),
              const SizedBox(height: 4),
              SelectableText(payload.conclusion),
              if (existing != null) ...[
                const SizedBox(height: 12),
                Text(echoAlreadyImported),
              ],
              const SizedBox(height: 12),
              Text(echoIdentityNotice),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(_EchoReportChoice.cancel),
            child: Text(cancel),
          ),
          if (existingArchive)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(_EchoReportChoice.open),
              child: Text(echoOpenReport),
            ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(_EchoReportChoice.save),
            child: Text(existing == null ? echoImportConfirmAction : echoUpdateImported),
          ),
        ],
      ),
    );

    if (!mounted || choice == null || choice == _EchoReportChoice.cancel) return;
    if (choice == _EchoReportChoice.open) {
      final reportId = raw['id'];
      if (reportId is String) {
        await _webViewController?.evaluateJavascript(
          source: "window.dispatchEvent(new CustomEvent('patient-register-open-report', {detail: {reportId: ${jsonEncode(reportId)}}}));",
        );
      }
      return;
    }

    try {
      final draft = echoReportToMedicalRecordDraft(
        report: payload,
        patientId: patientId,
        existing: existing,
      );
      await ref.read(recordsRepositoryProvider).save(draft);
      ref.invalidate(patientRecordsProvider(patientId));
      ref.invalidate(patientRecordsForEchoImportProvider(patientId));
      _showMessage(existing == null ? echoImportSuccess(1) : echoImportUpdatedSuccess);
    } catch (error) {
      _showMessage(mapErrorToArabic(error));
    }
  }

  Map<String, Object?> _contextDetail(PatientDetails patient) {
    final age = yearsBetween(patient.dateOfBirth)?.toString() ?? '';
    final today = todayInBaghdad();
    return {
      'patientId': patient.id,
      'patient': {
        'name': patient.fullName,
        'age': age,
        'studyDate':
            '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}',
        'fileNumber': '',
      },
    };
  }

  void _sendPatientContext(InAppWebViewController controller, PatientDetails patient) {
    if (_patientSeedSent) return;
    _patientSeedSent = true;
    final contextJson = jsonEncode(_contextDetail(patient));
    unawaited(controller.evaluateJavascript(
      source: "window.dispatchEvent(new CustomEvent('patient-register-context', {detail: $contextJson}));",
    ));
  }

  Widget _patientChooser() {
    final results = ref.watch(patientsSearchProvider(_patientQuery));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Text(echoImportTitle, style: Theme.of(context).textTheme.titleLarge),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            onChanged: (value) => setState(() => _patientQuery = value),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              labelText: patientSearchLabel,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: results.when(
            loading: () => const SectionLoading(),
            error: (error, _) => SectionError(
              error: error,
              onRetry: () => ref.invalidate(patientsSearchProvider(_patientQuery)),
            ),
            data: (patients) => patients.isEmpty
                ? Center(child: Text(echoNoPatientMatches))
                : ListView.builder(
                    itemCount: patients.length,
                    itemBuilder: (context, index) {
                      final patient = patients[index];
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                        title: Text(patient.fullName),
                        subtitle: Text(patient.phone),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => setState(() {
                          _selectedPatientId = patient.id;
                          _patientSeedSent = false;
                        }),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _studioForPatient(PatientDetails patient) {
    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                if (widget.patientId == null)
                  IconButton(
                    tooltip: echoChangePatient,
                    onPressed: () => setState(() {
                      _selectedPatientId = null;
                      _patientSeedSent = false;
                      _webViewController = null;
                    }),
                    icon: const Icon(Icons.person_search_outlined),
                  ),
                Expanded(
                  child: Text(
                    '$echoEmbeddedSection: ${patient.fullName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                if (_progress < 1)
                  SizedBox(
                    width: 72,
                    child: LinearProgressIndicator(value: _progress == 0 ? null : _progress),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<EchoWebViewLaunch>(
            future: _launch,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                debugPrint('Echo Studio launch failed: ${snapshot.error}');
                return Center(child: Text(echoStudioLoadFailure));
              }
              final launch = snapshot.data;
              if (launch == null) {
                return const Center(child: CircularProgressIndicator());
              }
              final documentUri = launch.documentUri;
              final localServer = EchoStudioLocalServer.useLocalServer;
              if (localServer) {
                _scheduleAutoOpen(launch, patient);
                return _windowsPlaceholder(patient);
              }
              return InAppWebView(
                key: ValueKey(patient.id),
                webViewEnvironment: launch.webViewEnvironment,
                initialUrlRequest: URLRequest(
                  url: WebUri(documentUri.toString()),
                ),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              javaScriptCanOpenWindowsAutomatically: false,
              supportMultipleWindows: false,
              allowFileAccess: false,
              allowContentAccess: false,
              allowFileAccessFromFileURLs: false,
              allowUniversalAccessFromFileURLs: false,
              thirdPartyCookiesEnabled: false,
              cacheEnabled: true,
              useShouldInterceptRequest: !localServer,
              useShouldOverrideUrlLoading: !localServer,
              webViewAssetLoader:
                  defaultTargetPlatform == TargetPlatform.android
                      ? WebViewAssetLoader(
                          pathHandlers: [AssetsPathHandler(path: '/assets/')],
                        )
                      : null,
            ),
                shouldInterceptRequest: localServer
                    ? null
                    : (_, request) =>
                        EchoStudioAssetInterceptor.handle(request),
            onWebViewCreated: (controller) {
              _webViewController = controller;
              controller.addJavaScriptHandler(
                handlerName: 'echoReportFound',
                callback: _onReportFound,
              );
              controller.addJavaScriptHandler(
                handlerName: 'echoReportSaved',
                callback: _onReportSaved,
              );
            },
                shouldOverrideUrlLoading: localServer
                    ? null
                    : (_, action) async =>
                        EchoStudioAssetInterceptor.allowsNavigation(
                          action.request.url,
                        )
                            ? NavigationActionPolicy.ALLOW
                            : NavigationActionPolicy.CANCEL,
            onLoadStop: (controller, _) => _sendPatientContext(controller, patient),
            onProgressChanged: (_, progress) {
              if (mounted) setState(() => _progress = progress / 100);
            },
            onConsoleMessage: (_, message) {
              debugPrint(
                'Echo Studio console [${message.messageLevel}]: ${message.message}',
              );
              if (mounted && message.messageLevel == ConsoleMessageLevel.ERROR) {
                _showMessage('Echo Studio: ${message.message}');
              }
            },
            onReceivedError: (_, request, error) {
              if (request.isForMainFrame == true) {
                _showMessage('$echoStudioLoadFailure: ${error.description}');
              }
            },
                onReceivedHttpError: (_, request, error) {
                  if (request.isForMainFrame == true) {
                    _showMessage(
                      '$echoStudioLoadFailure: HTTP ${error.statusCode} ${error.reasonPhrase ?? ''}',
                    );
                  }
                },
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return Center(child: Text(echoStudioRequiresNative));
    final patientId = _selectedPatientId;
    if (patientId == null) return _patientChooser();

    final patientAsync = ref.watch(patientDetailsProvider(patientId));
    return patientAsync.when(
      loading: () => const SectionLoading(),
      error: (error, _) => SectionError(
        error: error,
        onRetry: () => ref.invalidate(patientDetailsProvider(patientId)),
      ),
      data: (patient) {
        if (patient == null) return Center(child: Text(notFound));
        return _studioForPatient(patient);
      },
    );
  }
}

enum _EchoReportChoice { cancel, open, save }
