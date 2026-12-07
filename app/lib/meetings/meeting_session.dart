import 'dart:async';

import 'package:flutter/foundation.dart';

import 'meeting_api.dart';
import 'meeting_audio.dart';

enum MeetingRoomPhase { idle, joining, active, ended, failed }

/// Owns one joined mobile meeting: audio mesh, signal polling, transcript,
/// action items and digest. The page is a view over this object.
class MeetingSession extends ChangeNotifier {
  MeetingSession({required this.api, this.pollIntervalHint = const Duration(milliseconds: 1500)});

  final MeetingApi api;
  final Duration pollIntervalHint;

  MeetingRoomPhase _phase = MeetingRoomPhase.idle;
  MeetingJoinResult? _joined;
  MeetingAudioEngine? _audio;
  Timer? _syncTimer;
  Timer? _transcriptTimer;
  Timer? _todoTimer;
  Timer? _digestTimer;
  int _signalCursor = 0;
  int _pollCount = 0;
  bool _busy = false;
  bool _disposed = false;
  bool _muted = true;
  String? _error;
  List<MeetingTranscriptSegment> _transcript = const [];
  List<MeetingTodo> _todos = const [];
  String? _summary;

  MeetingRoomPhase get phase => _phase;
  MeetingJoinResult? get joined => _joined;
  MeetingInfo? get meeting => _joined?.meeting;
  bool get active => _phase == MeetingRoomPhase.active;
  bool get muted => _muted;
  String? get error => _error;
  List<MeetingTranscriptSegment> get transcript => _transcript;
  List<MeetingTodo> get todos => _todos;
  String? get summary => _summary;
  List<MeetingTranscriptSegment> get recentCaptions =>
      _transcript.length <= 3 ? _transcript : _transcript.sublist(_transcript.length - 3);
  int get openTodoCount => _todos.where((todo) => !todo.done).length;

  Future<void> joinMeeting(String meetingId, {required String deviceId, required String installationId}) async {
    await _join(() => api.joinMeeting(meetingId, deviceId: deviceId, installationId: installationId));
  }

  Future<void> joinByCode(String code, {required String deviceId, required String installationId}) async {
    await _join(() => api.joinMeetingByCode(code, deviceId: deviceId, installationId: installationId));
  }

