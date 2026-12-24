import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show FlutterError, debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:clinic_app/features/echo_import/data/echo_studio_platform_mark.dart';

/// Supplies the bundled Echo Studio files directly to WebView requests.
///
/// No HTTP server, localhost port, or network connection is involved. The
/// virtual HTTPS origin keeps IndexedDB stable while each file is read from
/// Flutter's assets in the installed APK/desktop bundle.
abstract final class EchoStudioAssetInterceptor {
  static const _scheme = 'https';
  static const _host = 'appassets.androidplatform.net';
  static const _prefix = '/assets/echo/';

  static final Uri documentUri = Uri(
    scheme: _scheme,
    host: _host,
    path: '${_prefix}index.html',
  );

  static bool allowsNavigation(Uri? uri) =>
      uri != null &&
      uri.scheme == _scheme &&
      uri.host == _host &&
      uri.port == 443 &&
      uri.path.startsWith(_prefix);

  static Future<WebResourceResponse?> handle(
    WebResourceRequest request,
  ) async {
    final uri = request.url.uriValue;
    if (uri.scheme == 'data' || uri.scheme == 'blob' || uri.scheme == 'about') {
      return null;
    }
    if (uri.scheme != _scheme || uri.host != _host || uri.port != 443) {
      if (uri.scheme == 'http' || uri.scheme == 'https') {
        return _response(
          statusCode: 403,
          reasonPhrase: 'Offline Resource Blocked',
          contentType: 'text/plain',
          bytes: Uint8List(0),
        );
      }
      return null;
    }

    final method = (request.method ?? 'GET').toUpperCase();
    if (method != 'GET' && method != 'HEAD') {
      return _response(
        statusCode: 405,
        reasonPhrase: 'Method Not Allowed',
        contentType: 'text/plain',
        bytes: Uint8List(0),
      );
    }

    final pathSegments = uri.pathSegments;
    const assetRoot = ['assets', 'echo'];
    if (pathSegments.length < assetRoot.length ||
        pathSegments.take(assetRoot.length).join('/') != assetRoot.join('/')) {
      return _response(
        statusCode: 404,
        reasonPhrase: 'Not Found',
        contentType: 'text/plain',
        bytes: Uint8List(0),
      );
    }

    final segments =
        pathSegments.skip(assetRoot.length).where((part) => part.isNotEmpty);
    if (segments.any(
      (part) =>
          part == '.' ||
          part == '..' ||
          part.contains('/') ||
          part.contains('\\'),
    )) {
      return _response(
        statusCode: 400,
        reasonPhrase: 'Bad Request',
        contentType: 'text/plain',
        bytes: Uint8List(0),
      );
    }

    var relativePath = segments.join('/');
    if (relativePath.isEmpty || !relativePath.contains('.')) {
      relativePath = 'index.html';
    }
    final assetPath = 'assets/echo_studio/$relativePath';

    try {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      // The entry page is marked as served by the ANDROID program. The Echo
      // app keeps the editor it had before the Windows side rail for it, and
      // the mark is what tells it which host it lives in (the Capacitor
      // runtime alone cannot: the same bundle also runs in a plain browser).
      final served = relativePath == 'index.html'
          ? Uint8List.fromList(
              utf8.encode(
                markPatientRegisterPlatform(
                  utf8.decode(bytes),
                  platform: patientRegisterPlatformAndroid,
                ),
              ),
            )
          : bytes;
      return _response(
        statusCode: 200,
        reasonPhrase: 'OK',
        contentType: contentTypeFor(relativePath),
        bytes: method == 'HEAD' ? Uint8List(0) : served,
        cacheControl: relativePath == 'index.html'
            ? 'no-cache'
            : 'public, max-age=31536000, immutable',
      );
    } on FlutterError catch (error) {
      debugPrint('Echo Studio asset missing ($assetPath): $error');
      return _response(
        statusCode: 404,
        reasonPhrase: 'Not Found',
        contentType: 'text/plain',
        bytes: Uint8List(0),
      );
    } on Object catch (error, stackTrace) {
      debugPrint('Echo Studio asset read failed ($assetPath): $error\n$stackTrace');
      return _response(
        statusCode: 500,
        reasonPhrase: 'Internal Server Error',
        contentType: 'text/plain',
        bytes: Uint8List(0),
      );
    }
  }

  static WebResourceResponse _response({
    required int statusCode,
    required String reasonPhrase,
    required String contentType,
    required Uint8List bytes,
    String? cacheControl,
  }) =>
      WebResourceResponse(
        data: bytes,
        contentType: contentType,
        contentEncoding: contentType.startsWith('text/') ||
                contentType == 'application/javascript' ||
                contentType == 'application/json'
            ? 'utf-8'
            : null,
        statusCode: statusCode,
        reasonPhrase: reasonPhrase,
        headers: {
          'X-Content-Type-Options': 'nosniff',
          if (cacheControl != null) 'Cache-Control': cacheControl,
          'Content-Length': '${bytes.length}',
        },
      );

  /// MIME type for a bundled Echo Studio file path (shared with the
  /// local desktop server in `echo_studio_local_server.dart`).
  static String contentTypeFor(String path) {
    switch (path.split('.').last.toLowerCase()) {
      case 'html':
        return 'text/html';
      case 'js':
        return 'application/javascript';
      case 'css':
        return 'text/css';
      case 'json':
      case 'webmanifest':
        return 'application/json';
      case 'svg':
        return 'image/svg+xml';
      case 'png':
        return 'image/png';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'ico':
        return 'image/vnd.microsoft.icon';
      case 'woff':
        return 'font/woff';
      case 'woff2':
        return 'font/woff2';
      default:
        return 'application/octet-stream';
    }
  }
}
