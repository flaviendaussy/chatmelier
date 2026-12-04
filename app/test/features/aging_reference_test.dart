import 'package:flutter_test/flutter_test.dart';

import 'package:chatmelier/features/cellar/domain/aging_reference.dart';
import 'package:chatmelier/features/cellar/domain/wine_service_advisor.dart';

/// La fenêtre d'apogée, qui est au centre de la fiche d'un vin.
///
/// Remonté par un utilisateur : un Margaux 1987 affichait une apogée 1989-1991 — deux
/// ans après la vendange — et « PASSÉ L'APOGÉE ». Audit sur une cave réelle de
/// 41 bouteilles : 78 % des fenêtres renvoyées par l'enrichissement étaient plus courtes
/// que ce que la catégorie du vin implique, de 4,3 ans en moyenne.
///
/// Cause : le code acceptait la fenêtre de l'IA dès qu'elle était cohérente AVEC
/// ELLE-MÊME, sans jamais la confronter à l'appellation. La table de savoir métier
/// n'était consultée que si l'IA ne répondait rien — l'inverse de ce qu'il faudrait.
void main() {
  ({int debut, int fin, int picDebut, int picFin}) fenetre({
    required String type,
    required int millesime,
    String? pays,
    String? region,
    String? appellation,
    String? classification,
    String? nom,
    List<String> cepages = const [],
    int? iaDebut,
    int? iaFin,
  }) {
    final w = WineOenologyAdvisor.computeDrinkingWindow(
      wineType: type,
      vintage: millesime,
      country: pays,
      region: region,
      appellation: appellation,
      classification: classification,
      wineName: nom,
      grapes: cepages,
      explicitDrinkStart: iaDebut,
      explicitDrinkEnd: iaFin,
    );
    return (
      debut: w.drinkStart - millesime,
      fin: w.drinkEnd - millesime,
      picDebut: w.peakStart - millesime,
      picFin: w.peakEnd - millesime,
    );
  }

  // 04/12 : la fenêtre de l'IA n'est plus confrontée à une enveloppe d'appellation — elle est gardée tant
  // qu'elle tient physiquement (hiérarchie de vérité). Ces cas mesurent donc l'ESTIMATION LOCALE, celle
  // d'un vin sans fenêtre (import, hors ligne, ajout rapide).
  group('🍷 Le cas signalé', () {
    test('un Margaux ne meurt pas douze ans après la vendange', () {
      final f = fenetre(
        type: 'red', millesime: 1987, region: 'Bordeaux', appellation: 'Margaux',
        nom: 'Château X',
      );
      expect(f.fin, greaterThanOrEqualTo(20), reason: 'Un Bordeaux du Médoc en tient vingt.');
      expect(f.picDebut, greaterThanOrEqualTo(6),
          reason: 'Un pic à quatre ans est absurde pour un Margaux.');
    });

    test('le rang du vin change la longévité dans la même appellation', () {
      final simple = fenetre(
        type: 'red', millesime: 1987, region: 'Bordeaux', appellation: 'Margaux',
        nom: 'Château X',
      );
      final premier = fenetre(
        type: 'red', millesime: 1987, region: 'Bordeaux', appellation: 'Margaux',
        nom: 'Château Margaux', classification: 'Premier Grand Cru Classé',
      );
      expect(premier.fin, greaterThan(simple.fin + 10),
          reason: 'Deux Margaux n\'ont pas la même longévité : c\'est la dimension qui '
              'manquait entièrement.');
    });
  });

  group('🍯 La catégorie qui manquait : les vins doux', () {
    test('un Sauternes n\'est pas un Sancerre', () {
      final f = fenetre(
        type: 'Moelleux', millesime: 2022, region: 'Bordeaux',
        appellation: 'Sauternes',
      );
      expect(f.fin, greaterThanOrEqualTo(30),
          reason: 'Avant, un Sauternes tombait dans « blancs frais » : sept ans. Un '
              'Sauternes se garde vingt à cent ans.');
    });

    test('un Porto Vintage tient des décennies', () {
      final f = fenetre(
        type: 'Fortifié', millesime: 2016, pays: 'Portugal',
        appellation: 'Vintage Port',
      );
      expect(f.fin, greaterThanOrEqualTo(40));
    });
  });

  group('🌍 Hors de France', () {
    test('un Aglianico du Vulture n\'est pas un rouge générique', () {
      final f = fenetre(
        type: 'red', millesime: 2018, pays: 'Italie',
        appellation: 'Aglianico del Vulture', cepages: ['Aglianico'],
      );
      // Un Aglianico du Vulture courant tient une quinzaine d'années ; le générique
      // rouge en donne neuf.
      expect(f.fin, greaterThanOrEqualTo(14),
          reason: 'Il ne doit pas tomber dans le générique par couleur.');
    });

    test('un Barolo vit plus longtemps qu\'un Chianti', () {
      final barolo = fenetre(
          type: 'red', millesime: 2018, pays: 'Italie', appellation: 'Barolo');
      final chianti = fenetre(
          type: 'red', millesime: 2018, pays: 'Italie', appellation: 'Chianti Classico');
      expect(barolo.fin, greaterThan(chianti.fin));
    });

    test('un chilien, un espagnol et un australien sont reconnus', () {
      expect(fenetre(type: 'red', millesime: 2020, pays: 'Chili',
              appellation: 'Valle del Maipo').fin, greaterThanOrEqualTo(10));
      expect(fenetre(type: 'white', millesime: 2024, pays: 'Portugal',
              appellation: 'Vinho Verde').fin, lessThan(12));
      expect(fenetre(type: 'red', millesime: 2020, pays: 'Australie',
              appellation: 'Barossa Valley').fin, greaterThanOrEqualTo(12));
    });
  });

  group('🌹 Les rosés ne sont pas une seule catégorie', () {
    test('un Bandol rosé n\'est pas un rosé de soif', () {
      // Porté par le mourvèdre, il tient 5 à 10 ans — et Domaine de Terrebrune en sert
      // couramment des bouteilles de vingt ans. Il tombait dans le rosé générique :
      // trois ans, soit la pire erreur possible sur ce vin.
      final bandol = fenetre(
          type: 'Rosé', millesime: 2022, region: 'Provence', appellation: 'Bandol',
          nom: 'Domaine de Terrebrune');
      final provence = fenetre(
          type: 'Rosé', millesime: 2022, region: 'Provence',
          appellation: 'Côtes de Provence');
      expect(bandol.fin, greaterThanOrEqualTo(10));
      expect(bandol.fin, greaterThan(provence.fin + 5));
    });

    test('un Tavel n\'hérite pas de la garde des crus du Rhône', () {
      // Tavel figurait parmi les crus du Rhône méridional, règle sans contrainte de
      // couleur : ce rosé y recevait vingt ans.
      final f = fenetre(type: 'Rosé', millesime: 2023, appellation: 'Tavel');
      expect(f.fin, lessThanOrEqualTo(10));
    });

    test('un Bandol blanc se garde un peu plus qu\'un blanc de Provence', () {
      final f = fenetre(
          type: 'Blanc', millesime: 2022, region: 'Provence', appellation: 'Bandol');
      final provence = fenetre(
          type: 'Blanc', millesime: 2022, region: 'Provence', appellation: 'Côtes de Provence');
      expect(f.fin, greaterThan(provence.fin));
      expect(f.fin, lessThanOrEqualTo(10), reason: 'un blanc de Provence n\'est pas un vin de longue garde');
    });

    test('un Bandol rosé courant n\'est pas un vin de garde (30/09)', () {
      // La base en donnait quatorze ans : des rosés 2023 s'affichaient « à boire jusqu'en
      // 2037 ».
      final f = fenetre(
          type: 'Rosé', millesime: 2023, region: 'Provence', appellation: 'Bandol',
          nom: 'Coste Brune Cuvée Prestige', iaDebut: 2024, iaFin: 2037);
      expect(f.fin, lessThanOrEqualTo(6));
    });
  });

  test('le mourvèdre espagnol vaut le mourvèdre français', () {
    // Jumilla, Yecla, Alicante : même cépage que le Bandol, même aptitude à la garde,
    // et absents de la table — ils tombaient dans le générique espagnol.
    final f = fenetre(
        type: 'red', millesime: 2019, pays: 'Espagne', appellation: 'Jumilla',
        nom: 'Clio', cepages: ['Monastrell']);
    expect(f.fin, greaterThanOrEqualTo(14),
        reason: 'El Nido « Clio » est donné pour 10 à 15 ans.');
  });

  group('🛡️ Ce que l\'enveloppe rejette', () {
    test('une fenêtre qui commence avant la vendange est impossible', () {
      // Constaté en cave : un « Pur Ju 2024 » avec un début en 2023.
      final f = fenetre(
        type: 'red', millesime: 2024, region: 'IGP Méditerranée',
        iaDebut: 2023, iaFin: 2025,
      );
      expect(f.debut, greaterThanOrEqualTo(0),
          reason: 'On ne boit pas un vin avant de l\'avoir vendangé.');
    });

    test('une fenêtre plausible est conservée telle quelle', () {
      // L'IA connaît le domaine et le millésime : quand elle reste dans la fourchette
      // de sa catégorie, elle est plus précise que la table.
      final f = fenetre(
        type: 'red', millesime: 2022, appellation: 'Morgon',
        iaDebut: 2024, iaFin: 2030,
      );
      expect(f.fin, equals(8), reason: 'Morgon : 5 à 12 ans. Huit y tient, on garde.');
    });

    test('04/12 : une fenêtre courte mais physique est gardée, une fenêtre impossible ne l\'est pas', () {
      // Trois ans pour un Bordeaux rouge : courte, pas impossible — la vérification en ligne et le script
      // de la base la reprendront, l'app ne la remplace plus par une moyenne.
      final courte = fenetre(type: 'red', millesime: 2019, region: 'Bordeaux', iaDebut: 2020, iaFin: 2022);
      expect(courte.fin, 3);
      // Finie l'année de la vendange : impossible, l'estimation locale la remplace.
      final impossible = fenetre(type: 'red', millesime: 2019, region: 'Bordeaux', iaDebut: 2019, iaFin: 2019);
      expect(impossible.fin, greaterThanOrEqualTo(8));
    });

    test('04/12 : au-delà de la vie physique d\'un rosé, la fenêtre est rejetée', () {
      // Un rosé sec non boisé « à boire jusqu'en 2037 » : dix ans au plus.
      final f = fenetre(type: 'rose', millesime: 2023, appellation: 'Côtes de Provence', iaDebut: 2024, iaFin: 2037);
      expect(f.fin, lessThanOrEqualTo(5));
      // Un rouge de coopérative jusqu'en 2051 (trente ans) reste physiquement possible : gardé.
      final rouge = fenetre(
        type: 'red', millesime: 2021, region: 'Vallée du Rhône', appellation: 'Cairanne',
        nom: 'Réserve des Hospitaliers', iaDebut: 2025, iaFin: 2051,
      );
      expect(rouge.fin, 30);
    });
  });

  group('🔎 Revue bouteille par bouteille d\'une cave réelle', () {
    test('un champagne sans millésime ne se garde pas vingt-cinq ans', () {
      // Sans millésime, le code en invente un (`année - 3`) puis applique la fenêtre de
      // la catégorie. Un brut non millésimé y récoltait vingt-cinq ans ; il se boit dans
      // les trois à cinq.
      final w = WineOenologyAdvisor.computeDrinkingWindow(
          wineType: 'sparkling', vintage: null, appellation: 'Champagne');
      expect(w.drinkEnd - w.vintage, lessThanOrEqualTo(5));
      expect(w.agingPotentialText, contains('Sans millésime'));
    });

    test('un second vin se boit avant le grand vin', () {
      // « Les Hauts de Lynch-Moussas » héritait des vingt-deux ans d'un Haut-Médoc de
      // garde. Un second vin est vinifié pour être accessible.
      final second = fenetre(
          type: 'red', millesime: 2018, region: 'Bordeaux',
          appellation: 'Haut-Médoc', nom: 'Les Hauts de Lynch-Moussas');
      final grand = fenetre(
          type: 'red', millesime: 2018, region: 'Bordeaux',
          appellation: 'Haut-Médoc', nom: 'Château Lynch-Moussas');
      expect(second.fin, lessThan(grand.fin));
      expect(second.fin, lessThanOrEqualTo(15));
    });

    test('Crianza est le premier échelon espagnol, pas le haut', () {
      // Joven < Crianza < Reserva < Gran Reserva. Classer Crianza en supérieur donnait
      // vingt-sept ans à un Ribera del Duero qui en tient cinq à douze ; en entrée de gamme (jusqu'au
      // 04/12), sept. C'est la garde ordinaire de l'appellation.
      expect(AgingReference.rangDe(nom: 'Tinto Crianza'), WineTier.standard);
      final f = fenetre(
          type: 'red', millesime: 2023, pays: 'Espagne',
          appellation: 'Ribera del Duero', nom: 'Tinto Crianza');
      expect(f.fin, lessThanOrEqualTo(14));
    });

    test('une appellation régionale de Bourgogne n\'est pas un village', () {
      final regional = fenetre(
          type: 'red', millesime: 2022, region: 'Bourgogne',
          appellation: 'Bourgogne Hautes Côtes de Nuits');
      final village = fenetre(
          type: 'red', millesime: 2022, region: 'Bourgogne',
          appellation: 'Gevrey-Chambertin');
      expect(regional.fin, lessThan(village.fin));
      expect(regional.fin, lessThanOrEqualTo(12));
    });
  });

  group('🏅 Les mentions de rang', () {
    test('le sommet prime sur le supérieur', () {
      // « Gran Reserva » contient « reserva » : tester « reserva » d'abord classerait
      // tous les Gran Reserva en supérieur.
      expect(AgingReference.rangDe(nom: 'Rioja Gran Reserva'), WineTier.sommet);
      expect(AgingReference.rangDe(nom: 'Rioja Reserva'), WineTier.superieur);
      // Crianza est le PREMIER échelon de vieillissement espagnol, la garde ordinaire (04/12).
      expect(AgingReference.rangDe(nom: 'Rioja Crianza'), WineTier.standard);
      expect(AgingReference.rangDe(nom: 'Rioja Joven'), WineTier.entree);
      expect(AgingReference.rangDe(nom: 'Rioja'), WineTier.standard);
    });

    test('les mentions italiennes et allemandes sont reconnues', () {
      // 04/12 : Riserva et Auslese au rang « premier cru » (× 1,3) ; « Classico » n'est pas un rang.
      expect(AgingReference.rangDe(nom: 'Chianti Classico Riserva'), WineTier.premierCru);
      expect(AgingReference.rangDe(nom: 'Valpolicella Classico'), WineTier.standard);
      expect(AgingReference.rangDe(nom: 'Riesling Auslese'), WineTier.premierCru);
      expect(AgingReference.rangDe(nom: 'Riesling Trockenbeerenauslese'), WineTier.sommet);
      expect(AgingReference.rangDe(nom: 'Riesling Kabinett'), WineTier.standard);
      expect(AgingReference.rangDe(nom: 'Gavi', appellation: 'Gavi DOCG'), WineTier.standard);
    });
  });
}
