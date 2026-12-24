import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import 'package:clinic_app/features/echo_import/data/echo_studio_local_server.dart';

/// Everything an Echo WebView needs before it can be created: where to
/// navigate and (on Windows) which WebView2 environment to use.
class EchoWebViewLaunch {
  const EchoWebViewLaunch({
    required this.documentUri,
    this.webViewEnvironment,
  });

  final Uri documentUri;
  final WebViewEnvironment? webViewEnvironment;
}

/// Creates the shared Windows WebView2 environment for the Echo screens.
///
/// The Echo WebViews previously passed no `webViewEnvironment`, so the
/// Windows plugin fell back to a default WebView2 environment whose user
/// data folder lives next to the executable (`{exe}.WebView2/EBWebView`).
/// Microsoft documents that WebView2 creation fails when that folder is
/// not writable — the normal case for an app installed into a protected
/// directory — and the plugin then leaves a blank white surface with no
/// Dart-visible error. An explicit environment with a user data folder
/// under the app support directory (always writable) avoids that path.
///
/// The environment is created once per process and reused by both Echo
/// screens. Other platforms return `null` and keep their existing setup.
abstract final class EchoWebViewEnvironment {
  static WebViewEnvironment? _environment;
  static Future<WebViewEnvironment?>? _starting;

  /// Resolves the document URI and (on Windows) creates the environment
  /// first, so no WebView is ever built against the default environment.
  static Future<EchoWebViewLaunch> load() async {
    final environment = await ensureWindowsEnvironment();
    final documentUri = await EchoStudioLocalServer.documentUri();
    return EchoWebViewLaunch(
      documentUri: documentUri,
      webViewEnvironment: environment,
    );
  }

  /// Returns the shared Windows environment, creating it on first use.
  ///
  /// Throws when WebView2 is missing or the environment cannot be created
  /// so the Echo screens show their load-failure message instead of a
  /// silent blank page; a later call may retry.
  static Future<WebViewEnvironment?> ensureWindowsEnvironment() {
    if (defaultTargetPlatform != TargetPlatform.windows) {
      return Future<WebViewEnvironment?>.value(null);
    }
    final running = _environment;
    if (running != null) return Future<WebViewEnvironment?>.value(running);
    return _starting ??= _create();
  }

  /// Environment settings for the Echo WebViews on Windows: a
  /// writable user data folder under the app support directory, plus
  /// `--disable-gpu`. GPU-accelerated compositing is the silent
  /// failure mode behind the blank-white WebView2 windows (the page
  /// loads, its title fires, nothing is ever painted); disabling
  /// the GPU forces WebView2's software rendering path, which
  /// bypasses the broken surface on both the embedded and windowed
  /// hosts. `additionalBrowserArguments` is a documented
  /// `WebViewEnvironmentSettings` field in this plugin version.
  static WebViewEnvironmentSettings buildSettings(String userDataFolder) =>
      WebViewEnvironmentSettings(
        userDataFolder: userDataFolder,
        additionalBrowserArguments: '--disable-gpu',
      );

  static Future<WebViewEnvironment?> _create() async {
    try {
      final version = await WebViewEnvironment.getAvailableVersion();
      debugPrint('Echo WebView2 runtime version: $version');
      if (version == null) {
        throw StateError('Microsoft Edge WebView2 Runtime is not available');
      }
      final supportDirectory = await getApplicationSupportDirectory();
      final userDataDirectory = Directory(
        '${supportDirectory.path}\\EBWebView',
      );
      await userDataDirectory.create(recursive: true);
      debugPrint('Echo WebView2 user data folder: ${userDataDirectory.path}');
      final environment = await WebViewEnvironment.create(
        settings: buildSettings(userDataDirectory.path),
      );
      _environment = environment;
      return environment;
    } on Object catch (error, stackTrace) {
      // Allow a later retry instead of caching the failed future.
      _starting = null;
      debugPrint(
        'Echo WebView2 environment creation failed: $error\n$stackTrace',
      );
      rethrow;
    }
  }
}
