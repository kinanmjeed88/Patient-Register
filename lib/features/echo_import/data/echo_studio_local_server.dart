import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:clinic_app/features/echo_import/data/echo_studio_asset_interceptor.dart';
import 'package:clinic_app/features/echo_import/data/echo_studio_platform_mark.dart';

/// Serves the bundled Echo Studio files from a loopback-only HTTP server.
///
/// The Windows desktop WebView (flutter_inappwebview 6.2.0-beta.3 over
/// WebView2) proved unreliable at request interception: the virtual-host
/// document never arrived and the Echo screens stayed blank white. On
/// Windows the WebView therefore navigates straight to
/// `http://127.0.0.1:<port>/index.html` and the files are served from
/// Flutter's asset bundle by this tiny server — no request interception,
/// no navigation override, and no network beyond loopback. Android keeps
/// the proven WebViewAssetLoader + interceptor setup.
///
/// The server binds an ephemeral loopback port once and stays up for the
/// app's lifetime; asset bytes are cached in memory after first read.
/// Receives a report bridge call from the Echo page: the handler name
/// (`echoReportFound` / `echoReportSaved`) and the decoded JSON payload.
/// Returns a JSON-encodable result (or null for `{ok: true}`).
typedef EchoBridgeHandler = Future<Object?> Function(
  String handlerName,
  Object? payload,
);

abstract final class EchoStudioLocalServer {
  static HttpServer? _server;
  static Future<HttpServer>? _starting;
  static final Map<String, Uint8List> _cache = {};

  /// The Flutter-side bridge receiver, registered by the Echo import
  /// screen while it is alive. The injected shim only defines the
  /// bridge when the native `window.flutter_inappwebview` object is
  /// absent, posting bridge calls here instead, so imports keep
  /// working even where WebView injection is unavailable.
  static EchoBridgeHandler? bridgeHandler;

  /// JSON patient context (`patient-register-context` detail) for the
  /// per-patient import flow, embedded in the injected shim so the
  /// external-browser page receives it exactly as the embedded
  /// WebView did via `evaluateJavascript`. Null for standalone use.
  static String? bridgeContextJson;

  /// Path of the same-origin endpoint the bridge shim posts to.
  static const String bridgeEndpointPath = '/__patient_register_bridge';

  /// File name of the injected shim script (served by this server, not
  /// part of the bundled assets).
  static const String _bridgeShimFile = 'patient-register-bridge.js';

  /// Shim injected into the served entry page on Windows. It defines
  /// the same `window.flutter_inappwebview.callHandler` surface the
  /// Echo app already uses, forwarding each call to this server. CSP
  /// note: served as an external same-origin script because the
  /// page CSP (`script-src 'self'`) blocks inline scripts; declared
  /// before the deferred module script, it runs first.
  static const String _bridgeShimJs = '''
window.flutter_inappwebview = window.flutter_inappwebview || {
  callHandler: async function (handlerName, payload) {
    const response = await fetch('/__patient_register_bridge', {
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({name: handlerName, payload: payload}),
    });
    return response.json().catch(function () { return {ok: false}; });
  },
};
''';

  /// Desktop Windows loads Echo from this server instead of the
  /// interceptor's virtual HTTPS host.
  static bool get useLocalServer =>
      defaultTargetPlatform == TargetPlatform.windows;

  /// The URL the Echo WebViews should open on this platform.
  static Future<Uri> documentUri() async {
    if (!useLocalServer) {
      return EchoStudioAssetInterceptor.documentUri;
    }
    final server = await ensureStarted();
    return Uri.parse('http://127.0.0.1:${server.port}/index.html');
  }

  /// Starts (once) and returns the loopback server.
  static Future<HttpServer> ensureStarted() {
    final running = _server;
    if (running != null) return Future.value(running);
    return _starting ??= _start();
  }

  /// Preferred loopback port. A stable port keeps the Echo origin
  /// (and therefore its IndexedDB archive) the same across launches;
  /// an ephemeral port made every launch a fresh origin. Falls back
  /// to an ephemeral port when this one is already taken.
  static const int _preferredPort = 53117;

