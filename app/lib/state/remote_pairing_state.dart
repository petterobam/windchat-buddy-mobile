// 扫码配对电脑 (Remote device pairing v1), the phone's side: scan the code the
// computer's Remote plugin shows, confirm it is that computer, show the 8-digit
// code the person types into the computer, wait, then connect.
//
// The phone never confirms for the computer, and the code has one attempt:
// a wrong one on the computer ends the session and the scan starts over.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../remote/relay/relay_backend.dart';
import '../windchat/mobile_product_state.dart';
import 'app_info.dart';
import 'hosts_state.dart';
import 'read_list_epoch.dart';

enum PairingStep {
  /// The camera (or a pasted link) is looking for a code.
  scanning,

  /// Asking the Server what the code points at (nothing claimed yet).
  resolving,

  /// Showing the computer and Server for the person to confirm.
  confirming,

  /// Claiming the session with this phone's identity.
  claiming,

  /// Showing the code until the computer submitted it.
  showingCode,

  /// Paired: [PairingFlowState.host] is the computer. Switching to it is a
  /// separate page action and cannot turn this success back into a scan.
  paired,
  failed,
}

/// Which input produced a pairing code. Used only for non-secret diagnostics.
enum PairingScanSource {
  camera('camera'),
  image('image'),
  systemScanner('system_scanner'),
  paste('paste'),
  e2e('e2e'),
  unknown('unknown');

  const PairingScanSource(this.wire);
  final String wire;
}

/// Safe, copyable pairing diagnostics. It never stores the scanned code, QR
/// ticket, verification code, token or identity key.
@immutable
class PairingDiagnostics {
  const PairingDiagnostics({
    this.scanBytes,
    this.scanOrigin,
    this.fragmentTicket = false,
    this.scanSource,
    this.entryResults = const {},
    this.errorCode,
  });

  final int? scanBytes;
  final String? scanOrigin;
  final bool fragmentTicket;
  final PairingScanSource? scanSource;
  final Map<PairingScanSource, String> entryResults;
  final String? errorCode;

  PairingDiagnostics withScan(String text, PairingScanSource source) {
    final summary = _describeScan(text);
    return PairingDiagnostics(
      scanBytes: summary.bytes,
      scanOrigin: summary.origin,
      fragmentTicket: summary.fragmentTicket,
      scanSource: source,
      // A successful decode supersedes an earlier transient issue from the
      // same input (for example, a camera that recovered before reading the
      // code). Keep other inputs' history for support diagnostics.
      entryResults: {...entryResults}..remove(source),
      errorCode: null,
    );
  }

  PairingDiagnostics withEntry(PairingScanSource source, String outcome) => PairingDiagnostics(
    scanBytes: scanBytes,
    scanOrigin: scanOrigin,
    fragmentTicket: fragmentTicket,
    scanSource: scanSource,
    entryResults: {...entryResults, source: outcome},
    errorCode: errorCode,
  );

  PairingDiagnostics withError(String? code) => PairingDiagnostics(
    scanBytes: scanBytes,
    scanOrigin: scanOrigin,
    fragmentTicket: fragmentTicket,
    scanSource: scanSource,
    entryResults: entryResults,
    errorCode: code,
  );

  String report({required String remoteServer}) {
    final entries = entryResults.entries.toList()..sort((a, b) => a.key.index.compareTo(b.key.index));
    return [
      '有风 Buddy pairing diagnostics',
      'app=${AppInfo.version}',
      'build=${AppInfo.buildNumber}',
      'remoteServer=$remoteServer',
      if (scanBytes != null) 'scanBytes=$scanBytes',
      if (scanOrigin != null) 'scanOrigin=$scanOrigin',
      if (scanSource != null) 'scanSource=${scanSource!.wire}',
      if (scanBytes != null) 'fragmentTicket=$fragmentTicket',
      if (errorCode != null) 'errorCode=$errorCode',
      ...entries.map((entry) => '${entry.key.wire}=${entry.value}'),
    ].join('\n');
  }
}

({int bytes, String? origin, bool fragmentTicket}) _describeScan(String text) {
  final uri = Uri.tryParse(text.trim());
  String? origin;
  var fragmentTicket = false;
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty) {
    origin = uri.origin;
    fragmentTicket = uri.fragment.startsWith('v1.');
  } else if (text.trimLeft().startsWith('{')) {
    try {
      final decoded = jsonDecode(text);
      final serverUrl = decoded is Map ? decoded['serverUrl'] : null;
      if (serverUrl is String) {
        final server = Uri.tryParse(serverUrl);
        if (server != null && (server.scheme == 'http' || server.scheme == 'https') && server.host.isNotEmpty) {
          origin = server.origin;
        }
      }
    } catch (_) {
      // Invalid legacy payloads still produce a byte count and source result.
    }
  }
  return (bytes: utf8.encode(text).length, origin: origin, fragmentTicket: fragmentTicket);
}

