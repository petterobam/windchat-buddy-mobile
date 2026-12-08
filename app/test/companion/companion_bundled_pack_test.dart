// The room always falls back to the built-in Utopai pixel companion. A bundled
// Live2D zip is no longer unpacked behind her back; importing Live2D stays an
// explicit choice from setup/workshop.

import 'dart:io';
import 'dart:typed_data';

import 'package:dsh_app/companion/companion_keeper.dart';
import 'package:dsh_app/companion/companion_pack.dart';
import 'package:dsh_app/l10n/gen/app_localizations.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/ui/companion/companion_page.dart';
import 'package:dsh_app/ui/companion/companion_stage.dart';
import 'package:dsh_app/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone_keeper_fake.dart';

void main() {
  late Directory root;
  late CompanionPackStore store;
  const stageKey = Key('companion-bundled-stage');

  setUp(() {
    root = Directory.systemTemp.createTempSync('companion-bundled');
    store = CompanionPackStore(Directory('${root.path}/companion'), expectedRuntime: '');
    SharedPreferences.setMockInitialValues({'companion_touch_hint_done': true, 'companion_home_hint_done': true});
  });
  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows can hold a file a moment longer; the system clears temp.
    }
  });

  Future<void> open(WidgetTester tester, Future<Uint8List?> Function() bundled) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeConnectionProvider.overrideWithValue(const AsyncData<HostConnection?>(null)),
          companionPhoneKeeperProvider.overrideWithValue((_) => FakePhoneKeeper() as CompanionKeeper),
        ],
        child: MaterialApp(
          theme: buildDarkTheme(),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          locale: const Locale('zh'),
          home: CompanionPage(
            storeOverride: store,
            bundledPack: bundled,
            stageBuilder: (_, _) => const SizedBox.expand(key: stageKey),
            stageController: CompanionStageController(sink: (_, _) {}),
          ),
        ),
      ),
    );
  }

  Future<void> settle(WidgetTester tester, {bool Function()? until, int rounds = 60}) async {
    for (var i = 0; i < rounds && !(until?.call() ?? false); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  bool installed() => File('${store.pack.path}/character/index.json').existsSync();

  testWidgets('the built-in Utopai companion opens without unpacking Live2D', (tester) async {
    await open(tester, () async => Uint8List.fromList([1, 2, 3]));
    await tester.pump();
    expect(find.text('导入素材包'), findsNothing);
    await settle(tester, until: () => find.byKey(stageKey).evaluate().isNotEmpty);
    expect(find.byKey(stageKey), findsOneWidget);
    expect(installed(), isFalse);
    expect(find.text('接她回家'), findsNothing);
    await close(tester);
  });

  testWidgets('after removal, 接她回家 restores the built-in companion', (tester) async {
    SharedPreferences.setMockInitialValues({'companion_pack_removed': true});
    await open(tester, () async => Uint8List.fromList([1, 2, 3]));
    await settle(tester, until: () => find.text('接她回家').evaluate().isNotEmpty);
    expect(find.text('接她回家'), findsOneWidget);
    expect(find.text('导入别的素材包'), findsOneWidget);
    expect(installed(), isFalse);

    await tester.tap(find.text('接她回家'));
    await settle(tester, until: () => find.byKey(stageKey).evaluate().isNotEmpty);
    expect(find.byKey(stageKey), findsOneWidget);
    expect(installed(), isFalse, reason: 'the in-app sprite needs no Live2D install');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('companion_pack_removed'), isNull);
    await close(tester);
  });

  testWidgets('a build without a Live2D zip still falls back to the built-in companion', (tester) async {
    await open(tester, () async => null);
    await settle(tester, until: () => find.byKey(stageKey).evaluate().isNotEmpty);
    expect(find.byKey(stageKey), findsOneWidget);
    expect(find.text('导入素材包'), findsNothing);
    expect(find.text('接她回家'), findsNothing);
    expect(installed(), isFalse);
    await close(tester);
  });
}
