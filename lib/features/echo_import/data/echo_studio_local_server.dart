import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:clinic_app/features/echo_import/data/echo_studio_asset_interceptor.dart';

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
abstract final class EchoStudioLocalServer {
  static HttpServer? _server;
  static Future<HttpServer>? _starting;
  static final Map<String, Uint8List> _cache = {};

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

  static Future<HttpServer> _start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    debugPrint('Echo Studio local server: 127.0.0.1:${server.port}');
    unawaited(server.listen(
      _handle,
      onError: (Object error) =>
          debugPrint('Echo Studio local server error: $error'),
    ));
    return server;
  }

  static Future<void> _handle(HttpRequest request) async {
    try {
      final method = request.method.toUpperCase();
      if (method != 'GET' && method != 'HEAD') {
        await _sendStatus(request, HttpStatus.methodNotAllowed);
        return;
      }
      final relativePath = _resolvePath(request.uri.path);
      if (relativePath == null) {
        await _sendStatus(request, HttpStatus.badRequest);
        return;
      }
      final bytes = await _loadAsset(relativePath);
      if (bytes == null) {
        await _sendStatus(request, HttpStatus.notFound);
        return;
      }
      final response = request.response
        ..statusCode = HttpStatus.ok
        ..headers.set(
          HttpHeaders.contentTypeHeader,
          EchoStudioAssetInterceptor.contentTypeFor(relativePath),
        )
        ..headers.set('X-Content-Type-Options', 'nosniff')
        ..headers.set(
          HttpHeaders.cacheControlHeader,
          relativePath == 'index.html'
              ? 'no-cache'
              : 'public, max-age=31536000, immutable',
        )
        ..contentLength = bytes.length;
      if (method == 'GET') response.add(bytes);
      await response.close();
    } on Object catch (error) {
      debugPrint('Echo Studio local server request failed: $error');
      try {
        await _sendStatus(request, HttpStatus.internalServerError);
      } on Object {
        // The response may already be partially sent; nothing else to do.
      }
    }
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
    try {
      final data = await rootBundle.load('assets/echo_studio/$relativePath');
      final bytes =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      _cache[relativePath] = bytes;
      return bytes;
    } on Object catch (error) {
      debugPrint('Echo Studio local asset missing ($relativePath): $error');
      return null;
    }
  }

  static Future<void> _sendStatus(HttpRequest request, int statusCode) async {
    request.response.statusCode = statusCode;
    await request.response.close();
  }
}
