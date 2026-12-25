import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/features/echo_import/data/echo_studio_asset_interceptor.dart';
import 'package:clinic_app/features/echo_import/data/echo_studio_local_server.dart';
import 'package:clinic_app/features/echo_import/data/echo_webview_environment.dart';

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

  test('marks the entry page as served by the Android program', () async {
    // The Echo app keeps the editor it had before the Windows side rail for
    // Android; this mark is how the page knows which host it lives in.
    final response = await EchoStudioAssetInterceptor.handle(
      WebResourceRequest(
        url: WebUri(EchoStudioAssetInterceptor.documentUri.toString()),
        method: 'GET',
      ),
    );

    final html = utf8.decode(response!.data!);
    expect(html, contains('<html'));
    expect(html, contains('data-patient-register-platform="android"'));
    expect(
      RegExp('data-patient-register-platform').allMatches(html).length,
      1,
      reason: 'the served page carries exactly one mark',
    );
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

  test('Windows environment settings disable GPU compositing', () {
    final settings =
        EchoWebViewEnvironment.buildSettings(r'C:\support\EBWebView');
    expect(settings.userDataFolder, r'C:\support\EBWebView');
    expect(settings.additionalBrowserArguments, contains('--disable-gpu'));
  });

  group('EchoStudioLocalServer (Windows loopback serving)', () {
    late int port;

    setUpAll(() async {
      final server = await EchoStudioLocalServer.ensureStarted();
      port = server.port;
    });

    tearDown(() {
      EchoStudioLocalServer.bridgeHandler = null;
      EchoStudioLocalServer.bridgeContextJson = null;
    });

    // Raw sockets instead of HttpClient: TestWidgetsFlutterBinding mocks
    // HttpClient (every request returns 400), but real sockets still work.
    Future<({int status, Map<String, String> headers, String body})> request(
      String method,
      String path, {
      Map<String, String> requestHeaders = const {},
      String? requestBody,
    }) async {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(seconds: 10),
      );
      final headerLines = requestHeaders.entries
          .map((entry) => '${entry.key}: ${entry.value}')
          .join('\r\n');
      final bodyBytes =
          requestBody == null ? null : utf8.encode(requestBody);
      socket.write(
        '$method $path HTTP/1.1\r\n'
        'Host: 127.0.0.1\r\n'
        '${headerLines.isEmpty ? '' : '$headerLines\r\n'}'
        '${bodyBytes == null ? '' : 'Content-Length: ${bodyBytes.length}\r\n'}'
        'Connection: close\r\n\r\n',
      );
      if (bodyBytes != null) socket.add(bodyBytes);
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

    test('dynamic chunks resolve at the root via the assets fallback',
        () async {
      // The inlined bundle imports './web-*.js' relative to the page
      // URL, so chunks arrive at the root instead of under assets/. The
      // server answers those from the bundled assets subfolder (see
      // `EchoStudioLocalServer._loadAsset`). A chunk name carries a
      // content hash, so it is read from the shipped folder here instead
      // of being written down in this file and going stale on every build.
      final shipped = Directory('assets/echo_studio/assets');
      final chunks = shipped.existsSync()
          ? shipped
              .listSync()
              .whereType<File>()
              .map((file) => file.uri.pathSegments.last)
              .where((name) => name.startsWith('web-') && name.endsWith('.js'))
              .toList()
          : <String>[];
      expect(
        chunks,
        isNotEmpty,
        reason: 'the Echo bundle ships its chunks in ${shipped.path}',
      );

      final response = await request('GET', '/${chunks.first}');
      expect(response.status, 200);
      expect(response.headers['content-type'], contains('javascript'));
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

    test('loopback Origin gets CORS headers; OPTIONS succeeds', () async {
      final origin = 'http://127.0.0.1:$port';
      final response = await request(
        'GET',
        '/index.html',
        requestHeaders: {'Origin': origin},
      );
      expect(response.status, 200);
      expect(response.headers['access-control-allow-origin'], origin);
      expect(response.headers['vary'], contains('Origin'));

      final preflight = await request(
        'OPTIONS',
        '/index.html',
        requestHeaders: {'Origin': origin},
      );
      expect(preflight.status, 204);
      expect(preflight.headers['access-control-allow-origin'], origin);
      expect(
        preflight.headers['access-control-allow-methods'],
        contains('GET'),
      );
    });

    test('non-loopback Origin gets no CORS grant', () async {
      final response = await request(
        'GET',
        '/index.html',
        requestHeaders: {'Origin': 'https://example.com'},
      );
      expect(response.status, 200);
      expect(
        response.headers.containsKey('access-control-allow-origin'),
        isFalse,
      );
    });

    test('entry page carries the bridge shim before the app module',
        () async {
      final response = await request('GET', '/index.html');
      expect(response.status, 200);
      final shimAt = response.body.indexOf('patient-register-bridge.js');
      final moduleAt = response.body.indexOf('<script type="module"');
      expect(shimAt, greaterThanOrEqualTo(0));
      expect(moduleAt, greaterThan(shimAt));
      expect(response.body, contains('<div id="root"></div>'));
      // Same-origin module fetch needs no CORS: the attribute (and
      // its whole failure class) is stripped from the served page.
      expect(response.body, isNot(contains('crossorigin')));
      // The main bundle is inlined (into the page, not fetched), so
      // the served document carries it and its CSP allows it.
      expect(response.body.length, greaterThan(200000));
      expect(response.body, contains("'unsafe-inline'"));
    });

    test('marks the entry page as served by the Windows program', () async {
      // The Windows WebView reports the same `browser` platform kind as a
      // plain browser, so this mark is the only thing that can tell the Echo
      // app to show every control in a side rail beside the sheet.
      final response = await request('GET', '/index.html');
      expect(response.status, 200);
      expect(response.body, contains('data-patient-register-platform="windows"'));
      expect(response.body, isNot(contains('data-patient-register-platform="android"')));
      expect(
        RegExp('data-patient-register-platform').allMatches(response.body).length,
        1,
        reason: 'the served page carries exactly one mark',
      );

      // The SPA fallback serves the very same prepared page.
      final fallback = await request('GET', '/reports/123');
      expect(fallback.body, contains('data-patient-register-platform="windows"'));
    });

    test('serves the bridge shim script', () async {
      final response = await request('GET', '/patient-register-bridge.js');
      expect(response.status, 200);
      expect(response.headers['content-type'], contains('javascript'));
      expect(response.body, contains('window.flutter_inappwebview ||'));
      expect(response.body, contains('callHandler'));
      expect(response.body, contains('/__patient_register_bridge'));
    });

    test('shim carries the registered patient context', () async {
      EchoStudioLocalServer.bridgeContextJson = jsonEncode({
        'patientId': 'p1',
        'patient': {'name': 'أحمد علي'},
      });
      final response = await request('GET', '/patient-register-bridge.js');
      expect(response.body, contains('patient-register-context'));
      expect(response.body, contains('أحمد علي'));
    });

    test('bridge POST without a host answers ok:false', () async {
      final response = await request(
        'POST',
        '/__patient_register_bridge',
        requestHeaders: {
          'Origin': 'http://127.0.0.1:$port',
          'Content-Type': 'application/json',
        },
        requestBody: jsonEncode({
          'name': 'echoReportSaved',
          'payload': {'id': 'r1'},
        }),
      );
      expect(response.status, 200);
      expect(jsonDecode(response.body), {'ok': false, 'reason': 'no_host'});
    });

    test('bridge POST reaches the registered handler', () async {
      String? seenName;
      Object? seenPayload;
      EchoStudioLocalServer.bridgeHandler = (name, payload) async {
        seenName = name;
        seenPayload = payload;
        return {'ok': true};
      };
      final response = await request(
        'POST',
        '/__patient_register_bridge',
        requestHeaders: {
          'Origin': 'http://127.0.0.1:$port',
          'Content-Type': 'application/json',
        },
        requestBody: jsonEncode({
          'name': 'echoReportSaved',
          'payload': {'id': 'r1'},
        }),
      );
      expect(response.status, 200);
      expect(seenName, 'echoReportSaved');
      expect(seenPayload, {'id': 'r1'});
      expect(jsonDecode(response.body), {'ok': true});
    });

    test('bridge POST from a foreign origin is rejected', () async {
      var called = false;
      EchoStudioLocalServer.bridgeHandler = (name, payload) async {
        called = true;
        return {'ok': true};
      };
      final response = await request(
        'POST',
        '/__patient_register_bridge',
        requestHeaders: {
          'Origin': 'https://example.com',
          'Content-Type': 'application/json',
        },
        requestBody: jsonEncode({
          'name': 'echoReportSaved',
          'payload': {'id': 'r1'},
        }),
      );
      expect(response.status, 403);
      expect(called, isFalse);
      expect(
        jsonDecode(response.body),
        {'ok': false, 'reason': 'forbidden_origin'},
      );
    });

    test('bridge POST from another loopback port is rejected', () async {
      var called = false;
      EchoStudioLocalServer.bridgeHandler = (name, payload) async {
        called = true;
        return {'ok': true};
      };
      final foreignPort = port == 65535 ? port - 1 : port + 1;
      final response = await request(
        'POST',
        '/__patient_register_bridge',
        requestHeaders: {
          'Origin': 'http://127.0.0.1:$foreignPort',
          'Content-Type': 'application/json',
        },
        requestBody: jsonEncode({
          'name': 'echoReportSaved',
          'payload': {'id': 'r1'},
        }),
      );
      expect(response.status, 403);
      expect(called, isFalse);
      expect(
        jsonDecode(response.body),
        {'ok': false, 'reason': 'forbidden_origin'},
      );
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
