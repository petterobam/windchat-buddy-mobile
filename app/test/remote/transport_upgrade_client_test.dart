import 'dart:async';
import 'dart:typed_data';

import 'package:dsh_remote/src/channel/rpc_client.dart';
import 'package:dsh_remote/src/channel/transport_upgrade_client.dart';
import 'package:dsh_remote/src/transport/peer_connection.dart';
import 'package:dsh_remote/src/transport/transport.dart';
import 'package:dsh_remote/src/transport/upgrade_sequence.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('live upgrader attaches and switches the Noise channel to LAN', () async {
    final rpc = _FakeRpc();
    final channel = _FakeChannel();
    FakePeerConnection? peer;
    final upgrader = RemoteTransportUpgrader(
      rpc: rpc,
      channel: channel,
      connector: (servers, handlers) async {
        peer = FakePeerConnection(handlers);
        return peer!;
      },
      fetchIceServers: () async => const [],
      connectionId: 'connection-1',
    );

    expect(await upgrader.upgrade(), isTrue);
    expect(channel.attached, isNotNull);
    expect(channel.switched, same(channel.attached));
    expect(channel.outboundEndCounter, 17);
    expect(
      rpc.calls,
      containsAllInOrder([
        'remote.transport.upgrade.offer',
        'remote.transport.upgrade.activate',
        'remote.transport.upgrade.drain',
      ]),
    );
    expect(peer!.answer, 'fake-answer');
    expect(peer!.remoteCandidates, isNotEmpty);
    expect(upgrader.mode, RemoteTransportMode.lan);
  });
}

class _FakeRpc implements RemoteRpc {
  final _events = StreamController<RemoteEvent>.broadcast();
  final calls = <String>[];

  @override
  Stream<RemoteEvent> get events => _events.stream;

  @override
  Future<Object?> call(String method, Object? params, {Duration? timeout}) async {
    calls.add(method);
    if (method == 'remote.transport.upgrade.offer') {
      final attemptId = (params as Map)['attemptId'];
      scheduleMicrotask(() {
        _events.add(
          RemoteEvent('remote.transport.upgrade.ice', {
            'attemptId': attemptId,
            'candidate': {'candidate': 'remote-candidate'},
          }),
        );
      });
      return {'sdp': 'fake-answer'};
    }
    if (method == 'remote.transport.upgrade.activate') {
      return {'activated': true, 'mode': 'LAN'};
    }
    return const <String, Object?>{};
  }
}

class _FakeChannel implements UpgradeableSecureChannel {
  @override
  bool isClosed = false;
  @override
  RemoteTransportMode mode = RemoteTransportMode.relay;
  SequencedOutboundTransport? attached;
  SequencedOutboundTransport? switched;
  int outboundEndCounter = 17;

  @override
  void attachIncomingLeg(SequencedOutboundTransport leg) => attached = leg;

  @override
  void detachIncomingLeg(SequencedOutboundTransport leg) => attached = null;

  @override
  Future<int> switchOutboundLeg(SequencedOutboundTransport leg) async {
    switched = leg;
    return outboundEndCounter;
  }
}

class FakePeerConnection implements RemotePeerConnection {
  FakePeerConnection(this.handlers);

  final RemotePeerHandlers handlers;
  String? answer;
  final remoteCandidates = <Map<String, Object?>>[];
  final frames = <Uint8List>[];

  @override
  Future<String> createOffer(String channelLabel) async {
    handlers.onIceCandidate({'candidate': 'local-candidate'});
    return 'fake-offer';
  }

  @override
  Future<void> setAnswer(String sdp) async {
    answer = sdp;
    handlers.onOpen();
  }

  @override
  Future<void> addIceCandidate(Map<String, Object?> candidate) async => remoteCandidates.add(candidate);

  @override
  Future<void> send(Uint8List data) async => frames.add(data);

  @override
  Future<List<Map<String, Object?>>> stats() async => const [];

  @override
  Future<void> close() async {}
}
