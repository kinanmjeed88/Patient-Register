import 'dart:io';

import 'package:flutter/foundation.dart';

/// Opens the Echo Studio loopback page in the system default browser.
///
/// On Windows the in-app WebView2 surfaces (embedded composition view
/// and the native `InAppBrowser` window alike) stayed blank white on
/// the user's machine even though the page loaded, so Windows now
/// hands the bundled web app to Edge/Chrome — the environment it is
/// built for. The page's patient-register bridge still works there:
/// the loopback server injects a shim that posts bridge calls back
/// to the app (see `EchoStudioLocalServer`).
abstract final class EchoExternalBrowser {
  /// The Windows command that opens [uri] in the default browser.
  /// `rundll32 url.dll,FileProtocolHandler` is the classic shell
  /// protocol-handler entry point; our URIs are loopback URLs with no
  /// spaces or shell metacharacters.
  static List<String> commandFor(Uri uri) => [
        'rundll32.exe',
        'url.dll,FileProtocolHandler',
        uri.toString(),
      ];

  /// Launches [uri] in the default browser. Returns false off Windows
  /// or when the launch itself fails, so callers can show the URL for
  /// manual opening instead.
  static Future<bool> open(Uri uri) async {
    if (defaultTargetPlatform != TargetPlatform.windows) return false;
    try {
      final command = commandFor(uri);
      await Process.start(
        command.first,
        command.sublist(1),
        mode: ProcessStartMode.detached,
      );
      return true;
    } on Object catch (error) {
      debugPrint('Echo external browser launch failed: $error');
      return false;
    }
  }
}
