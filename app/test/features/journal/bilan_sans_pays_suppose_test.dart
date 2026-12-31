import 'dart:io';

import 'package:chatmelier/features/cellar/domain/wine_world/wine_world.dart';
import 'package:flutter_test/flutter_test.dart';

/// Le bilan d'une dégustation disait tous les vins français (31/12) : un pays connu écarte les régions d'ailleurs, et un
/// Malbec de Mendoza était jugé comme un Cahors, un Riesling de Moselle comme un Alsace grand cru.
void main() {
  test('sans pays, la région suffit ; dire « France » l\'écartait', () {
    for (final (region, cepage, attendue) in [
      ('Mendoza', 'Malbec', 'Mendoza'),
      ('Mosel', 'Riesling', 'Mosel'),
      ('Marlborough', 'Sauvignon Blanc', 'Marlborough'),
      ('Barossa Valley', 'Syrah', 'Barossa, Eden & Clare'),
      ('Rioja', 'Tempranillo', 'Rioja'),
      ('Bourgogne', 'Pinot Noir', 'Bourgogne régional'),
      ('Beaujolais', 'Gamay', 'Beaujolais & Villages'),
    ]) {
      expect(WineWorld.region(pays: '', region: region, cepages: [cepage])?.nom, attendue, reason: region);
    }
    expect(WineWorld.region(pays: 'France', region: 'Mendoza', cepages: ['Malbec'])?.nom, isNot('Mendoza'));
  });

  test('le questionnaire n\'invente pas de pays', () {
    final source = File('lib/features/journal/presentation/tasting_questionnaire_sheet.dart').readAsStringSync();
    expect(RegExp(r"country: '[^']+'").allMatches(source), isEmpty);
  });
}
