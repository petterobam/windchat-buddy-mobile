import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dsh_app/remote/buddy_remote_grant.dart';

void main() {
  test('issues an audience-scoped Buddy Remote grant', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://chat.example.test/api/buddy/remote/v1/grants');
      expect(request.headers['Authorization'], 'Bearer app18-token');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['intent'], 'pair_claim');
      expect(body['deviceId'], 'phone-device');
      expect(body['identityKey'], 'A' * 43);
      expect(body['remoteUrl'], 'https://remote.example.test');
      return http.Response(
        jsonEncode({
          'grant': 'remote-grant',
          'remoteUrl': 'https://remote.example.test',
          'expiresAt': 1790000000000,
          'buddyUserId': 'buddy-user-1',
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final api = BuddyRemoteGrantApi(client: client, apiBase: Uri.parse('https://chat.example.test/api/buddy/remote/v1'));
    final grant = await api.issue(
      accessToken: 'app18-token',
      intent: 'pair_claim',
      deviceId: 'phone-device',
      role: 'client',
      identityKey: 'A' * 43,
      platform: 'ios',
      clientVersion: '0.1.0',
      remoteUrl: 'https://remote.example.test',
    );
    expect(grant.grant, 'remote-grant');
    expect(grant.remoteUrl, 'https://remote.example.test');
    expect(grant.buddyUserId, 'buddy-user-1');
  });

  test('surfaces a structured grant rejection', () async {
    final api = BuddyRemoteGrantApi(
      client: MockClient((_) async => http.Response(
        jsonEncode({'detail': '未开通'}),
        403,
        headers: {'content-type': 'application/json; charset=utf-8'},
      )),
      apiBase: Uri.parse('https://chat.example.test/api/buddy/remote/v1'),
    );
    expect(
      () => api.issue(
        accessToken: 'app18-token',
        intent: 'pair_claim',
        deviceId: 'phone-device',
        role: 'client',
        identityKey: 'A' * 43,
        platform: 'ios',
      ),
      throwsA(isA<BuddyRemoteGrantException>().having((e) => e.message, 'message', '未开通')),
    );
  });
}
