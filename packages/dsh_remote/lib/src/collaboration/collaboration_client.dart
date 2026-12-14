/// Collaboration lease and roster calls over an authenticated Remote session.
library;

import 'package:dsh_client/dsh_client.dart';

import '../carrier/tunnel_carrier.dart';
import '../util/bytes.dart';

const remoteCollaborationCapability = 'remote.collaboration.v1';
const remoteCollaborationInteractionsCapability = 'remote.collaboration.interactions.v1';
const _collaborationTimeout = Duration(seconds: 10);

enum RemoteCollaborationLeaseResource { sessionTurn, terminalInput }

extension RemoteCollaborationLeaseResourceWire on RemoteCollaborationLeaseResource {
  String get wireName => switch (this) {
    RemoteCollaborationLeaseResource.sessionTurn => 'session-turn',
    RemoteCollaborationLeaseResource.terminalInput => 'terminal-input',
  };
}

class RemoteCollaborationHolder {
  const RemoteCollaborationHolder({
    required this.connectionId,
    required this.deviceId,
    this.membershipId,
    this.displayName,
  });

  final String connectionId;
  final String deviceId;
  final String? membershipId;
  final String? displayName;

  factory RemoteCollaborationHolder.parse(Object? input) {
    final map = asMap(input);
    final connectionId = asString(map?['connectionId']);
    final deviceId = asString(map?['deviceId']);
    if (connectionId == null || deviceId == null) {
      throw const DshProtocolException('Invalid collaboration lease holder.');
    }
    return RemoteCollaborationHolder(
      connectionId: connectionId,
      deviceId: deviceId,
      membershipId: asString(map?['membershipId']),
      displayName: asString(map?['displayName']),
    );
  }
}

class RemoteCollaborationLease {
  const RemoteCollaborationLease({
    required this.leaseId,
    required this.generation,
    required this.resource,
    required this.resourceId,
    required this.holder,
    required this.state,
    required this.acquiredAt,
    required this.expiresAt,
    required this.renewable,
    this.disconnectedAt,
  });

  final String leaseId;
  final int generation;
  final String resource;
  final String resourceId;
  final RemoteCollaborationHolder holder;
  final String state;
  final DateTime acquiredAt;
  final DateTime expiresAt;
  final bool renewable;
  final DateTime? disconnectedAt;

  factory RemoteCollaborationLease.parse(Object? input) {
    final map = asMap(input);
    final leaseId = asString(map?['leaseId']);
    final generation = asInt(map?['generation']);
    final resource = asString(map?['resource']);
    final resourceId = asString(map?['resourceId']);
    final state = asString(map?['state']);
    final acquiredAt = asInt(map?['acquiredAt']);
    final expiresAt = asInt(map?['expiresAt']);
    final renewable = map?['renewable'];
    if (leaseId == null ||
        generation == null ||
        generation < 1 ||
        resource == null ||
        resourceId == null ||
        state == null ||
        acquiredAt == null ||
        expiresAt == null ||
        renewable is! bool) {
      throw const DshProtocolException('Invalid collaboration lease.');
    }
    return RemoteCollaborationLease(
      leaseId: leaseId,
      generation: generation,
      resource: resource,
      resourceId: resourceId,
      holder: RemoteCollaborationHolder.parse(map?['holder']),
      state: state,
      acquiredAt: DateTime.fromMillisecondsSinceEpoch(acquiredAt),
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresAt),
      renewable: renewable,
      disconnectedAt: switch (asInt(map?['disconnectedAt'])) {
        final value? => DateTime.fromMillisecondsSinceEpoch(value),
        null => null,
      },
    );
  }
}

class RemoteCollaborationDescription {
  const RemoteCollaborationDescription({
    required this.revision,
    required this.self,
    required this.peers,
    required this.maxWritersPerSession,
    required this.maxActiveLeases,
    required this.leases,
    required this.resources,
  });

  final RemoteCollaborationHolder self;
  final List<RemoteCollaborationHolder> peers;
  final int revision;
  final int maxWritersPerSession;
  final int maxActiveLeases;
  final List<RemoteCollaborationLease> leases;
  final List<RemoteCollaborationResourceState> resources;

