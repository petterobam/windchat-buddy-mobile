/// Collaboration lease and roster calls over an authenticated Remote session.
library;

import 'package:dsh_client/dsh_client.dart';

import '../carrier/tunnel_carrier.dart';
import '../util/bytes.dart';

const remoteCollaborationCapability = 'remote.collaboration.v1';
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
    required this.self,
    required this.maxWritersPerSession,
    required this.maxActiveLeases,
    required this.leases,
    required this.resources,
  });

  final RemoteCollaborationHolder self;
  final int maxWritersPerSession;
  final int maxActiveLeases;
  final List<RemoteCollaborationLease> leases;
  final List<RemoteCollaborationResourceState> resources;

  factory RemoteCollaborationDescription.parse(Object? input) {
    final map = asMap(input);
    final limits = asMap(map?['limits']);
    final rawLeases = map?['leases'];
    final rawResources = map?['resources'];
    if (map?['version'] != 1 || limits == null || rawLeases is! List || rawResources is! List) {
      throw const DshProtocolException('Invalid collaboration description.');
    }
    final maxWriters = asInt(limits['maxWritersPerSession']);
    final maxActive = asInt(limits['maxActiveLeases']);
    if (maxWriters == null || maxActive == null) {
      throw const DshProtocolException('Invalid collaboration limits.');
    }
    return RemoteCollaborationDescription(
      self: RemoteCollaborationHolder.parse(map?['self']),
      maxWritersPerSession: maxWriters,
      maxActiveLeases: maxActive,
      leases: [for (final lease in rawLeases) RemoteCollaborationLease.parse(lease)],
      resources: [for (final resource in rawResources) RemoteCollaborationResourceState.parse(resource)],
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

  Future<RemoteCollaborationDescription> describe() async => RemoteCollaborationDescription.parse(
    await _session.rpc.call('collaboration.describe', const <String, Object?>{}, timeout: _collaborationTimeout),
  );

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
}

extension RemoteCollaborationDshClient on DshClient {
  RemoteCollaborationClient? get remoteCollaboration {
    final session = remoteCarrier?.session;
    return session == null ? null : RemoteCollaborationClient(session);
  }
}
