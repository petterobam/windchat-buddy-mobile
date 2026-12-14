import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' as remote;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/connection_state.dart';
import '../settings/settings_widgets.dart';
import '../theme/app_icons.dart';

/// Live collaboration roster for the active Remote connection.
class CollaborationCard extends ConsumerStatefulWidget {
  const CollaborationCard({super.key});

  @override
  ConsumerState<CollaborationCard> createState() => _CollaborationCardState();
}

class _CollaborationCardState extends ConsumerState<CollaborationCard> {
  ProviderSubscription<AsyncValue<HostConnection?>>? _connectionSub;
  StreamSubscription<remote.RemoteCollaborationEvent>? _eventSub;
  remote.DshClient? _client;
  remote.RemoteCollaborationFollow? _follow;
  int _generation = 0;
  bool _loading = false;
  String? _error;
  String? _takingOverId;

  @override
  void initState() {
    super.initState();
    _connectionSub = ref.listenManual<AsyncValue<HostConnection?>>(
      activeConnectionProvider,
      (_, next) => unawaited(_attach(next.value?.client)),
      fireImmediately: true,
    );
  }

  Future<void> _takeover(remote.RemoteCollaborationLease lease) async {
    final collaboration = _client?.remoteCollaboration;
    if (collaboration == null || _takingOverId != null) return;
    setState(() {
      _takingOverId = lease.leaseId;
      _error = null;
    });
    try {
      final next = await collaboration.takeover(lease);
      if (!mounted) return;
      final current = _follow;
      if (current != null) {
        final leases = current.description.leases.where((item) => item.leaseId != lease.leaseId).toList()..add(next);
        setState(() {
          _follow = remote.RemoteCollaborationFollow(
            streamId: current.streamId,
            description: remote.RemoteCollaborationDescription(
              revision: current.description.revision,
              self: current.description.self,
              peers: current.description.peers,
              maxWritersPerSession: current.description.maxWritersPerSession,
              maxActiveLeases: current.description.maxActiveLeases,
              leases: leases,
              resources: current.description.resources,
            ),
          );
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = context.l10n.remoteErrRefreshHosts);
    } finally {
      if (mounted) setState(() => _takingOverId = null);
    }
  }

  @override
  void dispose() {
    _connectionSub?.close();
    unawaited(_eventSub?.cancel());
    final collaboration = _client?.remoteCollaboration;
    if (collaboration != null) unawaited(collaboration.unfollow().catchError((Object _) {}));
    super.dispose();
  }

  Future<void> _attach(remote.DshClient? client) async {
    if (identical(client, _client)) return;
    final generation = ++_generation;
    await _eventSub?.cancel();
    final previous = _client?.remoteCollaboration;
    if (previous != null) unawaited(previous.unfollow().catchError((Object _) {}));
    _eventSub = null;
    _client = client;
    _follow = null;
    _error = null;
    if (client == null || client.remoteCollaboration?.supported != true) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (mounted) setState(() => _loading = true);
    try {
      final collaboration = client.remoteCollaboration!;
      final follow = await collaboration.follow();
      if (!mounted || generation != _generation) {
        await collaboration.unfollow().catchError((Object _) {});
        return;
      }
      setState(() {
        _follow = follow;
        _loading = false;
      });
      _eventSub = collaboration.events.listen((event) {
        if (!mounted || generation != _generation) return;
        final current = _follow;
        if (current == null) return;
        final leases = <remote.RemoteCollaborationLease>[...current.description.leases]
            .where((lease) => event.type != 'lease.released' || lease.leaseId != event.lease.leaseId)
            .where((lease) => event.type != 'lease.expired' || lease.leaseId != event.lease.leaseId)
            .toList();
        if (event.lease.state == 'active' || event.lease.state == 'interrupting') {
          leases.removeWhere((lease) => lease.leaseId == event.lease.leaseId);
          leases.add(event.lease);
        }
        setState(() {
          _follow = remote.RemoteCollaborationFollow(
            streamId: current.streamId,
            description: remote.RemoteCollaborationDescription(
              revision: event.revision,
              self: current.description.self,
              peers: current.description.peers,
              maxWritersPerSession: current.description.maxWritersPerSession,
              maxActiveLeases: current.description.maxActiveLeases,
              leases: leases,
              resources: current.description.resources,
            ),
          );
        });
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _error = context.l10n.remoteErrRefreshHosts;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final follow = _follow;
    if (!_loading && follow == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final description = follow?.description;
    final leases = description?.leases ?? const <remote.RemoteCollaborationLease>[];
    return SettingsSection(
      title: l10n.windChatSettingsConnectTitle,
      footer: _error == null ? null : Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      children: [
        SettingsTile(
          icon: AppIcons.computer,
          tinted: false,
          title: l10n.remoteThisDevice,
          subtitle: description == null
              ? l10n.remoteReconnectingEllipsis
              : '${description.peers.length} · v${description.revision}',
          trailing: _loading
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : null,
        ),
        if (description != null)
          for (final peer in description.peers)
            SettingsTile(
              icon: AppIcons.profile,
              tinted: false,
              title: peer.displayName ?? peer.deviceId,
              subtitle: peer.connectionId == description.self.connectionId ? l10n.commonThisPhone : null,
              trailing: peer.connectionId == description.self.connectionId
                  ? Icon(AppIcons.pending, size: 14, color: Theme.of(context).colorScheme.primary)
                  : null,
            ),
        for (final lease in leases)
          SettingsTile(
            icon: AppIcons.edit,
            tinted: false,
            title: lease.holder.displayName ?? lease.holder.deviceId,
            subtitle: '${lease.resource} · ${lease.resourceId}',
            trailing: description != null && lease.holder.connectionId != description.self.connectionId
                ? TextButton(
                    onPressed: _takingOverId == null ? () => unawaited(_takeover(lease)) : null,
                    child: Text(l10n.commonConfirm),
                  )
                : null,
          ),
      ],
    );
  }
}
