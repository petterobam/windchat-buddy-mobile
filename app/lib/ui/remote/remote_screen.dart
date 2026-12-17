import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../runtime/local_footprint.dart';
import '../../runtime/runtime_state.dart';
import '../../state/connection_state.dart';
import '../../state/hosts_state.dart';
import '../../remote/buddy_remote_grant.dart';
import '../../windchat/windchat_auth.dart';
import '../common/ask_ai.dart';
import '../common/overview_card.dart';
import '../common/status_chip.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../windchat/windchat_account_card.dart';
import 'host_key_dialog.dart';
import 'host_status.dart';
import 'collaboration_card.dart';
import 'link_progress.dart';
import 'network_details_sheet.dart';
import 'pairing_page.dart';
import 'relay_login_sheet.dart' show showSelfHostedLogin;
import 'ssh_host_form.dart';
import 'session_backup_page.dart';

/// 远程主机 (a list page): the computers and servers this phone can drive.
///
/// From the top: the DSH Remote account (李国宝's ds-harness-remote,
/// end-to-end encrypted relay, no network setup) — who is signed in, or the
/// way to sign in; the host in use; the account's hosts; SSH hosts
/// (self-contained: dsh-app starts `dsh web` over SSH and tunnels to it);
/// then the connection settings and the rest. Picking a host makes it the
/// active one; the chat and the session list follow. A host's DSH Web opens
/// from 网页版, as on every host (dsh_web_launcher.dart).
class RemoteScreen extends ConsumerStatefulWidget {
  const RemoteScreen({super.key});

  @override
  ConsumerState<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends ConsumerState<RemoteScreen> {
  String? _pairedHostId;

  @override
  void initState() {
    super.initState();
    // The account's hosts as they are now: who came online since the list
    // was read (it is read once at start). Signed out: nothing to do. After
    // the first frame: providers can't change while the tree builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(relayAccountProvider.notifier).refresh());
    });
  }

  Future<void> _use(HostRef host) async {
    final navigator = Navigator.of(context);
    if (ref.read(activeHostProvider) == host) {
      // Tapping the active host after a failure: confirm trust if that was
      // the problem, then connect again.
      final failed = ref.read(hostLinkStatusProvider(host)).value?.phase == HostLinkPhase.failed;
      if (!failed) {
        navigator.maybePop();
        return;
      }
      if (await activateHost(context, ref, host)) {
        ref.read(remoteConnectionProvider(host).notifier).retry();
      }
      return;
    }
    final ok = await activateHost(context, ref, host);
    if (ok && navigator.mounted) navigator.maybePop();
  }

  /// An offline host may have come online since the list was read: look
  /// again, then connect, or say it is still offline — or that the look
  /// failed (the list then still holds the old entry).
  Future<void> _useOffline(RelayHost host) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await ref.read(relayAccountProvider.notifier).refresh();
    if (!mounted) return;
    final account = ref.read(relayAccountProvider).value;
    // Signed out meanwhile, or the host left the account: the page shows it.
    final now = account?.hostById(host.id);
    if (account == null || !account.signedIn || now == null) return;
    if (!account.hostsFailed && now.online) {
      await _use(HostRef.relay(now.id, name: now.name));
      return;
    }
    final l10n = context.l10n;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(account.hostsFailed ? l10n.remoteErrRefreshHosts : l10n.remoteHostOfflineHint(host.name)),
        ),
      );
  }

  /// The pairing page returns the new Host once it has been pinned and
  /// activated. Refresh the account list and keep that row visibly marked.
  Future<void> _openPairing() async {
    final host = await Navigator.of(context).push<RelayHost?>(RemotePairingPage.route());
    if (!mounted || host == null) return;
    setState(() => _pairedHostId = host.id);
    await ref.read(relayAccountProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final active = ref.watch(activeHostProvider);
    final windChatSignedIn =
        (ref.watch(windChatAuthProvider).value?.signedIn ?? false) || BuddyRemoteGrantConfig.devToken.isNotEmpty;
    final hasLegacyRemote = ref.watch(legacyHostedRemoteAuthorizationProvider).value ?? false;
    final (signedIn, refreshing) = ref.watch(
      relayAccountProvider.select((a) => (a.value?.signedIn ?? false, a.value?.refreshing ?? false)),
    );
    return AppPage.list(
      title: l10n.windChatSettingsTitle,
      subtitle: Text(l10n.windChatSettingsSubtitle),
      actions: [
        if (signedIn)
          GlassIconButton(
            icon: AppIcons.refresh,
            tooltip: l10n.remoteRefreshHosts,
            onPressed: refreshing ? null : () => unawaited(ref.read(relayAccountProvider.notifier).refresh()),
          ),
        const AskAiButton(AskAiTopic.remote),
      ],
      children: [
        const WindChatAccountCard(),
        _ActiveCard(active: active, onPair: _openPairing),
        if (active.kind == HostKind.relay) const CollaborationCard(),
        if (windChatSignedIn && hasLegacyRemote)
          SettingsSection(
            title: l10n.remotePairTitle,
            footer: Text(l10n.remotePairSubtitle),
            children: [
              SettingsTile(
                icon: AppIcons.qrCode,
                tinted: false,
                title: l10n.remotePairAddComputer,
                onTap: () => unawaited(_openPairing()),
              ),
            ],
          ),
        if (windChatSignedIn)
          SettingsSection(
            title: l10n.windChatSettingsConnectTitle,
            footer: Text(l10n.windChatSettingsPairFooter),
            children: [
              SettingsTile(
                icon: AppIcons.qrCode,
                tinted: false,
                title: l10n.windChatSettingsConnectTitle,
                subtitle: l10n.windChatSettingsConnectHint,
                onTap: () => unawaited(_openPairing()),
              ),
            ],
          ),
        if (signedIn)
          _RelayHostsSection(
            onUse: (h) => unawaited(_use(h)),
            onOffline: _useOffline,
            onPair: _openPairing,
            highlightedHostId: _pairedHostId,
          ),
        SettingsSection(
          title: l10n.remoteConnectionSettings,
          children: [
            SettingsTile(
              key: const ValueKey('remote-change-server'),
              icon: AppIcons.cloud,
              tinted: false,
              title: l10n.remoteChangeServer,
              subtitle: ref.watch(relayServerProvider) ?? defaultRelayServer,
              onTap: () async {
                await showSelfHostedLogin(
                  context,
                  initialServer: ref.read(relayServerProvider) ?? defaultRelayServer,
                  title: l10n.remoteChangeServer,
                );
              },
            ),
            // Only meaningful once there is a host to come back to.
            if (signedIn)
              SettingsSwitchTile(
                key: const ValueKey('remote-auto-connect'),
                spot: Spots.remoteAutoConnect,
                subtitle: l10n.remoteAutoConnectOnStartupHint,
                value: ref.watch(remoteAutoConnectProvider),
                onChanged: (value) => unawaited(ref.read(remoteAutoConnectProvider.notifier).set(value)),
              ),
            // Always here: settings search lands on it, signed in or not.
            SettingsSwitchTile(
              key: const ValueKey('remote-compact-history'),
              spot: Spots.remoteCompactHistory,
              subtitle: l10n.remoteCompactHistoryHint,
              value: ref.watch(remoteCompactHistoryProvider),
              onChanged: (value) => unawaited(ref.read(remoteCompactHistoryProvider.notifier).set(value)),
            ),
          ],
        ),
        SettingsSection(
          title: l10n.commonMore,
          children: [
            SettingsTile(
              icon: AppIcons.save,
              tinted: false,
              spot: Spots.remoteSessionBackup,
              onTap: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SessionBackupPage())),
            ),
          ],
        ),
      ],
    );
  }
}

