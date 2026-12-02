import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/menu_scan/domain/explication_du_score.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_table_matcher_engine.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

/// Audit du 01/12 : les bogues P0 du pourcentage « pour vous » et de la table.
void main() {
  setUp(() => Langue.code = 'fr');

  MenuWine vin({String type = 'red', double tanins = 5, double boise = 3, double douceur = 1, List<String> tags = const [], String nom = 'Vin'}) => MenuWine(
        id: nom,
        name: nom,
        producer: 'Domaine',
        wineType: type,
        tags: tags,
        metrics: MenuWineRadarMetrics(tannins: tanins, acidity: 5, body: 5, fruit: 5, oak: boise, minerality: 5, butteriness: 0, sweetness: douceur),
      );

  TasteProfile profil({List<String> types = const ['Rouge'], List<String> aversions = const [], Map<String, Map<String, double>> palais = const {},
          Map<String, double> depart = const {'tannin': 5}}) =>
      TasteProfile(
        id: 'moi',
        name: 'Moi',
        isPrimary: true,
        favoriteTypes: types,
        favoriteRegions: const ['Bordeaux'],
        favoriteGrapes: const ['Merlot'],
        dislikedCharacteristics: aversions,
        palaisDeDepart: depart,
        palais: palais,
      );

  double? points(ExplicationDuScore? e, String debut) =>
      e?.raisons.where((r) => r.phrase.startsWith(debut)).firstOrNull?.points;

  // Tanins à 9 : le plafond de l'aversion, devenue progressive le 02/12 (à 8, −22).
  group('les aversions', () {
    test('« tanin », la clé du palais de départ, pèse enfin dans le pourcentage', () {
      for (final phrase in ['tanin', 'Trop tannique', 'Tanins trop râpeux']) {
        final e = ExplicationDuScore.expliquer(vin(tanins: 9), profil(aversions: [phrase]));
        expect(points(e, 'Des tanins marqués'), -25, reason: phrase);
      }
    });

    test('dite trois fois, elle ne retire ses points qu\'une fois', () {
      final e = ExplicationDuScore.expliquer(vin(tanins: 9), profil(aversions: ['tanin', 'Trop tannique', 'Tanins trop râpeux']));
      expect(points(e, 'Des tanins marqués'), -25);
    });

    test('à table, deux phrases sur les tanins ne comptent pas double, et ne font qu\'une alerte', () {
      GuestProfile camille(List<String> aversions) => GuestProfile(id: 'c', name: 'Camille', dislikedCharacteristics: aversions);
      final une = MenuTableMatcherEngine.classerLaCarte(menuWines: [vin(tanins: 9)], guests: [camille(['tanin'])]).single;
      final trois = MenuTableMatcherEngine.classerLaCarte(
          menuWines: [vin(tanins: 9)], guests: [camille(['tanin', 'Trop tannique', 'Tanins durs'])]).single;
      expect(une.aversionAlerts, hasLength(1));
      expect(trois.aversionAlerts, hasLength(1));
      expect(trois.harmonyScore, une.harmonyScore);
    });

    test('la table des avis divergents : Arthur puissant, Camille sans tanins — le rouge souple gagne', () {
      final resultat = MenuTableMatcherEngine.classerLaCarte(menuWines: [
        vin(tanins: 9, nom: 'Madiran'),
        vin(tanins: 3, nom: 'Fleurie'),
      ], guests: const [
        GuestProfile(id: 'a', name: 'Arthur', favoriteTypes: ['Rouge']),
        GuestProfile(id: 'c', name: 'Camille', favoriteTypes: ['Rouge'], dislikedCharacteristics: ['tanin']),
      ]);
      expect(resultat.first.menuWine.name, 'Fleurie');
    });
  });

  group('une plage qui plaît', () {
    test('ne retire jamais de points', () {
      for (var tanins = 0.0; tanins <= 10; tanins += 0.5) {
        for (var boise = 0.0; boise <= 10; boise += 0.5) {
          final p = profil(depart: const {'tannin': 2, 'oak': 1}).copyWith(zonesPalais: {
            FamillesDeVins.rouge: {
              AxesDuPalais.tanins: const [(0.0, 10.0)],
              AxesDuPalais.boise: const [(0.0, 10.0)],
            },
          });
          final e = ExplicationDuScore.expliquer(vin(tanins: tanins, boise: boise), p)!;
          for (final r in e.raisons.where((r) => r.phrase.contains('comme vous'))) {
            expect(r.points, greaterThanOrEqualTo(0), reason: 'tanins $tanins, boisé $boise : ${r.phrase}');
          }
        }
      }
    });
  });

  group('la couleur', () {
    double? couleur(MenuWine v, List<String> types) {
      final e = ExplicationDuScore.expliquer(v, profil(types: types))!;
      return e.raisons.where((r) => r.phrase.startsWith('Vous aimez') || r.phrase.startsWith('Pas dans')).firstOrNull?.points;
    }

    test('se lit en français, en anglais, et sans accents', () {
      expect(couleur(vin(), ['Rouge puissant & structuré']), 4);
      expect(couleur(vin(), ['red']), 4);
      expect(couleur(vin(type: 'white'), ['Dry white']), 4);
      expect(couleur(vin(type: 'rose'), ['Rose']), 4);
      expect(couleur(vin(type: 'rose'), ['Rosé de gastronomie']), 4);
      expect(couleur(vin(type: 'sparkling'), ['Sparkling']), 4);
      expect(couleur(vin(type: 'sparkling'), ['Champagne & Effervescents']), 4);
      expect(couleur(vin(type: 'white'), ['red']), -10);
      expect(couleur(vin(), ['Prepared']), isNull, reason: '« red » dans un mot n\'est pas la couleur');
    });

    test('« Moelleux » aime les vins doux, et eux seuls', () {
      expect(couleur(vin(type: 'dessert', douceur: 8), ['Moelleux / Liquoreux']), 4);
      expect(couleur(vin(type: 'white', douceur: 6), ['Moelleux / Liquoreux']), 4);
      expect(couleur(vin(type: 'white', douceur: 1), ['Moelleux / Liquoreux']), -10);
    });

    test('« Nature » seul n\'exclut aucune couleur, et reconnaît un vin nature', () {
      expect(couleur(vin(), ['Vins Nature & Biodynamie']), isNull);
      expect(couleur(vin(type: 'white'), ['Vins Nature & Biodynamie']), isNull);
      expect(couleur(vin(tags: ['nature']), ['Vins Nature & Biodynamie']), 4);
      expect(couleur(vin(type: 'white'), ['Vins Nature & Biodynamie', 'Rouge']), -10);
    });
  });
}