  factory RemoteCollaborationDescription.parse(Object? input) {
    final map = asMap(input);
    final limits = asMap(map?['limits']);
    final rawLeases = map?['leases'];
    final rawResources = map?['resources'];
    final rawPeers = map?['peers'];
    if (map?['version'] != 1 || limits == null || rawLeases is! List || rawResources is! List || rawPeers is! List) {
      throw const DshProtocolException('Invalid collaboration description.');
    }
    final revision = asInt(map?['revision']);
    final maxWriters = asInt(limits['maxWritersPerSession']);
    final maxActive = asInt(limits['maxActiveLeases']);
    if (revision == null || revision < 0 || maxWriters == null || maxActive == null) {
      throw const DshProtocolException('Invalid collaboration limits.');
    }
    return RemoteCollaborationDescription(
      self: RemoteCollaborationHolder.parse(map?['self']),
      revision: revision,
      peers: [for (final peer in rawPeers) RemoteCollaborationHolder.parse(peer)],
      maxWritersPerSession: maxWriters,
      maxActiveLeases: maxActive,
      leases: [for (final lease in rawLeases) RemoteCollaborationLease.parse(lease)],
      resources: [for (final resource in rawResources) RemoteCollaborationResourceState.parse(resource)],
    );
  }
}

class RemoteCollaborationFollow {
  const RemoteCollaborationFollow({required this.streamId, required this.description});

  final String streamId;
  final RemoteCollaborationDescription description;
}

class RemoteCollaborationEvent {
  const RemoteCollaborationEvent({required this.revision, required this.type, required this.lease});

  final int revision;
  final String type;
  final RemoteCollaborationLease lease;

  factory RemoteCollaborationEvent.parse(Object? input) {
    final map = asMap(input);
    final revision = asInt(map?['revision']);
    final type = asString(map?['type']);
    if (revision == null || revision < 1 || type == null) {
      throw const DshProtocolException('Invalid collaboration event.');
    }
    return RemoteCollaborationEvent(
      revision: revision,
      type: type,
      lease: RemoteCollaborationLease.parse(map?['lease']),
    );
  }
}

class RemoteCollaborationInteraction {
  const RemoteCollaborationInteraction({required this.sessionId, required this.kind, required this.updatedAt});

  final String sessionId;

  /// `approval` or `question`; the Host never sends the original payload.
  final String kind;
  final DateTime updatedAt;

  factory RemoteCollaborationInteraction.parse(Object? input) {
    final map = asMap(input);
    final sessionId = asString(map?['sessionId']);
    final rawKind = asString(map?['kind']);
    final kind = rawKind == 'approval' || rawKind == 'question' ? rawKind : null;
    final updatedAt = asInt(map?['updatedAt']);
    if (sessionId == null || kind == null || updatedAt == null || updatedAt < 0) {
      throw const DshProtocolException('Invalid collaboration interaction.');
    }
    return RemoteCollaborationInteraction(
      sessionId: sessionId,
      kind: kind,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt),
    );
  }
}

class RemoteCollaborationInteractions {
  const RemoteCollaborationInteractions({required this.revision, required this.interactions});

  final int revision;
  final List<RemoteCollaborationInteraction> interactions;

  factory RemoteCollaborationInteractions.parse(Object? input) {
    final map = asMap(input);
    final revision = asInt(map?['revision']);
    final raw = map?['interactions'];
    if (map?['version'] != 1 || revision == null || revision < 0 || raw is! List) {
      throw const DshProtocolException('Invalid collaboration interactions.');
    }
    return RemoteCollaborationInteractions(
      revision: revision,
      interactions: [for (final item in raw) RemoteCollaborationInteraction.parse(item)],
    );
  }
}

class RemoteCollaborationResourceState {
  const RemoteCollaborationResourceState({required this.resource, required this.resourceId, required this.generation});

  final String resource;
  final String resourceId;
  final int generation;

  factory RemoteCollaborationResourceState.parse(Object? input) {
    final map = asMap(input);
    final resource = asString(map?['resource']);
    final resourceId = asString(map?['resourceId']);
    final generation = asInt(map?['generation']);
    if (resource == null || resourceId == null || generation == null || generation < 0) {
      throw const DshProtocolException('Invalid collaboration resource state.');
    }
    return RemoteCollaborationResourceState(resource: resource, resourceId: resourceId, generation: generation);
  }
}

/// Lease operations for one authenticated Remote connection.
class RemoteCollaborationClient {
  RemoteCollaborationClient(this._session);

  final RemoteHostSession _session;

  bool get supported => _session.capabilities.contains(remoteCollaborationCapability);

  bool get interactionsSupported => _session.capabilities.contains(remoteCollaborationInteractionsCapability);

  Stream<RemoteCollaborationEvent> get events => _session.rpc.events
      .where((event) => event.event == 'collaboration.event')
      .map((event) => RemoteCollaborationEvent.parse(event.data));

  Future<RemoteCollaborationDescription> describe() async => RemoteCollaborationDescription.parse(
    await _session.rpc.call('collaboration.describe', const <String, Object?>{}, timeout: _collaborationTimeout),
  );