  Future<void> _join(Future<MeetingJoinResult> Function() join) async {
    if (_phase == MeetingRoomPhase.joining) return;
    await _stopRoom(notify: false, tellServer: true);
    _phase = MeetingRoomPhase.joining;
    _error = null;
    _transcript = const [];
    _todos = const [];
    _summary = null;
    _signalCursor = 0;
    _pollCount = 0;
    _notify();
    try {
      final joined = await join();
      if (_disposed) return;
      _joined = joined;
      _muted = true;
      final audio = MeetingAudioEngine(
        selfParticipantId: joined.participantId,
        iceServers: joined.iceServers,
        onSignal: (peer, kind, payload) => _sendSignal(peer, kind, payload),
      );
      _audio = audio;
      await audio.start();
      if (_disposed) {
        await audio.stop();
        return;
      }
      audio.syncPeers(_connectedPeerIds(joined.meeting));
      _phase = MeetingRoomPhase.active;
      _notify();
      unawaited(_refreshTranscript(full: true));
      unawaited(_refreshTodos());
      unawaited(_refreshDigest());
      _scheduleSync();
      _transcriptTimer = Timer.periodic(const Duration(seconds: 3), (_) => unawaited(_pollTranscript()));
      _todoTimer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_refreshTodos()));
      _digestTimer = Timer.periodic(const Duration(seconds: 12), (_) => unawaited(_refreshDigest()));
    } catch (error) {
      _phase = MeetingRoomPhase.failed;
      _error = _friendly(error);
      _notify();
    }
  }

  Future<void> toggleMute() async {
    _muted = !_muted;
    _audio?.setMuted(_muted);
    _notify();
    await _syncOnce();
  }

  Future<void> refresh() async {
    await Future.wait([_refreshTranscript(full: true), _refreshTodos(), _refreshDigest()]);
  }

  Future<void> toggleTodo(MeetingTodo todo) async {
    final joined = _joined;
    if (joined == null) return;
    final done = !todo.done;
    try {
      final updated = await api.updateTodo(joined.meeting.id, todo.id, done: done);
      _todos = [for (final item in _todos) item.id == updated.id ? updated : item];
      _notify();
    } catch (error) {
      _error = _friendly(error);
      _notify();
    }
  }

  Future<void> leave() async {
    await _stopRoom(notify: true, tellServer: true);
    _phase = MeetingRoomPhase.ended;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_stopRoom(notify: false, tellServer: true));
    super.dispose();
  }

  void _scheduleSync() {
    _syncTimer?.cancel();
    if (_phase != MeetingRoomPhase.active) return;
    final delay = _joined?.pollInterval ?? pollIntervalHint;
    _syncTimer = Timer(delay, () async {
      await _syncOnce();
      _scheduleSync();
    });
  }

  Future<void> _syncOnce() async {
    if (_busy || !active) return;
    final joined = _joined;
    if (joined == null) return;
    _busy = true;
    try {
      final result = await api.syncMeeting(
        joined.meeting.id,
        clientId: joined.clientId,
        sessionGeneration: joined.sessionGeneration,
        afterSignalId: _signalCursor,
        muted: _muted,
      );
      _signalCursor = result.nextSignalId;
      _joined = MeetingJoinResult(
        meeting: result.meeting,
        participantId: joined.participantId,
        clientId: joined.clientId,
        sessionGeneration: joined.sessionGeneration,
        iceServers: joined.iceServers,
        pollInterval: joined.pollInterval,
      );
      _audio?.syncPeers(_connectedPeerIds(result.meeting));
      for (final signal in result.signals) {
        await _audio?.handleSignal(signal);
      }
      if (result.meeting.isEnded) {
        await _stopRoom(notify: false, tellServer: false);
        _phase = MeetingRoomPhase.ended;
      }
      _error = null;
      _notify();
    } catch (error) {
      if (error is MeetingApiException && error.code == 'MEETING_NOT_JOINED') {
        await _stopRoom(notify: false, tellServer: false);
        _phase = MeetingRoomPhase.ended;
      }
      _error = _friendly(error);
      _notify();
    } finally {
      _busy = false;
    }
  }

  Future<void> _sendSignal(int peer, String kind, Map<String, Object?> payload) async {
    final joined = _joined;
    if (joined == null || !active) return;
    try {
      await api.sendSignal(
        joined.meeting.id,
        clientId: joined.clientId,
        sessionGeneration: joined.sessionGeneration,
        toParticipantId: peer,
        kind: kind,
        payload: payload,
      );
    } catch (error) {
      _error = _friendly(error);
      _notify();
    }
  }

  Future<void> _pollTranscript() async {
    _pollCount += 1;
    await _refreshTranscript(full: _pollCount % 10 == 0);
  }

  Future<void> _refreshTranscript({required bool full}) async {
    final meeting = _joined?.meeting;
    if (meeting == null) return;
    try {
      final next = <int, MeetingTranscriptSegment>{
        if (!full)
          for (final item in _transcript) item.id: item,
      };
      var afterId = full ? 0 : (_transcript.isEmpty ? 0 : _transcript.last.id);
      while (true) {
        final page = await api.listTranscript(meeting.id, afterId: afterId, limit: 2000);
        for (final item in page) {
          next[item.id] = item;
        }
        if (page.length < 2000) break;
        afterId = page.last.id;
      }
      final rows = next.values.toList()
        ..sort((a, b) => a.startMs.compareTo(b.startMs) == 0 ? a.id.compareTo(b.id) : a.startMs.compareTo(b.startMs));
      _transcript = List.unmodifiable(rows);
      _error = null;
      _notify();
    } catch (error) {
      _error = _friendly(error);
      _notify();
    }
  }

  Future<void> _refreshTodos() async {
    final meeting = _joined?.meeting;
    if (meeting == null) return;
    try {
      _todos = List.unmodifiable(await api.listTodos(meeting.id));
      _notify();
    } catch (error) {
      _error = _friendly(error);
      _notify();
    }
  }

  Future<void> _refreshDigest() async {
    final meeting = _joined?.meeting;
    if (meeting == null) return;
    try {
      _summary = (await api.getDigest(meeting.id)).summaryMarkdown;
      _notify();
    } catch (error) {
      _error = _friendly(error);
      _notify();
    }
  }

  Future<void> _stopRoom({required bool notify, required bool tellServer}) async {
    _syncTimer?.cancel();
    _transcriptTimer?.cancel();
    _todoTimer?.cancel();
    _digestTimer?.cancel();
    _syncTimer = null;
    _transcriptTimer = null;
    _todoTimer = null;
    _digestTimer = null;
    final joined = _joined;
    final audio = _audio;
    _audio = null;
    if (tellServer && joined != null && joined.clientId > 0) {
      try {
        await api.leaveMeeting(
          joined.meeting.id,
          clientId: joined.clientId,
          sessionGeneration: joined.sessionGeneration,
        );
      } catch (_) {
        // Leaving is best effort; local media must stop even when offline.
      }
    }
    await audio?.stop();
    _joined = null;
    if (notify) _notify();
  }

  Set<int> _connectedPeerIds(MeetingInfo meeting) => {
    for (final participant in meeting.participants)
      if (participant.connected && participant.id != meeting.selfParticipantId) participant.id,
  };

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  String _friendly(Object error) => error is MeetingApiException ? error.message : '会议连接中断，请重试';
}
