// 扫码配对电脑: the camera reads the code the computer's Remote plugin shows,
// the person confirms the computer, the phone shows an 8-digit code to type
// into the computer, and once the computer confirmed it the phone connects.
//
// The pairing code is shown only here: never logged, notified, copied or
// shared, and the phone never confirms for the computer.

import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' show formatPairingFingerprint;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../l10n/l10n.dart';
import '../../clipboard/paste_reader.dart';
import '../../remote/relay/relay_backend.dart';
import '../../windchat/windchat_auth.dart';
import '../../state/android_features.dart' show operatingSystemProvider;
import '../../state/hosts_state.dart';
import '../../remote/buddy_remote_grant.dart';
import '../../state/remote_pairing_state.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../windchat/windchat_login_page.dart';
import 'host_key_dialog.dart' show activateHost;
import 'relay_login_sheet.dart' show showSelfHostedLogin;

/// The live camera that reports the text of a QR code. Tests swap in a
/// stand-in (there is no camera there).
class PairingScannerCallbacks {
  const PairingScannerCallbacks({required this.onCode, required this.onImage, required this.onIssue});

  final ValueChanged<String> onCode;
  final ValueChanged<String> onImage;
  final void Function(PairingScanSource source, String outcome) onIssue;
}

typedef PairingScannerBuilder = Widget Function(BuildContext context, PairingScannerCallbacks callbacks);

final pairingScannerProvider = Provider<PairingScannerBuilder>((ref) {
  // HarmonyOS has no mobile_scanner: the system scan page reads the code there.
  if (ref.watch(operatingSystemProvider) == 'ohos') {
    return (context, callbacks) => _SystemScanner(callbacks: callbacks);
  }
  return (context, callbacks) => _CameraScanner(callbacks: callbacks);
});

/// Whether the current Remote Server pairs by scanning (the entry shows only
/// then).
final relayPairingSupportProvider = FutureProvider.autoDispose<bool>((ref) async {
  final backend = ref.watch(relayBackendProvider);
  if (!backend.available || backend is! RelayPairingBackend) return false;
  return (backend as RelayPairingBackend).supportsPairing();
});

class RemotePairingPage extends ConsumerStatefulWidget {
  const RemotePairingPage({super.key});

  static Route<RelayHost?> route() => MaterialPageRoute<RelayHost?>(builder: (_) => const RemotePairingPage());

  @override
  ConsumerState<RemotePairingPage> createState() => _RemotePairingPageState();
}

class _RemotePairingPageState extends ConsumerState<RemotePairingPage> {
  late final AppLifecycleListener _lifecycle;
  bool _finishing = false;
  bool _connecting = false;
  bool _popped = false;

