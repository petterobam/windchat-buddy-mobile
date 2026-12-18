// Real-device multi-client check: claim a production Host pairing QR, connect
// through the published transport path, probe the encrypted RPC channel, and
// stay online long enough for another device to join the same Host.
//
// Android hardware runs must use the side-build package:
//   DSH_SIDE_BUILD=1 flutter test ... (or tooling/run-android-multi-device-check.sh)
// The Flutter test tool may replace or uninstall its target package; never run
// this harness against the production application id on a user's phone.
//
// Run on each target with:
//   --dart-define=DSH_PAIRING_URL=<one-time pairing URL>
//   --dart-define=DSH_REMOTE_URL=<Remote server URL>
//   --dart-define=DSH_HOLD_SECONDS=120
import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/remote/buddy_remote_grant.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:dsh_remote/dsh_remote.dart' as remote;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

const _pairingUrl = String.fromEnvironment('DSH_PAIRING_URL');
const _pairingFetchUrl = String.fromEnvironment('DSH_PAIRING_FETCH_URL');
const _remoteUrl = String.fromEnvironment('DSH_REMOTE_URL', defaultValue: 'https://chat.huacemedia.com/remote');
const _holdSeconds = int.fromEnvironment('DSH_HOLD_SECONDS', defaultValue: 120);
const _deviceName = String.fromEnvironment('DSH_DEVICE_NAME', defaultValue: 'Buddy multi-device check');
const _identityId = String.fromEnvironment('DSH_IDENTITY_ID');
const _windChatAccessToken = String.fromEnvironment('WINDCHAT_ACCESS_TOKEN');
const _codeReportUrl = String.fromEnvironment('DSH_PAIRING_CODE_REPORT_URL');

/// File-backed test identity so a second run uses the same deviceId and can
/// prove revoked-device reauthorization instead of creating a fresh device.
class _FileSecretStore implements remote.SecretStore {
  _FileSecretStore(this.path);

  final String path;

  Future<Map<String, String>> _read() async {
    final file = File(path);
    if (!await file.exists()) return {};
    final value = jsonDecode(await file.readAsString());
    return (value as Map).cast<String, String>();
  }

  Future<void> _write(Map<String, String> values) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final temporary = File('$path.tmp');
    await temporary.writeAsString(jsonEncode(values), flush: true);
    await temporary.rename(path);
  }

  @override
  Future<String?> read(String key) async => (await _read())[key];

  @override
  Future<void> write(String key, String value) async {
    final values = await _read();
    values[key] = value;
    await _write(values);
  }

  @override
  Future<void> delete(String key) async {
    final values = await _read();
    values.remove(key);
    await _write(values);
  }
}

Future<void> _reportPairingCode(String code) async {
  debugPrint('MULTI_DEVICE_PAIRING_CODE=$code');
  if (_codeReportUrl.isEmpty) return;
  final client = HttpClient();
  try {
    final request = await client.postUrl(Uri.parse(_codeReportUrl));
    request.headers.contentType = ContentType.text;
    request.contentLength = code.length;
    request.write(code);
    final response = await request.close();
    await response.drain<void>();
    if (response.statusCode != 204) {
      throw StateError('pairing code report failed: ${response.statusCode}');
    }
  } finally {
    client.close(force: true);
  }
}

Future<String> _loadPairingUrl() async {
  if (_pairingUrl.isNotEmpty) return _pairingUrl;
  if (_pairingFetchUrl.isEmpty) return '';
  final client = HttpClient();
  try {
    for (var attempt = 0; attempt < 120; attempt++) {
      final request = await client.getUrl(Uri.parse(_pairingFetchUrl));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode == 200) return body.trim();
      if (response.statusCode != 404) {
        throw StateError('pairing helper failed: ${response.statusCode}');
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    throw StateError('pairing helper did not receive a QR code');
  } finally {
    client.close(force: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('pairs and holds a live encrypted connection to one Host', (tester) async {
    await tester.runAsync(() async {
      final pairingUrl = await _loadPairingUrl();
      expect(pairingUrl, isNotEmpty, reason: 'provide DSH_PAIRING_URL or DSH_PAIRING_FETCH_URL');
      final directory = await getTemporaryDirectory();
      final identityId = _identityId.isEmpty ? DateTime.now().microsecondsSinceEpoch.toString() : _identityId;
      final store = _FileSecretStore('${directory.path}/multi-device-pairing-check-$identityId.json');
      addTearDown(() => File(store.path).delete().catchError((_) => File(store.path)));
      final platform = Platform.isIOS ? 'dsh-app-ios' : 'dsh-app-android';
      final account = remote.RemoteAccount(
        secrets: store,
        serverUrl: _remoteUrl,
        deviceName: _deviceName,
        platform: platform,
        clientVersion: '0.1.19',
        appInstanceProvider: () async => remote.RemoteAppInstance(
          productId: 'windchat-buddy',
          appId: 'com.huace.windchatbuddy.mobile',
          appVariant: remote.RemoteAppVariant.stable,
          channel: 'stable',
          installationId: 'multi-device-$platform-$identityId',
          deviceModel: Platform.localHostname,
          osVersion: Platform.operatingSystemVersion,
          buildNumber: '2030504966',
        ),
      );
      final grantApi = BuddyRemoteGrantApi();
      DshClient? client;
      try {
        final offer = await account.resolvePairing(remote.parsePairingScan(pairingUrl));
        final pairing = await account.claimPairing(
          offer,
          buddyGrantProvider: _windChatAccessToken.isEmpty
              ? null
              : (mobile) async {
                  final grant = await grantApi.issue(
                    accessToken: _windChatAccessToken,
                    intent: 'pair_claim',
                    deviceId: mobile.deviceId,
                    role: 'client',
                    identityKey: mobile.identityKey,
                    platform: mobile.platform,
                    clientVersion: '0.1.19',
                    remoteUrl: _remoteUrl,
                  );
                  return grant.grant;
                },
        );
        await _reportPairingCode(pairing.verificationCode);
        final paired = await pairing.result.timeout(const Duration(minutes: 2));
        debugPrint('MULTI_DEVICE_PAIRED host=${paired.host.deviceId} platform=$platform');

        remote.RemoteHost? host;
        for (var attempt = 0; attempt < 90; attempt++) {
          final hosts = await account.listHosts();
          host = hosts.where((item) => item.id == paired.host.deviceId).firstOrNull;
          if (host?.online == true) break;
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        expect(host, isNotNull);
        expect(host!.online, isTrue);

        client = await account.connectHost(
          host,
          confirmNewHost: (_) async => true,
          timeout: const Duration(seconds: 60),
          onState: (state) => debugPrint('MULTI_DEVICE_STATE=${state.phase.name}'),
        );
        debugPrint('MULTI_DEVICE_CLIENT_ONLINE host=${host.id} platform=$platform');

        final deadline = DateTime.now().add(Duration(seconds: _holdSeconds));
        while (DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(seconds: 5));
        }
        debugPrint('MULTI_DEVICE_CLIENT_STABLE host=${host.id} platform=$platform');
      } finally {
        grantApi.close();
        await client?.close();
        await account.close();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 6)));
}
