import 'dart:async';
import 'dart:typed_data';

import '../channel/rpc_client.dart';
import '../channel/secure_channel.dart';
import '../transport/peer_connection.dart';
import '../transport/transport.dart';
import '../transport/upgrade_sequence.dart';

/// A live WebRTC DataChannel leg using the Host's
/// `remote.transport.upgrade.v1` contract. The leg carries the existing Noise
/// session, so switching to it does not rotate keys or reopen business RPCs.
class UpgradedRtcDataChannelTransport implements SequencedOutboundTransport {
  UpgradedRtcDataChannelTransport(RemoteTransportMode mode) : _mode = mode;

  RemotePeerConnection? _peer;
  RemoteTransportMode _mode;
  void Function(int counter, Uint8List ciphertext)? _onMessage;
  void Function(RemoteTransportClosed reason)? _onClosed;
  bool _closed = false;

  @override
  RemoteTransportMode get mode => _mode;

  void attachPeer(RemotePeerConnection peer) => _peer = peer;

  RemotePeerConnection? get peer => _peer;

  void updateMode(RemoteTransportMode mode) => _mode = mode;

  @override
  Future<void> sendSequenced(int counter, Uint8List ciphertext) async {
    final peer = _peer;
    if (_closed || peer == null) {
      throw const RemoteTransportException('CONNECTION_FAILED', 'Upgraded WebRTC transport is closed.');
    }
    await peer.send(wrapUpgradedTransportFrame(counter, ciphertext));
  }

  @override
  void onSequencedMessage(void Function(int counter, Uint8List ciphertext) callback) {
    _onMessage = callback;
  }

  @override
  void onClosed(void Function(RemoteTransportClosed reason) callback) {
    _onClosed = callback;
  }

  void handleMessage(Uint8List frame) {
    if (_closed) return;
    try {
      final parsed = unwrapUpgradedTransportFrame(frame);
      _onMessage?.call(parsed.counter, parsed.ciphertext);
    } on Object catch (error) {
      handleClosed(RemoteTransportClosed('SECURE_CHANNEL_FAILED', 'Invalid upgraded WebRTC frame: $error'));
    }
  }

  void handleClosed(RemoteTransportClosed reason) {
    if (_closed) return;
    _closed = true;
    _onClosed?.call(reason);
  }

  @override
  Future<void> close() async {
    _closed = true;
    final peer = _peer;
    _peer = null;
    await peer?.close();
  }
}

/// Client side of `remote.transport.upgrade.v1`.
///
/// It negotiates a second WebRTC DataChannel over the already-established
/// Noise RPC channel, then asks the Host to verify and activate it. The old
/// Relay remains open during the switch so in-flight ciphertext is reordered
/// by [SecureChannel], not dropped.
class RemoteTransportUpgrader {
  RemoteTransportUpgrader({
    required this.rpc,
    required this.channel,
    required this.connector,
    required this.fetchIceServers,
    required this.connectionId,
    this.negotiateTimeout = const Duration(seconds: 12),
  });

  final RemoteRpc rpc;
  final UpgradeableSecureChannel channel;
  final RemotePeerConnector connector;
  final Future<List<RemoteIceServer>> Function() fetchIceServers;
  final String connectionId;
  final Duration negotiateTimeout;
  StreamSubscription<RemoteEvent>? _events;
  RemoteTransportMode? _currentMode;
  bool _closed = false;
  bool _running = false;
  UpgradedRtcDataChannelTransport? _activeLeg;
  UpgradedRtcDataChannelTransport? _attemptLeg;
  String? _attemptId;
  bool _attemptAttached = false;
  bool _attemptCommitted = false;
  final List<Map<String, Object?>> _pendingIce = [];
  bool _answerReady = false;

  RemoteTransportMode get mode => _currentMode ?? channel.mode;

  bool get isUpgraded => _currentMode != null && _currentMode != RemoteTransportMode.relay;

  /// Attempts one upgrade. Returns true only after the Host confirmed the
  /// WebRTC leg and the Noise outbound leg switched atomically.
  Future<bool> upgrade() async {
    if (_closed || _running || channel.isClosed || channel.mode != RemoteTransportMode.relay) return false;
    _running = true;
    try {
      return await _upgradeOnce();
    } on Object {
      final leg = _attemptLeg;
      if (!_attemptCommitted && leg != null) {
        if (_attemptAttached) channel.detachIncomingLeg(leg);
        await leg.close();
        final abortParams = _attemptId == null ? const <String, Object?>{} : {'attemptId': _attemptId};
        unawaited(
          rpc
              .call('remote.transport.upgrade.abort', abortParams, timeout: const Duration(seconds: 3))
              .catchError((Object _) => null),
        );
      }
      return false;
    } finally {
      _running = false;
      await _events?.cancel();
      _events = null;
      _pendingIce.clear();
      _answerReady = false;
      _attemptLeg = null;
      _attemptId = null;
      _attemptAttached = false;
      _attemptCommitted = false;
    }
  }