  static Future<HttpServer> _start() async {
    HttpServer server;
    try {
      server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        _preferredPort,
      );
    } on SocketException {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }
    _server = server;
    debugPrint('Echo Studio local server: 127.0.0.1:${server.port}');
    server.listen(
      _handle,
      onError: (Object error) =>
          debugPrint('Echo Studio local server error: $error'),
    );
    return server;
  }

  static Future<void> _handle(HttpRequest request) async {
    try {
      final method = request.method.toUpperCase();
      final allowOrigin = _loopbackOrigin(
        request.headers.value('origin'),
      );
      if (request.uri.path == bridgeEndpointPath) {
        if (method == 'POST') {
          await _handleBridgeRequest(request, allowOrigin);
        } else if (method == 'OPTIONS') {
          await _sendStatus(
            request,
            HttpStatus.noContent,
            allowOrigin: allowOrigin,
            allowMethods: true,
          );
        } else {
          await _sendStatus(
            request,
            HttpStatus.methodNotAllowed,
            allowOrigin: allowOrigin,
          );
        }
        return;
      }
      if (method == 'OPTIONS') {
        await _sendStatus(
          request,
          HttpStatus.noContent,
          allowOrigin: allowOrigin,
          allowMethods: true,
        );
        return;
      }
      if (method != 'GET' && method != 'HEAD') {
        await _sendStatus(
          request,
          HttpStatus.methodNotAllowed,
          allowOrigin: allowOrigin,
        );
        return;
      }
      final relativePath = _resolvePath(request.uri.path);
      if (relativePath == null) {
        await _sendStatus(
          request,
          HttpStatus.badRequest,
          allowOrigin: allowOrigin,
        );
        return;
      }
      final Uint8List bytes;
      final String contentType;
      final String cacheControl;
      if (relativePath == _bridgeShimFile) {
        bytes = utf8.encode(_bridgeShimForContext());
        contentType = 'application/javascript';
        cacheControl = 'no-cache';
      } else {
        final assetBytes = await _loadAsset(relativePath);
        if (assetBytes == null) {
          await _sendStatus(
            request,
            HttpStatus.notFound,
            allowOrigin: allowOrigin,
          );
          return;
        }
        bytes = relativePath == 'index.html'
            ? await _prepareIndexHtml(assetBytes)
            : assetBytes;
        contentType = EchoStudioAssetInterceptor.contentTypeFor(relativePath);
        cacheControl = relativePath == 'index.html'
            ? 'no-cache'
            : 'public, max-age=31536000, immutable';
      }
      final response = request.response
        ..statusCode = HttpStatus.ok
        ..headers.set(HttpHeaders.contentTypeHeader, contentType)
        ..headers.set('X-Content-Type-Options', 'nosniff')
        ..headers.set(HttpHeaders.cacheControlHeader, cacheControl)
        ..contentLength = bytes.length;
      if (allowOrigin != null) {
        response.headers
          ..set(HttpHeaders.accessControlAllowOriginHeader, allowOrigin)
          ..set('Vary', 'Origin');
      }
      if (method == 'GET') response.add(bytes);
      await response.close();
    } on Object catch (error) {
      debugPrint('Echo Studio local server request failed: $error');
      try {
        await _sendStatus(
          request,
          HttpStatus.internalServerError,
          allowOrigin: _loopbackOrigin(
            request.headers.value('origin'),
          ),
        );
      } on Object {
        // The response may already be partially sent; nothing else to do.
      }
    }
  }

  /// The shim source, plus — when a patient context is registered —
  /// a snippet that re-dispatches it as a `patient-register-context`
  /// window event. The Echo app only listens after it mounts, so the
  /// snippet repeats briefly; its own duplicate guard makes repeats
  /// harmless.
  static String _bridgeShimForContext() {
    final contextJson = bridgeContextJson;
    if (contextJson == null) return _bridgeShimJs;
    return '$_bridgeShimJs'
        'try{var __prDetail=$contextJson;'
        'var __prTimer=setInterval(function(){window.dispatchEvent('
        "new CustomEvent('patient-register-context',{detail:__prDetail}));},300);"
        'setTimeout(function(){clearInterval(__prTimer);},30000);}catch(e){}\n';
  }

  /// Prepares the served entry page:
  /// - marks it as served by the WINDOWS program
  ///   (`data-patient-register-platform="windows"` on `<html>`), which is what
  ///   makes the Echo app show every control in a side rail beside the sheet —
  ///   the Windows WebView reports the same `browser` platform kind as a plain
  ///   browser, so this mark is the only thing it can go by;
  /// - strips `crossorigin` attributes (the module script is
  ///   same-origin, so it needs no CORS grant — removing the
  ///   attribute removes that whole failure class);
  /// - inlines the main JS bundle into the page as a module script
  ///   and relaxes CSP with `'unsafe-inline'` for it, so the app
  ///   cannot die from a failed subresource fetch before it ever
  ///   renders (dynamic chunks still load from this server, with
  ///   the root-path fallback in [_loadAsset]);
  /// - inserts the bridge shim script tag just before the app's
  ///   module script so the shim exists before the app runs.
  /// Falls back to the external script tag / end of `<head>` when
  /// the module tag shape ever changes.
  static Future<Uint8List> _prepareIndexHtml(Uint8List indexBytes) async {
    var html = markPatientRegisterPlatform(
      utf8.decode(indexBytes).replaceAll(' crossorigin', ''),
      platform: patientRegisterPlatformWindows,
    );
    html = html.replaceAll(
      "script-src 'self'",
      "script-src 'self' 'unsafe-inline'",
    );
    final moduleTag = RegExp(
      r'<script type="module" src="([^"]+)"></script>',
    ).firstMatch(html);
    if (moduleTag != null) {
      var src = moduleTag.group(1)!;
      if (src.startsWith('./')) src = src.substring(2);
      if (src.startsWith('/')) src = src.substring(1);
      final bundle = await _loadAsset(src);
      if (bundle != null) {
        final js = utf8.decode(bundle).replaceAll('</script', '<\\/script');
        final inlined = '<script type="module">\n$js\n</script>';
        html = html.substring(0, moduleTag.start) +
            inlined +
            html.substring(moduleTag.end);
      }
    }
    const tag = '<script src="/$_bridgeShimFile"></script>';
    final moduleAt = html.indexOf('<script');
    final String injected;
    if (moduleAt >= 0) {
      injected =
          '${html.substring(0, moduleAt)}$tag${html.substring(moduleAt)}';
    } else if (html.contains('</head>')) {
      injected = html.replaceFirst('</head>', '$tag</head>');
    } else {
      injected = '$tag$html';
    }
    return utf8.encode(injected);
  }

  /// Handles one bridge POST from the Echo page (system browser on
  /// Windows). Only this app's own loopback origin may post: a random
  /// website must never be able to feed reports into the patient file,
  /// so a missing/foreign Origin is rejected outright and the host
  /// handler is never invoked.
  static Future<void> _handleBridgeRequest(
    HttpRequest request,
    String? allowOrigin,
  ) async {
    if (allowOrigin == null) {
      await _sendJson(request, HttpStatus.forbidden, const {
        'ok': false,
        'reason': 'forbidden_origin',
      });
      return;
    }
    Object? decoded;
    try {
      final body = await utf8.decoder.bind(request).join();
      if (body.isEmpty) throw const FormatException('empty bridge body');
      decoded = jsonDecode(body);
    } on Object {
      await _sendJson(request, HttpStatus.badRequest, const {
        'ok': false,
        'reason': 'invalid_json',
      });
      return;
    }
    final handler = bridgeHandler;
    if (handler == null || decoded is! Map) {
      await _sendJson(request, HttpStatus.ok, const {
        'ok': false,
        'reason': 'no_host',
      });
      return;
    }
    final name = decoded['name'];
    if (name is! String ||
        (name != 'echoReportFound' && name != 'echoReportSaved')) {
      await _sendJson(request, HttpStatus.badRequest, const {
        'ok': false,
        'reason': 'unknown_handler',
      });
      return;
    }
    try {
      final result = await handler(name, decoded['payload']);
      await _sendJson(request, HttpStatus.ok, result ?? const {'ok': true});
    } on Object catch (error) {
      debugPrint('Echo bridge handler failed: $error');
      await _sendJson(request, HttpStatus.internalServerError, const {
        'ok': false,
        'reason': 'host_error',
      });
    }
  }

  static Future<void> _sendJson(
    HttpRequest request,
    int statusCode,
    Object? value,
  ) async {
    final bytes = utf8.encode(jsonEncode(value));
    final response = request.response
      ..statusCode = statusCode
      ..headers.set(HttpHeaders.contentTypeHeader, 'application/json')
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-cache')
      ..contentLength = bytes.length;
    final allowOrigin = _loopbackOrigin(request.headers.value('origin'));
    if (allowOrigin != null) {
      response.headers
        ..set(HttpHeaders.accessControlAllowOriginHeader, allowOrigin)
        ..set('Vary', 'Origin');
    }
    response.add(bytes);
    await response.close();
  }

  /// Maps a request path to a bundled relative path, or null when the path
  /// tries to escape the Echo bundle. Extensionless paths (SPA routes)
  /// resolve to `index.html`, mirroring the interceptor.
  static String? _resolvePath(String urlPath) {
    var path = urlPath;
    try {
      path = Uri.decodeComponent(path);
    } on Object {
      return null;
    }
    if (path.startsWith('/assets/echo/')) {
      path = path.substring('/assets/echo'.length);
    }
    final segments =
        path.split('/').where((part) => part.isNotEmpty).toList();
    if (segments.any(
        (part) => part == '.' || part == '..' || part.contains('\\'))) {
      return null;
    }
    var relativePath = segments.join('/');
    if (relativePath.isEmpty || !relativePath.contains('.')) {
      relativePath = 'index.html';
    }
    return relativePath;
  }

  static Future<Uint8List?> _loadAsset(String relativePath) async {
    final cached = _cache[relativePath];
    if (cached != null) return cached;

    Future<Uint8List?> tryLoad(String assetPath) async {
      try {
        final data = await rootBundle.load(assetPath);
        return data.buffer
            .asUint8List(data.offsetInBytes, data.lengthInBytes);
      } on Object {
        return null;
      }
    }

    // The inlined bundle resolves its dynamic chunk imports against
    // the page URL, so chunks can be requested at the root
    // (`/web-*.js`) instead of under `assets/`; fall back to the
    // bundled assets subfolder in that case.
    final bytes = await tryLoad('assets/echo_studio/$relativePath') ??
        (relativePath.startsWith('assets/')
            ? null
            : await tryLoad('assets/echo_studio/assets/$relativePath'));
    if (bytes == null) {
      debugPrint('Echo Studio local asset missing ($relativePath)');
      return null;
    }
    _cache[relativePath] = bytes;
    return bytes;
  }

  /// The Origin to echo back, but only for this app's own loopback
  /// origin. The bundled entry page loads its module script with the
  /// `crossorigin` attribute, so responses need CORS headers or WebView2
  /// can block the script and leave a blank page; reflecting arbitrary
  /// origins would let any website talk to this loopback server.
  static String? _loopbackOrigin(String? origin) {
    if (origin == null) return null;
    final server = _server;
    if (server == null) return null;
    final uri = Uri.tryParse(origin);
    if (uri == null || uri.scheme != 'http') return null;
    if (uri.host != '127.0.0.1' && uri.host != 'localhost') return null;
    // A loopback hostname is not enough: another local web server can use a
    // different port and must not be able to call the report bridge. Require
    // the exact origin (including its port) of this Echo server.
    if (uri.port != server.port) return null;
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) return null;
    if (uri.path.isNotEmpty && uri.path != '/') return null;
    return origin;
  }

  static Future<void> _sendStatus(
    HttpRequest request,
    int statusCode, {
    String? allowOrigin,
    bool allowMethods = false,
  }) async {
    final response = request.response..statusCode = statusCode;
    if (allowOrigin != null) {
      response.headers
        ..set(HttpHeaders.accessControlAllowOriginHeader, allowOrigin)
        ..set('Vary', 'Origin');
    }
    if (allowMethods) {
      response.headers
        ..set(
          HttpHeaders.accessControlAllowMethodsHeader,
          'GET, HEAD, OPTIONS',
        )
        ..set(
          HttpHeaders.accessControlAllowHeadersHeader,
          request.headers
                  .value(HttpHeaders.accessControlRequestHeadersHeader) ??
              'Origin, Content-Type',
        );
    }
    response.headers.set(HttpHeaders.contentLengthHeader, '0');
    await response.close();
  }
}
