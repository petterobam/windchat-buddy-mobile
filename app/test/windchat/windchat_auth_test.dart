import 'dart:convert';

import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/windchat/windchat_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('WindChat auth callback', () {
    test('reads the one-time token pair from the custom scheme', () {
      final tokens = parseWindChatAuthCallback(
        Uri.parse('windchatbuddy://auth/callback?access_token=access-1&refresh_token=refresh-1'),
      );

      expect(tokens?.accessToken, 'access-1');
      expect(tokens?.refreshToken, 'refresh-1');
    });

    test('accepts the Desktop sync token names', () {
      final tokens = parseWindChatAuthCallback(
        Uri.parse('windchatbuddy://auth/callback?sync_access_token=access-2&sync_refresh_token=refresh-2'),
      );

      expect(tokens?.accessToken, 'access-2');
      expect(tokens?.refreshToken, 'refresh-2');
    });

    test('ignores unrelated redirects', () {
      expect(
        parseWindChatAuthCallback(Uri.parse('https://example.com/callback?access_token=a&refresh_token=r')),
        isNull,
      );
    });
  });

  group('WindChat Auth API', () {
    test('maps /auth/me and sends the bearer token', () async {
      late http.Request seen;
      final api = WindChatAuthApi(
        client: MockClient((request) async {
          seen = request;
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'user': {'id': 42, 'username': 'buddy', 'nickname': '有风用户', 'email': 'buddy@example.com'},
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final user = await api.currentUser('access-token');

      expect(user.id, '42');
      expect(user.displayName, '有风用户');
      expect(seen.url.path, '/aigc-auth/api/v1/auth/me');
      expect(seen.url.queryParameters['appId'], '18');
      expect(seen.headers['Authorization'], 'Bearer access-token');
    });

    test('rotates both tokens', () async {
      final api = WindChatAuthApi(
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/aigc-auth/api/v1/auth/refresh');
          expect(jsonDecode(request.body), {'refreshToken': 'old-refresh', 'appId': 18});
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {'accessToken': 'new-access', 'refreshToken': 'new-refresh'},
            }),
            200,
          );
        }),
      );

      final tokens = await api.refresh('old-refresh');

      expect(tokens.accessToken, 'new-access');
      expect(tokens.refreshToken, 'new-refresh');
    });

    test('marks a rejected refresh token as an expired session', () async {
      final api = WindChatAuthApi(
        client: MockClient(
          (_) async => http.Response(
            '{"code":40101,"message":"无效的刷新令牌","data":null}',
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      );

      await expectLater(
        api.refresh('old-refresh'),
        throwsA(
          isA<WindChatAuthException>()
              .having((error) => error.statusCode, 'statusCode', 401)
              .having((error) => error.sessionExpired, 'sessionExpired', isTrue),
        ),
      );
    });

    test('keeps transient refresh failures distinct from an expired session', () async {
      final api = WindChatAuthApi(
        client: MockClient((_) async => http.Response('{"message":"temporarily unavailable"}', 503)),
      );

      await expectLater(
        api.refresh('still-valid-refresh'),
        throwsA(
          isA<WindChatAuthException>()
              .having((error) => error.statusCode, 'statusCode', 503)
              .having((error) => error.sessionExpired, 'sessionExpired', isFalse),
        ),
      );
    });
  });

  test('reads JWT access-token expiry without trusting an opaque token', () {
    String jwt(int exp) {
      String segment(Object value) => base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
      return '${segment({'alg': 'none'})}.${segment({'exp': exp})}.signature';
    }

    expect(
      windChatAccessTokenExpiresAt(jwt(1893456000)),
      DateTime.fromMillisecondsSinceEpoch(1893456000000, isUtc: true),
    );
    expect(windChatAccessTokenExpiresAt('opaque-token'), isNull);
  });

  test('account-scoped secrets keep two WindChat users apart', () async {
    final inner = MemorySecretStore();
    final first = AccountScopedSecretStore(inner: inner, accountId: 'user-a');
    final second = AccountScopedSecretStore(inner: inner, accountId: 'user-b');

    await first.write('dsh_remote.v1.identity', 'first');
    await second.write('dsh_remote.v1.identity', 'second');

    expect(await first.read('dsh_remote.v1.identity'), 'first');
    expect(await second.read('dsh_remote.v1.identity'), 'second');
    expect(
      inner.values.keys,
      containsAll(['windchat.account.user-a.dsh_remote.v1.identity', 'windchat.account.user-b.dsh_remote.v1.identity']),
    );
  });
}
