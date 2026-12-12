import 'dart:io';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dsh_app/remote/remote_chat_cache.dart';
import 'package:dsh_app/remote/secret_store.dart';

void main() {
  test('encrypted cache round-trips a remote transcript window', () async {
    final directory = await Directory.systemTemp.createTemp('remote-chat-cache-');
    addTearDown(() => directory.delete(recursive: true));
    final secrets = MemorySecretStore();
    final cache = await RemoteChatCache.open(directory, secrets);
    final snapshot = RemoteChatSnapshot.create(
      hostId: 'host-1',
      sessionId: 'session-1',
      cursor: 2,
      hasMore: false,
      events: [
        SessionLogEvent.fromJson({
          'seq': 1,
          'time': 1000,
          'type': 'session/title',
          'data': {'title': 'Cached title'},
        }),
        SessionLogEvent.fromJson({
          'seq': 2,
          'time': 2000,
          'type': 'user/message',
          'data': {
            'text': 'hello from cache',
            'source': {'kind': 'user', 'requestId': 'request-1'},
          },
        }),
      ],
      projections: const SessionProjections(2, {'title': 'Cached title'}),
      header: SessionHeader(
        id: 'session-1',
        version: 4,
        createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
        isSeeded: false,
      ),
    );

    await cache.write(snapshot);
    final reopened = await RemoteChatCache.open(directory, secrets);
    final restored = await reopened.read('host-1', 'session-1');

    expect(restored, isNotNull);
    expect(restored!.cursor, 2);
    expect(restored.events, hasLength(2));
    expect(restored.decodeHeader()?.id, 'session-1');
    expect(restored.decodeProjections().title, 'Cached title');
    expect(restored.decodeEvents().map((event) => event.seq), [1, 2]);

    await reopened.clearHost('host-1');
    expect(await reopened.read('host-1', 'session-1'), isNull);
  });

  test('cache retains only the newest bounded event window', () {
    final events = [
      for (var seq = 0; seq < 300; seq++)
        SessionLogEvent.fromJson({
          'seq': seq,
          'time': seq,
          'type': 'unknown/event',
          'data': {'value': seq},
        }),
    ];
    final snapshot = RemoteChatSnapshot.create(
      hostId: 'host-1',
      sessionId: 'session-1',
      cursor: 299,
      hasMore: false,
      events: events,
      projections: SessionProjections.empty,
      header: null,
    );

    expect(snapshot.events, hasLength(RemoteChatSnapshot.maxEvents));
    expect(snapshot.events.first['seq'], 60);
    expect(snapshot.events.last['seq'], 299);
    expect(snapshot.hasMore, isTrue);
  });

  test('clearAll removes every encrypted transcript', () async {
    final directory = await Directory.systemTemp.createTemp('remote-chat-cache-');
    addTearDown(() => directory.delete(recursive: true));
    final cache = await RemoteChatCache.open(directory, MemorySecretStore());
    for (final id in ['a', 'b']) {
      await cache.write(
        RemoteChatSnapshot.create(
          hostId: 'host-$id',
          sessionId: 'session-$id',
          cursor: 0,
          hasMore: false,
          events: [
            SessionLogEvent.fromJson({
              'seq': 0,
              'time': 0,
              'type': 'unknown/event',
              'data': {'host': id},
            }),
          ],
          projections: SessionProjections.empty,
          header: null,
        ),
      );
    }

    await cache.clearAll();
    expect(await cache.read('host-a', 'session-a'), isNull);
    expect(await cache.read('host-b', 'session-b'), isNull);
  });
}