  Future<bool> _upgradeOnce() async {
    final attemptId = 'upg_${DateTime.now().microsecondsSinceEpoch}';
    _attemptId = attemptId;
    final open = Completer<void>();
    late final UpgradedRtcDataChannelTransport leg;
    leg = UpgradedRtcDataChannelTransport(RemoteTransportMode.p2p);
    _attemptLeg = leg;
    _events = rpc.events.listen((event) {
      if (event.event != 'remote.transport.upgrade.ice') return;
      final data = event.data;
      if (data is! Map || data['attemptId'] != attemptId) return;
      final candidate = data['candidate'];
      if (candidate is! Map) return;
      final map = candidate.cast<String, Object?>();
      if (!_answerReady) {
        if (_pendingIce.length < 64) _pendingIce.add(map);
        return;
      }
      final peer = leg.peer;
      if (peer != null) unawaited(peer.addIceCandidate(map).catchError((Object _) {}));
    });

    List<RemoteIceServer> servers = const [];
    try {
      servers = await fetchIceServers().timeout(const Duration(seconds: 10));
    } on Object {
      // Host candidates can still connect a same-LAN pair.
    }
    final localIce = <Map<String, Object?>>[];
    var offerSent = false;
    void sendIce(Map<String, Object?> candidate) {
      if (!offerSent) {
        if (localIce.length < 64) localIce.add(candidate);
        return;
      }
      unawaited(
        rpc
            .call('remote.transport.upgrade.ice', {
              'attemptId': attemptId,
              'candidate': candidate,
            }, timeout: const Duration(seconds: 5))
            .catchError((Object _) => null),
      );
    }

    final peer = await connector(
      servers,
      RemotePeerHandlers(
        onIceCandidate: sendIce,
        onOpen: () {
          if (!open.isCompleted) open.complete();
        },
        onMessage: leg.handleMessage,
        onClosed: (reason) =>
            leg.handleClosed(RemoteTransportClosed('CONNECTION_FAILED', 'Upgraded WebRTC closed: $reason')),
      ),
    );
    leg.attachPeer(peer);
    final offer = await peer.createOffer(remoteDataChannelLabel);
    final raw = await rpc.call('remote.transport.upgrade.offer', {
      'attemptId': attemptId,
      'sdp': offer,
    }, timeout: negotiateTimeout);
    final answer = raw is Map ? raw['sdp'] : null;
    if (answer is! String || answer.isEmpty) {
      throw const RemoteTransportException('INVALID_MESSAGE', 'Host returned no upgrade answer.');
    }
    offerSent = true;
    for (final candidate in localIce) {
      sendIce(candidate);
    }
    localIce.clear();
    await peer.setAnswer(answer);
    _answerReady = true;
    for (final candidate in _pendingIce) {
      unawaited(peer.addIceCandidate(candidate).catchError((Object _) {}));
    }
    _pendingIce.clear();
    await open.future.timeout(negotiateTimeout);
    if (_closed || channel.isClosed) throw const RemoteTransportException('CLIENT_CLOSED', 'Upgrade owner closed.');

    // Attach before activation so ciphertext arriving immediately after the
    // Host's switch is not discarded as an unknown leg.
    channel.attachIncomingLeg(leg);
    _attemptAttached = true;
    if (_closed || channel.isClosed) throw const RemoteTransportException('CLIENT_CLOSED', 'Upgrade owner closed.');
    final activation = await rpc.call('remote.transport.upgrade.activate', {
      'attemptId': attemptId,
    }, timeout: const Duration(seconds: 8));
    if (activation is! Map || activation['activated'] != true) {
      channel.detachIncomingLeg(leg);
      await leg.close();
      return false;
    }
    if (_closed || channel.isClosed) throw const RemoteTransportException('CLIENT_CLOSED', 'Upgrade owner closed.');
    leg.updateMode(_modeFromWire(activation['mode']));
    final endCounter = await channel.switchOutboundLeg(leg);
    _attemptCommitted = true;
    _currentMode = leg.mode;
    _activeLeg = leg;
    unawaited(
      rpc
          .call('remote.transport.upgrade.drain', {
            'attemptId': attemptId,
            'previousLegEndCounter': endCounter,
          }, timeout: const Duration(seconds: 5))
          .catchError((Object _) => null),
    );
    return true;
  }

  static RemoteTransportMode _modeFromWire(Object? value) => switch (value) {
    'LAN' || 'lan' => RemoteTransportMode.lan,
    'TURN' || 'turn' => RemoteTransportMode.turn,
    _ => RemoteTransportMode.p2p,
  };

  Future<void> close() async {
    _closed = true;
    await _events?.cancel();
    _events = null;
    final leg = _activeLeg;
    _activeLeg = null;
    await leg?.close();
    final attempt = _attemptLeg;
    _attemptLeg = null;
    if (!identical(attempt, leg)) await attempt?.close();
  }
}
