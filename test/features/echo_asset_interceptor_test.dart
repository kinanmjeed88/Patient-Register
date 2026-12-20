import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/features/echo_import/data/echo_studio_asset_interceptor.dart';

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
}
