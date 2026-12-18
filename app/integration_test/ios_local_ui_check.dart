// Runs the real first-run UI on an iOS Simulator: 开始 → 本机 → 外观 →
// 跳过权限 → 稍后登录, then waits for the embedded DSH runtime to reach
// `running`. This complements ios_engine_check.dart, which proves model tools
// and restart/reset behavior below the UI.
import 'package:dsh_app/app.dart';
import 'package:dsh_app/diagnostics/app_error_log.dart';
import 'package:dsh_app/launch/launch_state.dart';
import 'package:dsh_app/runtime/local_paths.dart';
import 'package:dsh_app/state/locale_state.dart';
import 'package:dsh_app/windchat/mobile_product_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:integration_test/integration_test.dart';

const _runtime = MethodChannel('dsh/runtime');

Future<void> _pumpUntil(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 60)}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}

Future<Map<Object?, Object?>> _status() async =>
    await _runtime.invokeMapMethod<Object?, Object?>('getStatus') ?? <Object?, Object?>{};

Future<Map<Object?, Object?>> _untilRunning(WidgetTester tester) async {
  final deadline = DateTime.now().add(const Duration(minutes: 6));
  while (DateTime.now().isBefore(deadline)) {
    final status = await _status();
    if (status['phase'] == 'running') return status;
    await tester.pump(const Duration(milliseconds: 500));
  }
  throw TestFailure('Local DSH runtime did not reach running: ${(await _status())['phase']}');
}

Future<void> _verifyManagedModelRepair(Map<Object?, Object?> runtime) async {
  final client = await DshClient.connect(
    baseUri: Uri.parse(runtime['baseUrl']! as String),
    token: runtime['token']! as String,
  );
  try {
    const preservedRoute = 'custom-ios-repair-preserve';
    await client.saveProvider(
      const ProviderProfile(
        route: preservedRoute,
        displayName: 'Preserved route',
        api: 'openai-completions',
        baseUrl: 'https://preserved.invalid/v1',
        models: [
          ProviderModelSpec(id: 'preserved-model', input: ['text']),
        ],
      ),
    );

    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'ios-local-repair-token',
      proxyBaseUrl: 'https://chat.invalid/api/mobile/model-proxy/v1',
    );
    Future<ProviderSettings?> readProviders() async {
      try {
        final settings = await client.providerSettings();
        if (settings != null) return settings;
      } catch (_) {
        // The main RPC path below is the iOS-safe fallback.
      }
      final section = await client.settingsSection(piAiSettingsNs);
      return section == null ? null : ProviderSettings.fromSection(section);
    }

    Future<void> install({bool force = false}) => installWindChatManagedModels(
      access: access,
      readProviders: readProviders,
      saveProvider: client.saveProvider,
      storeKey: (key, ref) => client.setProviderKey(key, ref: ref),
      readSettings: client.settingsSection,
      writeSettings: (ns, ops, revision) => client.mutateSettings(ns, ops, expectedRevision: revision),
      readCredentials: client.describeCredentials,
      forceProviderWrite: force,
    );

    await install();
    var settings = await readProviders();
    expect(settings?.byRoute(preservedRoute), isNotNull);
    expect(settings?.byRoute(windChatManagedProviderRoute), isNotNull);
    expect((await client.describeCredentials([windChatManagedKeyRef]))[windChatManagedKeyRef]?.configured, isTrue);

    // Simulate the failing state: the provider profile survived, but the
    // short-lived credential file did not. Repair must restore only the
    // managed key/route and leave the unrelated provider in place.
    await client.clearProviderKey(ref: windChatManagedKeyRef);
    expect((await client.describeCredentials([windChatManagedKeyRef]))[windChatManagedKeyRef]?.configured, isFalse);
    await install(force: true);
    settings = await readProviders();
    expect((await client.describeCredentials([windChatManagedKeyRef]))[windChatManagedKeyRef]?.configured, isTrue);
    expect(settings?.byRoute(windChatManagedProviderRoute), isNotNull);
    expect(settings?.byRoute(preservedRoute), isNotNull);
  } finally {
    await client.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('real iOS first-run accepts local mode and starts embedded DSH', (tester) async {
    appErrorCapture.install();
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    // CI must exercise the same labels on every machine, independent of its system language.
    await prefs.setString(AppLanguageController.prefsKey, AppLanguage.zh.name);
    await Future.wait([AppLanguageController.load(), LaunchController.begin(), LocalPaths.load()]);
    runApp(const ProviderScope(child: DshApp()));
    await _pumpUntil(tester, find.text('开始'));

    await tester.tap(find.text('开始'));
    await _pumpUntil(tester, find.byKey(const ValueKey('runtime-option-local')));
    expect(find.text('这台设备暂时不能在本机运行 DSH'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('runtime-option-local')));
    await tester.pump();
    await tester.tap(find.text('继续'));

    await tester.pump(const Duration(milliseconds: 500));
    if (find.byKey(const ValueKey('usage-privacy-notice')).evaluate().isNotEmpty) {
      final close = find.byTooltip('关闭');
      expect(close, findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
    }

    await _pumpUntil(tester, find.byKey(const ValueKey('setup-appearance-card')));
    await tester.tap(find.text('继续'));

    await _pumpUntil(tester, find.text('跳过'));
    await tester.tap(find.text('跳过'));

    await _pumpUntil(tester, find.text('稍后设置'), timeout: const Duration(seconds: 120));
    await tester.tap(find.text('稍后设置'));

    final runtime = await _untilRunning(tester);
    expect(runtime['bundledVersion'], isNotNull);
    expect(runtime['phase'], 'running');
    expect(runtime['error'], isNull);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('有风').evaluate().isNotEmpty || find.text('本机').evaluate().isNotEmpty, isTrue);

    await tester.runAsync(() => _verifyManagedModelRepair(runtime));
  }, timeout: const Timeout(Duration(minutes: 8)));
}
