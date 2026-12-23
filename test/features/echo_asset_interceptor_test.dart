import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

    // Raw sockets instead of HttpClient: TestWidgetsFlutterBinding mocks
    // HttpClient (every request returns 400), but real sockets still work.
    Future<({int status, Map<String, String> headers, String body})> request(
      String method,
      String path,
    ) async {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(seconds: 10),
      );
      socket.write(
        '$method $path HTTP/1.1\r\n'
        'Host: 127.0.0.1\r\n'
        'Connection: close\r\n\r\n',
      );
      await socket.flush();
      final builder = BytesBuilder();
      await for (final chunk
          in socket.timeout(const Duration(seconds: 10))) {
        builder.add(chunk);
      }
      await socket.close();

      final text = utf8.decode(builder.takeBytes(), allowMalformed: true);
      final split = text.indexOf('\r\n\r\n');
      final head = split >= 0 ? text.substring(0, split) : text;
      final body = split >= 0 ? text.substring(split + 4) : '';
      final lines = head.split('\r\n');
      final status = int.parse(lines.first.split(' ')[1]);
      final headers = <String, String>{};
      for (final line in lines.skip(1)) {
        final colon = line.indexOf(':');
        if (colon > 0) {
          headers[line.substring(0, colon).trim().toLowerCase()] =
              line.substring(colon + 1).trim();
        }
      }
      return (status: status, headers: headers, body: body);
    }

    test('serves the entry page at the root', () async {
      final response = await request('GET', '/');
      expect(response.status, 200);
      expect(response.headers['content-type'], contains('text/html'));
      expect(response.body, contains('<div id="root"></div>'));
    });

    test('serves bundled assets with their MIME type', () async {
      final response = await request('GET', '/favicon.svg');
      expect(response.status, 200);
      expect(response.headers['content-type'], contains('image/svg+xml'));
      expect(response.body, contains('<svg'));
    });

    test('extensionless SPA routes fall back to the entry page', () async {
      final response = await request('GET', '/reports/123');
      expect(response.status, 200);
      expect(response.headers['content-type'], contains('text/html'));
      expect(response.body, contains('<div id="root"></div>'));
    });

    test('rejects traversal outside the Echo bundle', () async {
      final response = await request('GET', '/%2e%2e/pubspec.yaml');
      expect(response.status, isNot(200));
      expect(response.body, isNot(contains('clinic_app')));
    });

    test('missing files are 404 and HEAD has no body', () async {
      final missing = await request('GET', '/no-such-file.js');
      expect(missing.status, 404);

      final head = await request('HEAD', '/index.html');
      expect(head.status, 200);
      expect(int.parse(head.headers['content-length']!), greaterThan(0));
      expect(head.body, isEmpty);
    });
  });
}