/// Extracts the stable protocol code from a [RelayPairingError.detail] string.
String? pairingErrorCode(String? detail) {
  if (detail == null) return null;
  return RegExp(r'^[A-Z][A-Z0-9_]{2,79}').firstMatch(detail)?.group(0);
}

@immutable
class PairingFlowState {
  const PairingFlowState({
    this.step = PairingStep.scanning,
    this.offer,
    this.session,
    this.approved = false,
    this.host,
    this.error,
    this.diagnostics = const PairingDiagnostics(),
  });

  final PairingStep step;
  final RelayPairingOffer? offer;

  /// Holds the code while [step] is [PairingStep.showingCode].
  final RelayPairingSession? session;

  /// The computer submitted the right code; the Server is finishing.
  final bool approved;
  final RelayHost? host;
  final RelayPairingError? error;
  final PairingDiagnostics diagnostics;
}

final remotePairingProvider = NotifierProvider.autoDispose<PairingFlowController, PairingFlowState>(
  PairingFlowController.new,
);

class PairingFlowController extends Notifier<PairingFlowState> {
  /// Bumped by every new attempt; late results of an older one are dropped.
  int _epoch = 0;

  /// The scanned text, kept in memory only to retry it after a Server
  /// switch (it holds the ticket secret).
  String? _scanned;
  StreamSubscription<RelayPairingPhase>? _phases;

  /// The session whose code is on screen (lifecycle callbacks cannot read
  /// [state]).
  RelayPairingSession? _shown;

  /// The app is in the background; a session claimed meanwhile starts paused.
  bool _paused = false;

  @override
  PairingFlowState build() {
    ref.onDispose(() {
      _epoch++;
      _scanned = null;
      unawaited(_phases?.cancel());
      final shown = _shown;
      _shown = null;
      if (shown != null) unawaited(shown.cancel());
    });
    return const PairingFlowState();
  }

  RelayPairingBackend? get _backend {
    final backend = ref.read(relayBackendProvider);
    return backend is RelayPairingBackend ? backend as RelayPairingBackend : null;
  }

  bool _current(int epoch) => ref.mounted && epoch == _epoch;

  void _fail(int epoch, Object error, {PairingDiagnostics? diagnostics}) {
    if (!_current(epoch)) return;
    _shown = null;
    final e = error is RelayPairingError
        ? error
        : RelayPairingError(RelayPairingErrorKind.other, appL10n.remotePairErrFailed, detail: '$error');
    final code = pairingErrorCode(e.detail);
    var next = (diagnostics ?? state.diagnostics).withError(code);
    final source = next.scanSource;
    if (source != null) {
      next = next.withEntry(source, code == null ? 'failed' : 'failed:$code');
    }
    state = PairingFlowState(step: PairingStep.failed, offer: state.offer, diagnostics: next, error: e);
  }

  /// Records a non-secret outcome from one scan input.
  void noteEntry(PairingScanSource source, String outcome) {
    if (!ref.mounted) return;
    state = PairingFlowState(
      step: state.step,
      offer: state.offer,
      session: state.session,
      approved: state.approved,
      host: state.host,
      error: state.error,
      diagnostics: state.diagnostics.withEntry(source, outcome),
    );
  }

  /// A code was read (camera, image or paste). Ignored unless scanning.
  Future<void> scanned(String text, {PairingScanSource source = PairingScanSource.unknown}) async {
    if (state.step != PairingStep.scanning) return;
    final backend = _backend;
    final epoch = ++_epoch;
    if (backend == null) {
      final diagnostics = state.diagnostics.withScan(text, source).withEntry(source, 'unsupported');
      return _fail(
        epoch,
        RelayPairingError(RelayPairingErrorKind.unsupported, appL10n.remotePairErrUnsupported),
        diagnostics: diagnostics,
      );
    }
    _scanned = text;
    final diagnostics = state.diagnostics.withScan(text, source).withEntry(source, 'scanning');
    ref.read(mobileAnalyticsProvider.notifier).track('mobile.pairing_scan_started');
    state = PairingFlowState(step: PairingStep.resolving, diagnostics: diagnostics);
    try {
      final offer = await backend.resolvePairing(text);
      if (!_current(epoch)) return;
      state = PairingFlowState(
        step: PairingStep.confirming,
        offer: offer,
        diagnostics: diagnostics.withEntry(source, 'resolved'),
      );
    } catch (e) {
      ref
          .read(mobileAnalyticsProvider.notifier)
          .track('mobile.pairing_scan_failed', status: 'failed', errorCode: 'SCAN_RESOLVE');
      _fail(epoch, e, diagnostics: diagnostics.withEntry(source, 'resolve_failed'));
    }
  }

