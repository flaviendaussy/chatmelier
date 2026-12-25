import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

/// Une liste importée dit « Casier 3 », « Étagère du haut » ou « B12 » (24/12) : la cave ne double pas le mot.
void main() {
  tearDown(() => Langue.code = 'fr');

  test('un numéro prend le mot « Casier », un nom garde le sien', () {
    expect(Bottle.nomDuCasier('3'), 'Casier 3');
    expect(Bottle.nomDuCasier('B12 '), 'Casier B12');
    expect(Bottle.nomDuCasier('Mur nord'), 'Mur nord');
    expect(Bottle.nomDeLaTablette('2'), 'Tablette 2');
    expect(Bottle.nomDeLaTablette('Étagère du haut'), 'Étagère du haut');
  });

  test('la place s\'écrit d\'un trait, sans ce qui manque', () {
    expect(Bottle.placeEcrite(rack: '3', shelf: '2', position: '4'), 'Casier 3 • Tablette 2 • Pos 4');
    expect(Bottle.placeEcrite(rack: 'Mur nord', shelf: ' ', position: null), 'Mur nord');
    expect(Bottle.placeEcrite(), isEmpty);
    Langue.code = 'en';
    expect(Bottle.placeEcrite(rack: '3', shelf: '2', isFr: false), 'Rack 3 • Shelf 2');
  });
}