/// What the chat is talking to right now (only for a remote host), with live
/// state, the way back to 本机, and the failure with its one fix.
class _ActiveCard extends ConsumerWidget {
  const _ActiveCard({required this.active, required this.onPair});

  final HostRef active;
  final Future<void> Function() onPair;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    if (active.isLocal) return const SizedBox.shrink();
    final status = ref.watch(hostLinkStatusProvider(active)).value ?? HostLinkStatus.idle;
    final view = HostStatusView.ofLink(status);
    final name = ref.watch(hostNameProvider(active)) ?? l10n.commonRemoteHost;
    final ssh = active.kind == HostKind.ssh ? ref.watch(hostsProvider).sshById(active.id) : null;
    final error = status.error;
    // Errors a retry can't fix go to the host's settings (SSH) or the trust
    // check (relay) instead.
    final needsLogin = active.kind == HostKind.relay && error?.kind == HostLinkErrorKind.notLoggedIn;
    final needsSettings = ssh != null && error != null && !error.retryable;
    final needsTrust =
        active.kind == HostKind.relay &&
        (error?.kind == HostLinkErrorKind.hostKeyMismatch || error?.kind == HostLinkErrorKind.hostKeyUnverified);
    void reconnect() => ref.read(remoteConnectionProvider(active).notifier).retry();
    final failed = status.phase == HostLinkPhase.failed && error != null;
    // No runtime on this phone: 本机 is nowhere to go back to.
    final canGoLocal = ref.watch(localRuntimeProvider.select((s) => !s.status.runtimeMissing));
    return OverviewCard(
      leading: OverviewGlyph(hostKindIcon(active.kind), tint: hostKindTint(active.kind)),
      title: Text(l10n.remoteActiveHost(name)),
      subtitle: InkWell(
        onTap: active.kind == HostKind.relay && status.isConnected
            ? () => showRemoteNetworkDetails(context, active)
            : null,
        child: Row(
          children: [
            AnimatedStatusDot(tone: view.tone, size: 7),
            const SizedBox(width: 6),
            Flexible(
              child: Text(_statusLine(status, view, ssh?.address), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (active.kind == HostKind.relay && status.isConnected) ...[
              const SizedBox(width: 6),
              Tooltip(message: l10n.remoteNetworkDetails, child: const Icon(AppIcons.info, size: 16)),
            ],
          ],
        ),
      ),
      trailing: canGoLocal
          ? _EdgeTextButton(
              label: l10n.remoteSwitchToPhone,
              onPressed: () => ref.read(activeHostProvider.notifier).select(HostRef.local),
            )
          : null,
      footer: failed
          ? Padding(
              padding: const EdgeInsets.only(left: OverviewCard.inset, right: OverviewCard.inset - 12),
              child: LinkErrorBox(
                error: error,
                action: needsLogin
                    ? (
                        l10n.remotePairScanAgain,
                        () async {
                          await onPair();
                          if (context.mounted &&
                              ref.read(activeHostProvider) == active &&
                              (ref.read(relayAccountProvider).value?.signedIn ?? false)) {
                            reconnect();
                          }
                        },
                      )
                    : needsSettings
                    ? (
                        l10n.remoteHostSettings,
                        () =>
                            Navigator.of(context)
                                .push(MaterialPageRoute<void>(builder: (_) => SshHostFormPage(existing: ssh))),
                      )
                    : needsTrust
                    ? (
                        l10n.remoteHostKeyTrustAgain,
                        () async {
                          if (await activateHost(context, ref, active)) {
                            reconnect();
                          }
                        },
                      )
                    : (active.kind == HostKind.relay ? l10n.remoteReconnect : l10n.commonRetry, reconnect),
              ),
            )
          : null,
    );
  }

  static String _statusLine(HostLinkStatus status, HostStatusView view, String? address) {
    if (status.phase == HostLinkPhase.reconnecting) {
      final why = status.error?.message;
      return why == null ? appL10n.remoteReconnectingEllipsis : appL10n.remoteReconnectReason(why);
    }
    if (status.phase == HostLinkPhase.connected) {
      if (address != null) return appL10n.remoteConnectedSsh(address);
      final path = status.network?.path ?? status.path;
      return path == null ? appL10n.remoteConnectedEncrypted : appL10n.remoteConnectedVia(path.label);
    }
    return view.label;
  }
}

/// Dot + word on the right of a host row.
class _HostState extends StatelessWidget {
  const _HostState(this.view);

