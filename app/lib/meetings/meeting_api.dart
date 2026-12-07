import 'dart:convert';

import 'package:http/http.dart' as http;

typedef MeetingAccessToken = Future<String?> Function({bool forceRefresh});

/// Native meeting companion API.
///
/// The web workspace and the native companion use the same WindChat account
/// and the same messenger control plane. Keeping this client here means the
/// mobile room does not depend on a WebView cookie or a second login.
abstract final class MeetingApiConfig {
  static const baseUrl = String.fromEnvironment(
    'MEETING_API_BASE',
    defaultValue: 'https://chat.huacemedia.com/api/messenger',
  );
}

class MeetingApiException implements Exception {
  const MeetingApiException(this.message, {this.statusCode, this.code});

  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() => message;
}

class MeetingParticipant {
  const MeetingParticipant({
    required this.id,
    required this.userId,
    required this.name,
    required this.status,
    required this.connected,
    required this.audioMuted,
  });

  factory MeetingParticipant.fromJson(Map<String, Object?> json) {
    final user = _map(json['user']);
    return MeetingParticipant(
      id: _int(json['id']) ?? 0,
      userId: _int(user['id']),
      name: _string(user['display_name']) ?? _string(user['nickname']) ?? _string(user['username']) ?? '参会人',
      status: _string(json['status']) ?? 'invited',
      connected: json['connected'] == true,
      audioMuted: json['audio_muted'] == true,
    );
  }

  final int id;
  final int? userId;
  final String name;
  final String status;
  final bool connected;
  final bool audioMuted;
}

class MeetingInfo {
  const MeetingInfo({
    required this.id,
    required this.code,
    required this.title,
    required this.status,
    required this.audioOnly,
    required this.captionsEnabled,
    required this.createdAt,
    required this.durationMinutes,
    required this.selfParticipantId,
    required this.participants,
    this.agenda,
    this.endedAt,
  });

  factory MeetingInfo.fromJson(Map<String, Object?> json) => MeetingInfo(
    id: _string(json['id']) ?? '',
    code: _string(json['code']) ?? '',
    title: _string(json['title']) ?? '会议',
    status: _string(json['status']) ?? 'scheduled',
    audioOnly: json['audio_only'] != false,
    captionsEnabled: json['captions_enabled'] == true,
    agenda: _string(json['agenda']),
    createdAt: DateTime.tryParse(_string(json['created_at']) ?? ''),
    durationMinutes: _int(json['duration_minutes']) ?? 0,
    selfParticipantId: _int(json['self_participant_id']),
    participants: [for (final item in _list(json['participants'])) MeetingParticipant.fromJson(_map(item))],
    endedAt: DateTime.tryParse(_string(json['ended_at']) ?? ''),
  );

  final String id;
  final String code;
  final String title;
  final String status;
  final bool audioOnly;
  final bool captionsEnabled;
  final String? agenda;
  final DateTime? createdAt;
  final int durationMinutes;
  final int? selfParticipantId;
  final List<MeetingParticipant> participants;
  final DateTime? endedAt;

  bool get isLive => status == 'live';
  bool get isEnded => status == 'ended';
  int get connectedCount => participants.where((participant) => participant.connected).length;
}

class MeetingIceServer {
  const MeetingIceServer({required this.urls, this.username, this.credential});

  factory MeetingIceServer.fromJson(Map<String, Object?> json) => MeetingIceServer(
    urls: _stringList(json['urls']),
    username: _string(json['username']),
    credential: _string(json['credential']),
  );

  final List<String> urls;
  final String? username;
  final String? credential;

  Map<String, Object?> toJson() => {
    'urls': urls.length == 1 ? urls.first : urls,
    if (username != null) 'username': username,
    if (credential != null) 'credential': credential,
  };
}

class MeetingJoinResult {
  const MeetingJoinResult({
    required this.meeting,
    required this.participantId,
    required this.clientId,
    required this.sessionGeneration,
    required this.iceServers,
    required this.pollInterval,
  });

  factory MeetingJoinResult.fromJson(Map<String, Object?> json) => MeetingJoinResult(
    meeting: MeetingInfo.fromJson(_map(json['meeting'])),
    participantId: _int(json['participant_id']) ?? 0,
    clientId: _int(json['client_id']) ?? 0,
    sessionGeneration: _string(json['client_session_generation']) ?? '',
    iceServers: [for (final item in _list(json['ice_servers'])) MeetingIceServer.fromJson(_map(item))],
    pollInterval: Duration(milliseconds: (_int(json['poll_interval_ms']) ?? 1500).clamp(800, 5000)),
  );

  final MeetingInfo meeting;
  final int participantId;
  final int clientId;
  final String sessionGeneration;
  final List<MeetingIceServer> iceServers;
  final Duration pollInterval;
}

class MeetingSignal {
  const MeetingSignal({required this.id, required this.fromParticipantId, required this.kind, required this.payload});

