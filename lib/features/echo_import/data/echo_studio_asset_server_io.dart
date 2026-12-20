import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show FlutterError, debugPrint;
import 'package:flutter/services.dart';

/// Serves only the bundled Echo UI on loopback so WebView gets a stable,
/// persistent localhost origin for its offline IndexedDB database.
class EchoStudioAssetServer {
  static const _port = 47681;
  static const _host = 'localhost';

  HttpServer? _server;

  Future<Uri> start() async {
    if (_server == null) {
      final server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        _port,
        shared: false,
      );
      _server = server;
      server.listen((request) => unawaited(_serve(request)));
    }
    return Uri(scheme: 'http', host: _host, port: _port, path: '/');
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      // The socket is bound only to IPv4 loopback, so non-local devices cannot
      // reach it. Avoid validating Host: Android WebView may format that header
      // differently while requesting the same localhost URL.
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        await response.close();
        return;
      }

      final segments = request.uri.pathSegments.where((part) => part.isNotEmpty);
      if (segments.any((part) => part == '.' || part == '..' || part.contains('\\'))) {
        response.statusCode = HttpStatus.badRequest;
        await response.close();
        return;
      }

      var relativePath = segments.join('/');
      if (relativePath.isEmpty || !relativePath.contains('.')) {
        relativePath = 'index.html';
      }
      final assetPath = 'assets/echo_studio/$relativePath';
      final data = await rootBundle.load(assetPath);
      response.headers
        ..set(HttpHeaders.contentTypeHeader, _contentType(relativePath))
        ..set('X-Content-Type-Options', 'nosniff')
        ..set(HttpHeaders.cacheControlHeader,
            relativePath == 'index.html' ? 'no-cache' : 'public, max-age=31536000, immutable');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      response.contentLength = bytes.length;
      if (request.method == 'GET') response.add(bytes);
      await response.close();
    } on FlutterError catch (error) {
      debugPrint('Echo Studio asset not found for ${request.uri.path}: $error');
      response.statusCode = HttpStatus.notFound;
      await response.close();
    } on Object catch (error, stackTrace) {
      debugPrint('Echo Studio failed to serve ${request.uri}: $error\n$stackTrace');
      response.statusCode = HttpStatus.internalServerError;
      await response.close();
    }
  }

  ContentType _contentType(String path) {
    switch (path.split('.').last.toLowerCase()) {
      case 'html':
        return ContentType.html;
      case 'js':
        return ContentType('application', 'javascript', charset: 'utf-8');
      case 'css':
        return ContentType('text', 'css', charset: 'utf-8');
      case 'json':
      case 'webmanifest':
        return ContentType.json;
      case 'svg':
        return ContentType('image', 'svg+xml');
      case 'png':
        return ContentType('image', 'png');
      case 'jpg':
      case 'jpeg':
        return ContentType('image', 'jpeg');
      case 'ico':
        return ContentType('image', 'vnd.microsoft.icon');
      case 'woff':
        return ContentType('font', 'woff');
      case 'woff2':
        return ContentType('font', 'woff2');
      default:
        return ContentType.binary;
    }
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }
}
