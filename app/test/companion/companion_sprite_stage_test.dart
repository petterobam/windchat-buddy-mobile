import 'package:dsh_app/ui/companion/companion_sprite_stage.dart';
import 'package:dsh_app/ui/companion/companion_stage.dart';
import 'package:dsh_app/ui/pets/pet_sprite.dart';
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
    await tester.pump(const Duration(milliseconds: 100));
    expect(ready, isTrue);
    expect(find.byType(PetSprite), findsOneWidget);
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

    for (final (action, animation) in [
      ('wave', 'wave'),
      ('spin', 'spin'),
      ('dance', 'dance'),
      ('stretch', 'stretch'),
      ('yawn', 'yawn'),
      ('shy', 'shy'),
      ('peek', 'peek'),
      ('cheer', 'cheer'),
      ('sit', 'sit'),
      ('sneeze', 'sneeze'),
    ]) {
      controller.command('action', {'name': action});
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.widget<PetSprite>(find.byType(PetSprite)).anim.name, animation, reason: action);
    }

    final gesture = find.ancestor(of: find.byType(PetSprite), matching: find.byType(GestureDetector)).first;
    await tester.tap(gesture);
    await tester.pump(const Duration(milliseconds: 500));
    expect(touched, isNotEmpty);
    expect(touched.first, anyOf('face:pat', 'body:pat'));
  });
}