  Future<RemoteCollaborationInteractions> interactions() async {
    if (!interactionsSupported) {
      throw const DshProtocolException('Collaboration interaction summaries are unsupported by this Host.');
    }
    return RemoteCollaborationInteractions.parse(
      await _session.rpc.call('collaboration.interactions', const <String, Object?>{}, timeout: _collaborationTimeout),
    );
  }

  Future<RemoteCollaborationFollow> follow() async {
    final result = asMap(
      await _session.rpc.call('collaboration.follow', const <String, Object?>{}, timeout: _collaborationTimeout),
    );
    final streamId = asString(result?['streamId']);
    if (streamId == null || streamId.isEmpty) {
      throw const DshProtocolException('Invalid collaboration follow result.');
    }
    return RemoteCollaborationFollow(streamId: streamId, description: RemoteCollaborationDescription.parse(result));
  }

  Future<void> unfollow() async {
    final result = asMap(
      await _session.rpc.call('collaboration.unfollow', const <String, Object?>{}, timeout: _collaborationTimeout),
    );
    if (result?['following'] != false) {
      throw const DshProtocolException('Invalid collaboration unfollow result.');
    }
  }

  Future<RemoteCollaborationLease> acquire({
    required RemoteCollaborationLeaseResource resource,
    required String resourceId,
    required int expectedGeneration,
    Duration? ttl,
    bool? renewable,
  }) async => RemoteCollaborationLease.parse(
    await _session.rpc.call('collaboration.lease.acquire', {
      'resource': resource.wireName,
      'resourceId': resourceId,
      'expectedGeneration': expectedGeneration,
      if (ttl != null) 'ttlMs': ttl.inMilliseconds,
      'renewable': ?renewable,
    }, timeout: _collaborationTimeout),
  );

  Future<RemoteCollaborationLease> renew(RemoteCollaborationLease lease, {Duration? ttl}) async =>
      RemoteCollaborationLease.parse(
        await _session.rpc.call('collaboration.lease.renew', {
          'leaseId': lease.leaseId,
          'generation': lease.generation,
          if (ttl != null) 'ttlMs': ttl.inMilliseconds,
        }, timeout: _collaborationTimeout),
      );

  Future<void> release(RemoteCollaborationLease lease) async {
    final result = asMap(
      await _session.rpc.call('collaboration.lease.release', {
        'leaseId': lease.leaseId,
        'generation': lease.generation,
      }, timeout: _collaborationTimeout),
    );
    if (result?['released'] != true || result?['leaseId'] != lease.leaseId) {
      throw const DshProtocolException('Invalid collaboration lease release result.');
    }
  }

  Future<RemoteCollaborationLease> takeover(RemoteCollaborationLease lease) async => RemoteCollaborationLease.parse(
    await _session.rpc.call('collaboration.lease.takeover', {
      'leaseId': lease.leaseId,
      'generation': lease.generation,
    }, timeout: _collaborationTimeout),
  );

  /// Calls one mutating Harness endpoint while presenting the Host-issued lease.
  /// The Host strips this metadata before forwarding to the Harness gateway.
  Future<Object?> callWithLease(
    String endpoint,
    Object? payload,
    RemoteCollaborationLease lease, {
    Duration timeout = const Duration(seconds: 60),
  }) => _session.rpc.call('harness.remote.call', {
    'endpoint': endpoint,
    'payload': payload,
    'collaborationLease': {'leaseId': lease.leaseId, 'generation': lease.generation},
  }, timeout: timeout);

  Future<Object?> callCodexWithLease(
    String method,
    Object? params,
    RemoteCollaborationLease lease, {
    Duration timeout = const Duration(seconds: 60),
  }) => _session.rpc.call('codex.app.call', _agentCall(method, params, lease), timeout: timeout);

  Future<Object?> callAcpWithLease(
    String method,
    Object? params,
    RemoteCollaborationLease lease, {
    Duration timeout = const Duration(seconds: 60),
  }) => _session.rpc.call('agent.acp.call', _agentCall(method, params, lease), timeout: timeout);

  Map<String, Object?> _agentCall(String method, Object? params, RemoteCollaborationLease lease) => {
    'method': method,
    'params': params,
    'collaborationLease': {'leaseId': lease.leaseId, 'generation': lease.generation},
  };
}

extension RemoteCollaborationDshClient on DshClient {
  RemoteCollaborationClient? get remoteCollaboration {
    final session = remoteCarrier?.session;
    return session == null ? null : RemoteCollaborationClient(session);
  }
}