  final HostStatusView view;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedStatusDot(tone: view.tone, size: 7),
        const SizedBox(width: 6),
        Text(view.label),
      ],
    );
  }
}

/// A trailing text button whose label ends exactly at the row's 16dp edge.
class _EdgeTextButton extends StatelessWidget {
  const _EdgeTextButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  /// Horizontal padding inside the button.
  static const _pad = 8.0;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      // Row padding (12) + button padding (8) − nudge (4) = 16 to the label.
      offset: const Offset(SettingsMetrics.trailingPad + _pad - SettingsMetrics.inset, 0),
      child: TextButton(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: _pad),
          minimumSize: const Size(0, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}

/// A trailing 20dp icon button whose glyph ends at the row's 16dp edge.
class _RelayHostsSection extends ConsumerWidget {
  const _RelayHostsSection({
    required this.onUse,
    required this.onOffline,
    required this.onPair,
    required this.highlightedHostId,
  });

  final ValueChanged<HostRef> onUse;
  final ValueChanged<RelayHost> onOffline;
  final Future<void> Function() onPair;
  final String? highlightedHostId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final account = ref.watch(relayAccountProvider).value ?? const RelayAccountState();
    final active = ref.watch(activeHostProvider);
    final notifier = ref.read(relayAccountProvider.notifier);
    return SettingsSection(
      title: l10n.windChatSettingsConnectTitle,
      footer: account.hostsFailed && account.hosts.isNotEmpty
          ? Text(l10n.remoteErrRefreshHosts, style: TextStyle(color: DshColors.of(context).danger))
          : account.hosts.length > 1
          ? Text(l10n.remoteSwitchWarning)
          : null,
      children: [
        if (account.device case final device?)
          SettingsTile(
            icon: AppIcons.fingerprint,
            tinted: false,
            title: l10n.remoteThisDevice,
            subtitle: l10n.remoteThisDeviceSubtitle(
              device.name,
              device.appVariant ?? 'legacy',
              device.installationId ?? device.deviceId,
            ),
            onTap: () => unawaited(_renameSelf(context, ref, device)),
            trailing: IconButton(
              tooltip: l10n.commonCopy,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: device.deviceId));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.remoteDeviceIdCopied)));
                }
              },
              icon: const Icon(AppIcons.copy, size: 18),
            ),
          ),
        if (account.hosts.isEmpty && account.hostsFailed)
          SettingsTile(
            icon: AppIcons.refresh,
            tinted: false,
            title: l10n.remoteErrHostsRetry,
            onTap: () => unawaited(notifier.refresh()),
          )
        else if (account.hosts.isEmpty)
          SettingsTile(
            icon: AppIcons.computer,
            tinted: false,
            title: l10n.remoteNoHosts,
            subtitle: l10n.remoteRelaySetupHelp,
          )
        else
          for (final h in account.hosts)
            _RelayRow(
              host: h,
              active: active == HostRef.relay(h.id),
              highlighted: highlightedHostId == h.id,
              onTap: h.online || active == HostRef.relay(h.id)
                  ? () => onUse(HostRef.relay(h.id, name: h.name))
                  : () => onOffline(h),
              onRemove: () => _removePairing(context, ref, h),
            ),
        if (ref.watch(relayPairingSupportProvider).value ?? false)
          SettingsTile(
            icon: AppIcons.qrCode,
            tinted: false,
            title: l10n.remotePairAddComputer,
            onTap: () => unawaited(onPair()),
          ),
      ],
    );
  }

  Future<void> _removePairing(BuildContext context, WidgetRef ref, RelayHost host) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.remotePairRemoveTitle),
        content: Text(l10n.remotePairRemoveBody(host.name)),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(l10n.commonCancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dialogContext).colorScheme.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.remotePairRemoveConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(relayAccountProvider.notifier).removePairing(host);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.remotePairRemoved)));
      }
    } on HostLinkError catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.remotePairRemoveFailed)));
      }
    }
  }

  Future<void> _renameSelf(BuildContext context, WidgetRef ref, RelayDeviceProfile device) async {
    final l10n = context.l10n;
    final controller = TextEditingController(text: device.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.remoteDeviceRenameTitle),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: InputDecoration(hintText: l10n.remoteDeviceRenameHint),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(l10n.commonCancel)),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
            child: Text(l10n.commonSave),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || name == device.name || !context.mounted) return;
    try {
      await ref.read(relayAccountProvider.notifier).renameSelf(name, expectedNameVersion: device.nameVersion);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.remoteDeviceRenamed)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.remoteDeviceRenameFailed)));
      }
    }
  }
}