  /// The code is for another Server and the person agreed to switch to it:
  /// switch, then resolve the same code there.
  Future<void> switchServerAndRetry() async {
    final server = state.error?.server;
    final text = _scanned;
    if (state.step != PairingStep.failed || server == null || text == null) return;
    final epoch = ++_epoch;
    final source = state.diagnostics.scanSource ?? PairingScanSource.unknown;
    final diagnostics = state.diagnostics.withEntry(source, 'switching_server');
    state = PairingFlowState(step: PairingStep.resolving, diagnostics: diagnostics);
    try {
      await ref.read(relayServerProvider.notifier).useServer(server);
    } catch (e) {
      return _fail(
        epoch,
        RelayPairingError(RelayPairingErrorKind.other, appL10n.remoteErrInvalidServer),
        diagnostics: diagnostics,
      );
    }
    if (!_current(epoch)) return;
    state = PairingFlowState(diagnostics: diagnostics);
    await scanned(text, source: source);
  }

  /// The person confirmed the computer: claim and show the code.
  /// [deepseekUserId] is the signed-in DeepSeek account's id (unverified
  /// metadata; never credentials).
  Future<void> confirm({String? deepseekUserId}) async {
    final offer = state.offer;
    final backend = _backend;
    if (state.step != PairingStep.confirming || offer == null || backend == null) return;
    final epoch = ++_epoch;
    final source = state.diagnostics.scanSource ?? PairingScanSource.unknown;
    final diagnostics = state.diagnostics.withEntry(source, 'claiming');
    state = PairingFlowState(step: PairingStep.claiming, offer: offer, diagnostics: diagnostics);
    // Pairing may sign this phone in: retire reads tied to the old sign-in,
    // as the other sign-in paths do.
    ref.read(readListCredentialEpochProvider.notifier).advance();
    final RelayPairingSession session;
    try {
      session = await backend.claimPairing(offer, deepseekUserId: deepseekUserId);
    } catch (e) {
      ref.read(mobileAnalyticsProvider.notifier).track('mobile.pairing_failed', status: 'failed', errorCode: 'CLAIM');
      return _fail(epoch, e, diagnostics: diagnostics.withEntry(source, 'claim_failed'));
    }
    if (!_current(epoch)) {
      // Nobody waits for this one: its cancellation error is expected.
      session.completed.ignore();
      unawaited(session.cancel());
      return;
    }
    _scanned = null;
    _shown = session;
    if (_paused) session.paused = true;
    final shownDiagnostics = diagnostics.withEntry(source, 'claimed');
    state = PairingFlowState(
      step: PairingStep.showingCode,
      offer: offer,
      session: session,
      diagnostics: shownDiagnostics,
    );
    await _phases?.cancel();
    _phases = session.phases.listen((phase) {
      if (!_current(epoch) || state.step != PairingStep.showingCode) return;
      state = PairingFlowState(
        step: PairingStep.showingCode,
        offer: offer,
        session: session,
        approved: phase == RelayPairingPhase.approved,
        diagnostics: shownDiagnostics,
      );
    });
    try {
      final host = await session.completed;
      if (!_current(epoch)) return;
      _shown = null;
      state = PairingFlowState(
        step: PairingStep.paired,
        offer: offer,
        host: host,
        diagnostics: shownDiagnostics.withEntry(source, 'paired'),
      );
      ref
          .read(mobileAnalyticsProvider.notifier)
          .track('mobile.pairing_succeeded', attributes: {'host_platform': host.platform ?? ''});
    } catch (e) {
      if (!_current(epoch)) return;
      _fail(epoch, e, diagnostics: shownDiagnostics);
    }
  }

  /// Back to the camera; a shown code is given up (the Server is told).
  void restart() {
    final shown = _shown;
    _shown = null;
    _epoch++;
    _scanned = null;
    unawaited(_phases?.cancel());
    _phases = null;
    if (shown != null) unawaited(shown.cancel());
    state = PairingFlowState(diagnostics: PairingDiagnostics(entryResults: state.diagnostics.entryResults));
  }

  /// Gives up a shown code (the Server is told) and ends in [PairingStep.failed].
  Future<void> cancel() async {
    final shown = _shown;
    if (shown == null) return;
    await shown.cancel();
  }

  /// The app went to the background (or came back): pause polling.
  void setPaused(bool paused) {
    _paused = paused;
    _shown?.paused = paused;
  }
}
