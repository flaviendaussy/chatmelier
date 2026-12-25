import 'package:flutter_test/flutter_test.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/domain/wine_service_advisor.dart';
import 'package:chatmelier/shared/widgets/grape_chart.dart';

void main() {
  group('WineServiceAdvisor Tests', () {
    test('Young powerful Bordeaux should require 2 hours in carafe at 16-17°C', () {
      final currentYear = DateTime.now().year;
      final advice = WineServiceAdvisor.computeAdvice(
        wineType: 'red',
        vintage: currentYear - 3,
        region: 'Bordeaux',
        appellation: 'Margaux',
        producer: 'Château Margaux',
        wineName: 'Grand Vin',
      );

      expect(advice.minTemp, 16);
      expect(advice.maxTemp, 17);
      expect(advice.carafeMinutes, 120);
      expect(advice.carafeLabel, contains('2h'));
      expect(advice.glasswareType, contains('Bordeaux'));
    });

    test('un chablis se sert frais et sans carafe, un meursault et un chablis grand cru respirent (24/12)', () {
      WineServiceAdvice servir(String appellation) => WineServiceAdvisor.computeAdvice(
          wineType: 'white', vintage: 2022, region: 'Bourgogne', appellation: appellation, producer: null, wineName: appellation);
      for (final vif in ['Chablis', 'Petit Chablis', 'Bourgogne Aligoté', 'Bouzeron', 'Saint-Bris']) {
        expect(servir(vif).carafeMinutes, 0, reason: vif);
        expect(servir(vif).decantingAdvice, isNot(contains('brioche')), reason: vif);
      }
      for (final ample in ['Meursault', 'Chablis Grand Cru']) {
        expect(servir(ample).carafeMinutes, 30, reason: ample);
      }
    });

    test('Old mature Bordeaux (25 years) should NOT be carafed', () {
      final currentYear = DateTime.now().year;
      final advice = WineServiceAdvisor.computeAdvice(
        wineType: 'red',
        vintage: currentYear - 25,
        region: 'Bordeaux',
        appellation: 'Pauillac',
        producer: 'Château Latour',
        wineName: 'Premier Grand Cru',
      );

      expect(advice.minTemp, 17);
      expect(advice.maxTemp, 18);
      expect(advice.carafeMinutes, 0);
      expect(advice.carafeLabel, contains('Pas de carafage'));
      expect(advice.decantingAdvice, contains('Éviter le carafage'));
    });

    // 16/10, Flavien, sur un crozes-hermitage 2024 de Combier : « vérifie s'il faut vraiment
    // le carafer 2h ». « hermitage » est dans « crozes-hermitage » : il était carafé comme un
    // hermitage, et tout rouge du Rhône de moins de huit ans avec lui.
    test('le temps de carafe suit la garde de l\'appellation, pas la seule région', () {
      final annee = DateTime.now().year;
      WineServiceAdvice conseil(String appellation, String producteur, int age) => WineServiceAdvisor.computeAdvice(
            wineType: 'red',
            vintage: annee - age,
            region: 'Vallée du Rhône',
            appellation: appellation,
            producer: producteur,
            wineName: appellation,
          );
      // Un crozes jeune, avant son apogée : une heure.
      final crozes = conseil('Crozes-Hermitage', 'Domaine Combier', 2);
      expect(crozes.carafeMinutes, 60);
      expect(crozes.carafeLabel, '1h en carafe');
      expect(crozes.decantingAdvice, isNot(contains('2 heures')));
      // Un côtes-du-rhône de deux ans, fait pour être bu jeune : une aération.
      expect(conseil('Côtes du Rhône', 'Domaine Jamet', 2).carafeMinutes, 30);
      // Un hermitage de trois ans, grand vin de garde encore fermé : deux heures.
      expect(conseil('Hermitage', 'Jean-Louis Chave', 3).carafeMinutes, 120);
      // Et le mot juste : un carafage, pas un « caravage ».
      expect(conseil('Hermitage', 'Jean-Louis Chave', 3).decantingAdvice, startsWith('Carafage'));
    });

    // 24/12 : le conseil suit la garde du vin lui-même, celle que montre sa fiche.
    test('la garde du vin décide : fermé, il se carafe ; passé, plus du tout', () {
      final annee = DateTime.now().year;
      Wine rouge(String nom, int age, {int? debut, int? pic, int? finPic, int? fin}) => Wine(
          id: nom, name: nom, type: 'red', region: 'Bordeaux', country: 'France', appellation: 'Pauillac', vintage: annee - age,
          drinkStart: debut == null ? null : annee + debut, peakStart: pic == null ? null : annee + pic,
          peakEnd: finPic == null ? null : annee + finPic, drinkEnd: fin == null ? null : annee + fin, liensExternes: const {Apogee.cleSource: 'sources_web'});
      // Un premier cru de 21 ans dont l'apogée est encore devant lui.
      expect(WineServiceAdvisor.pour(rouge('Grand Vin', 21, debut: -3, pic: 5, finPic: 20, fin: 35)).carafeMinutes, 120);
      // Un bandol de sept ans, à un an de son apogée : une heure, pas deux (24/12).
      expect(WineServiceAdvisor.pour(rouge('Bandol', 7, debut: -4, pic: 1, finPic: 9, fin: 14)).carafeMinutes, 60);
      expect(WineServiceAdvisor.pour(rouge('Bandol', 9, debut: -6, pic: -1, finPic: 7, fin: 12)).carafeMinutes, 45);
      // Vingt et un ans, en pleine apogée : on débouche, on ne carafe pas.
      expect(WineServiceAdvisor.pour(rouge('Grand Vin', 21, debut: -12, pic: -6, finPic: 5, fin: 12)).carafeMinutes, 0);
      // Quatorze ans pour un vin qui en tenait dix : l'air l'achèverait.
      expect(WineServiceAdvisor.pour(rouge('Petit Vin', 14, debut: -12, pic: -10, finPic: -7, fin: -4)).carafeMinutes, 0);
    });

    test('chaque muté à sa température, un liquoreux au frais', () {
      WineServiceAdvice servir(String type, String nom, {int? millesime}) => WineServiceAdvisor.computeAdvice(
          wineType: type, vintage: millesime, region: null, appellation: null, producer: null, wineName: nom);
      expect(servir('fortified', 'Fonseca Porto Vintage', millesime: 1994).minTemp, 16);
      expect(servir('fortified', 'Fonseca Porto Vintage', millesime: 1994).carafeMinutes, 60);
      expect(servir('fortified', 'Porto Tawny 20 ans').minTemp, 12);
      expect(servir('fortified', 'Porto Tawny 20 ans').carafeMinutes, 0);
      expect(servir('fortified', 'Colheita', millesime: 1985).minTemp, 12);
      expect(servir('fortified', 'Tio Pepe Fino').maxTemp, 9);
      expect(servir('fortified', 'Muscat de Beaumes-de-Venise', millesime: 2022).maxTemp, 10);
      expect(servir('Blanc liquoreux', 'Sauternes', millesime: 2015).maxTemp, 9);
    });

    test('Delicate Burgundy Pinot Noir should recommend balloon glass and 14-16°C', () {
      final advice = WineServiceAdvisor.computeAdvice(
        wineType: 'red',
        vintage: 2021,
        region: 'Bourgogne',
        appellation: 'Vosne-Romanée',
        producer: 'Domaine de la Romanée-Conti',
        wineName: 'Vosne-Romanée',
      );

      expect(advice.minTemp, 14);
      expect(advice.maxTemp, 16);
      expect(advice.glasswareType, contains('ballon'));
    });

    test('Rich White Burgundy (Meursault) should recommend 11-13°C with mild decanting', () {
      final advice = WineServiceAdvisor.computeAdvice(
        wineType: 'white',
        vintage: 2020,
        region: 'Bourgogne',
        appellation: 'Meursault',
        producer: 'Domaine des Comtes Lafon',
        wineName: 'Charmes',
      );

      expect(advice.minTemp, 11);
      expect(advice.maxTemp, 13);
      expect(advice.carafeMinutes, 30);
      expect(advice.glasswareType, contains('Bourgogne blanc'));
    });

    test('Crisp White (Sancerre) should recommend 9-11°C with direct service', () {
      final advice = WineServiceAdvisor.computeAdvice(
        wineType: 'white',
        vintage: 2023,
        region: 'Vallée de la Loire',
        appellation: 'Sancerre',
        producer: 'Henri Bourgeois',
        wineName: 'Les Baronnes',
      );

      expect(advice.minTemp, 9);
      expect(advice.maxTemp, 11);
      expect(advice.carafeMinutes, 0);
      expect(advice.carafeLabel, contains('direct'));
    });

    test('Champagne / Sparkling should recommend 8-10°C in tulip glass, a vintage one 10-12°C', () {
      WineServiceAdvice servir(int? millesime, {String region = 'Champagne'}) => WineServiceAdvisor.computeAdvice(
          wineType: 'sparkling', vintage: millesime, region: region, appellation: region, producer: null, wineName: 'Brut');
      expect(servir(null).minTemp, 8);
      expect(servir(null).maxTemp, 10);
      expect(servir(2012).minTemp, 10);
      expect(servir(2012).maxTemp, 12);
      expect(servir(DateTime.now().year - 1, region: 'Vénétie').maxTemp, 10, reason: 'un prosecco de l\'année');
      for (final a in [servir(null), servir(2012)]) {
        expect(a.carafeMinutes, 0);
        expect(a.glasswareType, contains('tulipe'));
      }
    });

    test('un vin jaune se chambre et s\'ouvre bien avant, pas un arbois ouillé', () {
      WineServiceAdvice servir(String appellation, String nom) => WineServiceAdvisor.computeAdvice(
          wineType: 'white', vintage: 2014, region: 'Jura', appellation: appellation, producer: null, wineName: nom);
      for (final v in [servir('Château-Chalon', 'Jean Macle'), servir('Arbois', 'Vin Jaune')]) {
        expect(v.minTemp, 13);
        expect(v.carafeMinutes, 120);
      }
      expect(servir('Arbois', 'Savagnin ouillé').maxTemp, 11);
      expect(servir('Arbois', 'Savagnin ouillé').carafeMinutes, 0);
    });

    test('Sweet wine (Sauternes) should recommend 7-9°C', () {
      final advice = WineServiceAdvisor.computeAdvice(
        wineType: 'sweet',
        vintage: 2015,
        region: 'Bordeaux',
        appellation: 'Sauternes',
        producer: 'Château d\'Yquem',
        wineName: 'Grand Vin',
      );

      expect(advice.minTemp, 7);
      expect(advice.maxTemp, 9);
      expect(advice.carafeMinutes, 15);
    });
  });

  group('WineOenologyAdvisor Tests', () {
    test('Grand Cru Bordeaux with explicit verified data should retain technical fields', () {
      final advice = WineOenologyAdvisor.computeAdvice(
        wineType: 'red',
        vintage: 2019,
        region: 'Bordeaux',
        appellation: 'Pauillac',
        producer: 'Château Latour',
        wineName: 'Premier Grand Cru Classé',
        explicitBarrelAging: '18 à 24 mois en barriques',
        explicitVinification: 'Égrappage total et tri optique',
        explicitMalolactic: '100% réalisée en barriques',
        explicitHarvest: 'Vendanges manuelles parcellaires',
        isVerified: true,
      );

      expect(advice.hasTechnicalData, isTrue);
      expect(advice.barrelAgingDuration, contains('18 à 24 mois'));
      expect(advice.vinificationMethod, contains('Égrappage total'));
      expect(advice.malolacticFermentation, contains('100% réalisée'));
      expect(advice.harvestMethod, contains('manuelles'));
      // Assertion sur la PROPRIÉTÉ, pas sur la chaîne : un premier grand cru classé doit
      // recevoir une longévité de premier grand cru classé. Les bornes exactes ont changé
      // avec la table de référence (`aging_reference.dart`) et sont désormais plus justes —
      // un Latour 2019 s'ouvre vers 2027, pas en 2039.
      final finLatour = RegExp(r'à (\d+) ans').firstMatch(advice.agingPotential);
      expect(finLatour, isNotNull);
      expect(int.parse(finLatour!.group(1)!), greaterThanOrEqualTo(35),
          reason: 'Un premier grand cru du Médoc tient quarante ans.');
    });

    test('Wine without verified data should not fabricate technical details but compute aging potential', () {
      final advice = WineOenologyAdvisor.computeAdvice(
        wineType: 'white',
        vintage: 2020,
        region: 'Bourgogne',
        appellation: 'Chablis Grand Cru',
        producer: 'Domaine Laroche',
        wineName: 'Les Clos Grand Cru',
      );

      expect(advice.hasTechnicalData, isFalse);
      expect(advice.barrelAgingDuration, isNull);
      expect(advice.malolacticFermentation, isNull);
      final finChablis = RegExp(r'à (\d+) ans').firstMatch(advice.agingPotential);
      expect(finChablis, isNotNull);
      // Laroche Les Clos 2020 : la critique le boit jusque vers 2035. Vingt ans et plus,
      // c'est l'exception des plus grands (Raveneau, Dauvissat), pas le cas général.
      final fin = int.parse(finChablis!.group(1)!);
      expect(fin, inInclusiveRange(15, 20),
          reason: 'Un Chablis grand cru se garde une quinzaine d\'années.');
    });
  });

  group('GrapeBlendResolver Tests', () {
    test('Chablis should resolve to 100% Chardonnay', () {
      final grapes = GrapeBlendResolver.resolveGrapes(
        existingGrapes: const [],
        wineType: 'white',
        appellation: 'Chablis Grand Cru',
        region: 'Bourgogne',
        wineName: 'Domaine Laroche Chablis Grand Cru',
      );

      expect(grapes.length, 1);
      expect(grapes.first.name, 'Chardonnay');
      expect(grapes.first.pct, 100);
    });

    test('Bordeaux Médoc should resolve typical sommelier encépagement for Médoc appellation', () {
      final grapes = GrapeBlendResolver.resolveGrapes(
        existingGrapes: const [],
        wineType: 'red',
        appellation: 'Pauillac',
        region: 'Bordeaux',
        wineName: 'Château Grand Vin',
      );

      expect(grapes.isNotEmpty, isTrue);
      expect(grapes.map((g) => g.name), containsAll(['Cabernet Sauvignon', 'Merlot', 'Cabernet Franc', 'Petit Verdot']));
      expect(grapes.first.name, 'Cabernet Sauvignon');
      expect(grapes.first.pct, 65.0);
      final totalPct = grapes.fold<double>(0.0, (sum, g) => sum + (g.pct ?? 0.0));
      expect(totalPct, 100.0);
    });
  });
}
