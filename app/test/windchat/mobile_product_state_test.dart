import 'dart:convert';

import 'package:dsh_app/windchat/mobile_product_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('mobile model preparation carries metadata, not the server MaaS key', () async {
    late http.Request captured;
    final api = MobileProductApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'credential': 'short-lived-proxy-token',
            'expires_at': '2026-12-02T14:00:00Z',
            'proxy_base_url': 'https://chat.example/api/mobile/model-proxy/v1',
            'models': [
              {'id': 'deepseek-v4-flash', 'name': 'V4 Flash'},
              {'id': 'deepseek-v4-pro', 'name': 'V4 Pro'},
            ],
            'default_model': 'deepseek-v4-flash',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final prepared = await api.prepareModels('windchat-access');

    expect(captured.url.path, '/api/mobile/model-access/v1/prepare');
    expect(captured.headers['authorization'], 'Bearer windchat-access');
    expect(prepared.credential, 'short-lived-proxy-token');
    expect(prepared.models.map((model) => model.id), ['deepseek-v4-flash', 'deepseek-v4-pro']);
    expect(prepared.defaultModel, 'deepseek-v4-flash');
    expect(captured.body, isEmpty);
  });

  test('expired WindChat auth is surfaced as an actionable unauthorized error', () async {
    final api = MobileProductApi(client: MockClient((_) async => http.Response('{"detail":"expired"}', 401)));

    await expectLater(
      api.prepareModels('expired'),
      throwsA(isA<MobileApiException>().having((error) => error.unauthorized, 'unauthorized', isTrue)),
    );
  });
}
