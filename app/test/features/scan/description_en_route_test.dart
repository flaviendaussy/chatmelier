// La description d'une étiquette arrivée après l'enregistrement (11/12). Le 10/12, en rafale, Kate a
// ajouté « Esprit des Trois Pierres » avant que la description n'arrive : l'app avait attendu douze
// secondes, puis l'avait enregistré sans cépages ni notes, la description perdue 1,4 s plus tard.
// Désormais elle complète le vin quand elle arrive — seulement ce qui manque, jamais ce que la
// personne a écrit entre-temps.

import 'package:chatmelier/features/cellar/domain/apogee.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/scan/domain/description_en_route.dart';
import 'package:chatmelier/features/scan/domain/scan_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const complet = ScanResult(
    name: 'Esprit des Trois Pierres',
    producer: 'J. Boulard',
    vintage: 2020,
    wineType: 'red',
    country: 'France',
    region: 'Bordeaux',
    appellation: 'Saint-Émilion Grand Cru',
    grapes: [Grape(name: 'Merlot', pct: 80), Grape(name: 'Cabernet Franc', pct: 20)],
    tastingNotes: 'Fruits noirs, cèdre, tanins fondus.',
    summary: 'Un Saint-Émilion de merlot et cabernet franc.',
    foodPairings: ['Agneau rôti', 'Cèpes'],
    idealDrinkingStart: 2024,
    idealDrinkingEnd: 2034,
    peakDrinkingStart: 2027,
    peakDrinkingEnd: 2031,
    apogeeConfidence: 'moyenne',
    elevageType: 'barrique',
    elevageMonths: 16,
  );

  const vin = Wine(
    id: '',
    name: 'Esprit des Trois Pierres',
    producer: 'J. Boulard',
    type: 'red',
    country: 'France',
    region: 'Bordeaux',
    appellation: 'Saint-Émilion Grand Cru',
    vintage: 2020,
  );

  // Le vin tel qu'enregistré sans la description : l'estimation de l'app pour la garde.
  Map<String, dynamic> ligne({Map<String, dynamic> en = const {}}) => {
        'tasting_notes': null,
        'ai_summary': null,
        'ai_food_pairings': null,
        'grapes': null,
        'elevage_type': null,
        'elevage_months': null,
        'estimated_market_value': null,
        'user_overrides': <String>[],
        'external_links': {Apogee.cleSource: 'estimation_style'},
        ...en,
      };

  test('enregistré sans elle : la description écrit notes, résumé, accords, cépages, élevage et garde', () {
    final r = DescriptionEnRoute.aEcrire(complet: complet, actuelle: ligne(), vin: vin);
    expect(r.champs['tasting_notes'], 'Fruits noirs, cèdre, tanins fondus.');
    expect(r.champs['ai_summary'], isNotNull);
    expect(r.champs['ai_food_pairings'], ['Agneau rôti', 'Cèpes']);
    expect((r.champs['grapes'] as List).length, 2);
    expect(r.champs['elevage_type'], 'barrique');
    expect(r.champs['elevage_months'], 16);
    expect(r.champs['ideal_drinking_start'], 2024);
    expect(r.champs['ideal_drinking_end'], 2034);
    expect(r.apogee?[Apogee.cleSource], 'ia_sommelier', reason: 'la garde du sommelier remplace l\'estimation de l\'app');
  });

  test('ce que la personne a écrit entre-temps reste à elle', () {
    final r = DescriptionEnRoute.aEcrire(
      complet: complet,
      actuelle: ligne(en: {
        'tasting_notes': 'Mes notes à moi',
        'grapes': [
          {'name': 'Merlot', 'pct': 100}
        ],
        'user_overrides': ['grapes', 'ideal_drinking_start', 'ideal_drinking_end'],
      }),
      vin: vin,
    );
    expect(r.champs.containsKey('tasting_notes'), isFalse);
    expect(r.champs.containsKey('grapes'), isFalse);
    expect(r.champs.containsKey('ideal_drinking_start'), isFalse, reason: 'une apogée écrite par la personne est sacrée');
    expect(r.apogee, isNull);
    expect(r.champs['ai_food_pairings'], isNotNull, reason: 'ce qui manque encore se complète');
  });

  test('millésime changé après le scan : la garde n\'est pas celle de ce millésime', () {
    final r = DescriptionEnRoute.aEcrire(complet: complet, actuelle: ligne(), vin: vin.copyWith(vintage: 2016));
    expect(r.champs.containsKey('ideal_drinking_start'), isFalse);
    expect(r.apogee, isNull);
    expect(r.champs['tasting_notes'], isNotNull);
  });

  test('une garde déjà vérifiée en ligne ne se remplace pas', () {
    final r = DescriptionEnRoute.aEcrire(
      complet: complet,
      actuelle: ligne(en: {
        'external_links': {Apogee.cleSource: 'sources_web'},
      }),
      vin: vin,
    );
    expect(r.champs.containsKey('ideal_drinking_start'), isFalse);
    expect(r.apogee, isNull);
  });

  test('une description vide n\'écrit rien', () {
    const lu = ScanResult(name: 'Esprit des Trois Pierres', vintage: 2020, wineType: 'red', country: 'France', region: 'Bordeaux');
    final r = DescriptionEnRoute.aEcrire(complet: lu, actuelle: ligne(), vin: vin);
    expect(r.champs, isEmpty);
    expect(r.apogee, isNull);
  });

  test('la fiche sait quels vins attendent encore leur description', () {
    DescriptionEnRoute.commencer('w1');
    DescriptionEnRoute.commencer('w2');
    expect(DescriptionEnRoute.enRoute.value, {'w1', 'w2'});
    DescriptionEnRoute.finir('w1');
    expect(DescriptionEnRoute.enRoute.value, {'w2'});
    DescriptionEnRoute.finir('w2');
    expect(DescriptionEnRoute.enRoute.value, isEmpty);
  });
}
