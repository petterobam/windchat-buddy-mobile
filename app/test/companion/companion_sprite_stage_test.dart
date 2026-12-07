import 'package:dsh_app/ui/companion/companion_sprite_stage.dart';
import 'package:dsh_app/ui/companion/companion_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fonts.dart';

void main() {
  testWidgets('built-in 花小呆 lights up without a Live2D pack and takes stage commands', (tester) async {
    final controller = CompanionStageController();
    var ready = false;
    final touched = <String>[];
    final events = CompanionStageEvents(
      onReady: () => ready = true,
      onFailed: (why) => fail(why),
      onTouch: (zone, kind) => touched.add('$zone:$kind'),
      onWake: () {},
      onMood: (_) {},
      onObject: (_) {},
      onActivity: (_) {},
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: withTestFonts(ThemeData.light()),
          home: Scaffold(
            body: CompanionSpriteStage(controller: controller, events: events),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 20 && !ready; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ready, isTrue);
    expect(find.byKey(const ValueKey('companion-buddy-art-idle')), findsOneWidget);
    expect(find.byType(CompanionSpriteStage), findsOneWidget);

    controller
      ..command('mood', {'mood': 'thinking'})
      ..command('emotion', {'name': 'happy'})
      ..command('activity', {'name': 'rest'})
      ..command('pause')
      ..command('resume')
      ..command('wake');
    await tester.pump(const Duration(milliseconds: 50));
    expect(touched, isEmpty);

    for (final (action, played) in [
      ('wave', 'wave'),
      ('spin', 'spin'),
      ('dance', 'dance'),
      ('stretch', 'stretch'),
      ('yawn', 'yawn'),
      ('shy', 'shy'),
      ('peek', 'peek'),
      ('cheer', 'cheer'),
      ('sit', 'rest'),
      ('sneeze', 'sneeze'),
    ]) {
      controller.command('action', {'name': action});
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(ValueKey('companion-buddy-art-$played')), findsOneWidget, reason: action);
    }

    await tester.tap(find.byKey(const ValueKey('companion-buddy-hit')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(touched, isNotEmpty);
    expect(touched.first, anyOf('face:pat', 'body:pat'));
  });
}