class _RelayRow extends ConsumerWidget {
  const _RelayRow({
    required this.host,
    required this.active,
    required this.onTap,
    required this.onRemove,
    this.highlighted = false,
  });

  final RelayHost host;
  final bool active;
  final VoidCallback? onTap;
  final VoidCallback onRemove;
  final bool highlighted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final hostRef = HostRef.relay(host.id, name: host.name);
    final status = active ? ref.watch(hostLinkStatusProvider(hostRef)).value : null;
    final view = status == null ? HostStatusView.ofRelayHost(host) : HostStatusView.ofLink(status);
    final tile = SettingsTile(
      icon: hostKindIcon(HostKind.relay),
      tinted: false,
      title: host.name,
      subtitle: highlighted
          ? '${context.l10n.remotePairJustAdded} · ${host.sharedWithMe ? '${context.l10n.commonShare} · ' : ''}${host.subtitle}'
          : host.sharedWithMe
          ? '${context.l10n.commonShare} · ${host.subtitle}'
          : host.subtitle,
      onTap: onTap,
      value: KeyedSubtree(
        key: ValueKey('remote-status-${host.id}'),
        child: status?.isConnected == true
            ? Tooltip(
                message: context.l10n.remoteNetworkDetails,
                child: TextButton.icon(
                  key: ValueKey('remote-network-${host.id}'),
                  onPressed: () => showRemoteNetworkDetails(context, hostRef),
                  icon: const Icon(AppIcons.info, size: 16),
                  label: Text((status!.network?.path ?? status.path)?.label ?? context.l10n.remoteNetworkDetails),
                ),
              )
            : _HostState(view),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 20, child: active ? Icon(AppIcons.selected, size: 20, color: scheme.primary) : null),
          PopupMenuButton<String>(
            tooltip: context.l10n.remotePairRemove,
            onSelected: (_) => onRemove(),
            itemBuilder: (_) => [PopupMenuItem(value: 'remove', child: Text(context.l10n.remotePairRemove))],
          ),
        ],
      ),
      chevron: false,
    );
    return Semantics(
      key: ValueKey('remote-row-${host.id}'),
      selected: active,
      inMutuallyExclusiveGroup: true,
      child: highlighted
          ? DecoratedBox(
              decoration: ShapeDecoration(
                color: scheme.primary.withValues(alpha: 0.08),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: tile,
            )
          : tile,
    );
  }
}
