import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_plugin_catalog.dart';
import 'package:dsh_app/state/plugins_state.dart';
import 'package:dsh_app/windchat/mobile_product_state.dart';
import 'package:dsh_app/ui/plugins/market_tab.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';

import 'package:dsh_app/state/hosts_state.dart';

import 'support/fake_plugin_host.dart';

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  for (final locale in [AppLocale.zhCN, AppLocale.en]) {
    testWidgets('market category follows $locale and still filters by its id', (tester) async {
      AppLocale.use(locale);
      final carrier = FakePluginCarrier();
      carrier.handlers['pluginManager/listBundles'] = (_) => sampleBundles;
      final client = DshClient.withCarrier(carrier);
      addTearDown(client.close);
      usePhoneView(tester);
      await tester.pumpWidget(
        testApp(
          Builder(
            builder: (context) => Localizations.override(
              context: context,
              locale: locale,
              child: const Scaffold(body: CustomScrollView(slivers: [MarketSliver()])),
            ),
          ),
          overrides: pluginOverrides(fakeHost(client, kind: HostKind.ssh, label: '电脑')),
        ),
      );
      await tester.pumpAndSettle();
      final english = locale.languageCode == 'en';
      final title = english ? 'Agent Boosters' : 'Agent 增强';
      final otherTitle = english ? 'Agent 增强' : 'Agent Boosters';
      await tester.ensureVisible(find.text(title));
      expect(find.text(title), findsOneWidget);
      expect(find.text(otherTitle), findsNothing);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(MarketSliver)));
      expect(container.read(marketFilterProvider).category, 'agent');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('local mode shows the mobile Chat catalog, not the PC dshfind market', (tester) async {
    final carrier = FakePluginCarrier();
    carrier.handlers['pluginManager/listBundles'] = (_) => sampleBundles;
    final client = DshClient.withCarrier(carrier);
    addTearDown(client.close);
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        const Scaffold(body: CustomScrollView(slivers: [MarketSliver()])),
        overrides: pluginOverrides(fakeHost(client)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Agent 增强'), findsNothing);
    expect(find.text('全部'), findsNothing);
  });

  testWidgets('Chat plugin row uses an actions menu for install, details and uninstall', (tester) async {
    const plugin = MobileBuddyPlugin(
      id: 'knowledge',
      name: '华测领导力知识库',
      summary: '领导力知识库',
      description: '对话时可以选择华测领导力知识库。',
      packageName: 'dsh-plugin-knowledge-huace-leadership-online',
      category: 'knowledge',
      kind: 'skill',
      latestVersion: '1.2.0',
      publisherType: 'official',
      platforms: ['ios'],
      changelog: '支持移动端选择知识库。',
    );
    final carrier = FakePluginCarrier();
    carrier.handlers['pluginManager/listBundles'] = (_) => [
      bundleJson(plugin.packageName, version: '1.1.0', title: {'zh': plugin.name}),
    ];
    final client = DshClient.withCarrier(carrier);
    addTearDown(client.close);
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        const Scaffold(body: CustomScrollView(slivers: [MarketSliver()])),
        overrides: [
          ...pluginOverrides(fakeHost(client)),
          chatPluginCatalogProvider.overrideWith((ref) async => const [plugin]),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(AppIcons.more));
    await tester.pumpAndSettle();
    expect(find.text('更新到 1.2.0'), findsOneWidget);
    expect(find.text('查看详情'), findsOneWidget);
    expect(find.text('卸载'), findsOneWidget);

    await tester.tap(find.text('查看详情'));
    await tester.pumpAndSettle();
    expect(find.text('插件详情'), findsOneWidget);
    expect(find.text('支持平台'), findsOneWidget);
    expect(find.text('更新内容'), findsOneWidget);
    expect(find.text('支持移动端选择知识库。'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.more));
    await tester.pumpAndSettle();
    await tester.tap(find.text('卸载'));
    await tester.pumpAndSettle();
    expect(find.text('卸载「华测领导力知识库」？'), findsOneWidget);
  });
}
