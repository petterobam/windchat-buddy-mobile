import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:dsh_client/dsh_client.dart';

import 'secret_store.dart';

/// One bounded, encrypted snapshot of a remote session's durable transcript.
///
/// Only durable [SessionLogEvent]s are stored. Streaming drafts, pending
/// prompts, approval state and tool results that are still changing remain
/// live-only; the Host's next follow snapshot is authoritative.
class RemoteChatSnapshot {
  const RemoteChatSnapshot({
    required this.hostId,
    required this.sessionId,
    required this.cursor,
    required this.hasMore,
    required this.events,
    required this.projections,
    required this.savedAt,
    this.header,
    this.hostFingerprint,
  });

  factory RemoteChatSnapshot.fromJson(Map<String, Object?> json) {
    final rawEvents = json['events'];
    return RemoteChatSnapshot(
      hostId: json['hostId'] as String? ?? '',
      sessionId: json['sessionId'] as String? ?? '',
      cursor: (json['cursor'] as num?)?.toInt() ?? -1,
      hasMore: json['hasMore'] == true,
      events: rawEvents is List
          ? [
              for (final event in rawEvents)
                if (event is Map) event.cast<String, Object?>(),
            ]
          : const [],
      projections: (json['projections'] as Map?)?.cast<String, Object?>() ?? const {},
      savedAt: DateTime.tryParse(json['savedAt'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      header: (json['header'] as Map?)?.cast<String, Object?>(),
      hostFingerprint: json['hostFingerprint'] as String?,
    );
  }

  /// Maximum encrypted payload before trimming. A session may contain large
  /// tool outputs; the newest events are enough for an immediately useful
  /// cold-start view and older pages remain available from the Host.
  static const maxBytes = 4 * 1024 * 1024;
  static const maxEvents = 240;

  final String hostId;
  final String sessionId;
  final int cursor;
  final bool hasMore;
  final List<Map<String, Object?>> events;
  final Map<String, Object?> projections;
  final DateTime savedAt;
  final Map<String, Object?>? header;
  final String? hostFingerprint;

  List<SessionLogEvent> decodeEvents() => [for (final event in events) SessionLogEvent.fromJson(event)];

  Map<String, Object?> toJson() => {
    'version': 1,
    'hostId': hostId,
    'sessionId': sessionId,
    'cursor': cursor,
    'hasMore': hasMore,
    'events': events,
    'projections': projections,
    'savedAt': savedAt.toUtc().toIso8601String(),
    if (header != null) 'header': header,
    if (hostFingerprint != null) 'hostFingerprint': hostFingerprint,
  };

  /// Serializes durable events and keeps the newest window under the size
  /// budget. The returned object still points at the same cursor, and
  /// [hasMore] is widened when older events were dropped.
  static RemoteChatSnapshot create({
    required String hostId,
    required String sessionId,
    required int cursor,
    required bool hasMore,
    required Iterable<SessionLogEvent> events,
    required SessionProjections projections,
    required SessionHeader? header,
    String? hostFingerprint,
    DateTime? savedAt,
  }) {
    final encoded = [
      for (final event in events)
        {'seq': event.seq, 'time': event.time.millisecondsSinceEpoch, 'type': event.type, 'data': event.data},
    ];
    var trimmed = hasMore;
    while (encoded.length > 1 && (encoded.length > maxEvents || utf8.encode(jsonEncode(encoded)).length > maxBytes)) {
      encoded.removeAt(0);
      trimmed = true;
    }
    return RemoteChatSnapshot(
      hostId: hostId,
      sessionId: sessionId,
      cursor: cursor,
      hasMore: trimmed,
      events: encoded,
      projections: {'asOfSeq': projections.asOfSeq, 'values': projections.values},
      savedAt: savedAt ?? DateTime.now(),
      header: header == null
          ? null
          : {
              'id': header.id,
              'version': header.version,
              'createdAt': header.createdAt.millisecondsSinceEpoch,
              'isSeeded': header.isSeeded,
              if (header.cwd != null) 'cwd': header.cwd,
              if (header.parentSession != null) 'parentSession': header.parentSession,
              if (header.origin != null) 'origin': header.origin,
              if (header.agentPreset != null) 'agentPreset': header.agentPreset,
            },
      hostFingerprint: hostFingerprint,
    );
  }

  SessionHeader? decodeHeader() => header == null ? null : SessionHeader.fromJson(header);

  SessionProjections decodeProjections() => SessionProjections.fromJson(projections);
}

/// Application-private, encrypted per-session cache used before the first
/// follow snapshot arrives after a cold start or a network switch.
class RemoteChatCache {
  RemoteChatCache._(this.directory, this._key);

  RemoteChatCache.disabled() : directory = null, _key = null;

  final Directory? directory;
  final SecretKey? _key;
  final _aes = DartAesGcm.with256bits();
  static const _keyName = 'remote_chat_cache.v1.key';
  static const _maxFiles = 256;

  static Future<RemoteChatCache> open(Directory directory, SecretStore secrets) async {
    await directory.create(recursive: true);
    var encoded = await secrets.read(_keyName);
    if (encoded == null) {
      final existing = directory.listSync().whereType<File>().any((file) => file.path.endsWith('.enc'));
      // Never replace a lost key: doing so would turn an existing cache into
      // permanent ciphertext that no later run can read.
      if (existing) throw StateError('REMOTE_CHAT_CACHE_KEY_MISSING');
      final key = await DartAesGcm.with256bits().newSecretKey();
      encoded = base64Encode(await key.extractBytes());
      await secrets.write(_keyName, encoded);
    }
    return RemoteChatCache._(directory, SecretKey(base64Decode(encoded)));
  }

  String _name(String hostId, String sessionId) => '${sha256.convert(utf8.encode('$hostId\u0000$sessionId'))}.enc';

  Future<RemoteChatSnapshot?> read(String hostId, String sessionId, {String? hostFingerprint}) async {
    final directory = this.directory;
    if (directory == null) return null;
    final file = File('${directory.path}/${_name(hostId, sessionId)}');
    if (!await file.exists()) return null;
    try {
      final box = SecretBox.fromConcatenation(await file.readAsBytes(), nonceLength: 12, macLength: 16);
      final bytes = await _aes.decrypt(box, secretKey: _key!);
      final map = jsonDecode(utf8.decode(bytes));
      if (map is! Map) return null;
      final snapshot = RemoteChatSnapshot.fromJson(map.cast<String, Object?>());
      if (snapshot.hostId != hostId ||
          snapshot.sessionId != sessionId ||
          (hostFingerprint != null && snapshot.hostFingerprint != hostFingerprint)) {
        return null;
      }
      return snapshot;
    } on Object {
      // A corrupt or stale cache must not prevent the live Host connection.
      return null;
    }
  }

  Future<void> write(RemoteChatSnapshot snapshot) async {
    final directory = this.directory;
    if (directory == null) return;
    final box = await _aes.encrypt(utf8.encode(jsonEncode(snapshot.toJson())), secretKey: _key!);
    final target = File('${directory.path}/${_name(snapshot.hostId, snapshot.sessionId)}');
    final temporary = File('${target.path}.tmp');
    await temporary.writeAsBytes(box.concatenation(), flush: true);
    await temporary.rename(target.path);
    await _prune();
  }

  Future<void> clearHost(String hostId) async {
    final directory = this.directory;
    if (directory == null) return;
    for (final file in directory.listSync().whereType<File>()) {
      if (!file.path.endsWith('.enc')) continue;
      try {
        // A host clear cannot use the hash of an unknown session. Remove only
        // files whose decrypted metadata names this host.
        final bytes = await file.readAsBytes();
        final box = SecretBox.fromConcatenation(bytes, nonceLength: 12, macLength: 16);
        final map = jsonDecode(utf8.decode(await _aes.decrypt(box, secretKey: _key!)));
        if (map is Map && map['hostId'] == hostId) await file.delete();
      } on Object {
        // Leave unreadable encrypted files for key-recovery diagnostics.
      }
    }
  }

  Future<void> clearAll() async {
    final directory = this.directory;
    if (directory == null) return;
    for (final file in directory.listSync().whereType<File>()) {
      if (file.path.endsWith('.enc')) await file.delete();
    }
  }

  Future<void> _prune() async {
    final directory = this.directory;
    if (directory == null) return;
    final files = directory.listSync().whereType<File>().where((file) => file.path.endsWith('.enc')).toList();
    if (files.length <= _maxFiles) return;
    files.sort((a, b) => a.statSync().modified.compareTo(b.statSync().modified));
    for (final file in files.take(files.length - _maxFiles)) {
      await file.delete();
    }
  }
}
