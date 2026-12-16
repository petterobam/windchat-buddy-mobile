import 'dart:convert';

import 'package:dsh_app/windchat/mobile_product_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('the Chat plugin catalogue is read for the requested mobile scene', () async {
    final requests = <Uri>[];
    final api = MobileProductApi(
      client: MockClient((request) async {
        requests.add(request.url);
        return http.Response(jsonEncode({'plugins': <Object?>[]}), 200, headers: {'content-type': 'application/json'});
      }),
    );
    await api.loadBuddyPlugins('windchat-access', platform: 'ios');
    await api.loadBuddyPlugins('windchat-access', platform: 'android');
    expect(requests, hasLength(2));
    expect(requests[0].path, '/api/buddy/plugins');
    expect(requests[0].queryParameters, {'channel': 'stable', 'platform': 'ios'});
    expect(requests[1].queryParameters, {'channel': 'stable', 'platform': 'android'});
  });
}
