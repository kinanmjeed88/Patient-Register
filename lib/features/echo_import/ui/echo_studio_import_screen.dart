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

  // Windows runs Echo in the embedded WebView (in-app), fed by the
  // loopback server, with GPU compositing disabled in the WebView2
  // environment (see EchoWebViewEnvironment). This screen also
  // registers its report handlers on the loopback server's bridge
  // endpoint as a fallback (see [_bridgeHandler]); the embedded
  // WebView's native bridge normally carries the calls. Page errors
  // land in a visible diagnostics banner, never debug-only logs.
  String _diagnostic = '';
  Timer? _rootProbeTimer;

  late final EchoBridgeHandler _bridgeHandler = _handleBridgeCall;

  Future<Object?> _handleBridgeCall(String name, Object? payload) async {
    if (name == 'echoReportFound') return _onReportFound([payload]);
    if (name == 'echoReportSaved') return _onReportSaved([payload]);
    return const {'ok': false, 'reason': 'unknown_handler'};
  }

  @override
  void dispose() {
    _rootProbeTimer?.cancel();
    if (EchoStudioLocalServer.bridgeHandler == _bridgeHandler) {
      EchoStudioLocalServer.bridgeHandler = null;
      EchoStudioLocalServer.bridgeContextJson = null;
    }
    super.dispose();
  }

  void _noteDiagnostic(String text) {
    if (!mounted || text.isEmpty) return;
    setState(() {
      _diagnostic = _diagnostic.isEmpty ? text : '$_diagnostic\n$text';
    });
  }

  /// Document-start collector: records page errors, unhandled
  /// rejections and console.error calls into `window.__prErrors`
  /// for the probe below (the plugin's own console forwarding is
  /// unreliable on Windows).
  static const String _errorCollectorJs =
      'window.__prErrors=[];'
      'window.addEventListener("error",function(e){try{'
      'window.__prErrors.push("ERR "+(e.filename||"")+":"+(e.lineno||"")+" "+e.message);'
      '}catch(_){}});'
      'window.addEventListener("unhandledrejection",function(e){try{'
      'window.__prErrors.push("REJ "+String((e.reason&&e.reason.message)||e.reason));'
      '}catch(_){}});'
      'try{var __ce=console.error.bind(console);'
      'console.error=function(){try{window.__prErrors.push("CERR "+'
      'Array.prototype.map.call(arguments,function(a){'
      'return String((a&&a.message)||a);}).join(" "));}catch(_){}'
      'return __ce.apply(null,arguments);};}catch(_){}';

  /// One-shot page inventory as a JSON string: root child count,
  /// script count, collected errors, resource entries
  /// (name + transfer size + response status), user agent and
  /// secure-context flag.
  static const String _rootProbeJs =
      '(function(){var root=document.getElementById("root");var res=[];'
      'try{res=performance.getEntriesByType("resource").map(function(e){'
      'return e.name.split("/").pop()+" t"+Math.round(e.transferSize)+'
      '" s"+(e.responseStatus||0);}).slice(0,12);}catch(_){}'
      'return JSON.stringify({root:root?root.childElementCount:-1,'
      'scripts:document.scripts.length,'
      'errs:(window.__prErrors||[]).slice(0,6),res:res,'
      'ua:navigator.userAgent.slice(0,60),secure:window.isSecureContext});})()';

  void _installErrorCollector(InAppWebViewController controller) {
    unawaited(controller.addUserScript(
      userScript: UserScript(
        source: _errorCollectorJs,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      ),
    ));
  }

  /// After load, checks the Echo app actually mounted its UI. An
  /// empty #root means the bundle never rendered; the banner then
  /// carries everything the page can tell us (see [_rootProbeJs]).
  void _probeRoot(InAppWebViewController controller) {
    _rootProbeTimer?.cancel();
    _rootProbeTimer = Timer(const Duration(milliseconds: 1500), () async {
      if (!mounted) return;
      Object? raw;
      try {
        raw = await controller.evaluateJavascript(source: _rootProbeJs);
      } on Object {
        return;
      }
      if (!mounted) return;
      if (raw is! String) {
        _noteDiagnostic(echoDiagnosticsEmptyRoot);
        return;
      }
      try {
        final info = jsonDecode(raw) as Map<String, dynamic>;
        if ((info['root'] as num?) != 0) return;
        final errs = (info['errs'] as List?)?.join('\n') ?? '';
        final res = (info['res'] as List?)?.join('\n') ?? '';
        _noteDiagnostic(
          '${echoDiagnosticsEmptyRoot}\n'
          'root=${info['root']} scripts=${info['scripts']} '
          'secure=${info['secure']}\nua=${info['ua']}\n'
          '${errs.isEmpty ? '' : 'errs:\n$errs\n'}'
          '${res.isEmpty ? '' : 'res:\n$res'}',
        );
      } on Object {
        _noteDiagnostic(echoDiagnosticsEmptyRoot);
      }
    });
  }

  Widget _diagnosticsBanner() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Material(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Row(
          children: [
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 140),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    _diagnostic,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: close,
              onPressed: () => setState(() => _diagnostic = ''),
              icon: const Icon(Icons.close),
            ),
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
    // Fallback bridge context for the loopback-served page; the
    // embedded WebView normally receives it via _sendPatientContext.
    EchoStudioLocalServer.bridgeContextJson =
        jsonEncode(_contextDetail(patient));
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
          child: Stack(
            children: [
              Positioned.fill(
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
              _installErrorCollector(controller);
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
            onLoadStop: (controller, _) {
              _sendPatientContext(controller, patient);
              _probeRoot(controller);
            },
            onProgressChanged: (_, progress) {
              if (mounted) setState(() => _progress = progress / 100);
            },
            onConsoleMessage: (_, message) {
              debugPrint(
                'Echo Studio console [${message.messageLevel}]: ${message.message}',
              );
              if (mounted && message.messageLevel == ConsoleMessageLevel.ERROR) {
                _noteDiagnostic(message.message);
                _showMessage('Echo Studio: ${message.message}');
              }
            },
            onReceivedError: (_, request, error) {
              final failedPath = request.url.uriValue.path;
              if (failedPath.endsWith('.js') || failedPath.endsWith('.css')) {
                _noteDiagnostic('${error.description} (${request.url})');
              }
              if (request.isForMainFrame == true) {
                _showMessage('$echoStudioLoadFailure: ${error.description}');
              }
            },
                onReceivedHttpError: (_, request, error) {
                  final failedPath = request.url.uriValue.path;
                  if (failedPath.endsWith('.js') ||
                      failedPath.endsWith('.css')) {
                    _noteDiagnostic(
                      'HTTP ${error.statusCode} (${request.url})',
                    );
                  }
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
              if (_diagnostic.isNotEmpty) _diagnosticsBanner(),
            ],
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
