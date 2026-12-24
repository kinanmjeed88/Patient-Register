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
            onConsoleMessage: (_, message) {
              debugPrint(
                'Echo Studio console [${message.messageLevel}]: ${message.message}',
              );
              if (mounted && message.messageLevel == ConsoleMessageLevel.ERROR) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(content: Text('Echo Studio: ${message.message}')),
                  );
              }
            },
            onReceivedError: (_, request, error) {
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
