import 'dart:async';

import 'package:dsh_app/pets/pet_pack.dart';
import 'package:dsh_app/pets/pet_signals.dart';
import 'package:dsh_app/ui/companion/companion_sprite_stage.dart';
import 'package:dsh_app/ui/companion/companion_stage.dart';
import 'package:dsh_app/ui/pets/pet_sprite.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_fonts.dart';

void main() {
  testWidgets('built-in 花小呆 loads the Utopai pack and takes stage commands', (tester) async {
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
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(PetSprite), findsOneWidget);
    PetSprite sprite() => tester.widget<PetSprite>(find.byType(PetSprite));
    expect(sprite().pack.id, 'windbuddy-detail');
    expect(sprite().pack.pixelArt, isTrue);
    expect(sprite().pack.animations, hasLength(28));
    expect(sprite().anim.name, 'idle');
    expect(sprite().anim.frames, hasLength(8));

    controller.command('mood', {'mood': 'speaking'});
    await tester.pump(const Duration(milliseconds: 16));
    expect(sprite().anim.name, 'speaking');

    controller.command('emotion', {'name': 'happy'});
    await tester.pump(const Duration(milliseconds: 16));
    expect(sprite().anim.name, 'happy');

    controller.command('activity', {'name': 'snack'});
    await tester.pump(const Duration(milliseconds: 16));
    expect(sprite().anim.name, 'snack');

    for (final (action, played) in [
      ('wave', 'wave'),
      ('spin', 'spin'),
      ('dance', 'dance'),
      ('stretch', 'stretch'),
      ('yawn', 'yawn'),
      ('shy', 'shy'),
      ('peek', 'peek'),
      ('cheer', 'cheer'),
      ('sit', 'sit'),
      ('hug', 'hug'),
      ('sneeze', 'surprised'),
      ('hop', 'roam-hop'),
    ]) {
      controller.command('action', {'name': action});
      await tester.pump(const Duration(milliseconds: 16));
      expect(sprite().anim.name, played, reason: action);
    }

    await tester.tap(find.byType(PetSprite));
    await tester.pump(const Duration(milliseconds: 500));
    expect(touched, isNotEmpty);
    expect(touched.first, anyOf('face:pat', 'body:pat'));
  });

  testWidgets('keeps the loading state until the pack resolves', (tester) async {
    final controller = CompanionStageController();
    final pending = Completer<PetPack>();
    final events = CompanionStageEvents(
      onReady: () {},
      onFailed: (why) => fail(why),
      onTouch: (_, _) {},
      onWake: () {},
      onMood: (_) {},
      onObject: (_) {},
      onActivity: (_) {},
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [petPackProvider.overrideWith((ref, id) => pending.future)],
        child: MaterialApp(
          theme: withTestFonts(ThemeData.light()),
          home: Scaffold(
            body: CompanionSpriteStage(controller: controller, events: events),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(PetSprite), findsNothing);
  });
}
