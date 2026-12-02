// Crash silencieux de la 1.16.0+89 (ASYNC_UNCAUGHT, 01/12) : `List<String>.from(wine['grapes'])` plantait
// dès que `wines.grapes` tenait des objets JSONB, et bloquait le débouchage (dégustation express,
// sommelier, histoire du vin).
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('des objets {name, pct} : leurs noms', () {
    expect(Grape.nomsDepuisJson([{'name': 'Merlot', 'pct': 80}, {'name': 'Cabernet Franc', 'pct': 20}]), ['Merlot', 'Cabernet Franc']);
  });
  test('des chaînes : telles quelles', () {
    expect(Grape.nomsDepuisJson(['Syrah', 'Grenache']), ['Syrah', 'Grenache']);
  });
  test('un mélange, des vides et des nuls : rien ne plante, rien de vide', () {
    expect(Grape.nomsDepuisJson(['Syrah', {'name': ' Mourvèdre '}, null, '', {'name': '  '}, {'variety': 'Cinsault'}]),
        ['Syrah', 'Mourvèdre', 'Cinsault']);
  });
  test('pas une liste : nul, comme avant', () {
    expect(Grape.nomsDepuisJson(null), isNull);
    expect(Grape.nomsDepuisJson('Merlot'), isNull);
    expect(Grape.nomsDepuisJson({'name': 'Merlot'}), isNull);
  });
}