  /// Paired, but switching to the computer failed: keep the paired state and
  /// offer to retry or open it from Remote hosts.
  bool _switchFailed = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => ref.read(remotePairingProvider.notifier).setPaused(true),
      onShow: () => ref.read(remotePairingProvider.notifier).setPaused(false),
    );
    const e2ePairUrl = String.fromEnvironment('BUDDY_REMOTE_E2E_PAIR_URL');
    if (e2ePairUrl.isNotEmpty) {
      unawaited(_autoScanForE2E(e2ePairUrl));
    }
  }

  Future<void> _autoScanForE2E(String url) async {
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200 && mounted) {
        await ref.read(remotePairingProvider.notifier).scanned(response.body.trim(), source: PairingScanSource.e2e);
      }
    } catch (_) {
      // The normal scanner remains available if the local E2E helper is down.
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Paired: refresh the account (this phone is signed in now) and connect.
  /// This is a post-pairing action: a failure keeps the paired card visible
  /// instead of turning the pairing itself into a failure.
  Future<void> _finish(RelayHost host) async {
    if (_finishing || _popped) return;
    _finishing = true;
    if (mounted) {
      setState(() {
        _connecting = true;
        _switchFailed = false;
      });
    }
    var ok = false;
    try {
      ref.invalidate(relayAccountProvider);
      try {
        await ref.read(relayAccountProvider.future);
      } catch (_) {}
      if (!mounted) return;
      ok = await activateHost(context, ref, HostRef.relay(host.id, name: host.name));
    } catch (_) {
      ok = false;
    } finally {
      _finishing = false;
      if (mounted) {
        setState(() => _connecting = false);
      }
    }
    if (!mounted) return;
    if (ok) {
      _openPairedHost(host);
    } else {
      setState(() => _switchFailed = true);
    }
  }

  void _openPairedHost(RelayHost host) {
    if (_popped) return;
    final navigator = Navigator.of(context);
    if (!navigator.mounted) return;
    _popped = true;
    navigator.pop(host);
  }

  Future<void> _pastePairingLink() async {
    final read = ref.read(pasteReaderProvider).begin();
    final result = await read.finish();
    if (!mounted) return;
    final notifier = ref.read(remotePairingProvider.notifier);
    final text = result.text?.trim();
    if (result.status == PasteStatus.text && text != null && text.isNotEmpty) {
      if (ref.read(remotePairingProvider).step != PairingStep.scanning) {
        notifier.restart();
      }
      await notifier.scanned(text, source: PairingScanSource.paste);
      return;
    }
    notifier.noteEntry(PairingScanSource.paste, result.status.name);
    final message =
        result.status == PasteStatus.empty || (result.status == PasteStatus.text && (text == null || text.isEmpty))
        ? context.l10n.remotePairPasteEmpty
        : pasteFailureText(result);
    if (message != null && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _retryFromImage() async {
    final result = await _pickAndReadPairingImage();
    if (!mounted) return;
    final notifier = ref.read(remotePairingProvider.notifier);
    if (result.outcome == 'scanned' && result.code != null) {
      if (ref.read(remotePairingProvider).step != PairingStep.scanning) {
        notifier.restart();
      }
      await notifier.scanned(result.code!, source: PairingScanSource.image);
      return;
    }
    notifier.noteEntry(PairingScanSource.image, result.outcome);
    final l10n = context.l10n;
    final message = switch (result.outcome) {
      'no_qr' => l10n.remotePairImageNoCode,
      'pick_failed' || 'decode_failed' => l10n.remotePairScannerFailed,
      _ => null,
    };
    if (message != null && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _copyDiagnostics(PairingFlowState flow) async {
    final report = flow.diagnostics.report(remoteServer: ref.read(relayServerProvider) ?? defaultRelayServer);
    await Clipboard.setData(ClipboardData(text: report));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.l10n.remotePairDiagnosticsCopied)));
  }

  Widget _scanStep() {
    final notifier = ref.read(remotePairingProvider.notifier);
    final source = ref.read(operatingSystemProvider) == 'ohos'
        ? PairingScanSource.systemScanner
        : PairingScanSource.camera;
    return _ScanStep(
      callbacks: PairingScannerCallbacks(
        onCode: (text) => unawaited(notifier.scanned(text, source: source)),
        onImage: (text) => unawaited(notifier.scanned(text, source: PairingScanSource.image)),
        onIssue: (source, outcome) {
          // A camera teardown can fail after the QR has already been delivered.
          // That is not a scan failure and must not replace the successful scan
          // diagnostics with `camera=failed`.
          if (ref.read(remotePairingProvider).step != PairingStep.scanning) return;
          notifier.noteEntry(source, outcome);
        },
      ),
      onPaste: () => unawaited(_pastePairingLink()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final flow = ref.watch(remotePairingProvider);
    final account = ref.watch(windChatAuthProvider).value;
    ref.listen(remotePairingProvider.select((s) => s.host), (_, host) {
      if (host != null) unawaited(_finish(host));
    });
    // A shown code stays even if the account state flickers.
    final gated =
        !((account?.signedIn ?? false) || BuddyRemoteGrantConfig.devToken.isNotEmpty) &&
        flow.step.index < PairingStep.claiming.index;
    final Widget body = gated
        ? const _WindChatGate()
        : switch (flow.step) {
            PairingStep.scanning => _scanStep(),
            PairingStep.resolving => _Busy(label: l10n.remotePairReading),
            PairingStep.confirming => _ConfirmStep(offer: flow.offer!),
            PairingStep.claiming => _Busy(label: l10n.remotePairClaiming),
            PairingStep.showingCode => _CodeStep(flow: flow),
            PairingStep.paired => _PairedStep(
              host: flow.host,
              connecting: _connecting,
              switchFailed: _switchFailed,
              onRetry: () => unawaited(_finish(flow.host!)),
              onOpen: () => _openPairedHost(flow.host!),
            ),
            PairingStep.failed => _FailedStep(
              error: flow.error!,
              diagnostics: flow.diagnostics,
              onImageRetry: _retryFromImage,
              onPaste: _pastePairingLink,
              onCopyDiagnostics: () => _copyDiagnostics(flow),
            ),
          };
    return AppPage.list(
      title: l10n.remotePairTitle,
      subtitle: Text(l10n.remotePairSubtitle),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: body),
        ),
      ],
    );
  }
}
// ── Pieces ──────────────────────────────────────────────────────────────────

