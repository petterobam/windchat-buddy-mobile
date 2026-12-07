import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'meeting_api.dart';

typedef MeetingSignalSender = Future<void> Function(int peerParticipantId, String kind, Map<String, Object?> payload);

/// Full-mesh audio for the mobile meeting companion.
///
/// The desktop meeting UI uses the same lower-id-is-offerer rule. Keeping the
/// rule here avoids glare when two phones join a meeting at the same time.
class MeetingAudioEngine {
  MeetingAudioEngine({required this.selfParticipantId, required this.iceServers, required this.onSignal});

  final int selfParticipantId;
  final List<MeetingIceServer> iceServers;
  final MeetingSignalSender onSignal;

  final Map<int, _MobilePeer> _peers = {};
  final Map<int, Future<_MobilePeer>> _creating = {};
  final Map<int, MediaStream> remoteStreams = {};
  MediaStream? _localStream;
  bool _muted = true;
  bool _stopped = false;

  MediaStream? get localStream => _localStream;
  bool get muted => _muted;
  bool get started => _localStream != null && !_stopped;

  Future<MediaStream> start() async {
    if (_localStream case final stream?) return stream;
    if (_stopped) throw StateError('会议音频已停止');
    await _initializeWebRtc();
    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true, 'channelCount': 1},
      'video': false,
    });
    _localStream = stream;
    setMuted(true);
    return stream;
  }

  void setMuted(bool muted) {
    _muted = muted;
    for (final track in _localStream?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      track.enabled = !muted;
    }
  }

  void syncPeers(Iterable<int> participantIds) {
    if (_stopped) return;
    final wanted = participantIds.where((id) => id != selfParticipantId).toSet();
    for (final id in _peers.keys.toList()) {
      if (!wanted.contains(id)) _closePeer(id);
    }
    for (final id in wanted) {
      if (_peers.containsKey(id) || _creating.containsKey(id)) continue;
      // The lower participant id is the single offerer for each pair.
      if (selfParticipantId >= id) continue;
      unawaited(_makeOffer(id));
    }
  }

  Future<void> handleSignal(MeetingSignal signal) async {
    if (_stopped) return;
    if (signal.kind != 'offer' && signal.kind != 'answer' && signal.kind != 'candidate') return;
    final peer = await _ensurePeer(signal.fromParticipantId);
    try {
      switch (signal.kind) {
        case 'offer':
          await peer.connection.setRemoteDescription(_description(signal.payload));
          await _flushCandidates(peer);
          final answer = await peer.connection.createAnswer();
          await peer.connection.setLocalDescription(answer);
          final local = await peer.connection.getLocalDescription();
          if (local != null) {
            await onSignal(signal.fromParticipantId, 'answer', {'type': 'answer', 'sdp': local.sdp ?? ''});
          }
        case 'answer':
          await peer.connection.setRemoteDescription(_description(signal.payload));
          await _flushCandidates(peer);
        case 'candidate':
          final candidate = _candidate(signal.payload);
          if (await peer.connection.getRemoteDescription() == null) {
            peer.pendingCandidates.add(candidate);
          } else {
            await peer.connection.addCandidate(candidate);
          }
      }
    } catch (_) {
      _closePeer(signal.fromParticipantId);
    }
  }

  Future<void> stop() async {
    _stopped = true;
    for (final id in _peers.keys.toList()) {
      _closePeer(id);
    }
    remoteStreams.clear();
    final stream = _localStream;
    _localStream = null;
    for (final track in stream?.getTracks() ?? const <MediaStreamTrack>[]) {
      await track.stop();
    }
  }

  Future<void> _makeOffer(int participantId) async {
    try {
      final peer = await _ensurePeer(participantId);
      final offer = await peer.connection.createOffer();
      await peer.connection.setLocalDescription(offer);
      final local = await peer.connection.getLocalDescription();
      if (local != null) {
        await onSignal(participantId, 'offer', {'type': 'offer', 'sdp': local.sdp ?? ''});
      }
    } catch (_) {
      _closePeer(participantId);
    }
  }

  Future<_MobilePeer> _ensurePeer(int participantId) {
    if (_peers[participantId] case final peer?) return Future.value(peer);
    if (_creating[participantId] case final pending?) return pending;
    final pending = _createPeer(participantId);
    _creating[participantId] = pending;
    return pending.whenComplete(() {
      if (identical(_creating[participantId], pending)) _creating.remove(participantId);
    });
  }

  Future<_MobilePeer> _createPeer(int participantId) async {
    final connection = await createPeerConnection({
      'iceServers': [for (final server in iceServers) server.toJson()],
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
    });
    final peer = _MobilePeer(connection);
    _peers[participantId] = peer;
    connection.onIceCandidate = (candidate) {
      final value = candidate.toMap();
      if (value['candidate'] != null) {
        unawaited(onSignal(participantId, 'candidate', value.cast<String, Object?>()));
      }
    };
    connection.onTrack = (event) {
      final stream = event.streams.isNotEmpty ? event.streams.first : null;
      if (stream != null) {
        remoteStreams[participantId] = stream;
      }
    };
    connection.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        _closePeer(participantId);
      }
    };
    final local = _localStream;
    if (local != null) {
      for (final track in local.getTracks()) {
        await connection.addTrack(track, local);
      }
    }
    return peer;
  }

  void _closePeer(int participantId) {
    final peer = _peers.remove(participantId);
    remoteStreams.remove(participantId);
    if (peer == null) return;
    peer.connection.onIceCandidate = null;
    peer.connection.onTrack = null;
    peer.connection.onConnectionState = null;
    unawaited(peer.connection.close().then((_) => peer.connection.dispose()).catchError((_) {}));
  }

  Future<void> _flushCandidates(_MobilePeer peer) async {
    final pending = peer.pendingCandidates.toList();
    peer.pendingCandidates.clear();
    for (final candidate in pending) {
      await peer.connection.addCandidate(candidate);
    }
  }

  static Future<void>? _initialization;

  static Future<void> _initializeWebRtc() => _initialization ??= WebRTC.initialize();
}

class _MobilePeer {
  _MobilePeer(this.connection);

  final RTCPeerConnection connection;
  final List<RTCIceCandidate> pendingCandidates = [];
}

RTCSessionDescription _description(Map<String, Object?> payload) {
  final type = payload['type']?.toString();
  if (type != 'offer' && type != 'answer') throw const FormatException('无效的 WebRTC 会话描述');
  return RTCSessionDescription(payload['sdp']?.toString() ?? '', type);
}

RTCIceCandidate _candidate(Map<String, Object?> payload) => RTCIceCandidate(
  payload['candidate']?.toString() ?? '',
  payload['sdpMid']?.toString(),
  (payload['sdpMLineIndex'] as num?)?.toInt(),
);
