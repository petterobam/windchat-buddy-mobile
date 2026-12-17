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

  test('desktop scenes can be queried together and merged by plugin identity', () async {
    final requests = <Uri>[];
    final api = MobileProductApi(
      client: MockClient((request) async {
        requests.add(request.url);
        final platform = request.url.queryParameters['platform'];
        final version = platform == 'win32' ? '1.2.0' : '1.0.0';
        return http.Response(
          jsonEncode({
            'plugins': [
              {
                'id': 'programming',
                'name': '编程研发',
                'package_name': 'dsh-plugin-huace-programming',
                'latest_version': version,
                'platforms': [platform],
                'archive_url':
                    'https://aigc-oss.huacemedia.com/upload/wind-chat/plugins/dsh-plugin-huace-programming/$version.zip',
                'checksum_sha256': 'a' * 64,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final plugins = await api.loadBuddyPlugins('windchat-access', platforms: ['darwin', 'win32']);
    expect(requests, hasLength(2));
    expect(requests.map((uri) => uri.queryParameters['platform']), containsAll(['darwin', 'win32']));
    expect(plugins, hasLength(1));
    expect(plugins.single.latestVersion, '1.2.0');
    expect(plugins.single.platforms, containsAll(['darwin', 'win32']));
  });
}
