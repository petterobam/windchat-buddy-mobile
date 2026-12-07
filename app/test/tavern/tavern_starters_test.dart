import 'package:dsh_app/tavern/tavern_starters.dart';
import 'package:dsh_tavern/dsh_tavern.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every built-in character is a complete CHARX card with a portrait', () async {
    expect(tavernStarterCharacters.map((card) => card.id).toSet(), hasLength(tavernStarterCharacters.length));
    expect(tavernStarterCharacters.map((card) => card.name).toSet(), hasLength(tavernStarterCharacters.length));

    for (final starter in tavernStarterCharacters) {
      final data = await rootBundle.load(starter.asset);
      final card = const CardCodec().decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      expect(card.name, starter.name, reason: starter.asset);
      expect(card.sourceFormat, TavernCardFormat.charx, reason: starter.asset);
      expect(card.data['description'], isNotEmpty, reason: starter.asset);
      expect(card.data['first_mes'], isNotEmpty, reason: starter.asset);
      expect(card.data['mes_example'], isNotEmpty, reason: starter.asset);
      expect(card.toCharacter('starter').hasLorebook, isTrue, reason: starter.asset);
      expect(card.assets['assets/icon/images/main.png'], isNotEmpty, reason: starter.asset);
      final cover = await rootBundle.load(starter.cover);
      expect(cover.lengthInBytes, greaterThan(1024), reason: starter.cover);
    }
  });
}
