// Real iOS remote path: claim a device-pairing QR, connect to the local Beta
// Host over its preferred transport (LAN/P2P/TURN when available, Relay
// otherwise), open a Harness session, and complete one model turn.
import 'dart:async';

import 'package:dsh_app/remote/relay/webrtc_peer.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:dsh_remote/dsh_remote.dart' as remote;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _pairingUrl = String.fromEnvironment('DSH_PAIRING_URL');

Future<String> _round(DshClient client, String sessionId) async {
  final events = StreamIterator(
    client.watch(sessionId, options: const WatchOptions(includeHostEvents: false, includeConnectionEvents: false)),
  );
  final clock = Stopwatch()..start();
  Future<bool> next() => events.moveNext().timeout(const Duration(seconds: 60) - clock.elapsed);
  try {
    while (await next()) {
      if (events.current is SessionSnapshotEvent) break;
    }
    final request = await client.prompt(sessionId, 'Reply with exactly REMOTE_IOS_OK and nothing else.');
    var dequeued = false;
    final reply = StringBuffer();
    while (await next()) {
      switch (events.current) {
        case UserMessageEvent(:final requestId) when requestId == request:
          dequeued = true;
        case AssistantChunkEvent(chunk: TextDeltaChunk(:final text)):
          reply.write(text);
        case TurnEndedEvent(:final reason):
          if (!reason.isCompleted) {
            throw StateError('Remote turn failed: ${reason.kind}: ${reason.error ?? reason.cancelCause}');
          }
          if (!dequeued) throw StateError('Remote turn was never dequeued');
          return reply.toString();
        default:
          break;
      }
    }
    throw StateError('Remote turn ended without TurnEndedEvent');
  } finally {
    await events.cancel();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iOS pairs with Beta Host and completes a remote model turn', (tester) async {
    expect(_pairingUrl, isNotEmpty, reason: 'pass --dart-define=DSH_PAIRING_URL=...');
    await tester.runAsync(() async {
      final account = remote.RemoteAccount(
        secrets: remote.MemorySecretStore(),
        serverUrl: 'https://dsh.r2049.cn',
        deviceName: 'DSH App (iOS simulator check)',
        platform: 'dsh-app-ios',
        clientVersion: '0.1.1',
        peerConnector: flutterPeerConnector,
      );
      final pairing = await account.claimPairing(
        await account.resolvePairing(remote.parsePairingScan(_pairingUrl)),
        deepseekUserId: '654',
      );
      debugPrint('PAIRING_CODE=${pairing.verificationCode}');
      final paired = await pairing.result.timeout(const Duration(minutes: 2));
      remote.RemoteHost? host;
      for (var attempt = 0; attempt < 90; attempt++) {
        final hosts = await account.listHosts();
        host = hosts.where((item) => item.id == paired.host.deviceId).firstOrNull;
        if (host?.online == true) break;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      expect(host, isNotNull);
      expect(host!.online, isTrue);
      expect(host.harnessVersion, '0.2.2-rc.5');

      final client = await account.connectHost(
        host,
        confirmNewHost: (_) async => true,
        timeout: const Duration(seconds: 60),
        onState: (state) => debugPrint('REMOTE_STATE=${state.phase.name}'),
      );
      try {
        final session = await client.createSession(
          cwd: '/Users/oyjie/.openclaw/workspace/codes/windchat-buddy',
          agentPreset: 'standard',
        );
        final reply = await _round(client, session.sessionId);
        expect(reply.trim(), 'REMOTE_IOS_OK');
        debugPrint('REMOTE_ROUND=${reply.trim()}');
      } finally {
        await client.close();
        await account.close();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}
