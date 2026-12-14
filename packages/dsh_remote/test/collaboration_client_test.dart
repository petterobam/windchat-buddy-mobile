import 'package:dsh_remote/dsh_remote.dart';
import 'package:test/test.dart';

import 'support/fake_remote.dart';

void main() {
  late FakeRemoteServer server;
  late FakeRemoteHost host;
  late RemoteAccount account;

  setUp(() async {
    server = await FakeRemoteServer.start();
    host = await FakeRemoteHost.start(server)
      ..capabilities = ['transport.relay', 'harness.remote.v3', remoteCollaborationCapability];
    account = RemoteAccount(secrets: MemorySecretStore(), serverUrl: server.url);
  });

  tearDown(() async {
    await account.close();
    await host.close();
    await server.close();
  });

  test('describes and fences collaboration leases over the authenticated Remote session', () async {
    var generation = 0;
    RemoteCollaborationLease? active;
    final now = DateTime.now();
    const holder = {'connectionId': 'connection-1', 'deviceId': 'phone-1', 'displayName': 'Phone'};
    host.collaboration = (method, params) async {
      switch (method) {
        case 'collaboration.describe':
          return {
            'version': 1,
            'revision': active == null ? 0 : 1,
            'self': holder,
            'peers': [holder],
            'limits': {'maxWritersPerSession': 1, 'maxActiveLeases': 64},
            'leases': active == null ? <Object?>[] : [active!.toJson()],
            'resources': [
              if (generation > 0) {'resource': 'session-turn', 'resourceId': 'session-1', 'generation': generation},
            ],
          };
        case 'collaboration.lease.acquire':
          final expected = params['expectedGeneration']! as int;
          if (expected != generation) throw StateError('stale');
          generation++;
          active = RemoteCollaborationLease(
            leaseId: 'lease-$generation',
            generation: generation,
            resource: 'session-turn',
            resourceId: params['resourceId']! as String,
            holder: RemoteCollaborationHolder(
              connectionId: holder['connectionId']!,
              deviceId: holder['deviceId']!,
              displayName: holder['displayName'],
            ),
            state: 'active',
            acquiredAt: now,
            expiresAt: now.add(const Duration(minutes: 1)),
            renewable: true,
          );
          return active!.toJson();
        case 'collaboration.lease.renew':
          if (active!.leaseId != params['leaseId'] || active!.generation != params['generation']) {
            throw StateError('stale renew');
          }
          active = active!.copyWith(expiresAt: now.add(const Duration(minutes: 2)));
          return active!.toJson();
        case 'collaboration.lease.release':
          final released = active!;
          active = null;
          return {'leaseId': released.leaseId, 'generation': released.generation, 'released': true};
      }
      throw StateError('unexpected $method');
    };

    await account.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    final client = await account.connectHost((await account.listHosts()).single);
    final collaboration = client.remoteCollaboration!;
    expect(collaboration.supported, isTrue);

    final initial = await collaboration.describe();
    expect(initial.self.deviceId, 'phone-1');
    expect(initial.leases, isEmpty);

    final lease = await collaboration.acquire(
      resource: RemoteCollaborationLeaseResource.sessionTurn,
      resourceId: 'session-1',
      expectedGeneration: 0,
    );
    expect(lease.generation, 1);
    expect(lease.leaseId, 'lease-1');
    expect((await collaboration.describe()).leases.single.leaseId, 'lease-1');

    final renewed = await collaboration.renew(lease, ttl: const Duration(minutes: 2));
    expect(renewed.expiresAt.isAfter(lease.expiresAt), isTrue);
    host.handlers['session/prompt'] = (args) => {'ok': true, 'value': args};
    final prompt = await collaboration.callWithLease('session/prompt', {
      'args': {'sessionId': 'session-1', 'prompt': 'hello'},
    }, renewed);
    expect(prompt, {
      'ok': true,
      'value': {'sessionId': 'session-1', 'prompt': 'hello'},
    });
    await collaboration.release(renewed);
    expect((await collaboration.describe()).leases, isEmpty);
  });

  test('automatically acquires and releases a turn lease around a prompt', () async {
    final methods = <String>[];
    var generation = 0;
    RemoteCollaborationLease? active;
    final now = DateTime.now();
    const holder = {'connectionId': 'connection-auto', 'deviceId': 'phone-auto'};
    host.collaboration = (method, params) async {
      methods.add(method);
      switch (method) {
        case 'collaboration.describe':
          return {
            'version': 1,
            'revision': active == null ? 0 : 1,
            'self': holder,
            'peers': [holder],
            'limits': {'maxWritersPerSession': 1, 'maxActiveLeases': 64},
            'leases': active == null ? <Object?>[] : [active!.toJson()],
            'resources': [
              if (generation > 0) {'resource': 'session-turn', 'resourceId': 'session-1', 'generation': generation},
            ],
          };
        case 'collaboration.lease.acquire':
          generation = (params['expectedGeneration']! as int) + 1;
          active = RemoteCollaborationLease(
            leaseId: 'auto-lease-$generation',
            generation: generation,
            resource: 'session-turn',
            resourceId: params['resourceId']! as String,
            holder: RemoteCollaborationHolder(connectionId: holder['connectionId']!, deviceId: holder['deviceId']!),
            state: 'active',
            acquiredAt: now,
            expiresAt: now.add(const Duration(minutes: 10)),
            renewable: true,
          );
          return active!.toJson();
        case 'collaboration.lease.release':
          active = null;
          return {'leaseId': params['leaseId'], 'generation': params['generation'], 'released': true};
      }
      throw StateError('unexpected $method');
    };
    host.handlers['session/prompt'] = (_) => {
      'ok': true,
      'value': {'accepted': true},
    };

    await account.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    final client = await account.connectHost((await account.listHosts()).single);
    await client.prompt('session-1', 'hello');
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (active != null && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(methods, ['collaboration.describe', 'collaboration.lease.acquire', 'collaboration.lease.release']);
    expect(active, isNull);
    expect(host.calls.where((call) => call.$1 == 'session/prompt'), hasLength(1));
  });

  test('follows collaboration revisions and exposes lease events', () async {
    const holder = {'connectionId': 'connection-follow', 'deviceId': 'phone-follow'};
    host.collaboration = (method, _) async {
      switch (method) {
        case 'collaboration.follow':
          return {
            'version': 1,
            'revision': 3,
            'self': holder,
            'peers': [holder],
            'limits': {'maxWritersPerSession': 1, 'maxActiveLeases': 64},
            'leases': <Object?>[],
            'resources': <Object?>[],
            'streamId': 'collaboration-stream',
          };
        case 'collaboration.unfollow':
          return {'following': false};
      }
      throw StateError('unexpected $method');
    };
    await account.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    final client = await account.connectHost((await account.listHosts()).single);
    final collaboration = client.remoteCollaboration!;
    final followed = await collaboration.follow();
    expect(followed.streamId, 'collaboration-stream');
    expect(followed.description.revision, 3);

    final events = <RemoteCollaborationEvent>[];
    final subscription = collaboration.events.listen(events.add);
    final now = DateTime.now().millisecondsSinceEpoch;
    host.connections.values.single.event('collaboration.event', {
      'revision': 4,
      'type': 'lease.released',
      'lease': {
        'leaseId': 'lease-follow',
        'generation': 2,
        'resource': 'session-turn',
        'resourceId': 'session-1',
        'holder': holder,
        'state': 'released',
        'acquiredAt': now,
        'expiresAt': now + 1000,
        'renewable': true,
      },
    });
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (events.isEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(events, hasLength(1));
    expect(events.single, isA<RemoteCollaborationEvent>().having((event) => event.type, 'type', 'lease.released'));
    await subscription.cancel();
    await collaboration.unfollow();
  });

  test('automatically leases terminal input until the terminal closes', () async {
    final methods = <String>[];
    RemoteCollaborationLease? active;
    final now = DateTime.now();
    const holder = {'connectionId': 'connection-terminal', 'deviceId': 'phone-terminal'};
    host.collaboration = (method, params) async {
      methods.add(method);
      switch (method) {
        case 'collaboration.describe':
          return {
            'version': 1,
            'revision': active == null ? 0 : 1,
            'self': holder,
            'peers': [holder],
            'limits': {'maxWritersPerSession': 1, 'maxActiveLeases': 64},
            'leases': active == null ? <Object?>[] : [active!.toJson()],
            'resources': active == null
                ? <Object?>[]
                : [
                    {'resource': active!.resource, 'resourceId': active!.resourceId, 'generation': active!.generation},
                  ],
          };
        case 'collaboration.lease.acquire':
          active = RemoteCollaborationLease(
            leaseId: 'terminal-lease',
            generation: 1,
            resource: params['resource']! as String,
            resourceId: params['resourceId']! as String,
            holder: RemoteCollaborationHolder(connectionId: holder['connectionId']!, deviceId: holder['deviceId']!),
            state: 'active',
            acquiredAt: now,
            expiresAt: now.add(const Duration(seconds: 30)),
            renewable: false,
          );
          return active!.toJson();
        case 'collaboration.lease.release':
          active = null;
          return {'leaseId': params['leaseId'], 'generation': params['generation'], 'released': true};
      }
      throw StateError('unexpected $method');
    };
    host.handlers['terminal/write'] = (_) => {
      'ok': true,
      'value': {'accepted': true},
    };
    host.handlers['terminal/close'] = (_) => {
      'ok': true,
      'value': {'closed': true},
    };
    await account.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    final client = await account.connectHost((await account.listHosts()).single);
    await client.rpc.call('terminal/write', {'agentId': 'codex', 'id': 'term-1', 'data': 'pwd\n'});
    expect(active?.resource, 'terminal-input');
    expect(active?.resourceId, 'codex:term-1');
    await client.rpc.call('terminal/close', {'agentId': 'codex', 'id': 'term-1'});
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (active != null && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(active, isNull);
    expect(methods, ['collaboration.describe', 'collaboration.lease.acquire', 'collaboration.lease.release']);
  });

  test('reads only the bounded guest interaction summaries', () async {
    host.capabilities = [
      'transport.relay',
      'harness.remote.v3',
      remoteCollaborationCapability,
      remoteCollaborationInteractionsCapability,
    ];
    host.collaboration = (method, _) async {
      if (method == 'collaboration.interactions') {
        return {
          'version': 1,
          'revision': 7,
          'interactions': [
            {'sessionId': 'session-1', 'kind': 'approval', 'updatedAt': 1000},
            {'sessionId': 'session-2', 'kind': 'question', 'updatedAt': 900},
          ],
        };
      }
      throw StateError('unexpected $method');
    };

    await account.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    final client = await account.connectHost((await account.listHosts()).single);
    final collaboration = client.remoteCollaboration!;
    expect(collaboration.interactionsSupported, isTrue);
    final result = await collaboration.interactions();
    expect(result.revision, 7);
    expect(result.interactions.map((item) => (item.sessionId, item.kind)), [
      ('session-1', 'approval'),
      ('session-2', 'question'),
    ]);
  });

  test('does not call interaction summaries on a Host without the capability', () async {
    final calls = <String>[];
    host.collaboration = (method, _) async {
      calls.add(method);
      throw StateError('unexpected $method');
    };

    await account.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    final client = await account.connectHost((await account.listHosts()).single);
    final collaboration = client.remoteCollaboration!;
    expect(collaboration.interactionsSupported, isFalse);
    await expectLater(collaboration.interactions(), throwsA(isA<DshProtocolException>()));
    expect(calls, isEmpty);
  });
}

extension on RemoteCollaborationLease {
  Map<String, Object?> toJson() => {
    'leaseId': leaseId,
    'generation': generation,
    'resource': resource,
    'resourceId': resourceId,
    'holder': {
      'connectionId': holder.connectionId,
      'deviceId': holder.deviceId,
      if (holder.membershipId != null) 'membershipId': holder.membershipId,
      if (holder.displayName != null) 'displayName': holder.displayName,
    },
    'state': state,
    'acquiredAt': acquiredAt.millisecondsSinceEpoch,
    'expiresAt': expiresAt.millisecondsSinceEpoch,
    'renewable': renewable,
  };

  RemoteCollaborationLease copyWith({DateTime? expiresAt}) => RemoteCollaborationLease(
    leaseId: leaseId,
    generation: generation,
    resource: resource,
    resourceId: resourceId,
    holder: holder,
    state: state,
    acquiredAt: acquiredAt,
    expiresAt: expiresAt ?? this.expiresAt,
    renewable: renewable,
    disconnectedAt: disconnectedAt,
  );
}