String _fingerprintLines(String fingerprint) {
  final groups = formatPairingFingerprint(fingerprint).split(' ');
  return [for (var i = 0; i < groups.length; i += 4) groups.skip(i).take(4).join(' ')].join('\n');
}

Future<void> _changePairingServer(BuildContext context, WidgetRef ref) async {
  final changed = await showSelfHostedLogin(
    context,
    initialServer: ref.read(relayServerProvider) ?? defaultRelayServer,
    title: context.l10n.remoteChangeServer,
  );
  if (changed != null && context.mounted) {
    ref.read(remotePairingProvider.notifier).restart();
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.fromLTRB(18, 18, 18, 18)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => GlassSurface(
    tier: GlassTier.card,
    borderRadius: AppShape.radiusLg,
    child: Padding(padding: padding, child: child),
  );
}

class _Busy extends StatelessWidget {
  const _Busy({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => _Card(
    child: Row(
      children: [
        const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.2)),
        const SizedBox(width: 14),
        Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyLarge)),
      ],
    ),
  );
}

/// Pairing belongs to the signed-in WindChat identity. Only its stable user
/// id is attached to the claim as metadata; no token or password is sent to
/// the paired computer.
class _WindChatGate extends ConsumerWidget {
  const _WindChatGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.windChatPairNeedsLoginTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                context.l10n.windChatPairNeedsLoginBody,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () =>
              Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const WindChatLoginPage())),
          icon: const Icon(AppIcons.profile, size: 18),
          label: Text(context.l10n.windChatPairLoginAction),
        ),
      ],
    );
  }
}

class _ScanStep extends ConsumerWidget {
  const _ScanStep({required this.callbacks, required this.onPaste});

  final PairingScannerCallbacks callbacks;
  final VoidCallback onPaste;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: ClipRSuperellipse(
            borderRadius: AppShape.radiusLg,
            child: ref.watch(pairingScannerProvider)(context, callbacks),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          l10n.remotePairScanHint,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          key: const ValueKey('remote-pair-paste-link'),
          onPressed: onPaste,
          icon: const Icon(AppIcons.link, size: 18),
          label: Text(l10n.remotePairPasteLink),
        ),
        const SizedBox(height: 4),
        const _PairingServerCard(),
      ],
    );
  }
}

