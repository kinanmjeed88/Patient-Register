import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/echo_import/data/echo_studio_asset_interceptor.dart';
import 'package:clinic_app/features/echo_import/data/echo_studio_local_server.dart';
import 'package:clinic_app/features/echo_import/data/echo_webview_environment.dart';

/// A standalone, offline-first Echo Studio entry point. It deliberately has no
/// patient-register, authentication, or Supabase dependencies.
///
/// The screen has a compact native back bar so users can always return from
/// the standalone Echo Studio screen, including when the WebView is active.
/// `resizeToAvoidBottomInset: false` keeps the WebView at full height when
/// the on-screen keyboard opens, so the keyboard floats over the sheet
/// (the web bundle uses `interactive-widget=overlays-content` for the same
/// reason) instead of shrinking the whole page while typing. Leaving this
/// screen is the Android system back button (the route is pushed), and the
/// editor's in-page «رجوع» button returns to the archive inside the studio.
class EchoStudioStandaloneScreen extends StatefulWidget {
  const EchoStudioStandaloneScreen({super.key});

  @override
  State<EchoStudioStandaloneScreen> createState() =>
      _EchoStudioStandaloneScreenState();
}

class _EchoStudioStandaloneScreenState
    extends State<EchoStudioStandaloneScreen> {
  double _progress = 0;

  // Resolved once: the interceptor's virtual host on most platforms, the
  // loopback server URL on Windows (see EchoStudioLocalServer), plus the
  // explicit Windows WebView2 environment (see EchoWebViewEnvironment).
  final Future<EchoWebViewLaunch> _launch = EchoWebViewEnvironment.load();

  // Windows runs Echo in the embedded WebView (in-app) again, fed by
  // the loopback server, with GPU compositing disabled in the
  // WebView2 environment (see EchoWebViewEnvironment). Page errors
  // are captured into a visible diagnostics banner instead of
  // debug-only logs, so a blank page can never fail silently again.
  String _diagnostic = '';
  Timer? _rootProbeTimer;

  @override
  void initState() {
    super.initState();
    // Standalone Echo never seeds a patient context.
    EchoStudioLocalServer.bridgeContextJson = null;
  }

  @override
  void dispose() {
    _rootProbeTimer?.cancel();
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

  Widget _body() {
    if (kIsWeb) return Center(child: Text(echoStudioRequiresNative));

    final localServer = EchoStudioLocalServer.useLocalServer;
    return FutureBuilder<EchoWebViewLaunch>(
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
        return Stack(
          children: [
            Positioned.fill(
              child: InAppWebView(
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
            shouldOverrideUrlLoading: localServer
                ? null
                : (_, action) async =>
                    EchoStudioAssetInterceptor.allowsNavigation(
                      action.request.url,
                    )
                        ? NavigationActionPolicy.ALLOW
                        : NavigationActionPolicy.CANCEL,
            onProgressChanged: (_, progress) {
              if (mounted) setState(() => _progress = progress / 100);
            },
            onWebViewCreated: _installErrorCollector,
            onLoadStop: (controller, _) => _probeRoot(controller),
            onConsoleMessage: (_, message) {
              debugPrint(
                'Echo Studio console [${message.messageLevel}]: ${message.message}',
              );
              if (mounted && message.messageLevel == ConsoleMessageLevel.ERROR) {
                _noteDiagnostic(message.message);
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(content: Text('Echo Studio: ${message.message}')),
                  );
              }
            },
            onReceivedError: (_, request, error) {
              final failedPath = request.url.uriValue.path;
              if (failedPath.endsWith('.js') || failedPath.endsWith('.css')) {
                _noteDiagnostic('${error.description} (${request.url})');
              }
              if (request.isForMainFrame == true && mounted) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        '$echoStudioLoadFailure: ${error.description}',
                      ),
                    ),
                  );
              }
            },
            onReceivedHttpError: (_, request, error) {
              final failedPath = request.url.uriValue.path;
              if (failedPath.endsWith('.js') || failedPath.endsWith('.css')) {
                _noteDiagnostic(
                  'HTTP ${error.statusCode} (${request.url})',
                );
              }
              if (request.isForMainFrame == true && mounted) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        '$echoStudioLoadFailure: HTTP ${error.statusCode} ${error.reasonPhrase ?? ''}',
                      ),
                    ),
                  );
              }
            },
              ),
            ),
            if (_progress < 1)
              Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(
                  value: _progress == 0 ? null : _progress,
                ),
              ),
            if (_diagnostic.isNotEmpty) _diagnosticsBanner(),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // When this screen is the only route (entered from the bottom bar with
    // go, or opened directly), there is nothing to pop to: keep the system
    // back button from leaving the app and send it to the shell instead
    // (the router redirects to sign-in when no session exists).
    final canPop = Navigator.of(context).canPop();
    return PopScope<void>(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/');
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          leading: IconButton(
            tooltip: back,
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              final navigator = Navigator.of(context);
              if (navigator.canPop()) {
                navigator.pop();
              } else {
                context.go('/');
              }
            },
          ),
          title: Text(navEcho),
        ),
        body: _body(),
      ),
    );
  }
}
