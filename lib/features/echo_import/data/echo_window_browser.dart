import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:clinic_app/features/echo_import/data/echo_webview_environment.dart';

/// A native Echo window used on Windows instead of the embedded
/// `InAppWebView`.
///
/// The embedded Windows WebView renders through a WinRT composition
/// texture (`CreateCoreWebView2CompositionController`). On machines
/// where that surface cannot be created, the plugin leaves a blank
/// white area with no Dart-visible error — the page may load and run
/// while nothing is drawn. `InAppBrowser` instead hosts a regular
/// HWND-based `CoreWebView2Controller` in its own window, which
/// bypasses the composition path entirely, so the same bundled Echo
/// app (same loopback origin, same IndexedDB profile) renders
/// normally. Android keeps the embedded WebView unchanged.
class EchoWindowBrowser extends InAppBrowser {
  EchoWindowBrowser({
    required WebViewEnvironment? webViewEnvironment,
    this.onCreated,
    this.onLoadStopUrl,
    this.onExitBrowser,
    this.onMainFrameError,
    this.onConsoleError,
  }) : super(webViewEnvironment: webViewEnvironment);

  /// Called once the browser (and its controller) exists; used to
  /// register the patient-register JavaScript handlers.
  final void Function(InAppWebViewController? controller)? onCreated;

  /// Called when the Echo page finished loading in the window.
  final void Function(InAppWebViewController? controller)? onLoadStopUrl;

  /// Called when the user closes the Echo window.
  final VoidCallback? onExitBrowser;

  /// Called with the error description for main-frame load failures.
  final void Function(String description)? onMainFrameError;

  /// Called with the message text of console errors from the page.
  final void Function(String message)? onConsoleError;

  /// Settings for the Echo window: scripts on, file/network access
  /// off, address bar hidden (the loopback URL is meaningless to the
  /// user), close button kept so the window can always be dismissed.
  static InAppBrowserClassSettings buildSettings() => InAppBrowserClassSettings(
        browserSettings: InAppBrowserSettings(hideUrlBar: true),
        webViewSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          javaScriptCanOpenWindowsAutomatically: false,
          supportMultipleWindows: false,
          allowFileAccess: false,
          allowContentAccess: false,
          allowFileAccessFromFileURLs: false,
          allowUniversalAccessFromFileURLs: false,
          thirdPartyCookiesEnabled: false,
          cacheEnabled: true,
        ),
      );

  /// Opens the bundled Echo Studio in a native window.
  Future<void> openEchoWindow(EchoWebViewLaunch launch) => openUrlRequest(
        urlRequest: URLRequest(url: WebUri(launch.documentUri.toString())),
        settings: buildSettings(),
      );

  @override
  void onBrowserCreated() {
    super.onBrowserCreated();
    onCreated?.call(webViewController);
  }

  @override
  void onLoadStop(WebUri? url) {
    super.onLoadStop(url);
    onLoadStopUrl?.call(webViewController);
  }

  @override
  void onExit() {
    super.onExit();
    onExitBrowser?.call();
  }

  @override
  void onReceivedError(WebResourceRequest request, WebResourceError error) {
    super.onReceivedError(request, error);
    if (request.isForMainFrame == true) {
      onMainFrameError?.call(error.description);
    }
  }

  @override
  void onConsoleMessage(ConsoleMessage consoleMessage) {
    super.onConsoleMessage(consoleMessage);
    if (consoleMessage.messageLevel == ConsoleMessageLevel.ERROR) {
      onConsoleError?.call(consoleMessage.message);
    }
  }
}