  factory MeetingSignal.fromJson(Map<String, Object?> json) => MeetingSignal(
    id: _int(json['id']) ?? 0,
    fromParticipantId: _int(json['from_participant_id']) ?? 0,
    kind: _string(json['kind']) ?? '',
    payload: _map(json['payload']),
  );

  final int id;
  final int fromParticipantId;
  final String kind;
  final Map<String, Object?> payload;
}

class MeetingSyncResult {
  const MeetingSyncResult({required this.meeting, required this.signals, required this.nextSignalId});

  factory MeetingSyncResult.fromJson(Map<String, Object?> json) => MeetingSyncResult(
    meeting: MeetingInfo.fromJson(_map(json['meeting'])),
    signals: [for (final item in _list(json['signals'])) MeetingSignal.fromJson(_map(item))],
    nextSignalId: _int(json['next_signal_id']) ?? 0,
  );

  final MeetingInfo meeting;
  final List<MeetingSignal> signals;
  final int nextSignalId;
}

class MeetingTranscriptSegment {
  const MeetingTranscriptSegment({
    required this.id,
    required this.speakerName,
    required this.text,
    required this.startMs,
    required this.endMs,
    required this.starred,
    this.translatedText,
  });

  factory MeetingTranscriptSegment.fromJson(Map<String, Object?> json) => MeetingTranscriptSegment(
    id: _int(json['id']) ?? 0,
    speakerName: _string(json['speaker_name']) ?? '发言人',
    text: _string(json['text']) ?? '',
    translatedText: _string(json['translated_text']),
    startMs: _int(json['start_ms']) ?? 0,
    endMs: _int(json['end_ms']) ?? 0,
    starred: json['starred'] == true,
  );

  final int id;
  final String speakerName;
  final String text;
  final String? translatedText;
  final int startMs;
  final int endMs;
  final bool starred;

  String get displayText => translatedText?.trim().isNotEmpty == true ? translatedText! : text;
}

class MeetingTodo {
  const MeetingTodo({
    required this.id,
    required this.meetingId,
    required this.task,
    required this.ownerLabel,
    required this.dueText,
    required this.status,
  });

  factory MeetingTodo.fromJson(Map<String, Object?> json) => MeetingTodo(
    id: _int(json['id']) ?? 0,
    meetingId: _string(json['meeting_id']) ?? '',
    task: _string(json['task']) ?? '',
    ownerLabel: _string(json['owner_label']) ?? '',
    dueText: _string(json['due_text']) ?? '',
    status: _string(json['status']) ?? 'open',
  );

  final int id;
  final String meetingId;
  final String task;
  final String ownerLabel;
  final String dueText;
  final String status;

  bool get done => status == 'done';
}

class MeetingDigest {
  const MeetingDigest({required this.summaryMarkdown, required this.transcriptText});

  factory MeetingDigest.fromJson(Map<String, Object?> json) => MeetingDigest(
    summaryMarkdown: _string(json['summary_markdown']),
    transcriptText: _string(json['transcript_text']) ?? '',
  );

  final String? summaryMarkdown;
  final String transcriptText;
}

class MeetingApi {
  MeetingApi({required this.accessToken, http.Client? client, Uri? baseUri})
    : _client = client ?? http.Client(),
      _baseUri = baseUri ?? Uri.parse(MeetingApiConfig.baseUrl);

  final MeetingAccessToken accessToken;
  final http.Client _client;
  final Uri _baseUri;

  Uri _url(String path, [Map<String, String>? query]) {
    final base = _baseUri.toString().replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$base$path').replace(queryParameters: query);
  }

