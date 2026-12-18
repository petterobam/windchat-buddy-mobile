import 'dart:async';
import 'dart:convert';

import 'package:dsh_app/remote/relay/relay_backend.dart';
import 'package:dsh_app/state/app_info.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/remote_pairing_state.dart';
import 'package:dsh_app/ui/remote/pairing_page.dart';
import 'package:dsh_app/windchat/windchat_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/support/harness.dart';

const _code = 'https://dsh.r2049.cn/pair#v1.AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
const _fingerprint = '0f1e2d3c4b5a69788796a5b4c3d2e1f00f1e2d3c4b5a69788796a5b4c3d2e1f0';

/// The pairing half of the Remote backend, scripted by the test.
class _Backend extends UnavailableRelayBackend implements RelayPairingBackend {
  _Backend();

  final resolved = <String>[];
  final claims = <String?>[];
  Object? resolveError;
  final phases = StreamController<RelayPairingPhase>.broadcast();
  final completed = Completer<RelayHost>();
  var cancels = 0;
  final paused = <bool>[];

  @override
  bool get available => true;

  @override
  String get serverLabel => 'dsh.r2049.cn';

  @override
  Future<bool> supportsPairing() async => true;

  @override
  Future<RelayPairingOffer> resolvePairing(String scanned) async {
    resolved.add(scanned);
    if (resolveError case final e?) throw e;
    return const RelayPairingOffer(
      server: 'https://dsh.r2049.cn',
      hostName: 'Studio Mac',
      hostPlatform: 'desktop',
      fingerprint: _fingerprint,
      token: Object(),
    );
  }

  @override
  Future<RelayPairingSession> claimPairing(
    RelayPairingOffer offer, {
    String? deepseekUserId,
    PairingGrantProvider? grantProvider,
  }) async {
    claims.add(deepseekUserId);
    return RelayPairingSession(
      code: '00123456',
      codeExpiresAt: DateTime.now().add(const Duration(minutes: 3)),
      phases: phases.stream,
      completed: completed.future,
      onPause: paused.add,
      onCancel: () async {
        cancels++;
        if (!completed.isCompleted) {
          completed.completeError(const RelayPairingError(RelayPairingErrorKind.cancelled, '配对已取消'));
        }
      },
    );
  }
}

class _FixedWindChatAuth extends WindChatAuthController {
  _FixedWindChatAuth(this.auth);

  final WindChatAuthState auth;

  @override
  Future<WindChatAuthState> build() async => auth;
}

class _PairingLauncher extends StatelessWidget {
  const _PairingLauncher({required this.onResult});

  final ValueChanged<RelayHost?> onResult;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () async {
          final result = await Navigator.of(context).push(RemotePairingPage.route());
          onResult(result);
        },
        child: const Text('open pairing'),
      ),
    ),
  );
}

