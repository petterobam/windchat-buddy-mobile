import 'package:dsh_app/tavern/tavern_settings.dart';
import 'package:dsh_app/ui/tavern/tavern_settings_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/test_fonts.dart';

void main() {

  test('华策托管 is the signed-in default until a channel is chosen explicitly', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(tavernSettingsProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(tavernSettingsProvider).useWindChatManaged, isTrue);

    await controller.setChannel(null);
    expect(container.read(tavernSettingsProvider).useWindChatManaged, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(TavernSettingsController.windChatManagedKey), isFalse);

    await controller.useWindChatModels();
    expect(container.read(tavernSettingsProvider).useWindChatManaged, isTrue);
    expect(prefs.getBool(TavernSettingsController.windChatManagedKey), isTrue);
    expect(prefs.getString(TavernSettingsController.channelKey), isNull);
  });
  testWidgets('酒馆设置 keeps the model and thinking', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: withTestFonts(buildLightTheme()),
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const TavernSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tavern-channel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tavern-channel-deepseek')));
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('V4 Pro'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tavern-thinking')));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(TavernSettingsController.modelKey), 'deepseek-v4-pro');
    expect(prefs.getBool(TavernSettingsController.thinkingKey), isTrue);
  });
}