/// The Relay server this pairing attempt uses. It stays visible before a scan
/// and after a failure so a self-hosted server can be selected without having
/// to find a separate settings page.
class _PairingServerCard extends ConsumerWidget {
  const _PairingServerCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final server = ref.watch(relayServerProvider) ?? defaultRelayServer;
    return _Card(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(
        children: [
          Icon(AppIcons.cloud, size: 19, color: colors.textTertiary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.remoteCurrentServer, style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary)),
                const SizedBox(height: 2),
                Text(
                  server,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(size: 12.5, color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          TextButton(
            key: const ValueKey('remote-pair-change-server'),
            onPressed: () => unawaited(_changePairingServer(context, ref)),
            child: Text(l10n.remoteChangeServer),
          ),
        ],
      ),
    );
  }
}

/// "Is this your computer?" — the Server, the computer's name and the full
/// fingerprint the computer's Remote plugin shows.
class _ConfirmStep extends ConsumerWidget {
  const _ConfirmStep({required this.offer});

  final RelayPairingOffer offer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final notifier = ref.read(remotePairingProvider.notifier);
    final windChatUserId = ref.watch(windChatAuthProvider.select((a) => a.value?.user?.id));
    Widget fact(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: colors.textTertiary)),
          ),
          Expanded(
            child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(AppIcons.computer, size: 22, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(l10n.remotePairConfirmTitle, style: theme.textTheme.titleMedium)),
                ],
              ),
              const SizedBox(height: 14),
              fact(l10n.remotePairComputer, offer.hostName.isEmpty ? l10n.remoteHostFallback : offer.hostName),
              fact(l10n.remotePairServer, offer.server),
              const SizedBox(height: 2),
              Text(l10n.remotePairFingerprint, style: theme.textTheme.bodyMedium?.copyWith(color: colors.textTertiary)),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: ShapeDecoration(
                  color: colors.codeWellBg,
                  shape: Squircle.border(AppShape.md, side: BorderSide(color: colors.codeWellBorder, width: 0.5)),
                ),
                child: Text(
                  // Four groups a line: the same rows the computer shows, read one by one.
                  _fingerprintLines(offer.fingerprint),
                  style: AppType.mono(size: 13, color: colors.codeWellFg, height: 1.6),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                l10n.remotePairFingerprintHint,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => unawaited(notifier.confirm(deepseekUserId: windChatUserId)),
          child: Text(l10n.remotePairConfirm),
        ),
        const SizedBox(height: 4),
        TextButton(onPressed: notifier.restart, child: Text(l10n.remotePairNotThis)),
      ],
    );
  }
}

/// The code, digit by digit, until the computer submitted it.
class _CodeStep extends ConsumerStatefulWidget {
  const _CodeStep({required this.flow});

  final PairingFlowState flow;

  @override
  ConsumerState<_CodeStep> createState() => _CodeStepState();
}

