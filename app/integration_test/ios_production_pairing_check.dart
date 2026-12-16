// Real iOS Simulator check against the production Buddy Remote pairing path.
//
// The test creates an owner-bind session as a temporary Host, lets the
// production dsh_remote client in the Simulator resolve and claim it, then
// confirms the 8-digit code as the Host and verifies the paired Host is visible.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dsh_remote/dsh_remote.dart' as remote;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _remoteUrl = String.fromEnvironment('BUDDY_REMOTE_URL', defaultValue: 'https://chat.huacemedia.com/remote');

Future<Map<String, dynamic>> _post(Uri uri, Object body, {Map<String, String> headers = const {}}) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(uri);
    request.headers.contentType = ContentType.json;
    headers.forEach(request.headers.set);
    request.write(jsonEncode(body));
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('${uri.path} failed: ${response.statusCode} $text');
    }
    return (jsonDecode(text) as Map).cast<String, dynamic>();
  } finally {
    client.close(force: true);
  }
}

Future<Map<String, dynamic>> _hostPost({
  required String privateKey,
  required String serverPublicKey,
  required String sessionId,
  required String action,
  required Map<String, Object?> body,
}) async {
  final path = '/api/v1/device-pairing/sessions/$sessionId/$action';
  final raw = jsonEncode(body);
  final proof = remote.pairingProof(
    devicePrivateKey: base64Url.decode(base64Url.normalize(privateKey)),
    serverPublicKey: serverPublicKey,
    sessionId: sessionId,
    side: 'host',
    path: path,
    rawJson: raw,
  );
  return _post(Uri.parse('$_remoteUrl$path'), body, headers: {'X-DSH-Pairing-Proof': proof});
}

String _uuid() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iOS Simulator pairs through the production Remote Server', (tester) async {
    await tester.runAsync(() async {
      final hostKeys = remote.X25519KeyPair.generate();
      final hostId = _uuid();
      final hostName = 'iOS Simulator Pairing Host';
      final created = await _post(Uri.parse('$_remoteUrl/api/v1/device-pairing/sessions'), {
        'v': 1,
        'device': {
          'deviceId': hostId,
          'name': hostName,
          'role': 'host',
          'platform': 'darwin',
          'identityKey': hostKeys.publicKeyBase64Url,
          'clientVersion': '0.2.10',
          'harnessVersion': '0.2.2-rc.5',
        },
      });

      final scan = remote.parsePairingScan('$_remoteUrl/pair#v1.${created['scanSecret'] as String}');
      final account = remote.RemoteAccount(
        secrets: remote.MemorySecretStore(),
        serverUrl: _remoteUrl,
        deviceName: 'Buddy iOS Simulator Production Check',
        platform: 'dsh-app-ios',
        clientVersion: '0.1.15',
        appInstanceProvider: () async => const remote.RemoteAppInstance(
          productId: 'windchat-buddy',
          appId: 'com.huace.windchatbuddy.mobile',
          appVariant: remote.RemoteAppVariant.stable,
          channel: 'stable',
          installationId: 'ios-simulator-production-check',
          deviceModel: 'iPhone Simulator',
          osVersion: '26.5',
          buildNumber: '2030502561',
        ),
      );
      try {
        final offer = await account.resolvePairing(scan);
        final pairing = await account.claimPairing(offer);
        debugPrint('IOS_PRODUCTION_PAIRING_CODE=${pairing.verificationCode}');

        final confirmed = await _hostPost(
          privateKey: hostKeys.privateKeyBase64Url,
          serverPublicKey: created['serverPublicKey'] as String,
          sessionId: created['sessionId'] as String,
          action: 'host/confirm',
          body: {'submissionId': 'submission-${_uuid()}', 'verificationCode': pairing.verificationCode},
        );
        expect(confirmed['state'], 'completed');

        final paired = await pairing.result.timeout(const Duration(seconds: 30));
        expect(paired.host.deviceId, hostId);
        final user = await account.currentUser();
        expect(user, isNotNull);
        expect(user!.account, startsWith('dsh-device:'));
        final hosts = await account.listHosts();
        expect(hosts.any((host) => host.id == hostId && host.name == hostName), isTrue);
        debugPrint('IOS_PRODUCTION_PAIRING_OK host=$hostId account=${user.account}');
      } finally {
        await account.close();
        hostKeys.destroy();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
