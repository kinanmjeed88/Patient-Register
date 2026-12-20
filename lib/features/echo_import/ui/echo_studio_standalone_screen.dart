import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/echo_import/data/echo_studio_asset_server.dart';

/// A standalone, offline-first Echo Studio entry point. It deliberately has no
/// patient-register, authentication, or Supabase dependencies.
class EchoStudioStandaloneScreen extends StatefulWidget {
  const EchoStudioStandaloneScreen({super.key});

  @override
  State<EchoStudioStandaloneScreen> createState() =>
      _EchoStudioStandaloneScreenState();
}

class _EchoStudioStandaloneScreenState
    extends State<EchoStudioStandaloneScreen> {
  late final EchoStudioAssetServer _assetServer;
  Uri? _studioUri;
  String? _serverError;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _assetServer = EchoStudioAssetServer();
    if (!kIsWeb) unawaited(_startAssetServer());
  }

  Future<void> _startAssetServer() async {
    try {
      final uri = await _assetServer.start();
      if (mounted) setState(() => _studioUri = uri);
    } catch (error) {
      if (mounted) setState(() => _serverError = error.toString());
    }
  }

  @override
  void dispose() {
    unawaited(_assetServer.close());
    super.dispose();
  }

  Widget _body() {
    if (kIsWeb) return Center(child: Text(echoStudioRequiresNative));
    final uri = _studioUri;
    if (uri == null) {
      if (_serverError != null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(echoStudioStartFailure),
                const SizedBox(height: 8),
                Text(_serverError!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => unawaited(_startAssetServer()),
                  child: Text(retry),
                ),
              ],
            ),
          ),
        );
      }
      return const SectionLoading();
    }

    return Stack(
      children: [
        Positioned.fill(
          child: InAppWebView(
            initialUrlRequest: URLRequest(url: WebUri(uri.toString())),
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
              useShouldOverrideUrlLoading: true,
            ),
            shouldOverrideUrlLoading: (_, action) async {
              final target = action.request.url;
              if (target == null ||
                  target.scheme != uri.scheme ||
                  target.host != uri.host ||
                  target.port != uri.port) {
                return NavigationActionPolicy.CANCEL;
              }
              return NavigationActionPolicy.ALLOW;
            },
            onProgressChanged: (_, progress) {
              if (mounted) setState(() => _progress = progress / 100);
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
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(echoImportTitle)),
      body: _body(),
    );
  }
}
