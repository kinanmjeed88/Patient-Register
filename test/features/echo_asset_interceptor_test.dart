import 'dart:convert';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/features/echo_import/data/echo_studio_asset_interceptor.dart';
import 'package:clinic_app/features/echo_import/data/echo_studio_local_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('serves the Echo entry page from Flutter assets', () async {
    final response = await EchoStudioAssetInterceptor.handle(
      WebResourceRequest(
        url: WebUri(EchoStudioAssetInterceptor.documentUri.toString()),
        method: 'GET',
      ),
    );

    expect(response, isNotNull);
    expect(response!.statusCode, 200);
    expect(response.contentType, 'text/html');
    expect(utf8.decode(response.data!), contains('<div id="root"></div>'));
  });

  test('blocks external HTTP requests so the Studio cannot require internet', () async {
    final response = await EchoStudioAssetInterceptor.handle(
      WebResourceRequest(
        url: WebUri('https://api.github.com/repos/example/example'),
        method: 'GET',
      ),
    );

    expect(response, isNotNull);
    expect(response!.statusCode, 403);
  });

  test('returns 404 for missing bundled files without network fallback', () async {
    final response = await EchoStudioAssetInterceptor.handle(
      WebResourceRequest(
        url: WebUri('https://appassets.androidplatform.net/assets/echo/missing.js'),
        method: 'GET',
      ),
    );

    expect(response, isNotNull);
    expect(response!.statusCode, 404);
  });

  group('EchoStudioLocalServer (Windows loopback serving)', () {
    late int port;

    setUpAll(() async {
      final server = await EchoStudioLocalServer.ensureStarted();
      port = server.port;
    });

    Future<HttpClientResponse> request(String path,
        {String method = 'GET'}) async {
      // The client is intentionally left open: closing it before the
      // caller drains the response body can truncate the read. The test
      // process exits right after, so the sockets do not matter.
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      final request = await client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:$port$path'),
      );
      return request.close();
    }

    Future<String> bodyOf(HttpClientResponse response) =>
        response.transform(utf8.decoder).join();

    test('serves the entry page at the root', () async {
      final response = await request('/');
      expect(response.statusCode, HttpStatus.ok);
      expect(response.headers.contentType?.mimeType, 'text/html');
      expect(await bodyOf(response), contains('<div id="root"></div>'));
    });

    test('serves bundled assets with their MIME type', () async {
      final response = await request('/favicon.svg');
      expect(response.statusCode, HttpStatus.ok);
      expect(response.headers.contentType?.mimeType, 'image/svg+xml');
      expect(await bodyOf(response), contains('<svg'));
    });

    test('extensionless SPA routes fall back to the entry page', () async {
      final response = await request('/reports/123');
      expect(response.statusCode, HttpStatus.ok);
      expect(response.headers.contentType?.mimeType, 'text/html');
      expect(await bodyOf(response), contains('<div id="root"></div>'));
    });

    test('rejects traversal outside the Echo bundle', () async {
      final response = await request('/%2e%2e/pubspec.yaml');
      expect(response.statusCode, isNot(HttpStatus.ok));
      expect(await bodyOf(response), isNot(contains('clinic_app')));
    });

    test('missing files are 404 and HEAD has no body', () async {
      final missing = await request('/no-such-file.js');
      expect(missing.statusCode, HttpStatus.notFound);
      await missing.drain<void>();

      final head = await request('/index.html', method: 'HEAD');
      expect(head.statusCode, HttpStatus.ok);
      expect(head.contentLength, greaterThan(0));
      expect(await bodyOf(head), isEmpty);
    });
  });}