class _CodeStepState extends ConsumerState<_CodeStep> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final session = widget.flow.session!;
    final left = session.codeExpiresAt.difference(DateTime.now());
    final expired = left.isNegative && !widget.flow.approved;
    final seconds = left.isNegative ? 0 : left.inSeconds;
    final countdown = '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    final digits = session.code.split('');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
          child: Column(
            children: [
              Text(l10n.remotePairCodeTitle, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              Semantics(
                label: l10n.remotePairCodeSemantics(digits.join(' ')),
                excludeSemantics: true,
                child: Row(
                  children: [
                    for (final (i, d) in digits.indexed) ...[
                      if (i == 4) const SizedBox(width: 10) else if (i > 0) const SizedBox(width: 5),
                      Expanded(child: _Digit(d)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                l10n.remotePairCodeHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.remotePairOneAttempt,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.warning, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (!expired) ...[
              const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                widget.flow.approved
                    ? l10n.remotePairApproved
                    : expired
                    ? l10n.remotePairCodeExpired
                    : l10n.remotePairWaiting(countdown),
                style: theme.textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (!widget.flow.approved)
          TextButton(
            onPressed: () => unawaited(ref.read(remotePairingProvider.notifier).cancel()),
            child: Text(l10n.commonCancel),
          ),
      ],
    );
  }
}

class _Digit extends StatelessWidget {
  const _Digit(this.digit);

  final String digit;

  @override
  Widget build(BuildContext context) {
    final colors = DshColors.of(context);
    return AspectRatio(
      aspectRatio: 0.78,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: colors.codeWellBg,
          shape: Squircle.border(AppShape.md, side: BorderSide(color: colors.codeWellBorder, width: 0.5)),
        ),
        child: Center(
          child: FittedBox(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Text(
                digit,
                style: AppType.mono(size: 28, weight: FontWeight.w600, color: colors.codeWellFg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The pairing itself succeeded. Switching to the computer is a separate
/// action: if it fails, the success card and the pinned Host stay available.
class _PairedStep extends StatelessWidget {
  const _PairedStep({
    required this.host,
    required this.connecting,
    required this.switchFailed,
    required this.onRetry,
    required this.onOpen,
  });

  final RelayHost? host;
  final bool connecting;
  final bool switchFailed;
  final VoidCallback onRetry;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final name = host?.name ?? l10n.remoteHostFallback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(AppIcons.success, size: 22, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(l10n.remotePairSuccessTitle(name), style: theme.textTheme.titleMedium)),
                ],
              ),
              const SizedBox(height: 10),
              if (connecting)
                Row(
                  children: [
                    const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        l10n.remotePairConnecting(name),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                )
              else
                Text(
                  switchFailed ? l10n.remotePairSwitchFailedBody : l10n.remotePairReadyBody,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: switchFailed ? colors.warning : theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (switchFailed) ...[
          FilledButton(onPressed: onRetry, child: Text(l10n.commonRetry)),
          const SizedBox(height: 4),
          TextButton(onPressed: onOpen, child: Text(l10n.remotePairOpenHost)),
        ] else if (!connecting) ...[
          TextButton(onPressed: onOpen, child: Text(l10n.remotePairOpenHost)),
        ],
      ],
    );
  }
}

class _FailedStep extends ConsumerWidget {
  const _FailedStep({
    required this.error,
    required this.diagnostics,
    required this.onImageRetry,
    required this.onPaste,
    required this.onCopyDiagnostics,
  });

  final RelayPairingError error;
  final PairingDiagnostics diagnostics;
  final Future<void> Function() onImageRetry;
  final Future<void> Function() onPaste;
  final Future<void> Function() onCopyDiagnostics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final notifier = ref.read(remotePairingProvider.notifier);
    final otherServer = error.kind == RelayPairingErrorKind.otherServer && error.server != null;
    final code = pairingErrorCode(error.detail);
    final server = ref.watch(relayServerProvider) ?? defaultRelayServer;
    final report = diagnostics.report(remoteServer: server);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(AppIcons.warning, size: 20, color: colors.danger),
                  const SizedBox(width: 10),
                  Expanded(child: Text(l10n.remotePairFailedTitle, style: theme.textTheme.titleMedium)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                otherServer ? l10n.remotePairOtherServerBody(error.server!) : error.message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              if (code != null) ...[
                const SizedBox(height: 10),
                SelectableText(
                  l10n.remotePairErrorCode(code),
                  style: AppType.mono(size: 11.5, color: colors.textTertiary),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Card(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.remotePairDiagnosticsTitle,
                style: theme.textTheme.labelMedium?.copyWith(color: colors.textTertiary),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: ShapeDecoration(
                  color: colors.codeWellBg,
                  shape: Squircle.border(AppShape.md, side: BorderSide(color: colors.codeWellBorder, width: 0.5)),
                ),
                child: SelectableText(report, style: AppType.mono(size: 11, color: colors.codeWellFg, height: 1.55)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const _PairingServerCard(),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => unawaited(onImageRetry()),
              icon: const Icon(AppIcons.gallery, size: 18),
              label: Text(l10n.remotePairFromImage),
            ),
            OutlinedButton.icon(
              onPressed: () => unawaited(onPaste()),
              icon: const Icon(AppIcons.link, size: 18),
              label: Text(l10n.remotePairPasteLink),
            ),
            OutlinedButton.icon(
              onPressed: () => unawaited(onCopyDiagnostics()),
              icon: const Icon(AppIcons.copy, size: 18),
              label: Text(l10n.remotePairCopyDiagnostics),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (otherServer) ...[
          FilledButton(
            onPressed: () => unawaited(notifier.switchServerAndRetry()),
            child: Text(l10n.remotePairSwitchServer),
          ),
          const SizedBox(height: 4),
          TextButton(onPressed: notifier.restart, child: Text(l10n.remotePairScanAgain)),
        ] else
          FilledButton(onPressed: notifier.restart, child: Text(l10n.remotePairScanAgain)),
      ],
    );
  }
}
// ── The camera ──────────────────────────────────────────────────────────────

class _ImagePairingResult {
  const _ImagePairingResult(this.outcome, {this.code});
  final String outcome;
  final String? code;
}

/// Photo input used by the failure-page retry action, where no live camera
/// widget is mounted. The live camera uses its own controller so its original
/// initialization and disposal rules stay intact.
Future<_ImagePairingResult> _pickAndReadPairingImage() async {
  final XFile? picked;
  try {
    picked = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
  } catch (_) {
    return const _ImagePairingResult('pick_failed');
  }
  if (picked == null) return const _ImagePairingResult('cancelled');
  MobileScannerController? controller;
  try {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await const MethodChannel('dsh/app').invokeMethod<void>('initializePairingScanner');
    }
    controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
    final capture = await controller.analyzeImage(picked.path, formats: const [BarcodeFormat.qrCode]);
    for (final barcode in capture?.barcodes ?? const <Barcode>[]) {
      final text = barcode.rawValue;
      if (text != null && text.isNotEmpty) {
        return _ImagePairingResult('scanned', code: text);
      }
    }
    return const _ImagePairingResult('no_qr');
  } catch (_) {
    return const _ImagePairingResult('decode_failed');
  } finally {
    try {
      await controller?.dispose();
    } catch (_) {
      // The decoding result is already known; cleanup cannot change it.
    }
  }
}

class _CameraScanner extends StatefulWidget {
  const _CameraScanner({required this.callbacks});

  final PairingScannerCallbacks callbacks;

  @override
  State<_CameraScanner> createState() => _CameraScannerState();
}

class _CameraScannerState extends State<_CameraScanner> {
  final _controller = MobileScannerController(
    // This widget owns the lifecycle callbacks. Starting the controller here,
    // through a serialized queue, avoids mobile_scanner's auto-start racing a
    // camera permission or app-lifecycle transition on iOS.
    autoStart: false,
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _reported = false;
  bool _disposed = false;
  bool _cameraIssueReported = false;
  bool _initializationIssueReported = false;
  bool _initializationReady = false;
  bool _initialCameraStartScheduled = false;
  bool _cameraShouldRun = true;
  Future<void> _cameraOperations = Future<void>.value();
  late final Future<void> _initialization;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Android disables ML Kit's eager provider for OCR privacy. Both the camera
    // and photo decoder need the shared SDK before mobile_scanner uses it.
    _initialization = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? const MethodChannel('dsh/app').invokeMethod<void>('initializePairingScanner')
        : Future<void>.value();
    unawaited(
      _initialization.then<void>(
        (_) => _initializationReady = true,
        onError: (Object _) {
          if (_disposed || !mounted || _initializationIssueReported) return;
          _initializationIssueReported = true;
          _reportCameraIssue('unavailable');
        },
      ),
    );
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    _cameraShouldRun = lifecycleState == null || lifecycleState == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycleStateChanged);
  }

  void _onLifecycleStateChanged(AppLifecycleState state) {
    final shouldRun = state == AppLifecycleState.resumed;
    if (_cameraShouldRun == shouldRun) return;
    _cameraShouldRun = shouldRun;
    _queueCameraOperation();
  }

  void _scheduleInitialCameraStart() {
    if (_initialCameraStartScheduled || _disposed) return;
    _initialCameraStartScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _disposed) return;
      _queueCameraOperation();
    });
  }

  void _queueCameraOperation() {
    if (_disposed) return;
    _cameraOperations = _cameraOperations.then((_) => _applyCameraState()).catchError((Object _) {
      // MobileScanner normally exposes start failures through errorBuilder.
      // This only catches an unexpected lifecycle operation failure.
      _reportCameraIssue('failed');
    });
  }

  Future<void> _applyCameraState() async {
    if (_disposed || _reported || !mounted || !_initializationReady) return;
    if (!_cameraShouldRun) {
      await _controller.stop();
      return;
    }
    final camera = _controller.value;
    if (!camera.isRunning && !camera.isStarting) {
      await _controller.start();
    }
  }

  void _reportCameraIssue(String outcome) {
    if (_disposed || !mounted || _reported || _cameraIssueReported) return;
    _cameraIssueReported = true;
    widget.callbacks.onIssue(PairingScanSource.camera, outcome);
  }

  void _queueCameraIssue(String outcome) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _reportCameraIssue(outcome));
  }

  @override
  void dispose() {
    _disposed = true;
    _lifecycle.dispose();
    unawaited(
      _cameraOperations.then((_) => _controller.dispose()).catchError((Object _) {
        // The page is already gone; there is nothing left to report.
      }),
    );
    super.dispose();
  }

  void _report(BarcodeCapture capture) {
    if (!mounted || _reported) return;
    for (final code in capture.barcodes) {
      final text = code.rawValue;
      if (text == null || text.isEmpty) continue;
      _reported = true;
      widget.callbacks.onCode(text);
      return;
    }
  }

  /// A screenshot of the code instead of the camera (no camera permission).
  Future<void> _fromImage() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final XFile? picked;
    try {
      picked = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    } catch (_) {
      widget.callbacks.onIssue(PairingScanSource.image, 'pick_failed');
      messenger?.showSnackBar(SnackBar(content: Text(l10n.remotePairImageNoCode)));
      return;
    }
    if (picked == null) {
      widget.callbacks.onIssue(PairingScanSource.image, 'cancelled');
      return;
    }
    if (!mounted) return;
    BarcodeCapture? capture;
    try {
      await _initialization;
      if (!mounted) return;
      capture = await _controller.analyzeImage(picked.path, formats: const [BarcodeFormat.qrCode]);
    } catch (_) {
      widget.callbacks.onIssue(PairingScanSource.image, 'decode_failed');
      if (mounted) messenger?.showSnackBar(SnackBar(content: Text(l10n.remotePairScannerFailed)));
      return;
    }
    if (!mounted) return;
    if (capture == null || capture.barcodes.every((b) => (b.rawValue ?? '').isEmpty)) {
      widget.callbacks.onIssue(PairingScanSource.image, 'no_qr');
      messenger?.showSnackBar(SnackBar(content: Text(l10n.remotePairImageNoCode)));
      return;
    }
    for (final barcode in capture.barcodes) {
      final text = barcode.rawValue;
      if (text == null || text.isEmpty) continue;
      widget.callbacks.onImage(text);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Stack(
      fit: StackFit.expand,
      children: [
        FutureBuilder<void>(
          future: _initialization,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return _CameraUnavailable(message: l10n.remotePairScannerFailed);
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            _scheduleInitialCameraStart();
            return MobileScanner(
              controller: _controller,
              useAppLifecycleState: false,
              onDetect: _report,
              errorBuilder: (context, error) {
                if (!_reported && !_disposed && !_cameraIssueReported) {
                  _queueCameraIssue(
                    error.errorCode == MobileScannerErrorCode.permissionDenied
                        ? 'permission_denied'
                        : 'failed:${error.errorCode.name}',
                  );
                }
                return _CameraUnavailable(
                  message: error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? l10n.remotePairCameraDenied
                      : l10n.remotePairCameraFailed,
                );
              },
            );
          },
        ),
        const IgnorePointer(child: CustomPaint(painter: _FramePainter())),
        Positioned(
          right: 10,
          bottom: 10,
          child: Material(
            color: Colors.black.withValues(alpha: 0.45),
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => unawaited(_fromImage()),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(AppIcons.gallery, size: 16, color: Colors.white),
                    const SizedBox(width: 6),
                    Text(l10n.remotePairFromImage, style: const TextStyle(color: Colors.white, fontSize: 13)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// HarmonyOS: a button that opens the system scan page (Scan Kit, through
/// `dsh/app.scanQrCode`). That page owns the camera and has its own album entry,
/// so there is no camera permission and no 从相册识别 here. Closing it does nothing.
class _SystemScanner extends StatefulWidget {
  const _SystemScanner({required this.callbacks});

  final PairingScannerCallbacks callbacks;

  @override
  State<_SystemScanner> createState() => _SystemScannerState();
}

class _SystemScannerState extends State<_SystemScanner> {
  static const _app = MethodChannel('dsh/app');
  bool _scanning = false;
  bool _failed = false;

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _failed = false;
    });
    String? text;
    var failed = false;
    var busy = false;
    try {
      text = await _app.invokeMethod<String>('scanQrCode');
    } on PlatformException catch (e) {
      // 'busy': a scan page is already open and will answer for itself.
      busy = e.code == 'busy';
      failed = !busy;
    } on MissingPluginException {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _failed = failed;
    });
    if (text != null && text.isNotEmpty) {
      widget.callbacks.onCode(text);
    } else if (failed) {
      widget.callbacks.onIssue(PairingScanSource.systemScanner, 'unavailable');
    } else if (busy) {
      widget.callbacks.onIssue(PairingScanSource.systemScanner, 'busy');
    } else {
      widget.callbacks.onIssue(PairingScanSource.systemScanner, 'cancelled');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    return ColoredBox(
      color: colors.codeWellBg,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton.icon(
                onPressed: _scanning ? null : () => unawaited(_scan()),
                style: FilledButton.styleFrom(minimumSize: const Size(168, 56), textStyle: theme.textTheme.titleMedium),
                icon: const Icon(AppIcons.qrCode, size: 24),
                label: Text(l10n.remotePairSystemScan),
              ),
              const SizedBox(height: 16),
              Text(
                _failed ? l10n.remotePairScannerFailed : l10n.remotePairSystemScanHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: _failed ? colors.danger : theme.colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CameraUnavailable extends StatelessWidget {
  const _CameraUnavailable({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = DshColors.of(context);
    return ColoredBox(
      color: colors.codeWellBg,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.qrCode, size: 36, color: colors.textTertiary),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Four corner brackets around the middle of the preview.
class _FramePainter extends CustomPainter {
  const _FramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide * 0.64;
    final rect = Rect.fromCenter(center: size.center(Offset.zero), width: side, height: side);
    final arm = side * 0.16;
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final (corner, dx, dy) in [
      (rect.topLeft, 1.0, 1.0),
      (rect.topRight, -1.0, 1.0),
      (rect.bottomLeft, 1.0, -1.0),
      (rect.bottomRight, -1.0, -1.0),
    ]) {
      canvas
        ..drawLine(corner, corner.translate(arm * dx, 0), paint)
        ..drawLine(corner, corner.translate(0, arm * dy), paint);
    }
  }

  @override
  bool shouldRepaint(_FramePainter oldDelegate) => false;
}