  Future<Map<String, Object?>> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    bool retried = false,
    String? tokenOverride,
  }) async {
    final token = tokenOverride ?? await accessToken(forceRefresh: false);
    if (token == null || token.isEmpty) {
      throw const MeetingApiException('登录状态已失效，请重新登录', statusCode: 401);
    }
    final request = http.Request(method, _url(path, query))
      ..headers['Accept'] = 'application/json'
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Cache-Control'] = 'no-store';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _client.send(request).then(http.Response.fromStream);
    Map<String, Object?> parsed = const {};
    try {
      final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      if (decoded is Map) parsed = decoded.cast<String, Object?>();
    } on FormatException {
      // The status and the raw body below carry the actionable error.
    }
    if (response.statusCode == 401 && !retried) {
      final renewed = await accessToken(forceRefresh: true);
      if (renewed != null && renewed.isNotEmpty) {
        return _request(method, path, query: query, body: body, retried: true, tokenOverride: renewed);
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = parsed['detail'];
      final detailMap = detail is Map ? detail.cast<String, Object?>() : const <String, Object?>{};
      final code = _string(detailMap['code']) ?? _string(parsed['code']);
      final message =
          _string(detailMap['message']) ??
          _string(parsed['message']) ??
          _string(detail) ??
          '会议请求失败 (${response.statusCode})';
      throw MeetingApiException(_meetingError(message, code), statusCode: response.statusCode, code: code);
    }
    return parsed;
  }

  Future<List<MeetingInfo>> listMeetings() async {
    final meetings = <MeetingInfo>[];
    var offset = 0;
    for (var page = 0; page < 100; page += 1) {
      final json = await _request('GET', '/meetings', query: {'limit': '100', 'offset': '$offset'});
      meetings.addAll([for (final item in _list(json['meetings'])) MeetingInfo.fromJson(_map(item))]);
      if (json['has_more'] != true) break;
      final next = _int(json['next_offset']);
      if (next == null || next <= offset) break;
      offset = next;
    }
    return meetings;
  }

  Future<MeetingJoinResult> joinMeeting(
    String meetingId, {
    required String deviceId,
    required String installationId,
  }) async {
    final json = await _request(
      'POST',
      '/meetings/${Uri.encodeComponent(meetingId)}/join',
      body: _identity(deviceId: deviceId, installationId: installationId),
    );
    return MeetingJoinResult.fromJson(json);
  }

  Future<MeetingJoinResult> joinMeetingByCode(
    String code, {
    required String deviceId,
    required String installationId,
  }) async {
    final json = await _request(
      'POST',
      '/meetings/join',
      body: {
        ..._identity(deviceId: deviceId, installationId: installationId),
        'code': code.trim(),
      },
    );
    return MeetingJoinResult.fromJson(json);
  }

  Future<MeetingSyncResult> syncMeeting(
    String meetingId, {
    required int clientId,
    required String sessionGeneration,
    required int afterSignalId,
    required bool muted,
  }) async {
    final json = await _request(
      'POST',
      '/meetings/${Uri.encodeComponent(meetingId)}/sync',
      body: {
        'client_id': clientId,
        'session_generation': sessionGeneration,
        'after_signal_id': afterSignalId,
        'muted': muted,
      },
    );
    return MeetingSyncResult.fromJson(json);
  }

  Future<void> sendSignal(
    String meetingId, {
    required int clientId,
    required String sessionGeneration,
    required int toParticipantId,
    required String kind,
    required Map<String, Object?> payload,
  }) async {
    await _request(
      'POST',
      '/meetings/${Uri.encodeComponent(meetingId)}/signals',
      body: {
        'client_id': clientId,
        'session_generation': sessionGeneration,
        'to_participant_id': toParticipantId,
        'kind': kind,
        'payload': payload,
      },
    );
  }

  Future<void> leaveMeeting(String meetingId, {required int clientId, required String sessionGeneration}) async {
    await _request(
      'POST',
      '/meetings/${Uri.encodeComponent(meetingId)}/leave',
      body: {'client_id': clientId, 'session_generation': sessionGeneration},
    );
  }

  Future<List<MeetingTranscriptSegment>> listTranscript(String meetingId, {int afterId = 0, int limit = 2000}) async {
    final json = await _request(
      'GET',
      '/meetings/${Uri.encodeComponent(meetingId)}/transcript',
      query: {'after_id': '$afterId', 'limit': '$limit'},
    );
    return [for (final item in _list(json['segments'])) MeetingTranscriptSegment.fromJson(_map(item))];
  }

  Future<MeetingDigest> getDigest(String meetingId) async {
    final json = await _request('GET', '/meetings/${Uri.encodeComponent(meetingId)}/digest');
    return MeetingDigest.fromJson(_map(json['digest']));
  }

  Future<List<MeetingTodo>> listTodos(String meetingId) async {
    final json = await _request('GET', '/meetings/${Uri.encodeComponent(meetingId)}/todos');
    return [for (final item in _list(json['todos'])) MeetingTodo.fromJson(_map(item))];
  }

  Future<MeetingTodo> updateTodo(String meetingId, int todoId, {required bool done}) async {
    final json = await _request(
      'PATCH',
      '/meetings/${Uri.encodeComponent(meetingId)}/todos/$todoId',
      body: {'status': done ? 'done' : 'open'},
    );
    return MeetingTodo.fromJson(_map(json['todo']));
  }

  Map<String, Object?> _identity({required String deviceId, required String installationId}) => {
    'auth_app_id': 18,
    'product_app_id': 'com.huace.windchatbuddy.mobile',
    'channel': 'official',
    'device_id': deviceId,
    'installation_id': installationId,
    'surface': 'mobile',
  };
}

String _meetingError(String message, String? code) => switch (code) {
  'MEETING_ENDED' => '会议已结束',
  'MEETING_FULL' => '会议人数已满',
  'MEETING_INVITE_REQUIRED' => '你还没有被邀请加入这场会议',
  'MEETING_NOT_JOINED' => '你已离开会议，请重新加入',
  'MEETING_CLIENT_SESSION_REPLACED' => '当前设备会话已被替换，请重新加入',
  'MEETING_PEER_NOT_FOUND' => '对方已离开会议',
  _ => message,
};

Map<String, Object?> _map(Object? value) => value is Map ? value.cast<String, Object?>() : const <String, Object?>{};

List<Object?> _list(Object? value) => value is List ? value : const <Object?>[];

String? _string(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

List<String> _stringList(Object? value) {
  if (value is String && value.isNotEmpty) return [value];
  if (value is List) {
    return [for (final item in value) ?_string(item)];
  }
  return const [];
}