const _signedIn = WindChatAuthState(
  user: WindChatUser(id: 'windchat-42', nickname: 'Chimney'),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('flow', () {
    late _Backend backend;
    late ProviderContainer container;
    PairingFlowState state() => container.read(remotePairingProvider);
    PairingFlowController flow() => container.read(remotePairingProvider.notifier);

    setUp(() {
      backend = _Backend();
      container = ProviderContainer(overrides: [relayBackendProvider.overrideWithValue(backend)]);
      addTearDown(container.dispose);
      // Keep the auto-dispose flow alive for the whole test.
      container.listen(remotePairingProvider, (_, _) {}, fireImmediately: true);
    });

    test('scan, confirm, code, approved, done', () async {
      await flow().scanned(_code);
      expect(state().step, PairingStep.confirming);
      expect(state().offer!.hostName, 'Studio Mac');
      expect(backend.claims, isEmpty, reason: 'nothing is claimed before the person confirms');

      unawaited(flow().confirm(deepseekUserId: 'ds-user-42'));
      await pumpEventQueue();
      expect(backend.claims, ['ds-user-42']);
      expect(state().step, PairingStep.showingCode);
      expect(state().session!.code, '00123456');

      flow().setPaused(true);
      flow().setPaused(false);
      expect(backend.paused, [true, false]);

      backend.phases.add(RelayPairingPhase.approved);
      await pumpEventQueue();
      expect(state().approved, isTrue);

      backend.completed.complete(const RelayHost(id: 'host-1', name: 'Studio Mac', online: true));
      await pumpEventQueue();
      expect(state().step, PairingStep.paired);
      expect(state().host!.id, 'host-1');
      expect(state().session, isNull, reason: 'the code is gone once paired');
    });

    test('diagnostics record safe scan metadata and never the code or ticket', () async {
      await flow().scanned(_code, source: PairingScanSource.image);
      final diagnostics = state().diagnostics;
      expect(diagnostics.scanBytes, utf8.encode(_code).length);
      expect(diagnostics.scanOrigin, 'https://dsh.r2049.cn');
      expect(diagnostics.fragmentTicket, isTrue);
      expect(diagnostics.scanSource, PairingScanSource.image);
      expect(diagnostics.entryResults[PairingScanSource.image], 'resolved');

      final report = diagnostics.report(remoteServer: 'https://dsh.r2049.cn');
      expect(report, contains('app=${AppInfo.version}'));
      expect(report, contains('build=${AppInfo.buildNumber}'));
      expect(report, contains('remoteServer=https://dsh.r2049.cn'));
      expect(report, contains('scanBytes=${utf8.encode(_code).length}'));
      expect(report, contains('scanOrigin=https://dsh.r2049.cn'));
      expect(report, contains('fragmentTicket=true'));
      expect(report, contains('image=resolved'));
      expect(report, isNot(contains('AAECAwQFBgc')));
      expect(report, isNot(contains('00123456')));

      flow().noteEntry(PairingScanSource.camera, 'permission_denied');
      expect(state().diagnostics.entryResults[PairingScanSource.camera], 'permission_denied');
    });

    test('a successful scan clears a transient issue from the same input', () async {
      flow().noteEntry(PairingScanSource.camera, 'failed');
      expect(state().diagnostics.entryResults[PairingScanSource.camera], 'failed');

      await flow().scanned(_code, source: PairingScanSource.camera);
      expect(state().step, PairingStep.confirming);
      expect(state().diagnostics.entryResults[PairingScanSource.camera], 'resolved');
      expect(state().diagnostics.report(remoteServer: 'https://dsh.r2049.cn'), isNot(contains('camera=failed')));
    });

    test('a resolve failure records the protocol code without the scanned secret', () async {
      backend.resolveError = const RelayPairingError(
        RelayPairingErrorKind.invalidCode,
        'invalid code',
        detail: 'PAIRING_SCAN_INVALID: This is not a pairing code.',
      );
      await flow().scanned(_code, source: PairingScanSource.paste);
      expect(state().step, PairingStep.failed);
      expect(state().diagnostics.errorCode, 'PAIRING_SCAN_INVALID');
      expect(state().diagnostics.entryResults[PairingScanSource.paste], 'failed:PAIRING_SCAN_INVALID');
      final report = state().diagnostics.report(remoteServer: 'https://dsh.r2049.cn');
      expect(report, contains('errorCode=PAIRING_SCAN_INVALID'));
      expect(report, isNot(contains('AAECAwQFBgc')));
    });

    test('a code claimed while the app is in the background starts paused', () async {
      await flow().scanned(_code);
      flow().setPaused(true);
      unawaited(flow().confirm());
      await pumpEventQueue();
      expect(state().step, PairingStep.showingCode);
      expect(backend.paused, [true]);
      flow().setPaused(false);
      expect(backend.paused, [true, false]);
    });

    test('a second code while one is being read is ignored', () async {
      final first = flow().scanned(_code);
      await flow().scanned('$_code#again');
      await first;
      expect(backend.resolved, [_code]);
    });

    test('a wrong code on the computer ends in a failure that needs a new code', () async {
      await flow().scanned(_code);
      unawaited(flow().confirm());
      await pumpEventQueue();
      backend.completed.completeError(const RelayPairingError(RelayPairingErrorKind.codeRejected, '电脑上输入的验证码不对'));
      await pumpEventQueue();
      expect(state().step, PairingStep.failed);
      expect(state().error!.needsNewCode, isTrue);
      expect(state().session, isNull);
    });

    test('scanning again gives up a shown code and tells the Server', () async {
      await flow().scanned(_code);
      unawaited(flow().confirm());
      await pumpEventQueue();
      flow().restart();
      await pumpEventQueue();
      expect(backend.cancels, 1);
      expect(state().step, PairingStep.scanning);
    });

    test('a code for another Server switches only when asked, then reads the same code there', () async {
      backend.resolveError = const RelayPairingError(
        RelayPairingErrorKind.otherServer,
        'other',
        server: 'https://relay.example.com',
      );
      await flow().scanned(_code);
      expect(state().step, PairingStep.failed);
      expect(state().error!.server, 'https://relay.example.com');
      expect(container.read(relayServerProvider), isNull, reason: 'nothing switched yet');

      backend.resolveError = null;
      await flow().switchServerAndRetry();
      expect(container.read(relayServerProvider), 'https://relay.example.com');
      expect(backend.resolved, [_code, _code]);
      expect(state().step, PairingStep.confirming);
    });

    test('leaving the page gives up a shown code', () async {
      final scoped = ProviderContainer(overrides: [relayBackendProvider.overrideWithValue(backend)]);
      final sub = scoped.listen(remotePairingProvider, (_, _) {});
      await scoped.read(remotePairingProvider.notifier).scanned(_code);
      unawaited(scoped.read(remotePairingProvider.notifier).confirm());
      await pumpEventQueue();
      sub.close();
      await pumpEventQueue();
      scoped.dispose();
      expect(backend.cancels, 1);
    });
  });

  group('page', () {
    Widget app(_Backend backend, {WindChatAuthState account = _signedIn}) => testApp(
      const RemotePairingPage(),
      overrides: [
        relayBackendProvider.overrideWithValue(backend),
        windChatAuthProvider.overrideWith(() => _FixedWindChatAuth(account)),
        pairingScannerProvider.overrideWithValue(
          (context, callbacks) => Center(
            child: TextButton(onPressed: () => callbacks.onCode(_code), child: const Text('stand-in camera')),
          ),
        ),
      ],
    );

    testWidgets('without a WindChat sign-in the camera stays closed', (tester) async {
      usePhoneView(tester);
      await tester.pumpWidget(app(_Backend(), account: const WindChatAuthState()));
      await tester.pumpAndSettle();
      expect(find.text('先登录有风账号'), findsOneWidget);
      expect(find.text('stand-in camera'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the scan page shows the current Server and a switch entry', (tester) async {
      usePhoneView(tester);
      await tester.pumpWidget(app(_Backend()));
      await tester.pumpAndSettle();

      expect(find.text('当前 Remote 服务器'), findsOneWidget);
      expect(find.text('https://chat.huacemedia.com/remote'), findsOneWidget);
      expect(find.byKey(const ValueKey('remote-pair-change-server')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the switch entry changes the Server used by the next scan', (tester) async {
      usePhoneView(tester);
      await tester.pumpWidget(app(_Backend()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('remote-pair-change-server')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'https://relay.example.com');
      await tester.tap(find.text('使用此服务器'));
      await tester.pumpAndSettle();

      expect(find.text('https://relay.example.com'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed scan keeps the Server switch visible and shows its error code', (tester) async {
      usePhoneView(tester);
      final clipboard = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final arguments = call.arguments as Map<Object?, Object?>;
          clipboard.add(arguments['text'] as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final backend = _Backend()
        ..resolveError = const RelayPairingError(
          RelayPairingErrorKind.invalidCode,
          'invalid code',
          detail: 'PAIRING_SCAN_INVALID: This is not a pairing code.',
        );
      await tester.pumpWidget(app(backend));
      await tester.pumpAndSettle();
      await tester.tap(find.text('stand-in camera'));
      await tester.pumpAndSettle();

      expect(find.text('错误代码：PAIRING_SCAN_INVALID'), findsOneWidget);
      expect(find.byKey(const ValueKey('remote-pair-change-server')), findsOneWidget);
      expect(find.textContaining('fragmentTicket=true'), findsOneWidget);
      expect(find.textContaining('scanOrigin=https://dsh.r2049.cn'), findsOneWidget);
      expect(find.text('从相册识别'), findsOneWidget);
      expect(find.text('粘贴配对链接'), findsOneWidget);
      expect(find.text('复制诊断信息'), findsOneWidget);
      await tester.tap(find.text('复制诊断信息'));
      await tester.pump();
      expect(clipboard, hasLength(1));
      expect(clipboard.single, contains('errorCode=PAIRING_SCAN_INVALID'));
      expect(clipboard.single, contains('fragmentTicket=true'));
      expect(clipboard.single, isNot(contains('AAECAwQFBgc')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a late camera issue cannot replace diagnostics after a code is read', (tester) async {
      usePhoneView(tester);
      final backend = _Backend();
      await tester.pumpWidget(
        testApp(
          _PairingLauncher(onResult: (_) {}),
          overrides: [
            relayBackendProvider.overrideWithValue(backend),
            windChatAuthProvider.overrideWith(() => _FixedWindChatAuth(_signedIn)),
            pairingScannerProvider.overrideWithValue(
              (context, callbacks) => Center(
                child: TextButton(
                  onPressed: () {
                    callbacks.onCode(_code);
                    callbacks.onIssue(PairingScanSource.camera, 'failed');
                  },
                  child: const Text('stand-in camera'),
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open pairing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('stand-in camera'));
      await tester.pumpAndSettle();

      expect(find.text('确认是这台电脑，开始配对'), findsOneWidget);
      final container = ProviderScope.containerOf(tester.element(find.byType(RemotePairingPage)));
      final diagnostics = container.read(remotePairingProvider).diagnostics;
      expect(diagnostics.entryResults[PairingScanSource.camera], 'resolved');
      expect(diagnostics.report(remoteServer: 'https://dsh.r2049.cn'), isNot(contains('camera=failed')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a successful pairing pops once and returns the pinned Host', (tester) async {
      usePhoneView(tester);
      final backend = _Backend();
      final results = <RelayHost?>[];
      await tester.pumpWidget(
        testApp(
          _PairingLauncher(onResult: results.add),
          overrides: [
            relayBackendProvider.overrideWithValue(backend),
            windChatAuthProvider.overrideWith(() => _FixedWindChatAuth(_signedIn)),
            pairingScannerProvider.overrideWithValue(
              (context, callbacks) => Center(
                child: TextButton(onPressed: () => callbacks.onCode(_code), child: const Text('stand-in camera')),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open pairing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('stand-in camera'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认是这台电脑，开始配对'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      backend.completed.complete(const RelayHost(id: 'host-1', name: 'Studio Mac', online: true));
      await tester.pumpAndSettle();

      expect(find.byType(RemotePairingPage), findsNothing);
      expect(find.text('open pairing'), findsOneWidget);
      expect(results, hasLength(1));
      expect(results.single?.id, 'host-1');
      expect(tester.takeException(), isNull);
    });

    testWidgets('confirm shows the computer and its whole fingerprint, then the code digit by digit', (tester) async {
      usePhoneView(tester);
      final semantics = tester.ensureSemantics();
      final clipboard = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method.startsWith('Clipboard.')) clipboard.add(call);
        return null;
      });
      final backend = _Backend();
      await tester.pumpWidget(app(backend));
      await tester.pumpAndSettle();
      await tester.tap(find.text('stand-in camera'));
      await tester.pumpAndSettle();

      expect(find.text('要连接这台电脑吗？'), findsOneWidget);
      expect(find.text('Studio Mac'), findsOneWidget);
      expect(find.text('https://dsh.r2049.cn'), findsOneWidget);
      expect(
        find.textContaining('0f1e 2d3c 4b5a 6978\n8796 a5b4 c3d2 e1f0\n'),
        findsOneWidget,
        reason: 'all 64 digits, 4 groups a line',
      );
      expect(find.textContaining('c3d2 e1f0'), findsOneWidget);

      await tester.tap(find.text('确认是这台电脑，开始配对'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(backend.claims, ['windchat-42'], reason: 'only the WindChat user id goes along');
      for (final d in ['0', '1', '2', '3', '4', '5', '6']) {
        expect(find.text(d), findsWidgets);
      }
      expect(find.bySemanticsLabel(RegExp('验证码 0 0 1 2 3 4 5 6')), findsOneWidget);
      expect(find.textContaining('只有一次机会'), findsOneWidget);
      expect(find.textContaining('等电脑确认'), findsOneWidget);

      backend.phases.add(RelayPairingPhase.approved);
      await tester.pump();
      expect(find.text('电脑已确认，正在完成绑定…'), findsOneWidget);
      expect(clipboard, isEmpty, reason: 'the code never reaches the clipboard');

      // Leaving gives the code up.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(backend.cancels, 1);
      semantics.dispose();
    });

    testWidgets('a code for another Server asks before switching', (tester) async {
      usePhoneView(tester);
      final backend = _Backend()
        ..resolveError = const RelayPairingError(
          RelayPairingErrorKind.otherServer,
          'other',
          server: 'https://relay.example.com',
          detail: 'PAIRING_SERVER_MISMATCH: The session belongs to another Server.',
        );
      await tester.pumpWidget(app(backend));
      await tester.pumpAndSettle();
      await tester.tap(find.text('stand-in camera'));
      await tester.pumpAndSettle();
      expect(find.textContaining('https://relay.example.com'), findsOneWidget);
      expect(find.text('错误代码：PAIRING_SERVER_MISMATCH'), findsOneWidget);
      expect(find.text('切换服务器并继续'), findsOneWidget);
      expect(find.text('重新扫码'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
