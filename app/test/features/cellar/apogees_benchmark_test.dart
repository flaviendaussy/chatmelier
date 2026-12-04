// Banc d'essai des apogées (refonte du 04/12, DEMANDE_apogees_2026-12-04.md).
//
// Des vins réels de la production — les pièges que l'audit a trouvés — et les grands archétypes du
// monde : chaque fenêtre doit tomber dans la vraie fourchette œnologique, et la hiérarchie de vérité
// tenir (la personne, puis une recherche, puis le sommelier, puis l'estimation locale). L'année est figée
// à 2026 pour que le banc ne dérive pas.
import 'package:chatmelier/features/cellar/domain/aging_reference.dart';
import 'package:chatmelier/features/cellar/domain/aging_simulator_engine.dart';
import 'package:chatmelier/features/cellar/domain/apogee_backfill.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/qualite_millesime.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/domain/wine_service_advisor.dart';
import 'package:chatmelier/features/cellar/domain/wine_world/wine_world.dart';
import 'package:chatmelier/features/stats/data/stats_repository.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

const annee = 2026;

Wine vin(
  String nom, {
  String type = 'red',
  int? millesime,
  String pays = 'France',
  String region = '',
  String? appellation,
  String? producteur,
  String? classification,
  String? cuvee,
  List<String> cepages = const [],
  int? debut,
  int? fin,
  int? pic1,
  int? pic2,
  List<String> userOverrides = const [],
  Map<String, dynamic> liens = const {},
}) =>
    Wine(
      id: 'w_$nom',
      name: nom,
      type: type,
      vintage: millesime,
      country: pays,
      region: region,
      appellation: appellation,
      producer: producteur,
      classification: classification,
      cuveeParcel: cuvee,
      grapes: [for (final c in cepages) Grape(name: c)],
      drinkStart: debut,
      drinkEnd: fin,
      peakStart: pic1,
      peakEnd: pic2,
      userOverrides: userOverrides,
      liensExternes: liens,
    );

Bottle bouteille(Wine w, {String format = '75cl', DateTime? achat, int quantite = 1}) => Bottle(
      id: 'b_${w.id}_$format',
      cellarId: 'c',
      wineId: w.id,
      addedBy: 'u',
      ownerId: 'u',
      createdAt: DateTime(2025, 3, 1),
      purchaseDate: achat,
      quantity: quantite,
      wine: w,
      bottleSize: format,
    );

/// La fenêtre affichée en 2026, en années absolues.
WineDrinkingWindowData f(Wine w) => w.fenetreEn(annee);

/// La garde (fin − millésime) de l'estimation affichée.
int garde(Wine w) => f(w).drinkEnd - w.vintage!;

void main() {
  setUp(() => Langue.code = 'fr');

  group('🪤 Les pièges réels de la production', () {
    test('Château Musar 2001 (Liban) : 2009–2043, jamais 2002–2010', () {
      final musar = vin('Château Musar', millesime: 2001, pays: 'Liban', region: 'Bekaa Valley', producteur: 'Château Musar');
      expect(f(musar).drinkStart, 2009);
      expect(f(musar).drinkEnd, 2043);
      expect(f(musar).drinkEnd, greaterThan(2010));
      // Une fenêtre de l'IA plausible est gardée telle quelle — plus jamais bornée à 13,5 ans par le rouge générique.
      final ia = vin('Château Musar', millesime: 2001, pays: 'Liban', region: 'Bekaa Valley', debut: 2008, fin: 2040, pic1: 2015, pic2: 2032);
      expect((f(ia).drinkStart, f(ia).drinkEnd, f(ia).source), (2008, 2040, SourceApogee.iaSommelier));
      // « Musar Jeune » et « Hochar » sont les vins de jeunesse de la maison.
      expect(WineWorld.reference(nom: 'Musar Jeune', producteur: 'Château Musar', pays: 'Liban'), isNull);
      // Le blanc a sa propre garde.
      expect(garde(vin('Château Musar', type: 'white', millesime: 2010, pays: 'Liban', region: 'Bekaa Valley')), 30);
    });

    test('Château St-Georges Petrus Desbois 1998 n\'est pas Pétrus', () {
      final w = vin('Petrus Desbois', millesime: 1998, region: 'Bordeaux', appellation: 'Saint-Georges-Saint-Émilion',
          producteur: 'Château Saint-Georges');
      expect(WineWorld.reference(nom: w.name, producteur: w.producer, pays: 'France', appellation: w.appellation)?.nom, isNot('Pétrus'));
      expect(garde(w), lessThan(30));
      expect(WineWorld.reference(nom: 'Pétrus', pays: 'France', appellation: 'Pomerol')?.nom, 'Pétrus', reason: 'le vrai Pétrus reste reconnu');
    });

    test('Domaine de Grange Neuve (Bergerac) 2021 n\'est pas le Grange de Penfolds', () {
      final w = vin('Domaine de Grange Neuve', millesime: 2021, region: 'Sud-Ouest', appellation: 'Bergerac', producteur: 'Domaine de Grange Neuve');
      expect(WineWorld.reference(nom: w.name, producteur: w.producer, pays: 'France', appellation: 'Bergerac')?.nom, isNot('Penfolds Grange'));
      expect(garde(w), lessThanOrEqualTo(15));
      expect(WineWorld.reference(nom: 'Grange', producteur: 'Penfolds', pays: 'Australie')?.nom, 'Penfolds Grange');
    });

    test('Domaine Rougier, IGP Mont-Caume 2023 (grenache-syrah) n\'est pas un Châteauneuf-du-Pape', () {
      final w = vin('Domaine Rougier Rouge', millesime: 2023, region: 'Provence', appellation: 'IGP Mont-Caume',
          producteur: 'Domaine Rougier', cepages: ['Grenache', 'Syrah']);
      expect(AgingReference.regionDe(pays: 'France', region: 'Provence', appellation: 'IGP Mont-Caume', cepages: const ['Grenache', 'Syrah'])?.id,
          isNot('fr_chateauneuf'));
      expect(garde(w), lessThan(12));
    });

    test('La Rosa Mayor 2019, sans pays, n\'est pas un Médoc', () {
      final w = vin('La Rosa Mayor', millesime: 2019, pays: '', cepages: ['Cabernet Sauvignon', 'Merlot']);
      expect(AgingReference.regionDe(cepages: const ['Cabernet Sauvignon', 'Merlot'])?.id, isNull);
      expect(garde(w), lessThanOrEqualTo(12));
    });

    // Les fenêtres de l'IA que l'ancienne enveloppe cassait : gardées à l'année près.
    for (final (nom, w, debut, fin) in [
      ('Château Musset Chevalier 2023, Saint-Émilion grand cru',
          vin('Château Musset Chevalier', millesime: 2023, region: 'Bordeaux', appellation: 'Saint-Émilion Grand Cru', debut: 2026, fin: 2032), 2026, 2032),
      ('Maison Jamet, Côte-Rôtie Fructus Voluptas 2024',
          vin('Côte-Rôtie Fructus Voluptas', millesime: 2024, region: 'Vallée du Rhône', appellation: 'Côte-Rôtie', producteur: 'Maison Jamet', debut: 2026, fin: 2036), 2026, 2036),
      ('Waitrose Gavi 2025 DOCG',
          vin('Waitrose Gavi', type: 'white', millesime: 2025, pays: 'Italie', region: 'Piémont', appellation: 'Gavi DOCG', debut: 2026, fin: 2028), 2026, 2028),
      ('Waitrose Côtes-du-Rhône-Villages 2023',
          vin('Waitrose Côtes du Rhône Villages', millesime: 2023, region: 'Vallée du Rhône', appellation: 'Côtes du Rhône Villages', debut: 2024, fin: 2027), 2024, 2027),
      ('De Martino Ungrafted Cinsault 2025',
          vin('De Martino Ungrafted Cinsault', millesime: 2025, pays: 'Chili', region: 'Itata', cepages: ['Cinsault'], debut: 2025, fin: 2028), 2025, 2028),
      ('Contino Rosado 2022',
          vin('Contino Rosado', type: 'rosé', millesime: 2022, pays: 'Espagne', region: 'Rioja', appellation: 'Rioja', debut: 2024, fin: 2029), 2024, 2029),
      ('Domaine Guinand, Languedoc Vieilles Vignes 2023',
          vin('Languedoc Vieilles Vignes', millesime: 2023, region: 'Languedoc', appellation: 'Languedoc', producteur: 'Domaine Guinand', debut: 2024, fin: 2028), 2024, 2028),
    ]) {
      test('$nom : la fenêtre de l\'IA est gardée ($debut–$fin)', () {
        expect((f(w).drinkStart, f(w).drinkEnd), (debut, fin));
        expect(f(w).source, SourceApogee.iaSommelier);
      });
    }

    test('Contino Rosado 2022 n\'est pas « Passé » en 2026', () {
      final w = vin('Contino Rosado', type: 'rosé', millesime: 2022, pays: 'Espagne', appellation: 'Rioja', debut: 2024, fin: 2029);
      expect(w.statutEn(annee), isNot(DrinkWindowStatus.pastPeak));
    });

    test('Château Potensac 2011 : un millésime précoce du Médoc, et un vin à enjeu', () {
      final w = vin('Château Potensac', millesime: 2011, region: 'Bordeaux', appellation: 'Médoc');
      expect(garde(w), inInclusiveRange(10, 20));
      expect(Apogee.estUnVinAEnjeu(vintage: 2011, type: 'red', nom: w.name, appellation: 'Médoc', annee: annee), isTrue);
    });

    test('Domaine de Terrebrune, Bandol rouge 2011 : la garde du domaine', () {
      final w = vin('Domaine de Terrebrune', millesime: 2011, region: 'Provence', appellation: 'Bandol');
      expect((f(w).drinkStart, f(w).drinkEnd), (2013, 2031));
      expect(w.statutEn(annee), DrinkWindowStatus.inPeak);
    });

    test('Mouton Cadet n\'est pas Mouton Rothschild', () {
      for (final nom in ['Mouton Cadet', 'Mouton Cadet Réserve', 'Baron Philippe de Rothschild Mouton Cadet']) {
        expect(WineWorld.reference(nom: nom, pays: 'France', appellation: 'Bordeaux')?.nom, isNot('Château Mouton Rothschild'), reason: nom);
      }
      expect(garde(vin('Mouton Cadet', millesime: 2020, region: 'Bordeaux', appellation: 'Bordeaux')), lessThanOrEqualTo(10));
      expect(WineWorld.reference(nom: 'Château Mouton Rothschild', pays: 'France')?.nom, 'Château Mouton Rothschild');
    });

    test('Château Haut-Brion blanc ne prend pas la garde du rouge', () {
      final blanc = vin('Château Haut-Brion Blanc', type: 'white', millesime: 2015, region: 'Bordeaux', appellation: 'Pessac-Léognan');
      final rouge = vin('Château Haut-Brion', millesime: 2015, region: 'Bordeaux', appellation: 'Pessac-Léognan');
      expect(garde(blanc), lessThan(50));
      expect(garde(rouge), greaterThan(garde(blanc)));
    });

    test('Vega Sicilia Alión et Valbuena ne prennent pas les soixante ans de l\'Único', () {
      for (final nom in ['Alión', 'Valbuena 5°']) {
        final w = vin(nom, millesime: 2018, pays: 'Espagne', appellation: 'Ribera del Duero', producteur: 'Vega Sicilia');
        expect(garde(w), lessThan(40), reason: nom);
      }
      expect(garde(vin('Único', millesime: 2012, pays: 'Espagne', appellation: 'Ribera del Duero', producteur: 'Vega Sicilia')), greaterThanOrEqualTo(55));
    });

    test('Biondi-Santi Rosso di Montalcino n\'est pas son Brunello', () {
      final rosso = vin('Biondi-Santi Rosso di Montalcino', millesime: 2020, pays: 'Italie', appellation: 'Rosso di Montalcino');
      expect(garde(rosso), lessThan(20));
    });

    test('la Barbera de Giacomo Conterno n\'est pas le Monfortino', () {
      final barbera = vin("Barbera d'Alba Cascina Francia", millesime: 2020, pays: 'Italie', appellation: "Barbera d'Alba", producteur: 'Giacomo Conterno');
      expect(garde(barbera), lessThan(25));
    });

    test('López de Heredia : ni le Cubillo ni le rosado ne sont le Tondonia', () {
      final cubillo = vin('Viña Cubillo Crianza', millesime: 2017, pays: 'Espagne', appellation: 'Rioja', producteur: 'R. López de Heredia');
      final rosado = vin('Viña Tondonia Rosado', type: 'rosé', millesime: 2012, pays: 'Espagne', appellation: 'Rioja', producteur: 'R. López de Heredia');
      expect(garde(cubillo), lessThan(40));
      expect(garde(rosado), lessThan(40));
    });

    test('un Sauternes 2022 se garde au moins quinze ans', () {
      expect(garde(vin('Château Doisy', type: 'Moelleux', millesime: 2022, region: 'Bordeaux', appellation: 'Sauternes')), greaterThanOrEqualTo(15));
    });

    test('un Crémant d\'Alsace est un crémant, pas un blanc tranquille d\'Alsace', () {
      expect(AgingReference.regionDe(pays: 'France', appellation: "Crémant d'Alsace")?.id, 'fr_cremants');
      expect(garde(vin("Crémant d'Alsace Brut", type: 'sparkling', millesime: 2021, region: 'Alsace', appellation: "Crémant d'Alsace")),
          lessThanOrEqualTo(7));
    });

    test('un vin orange se boit de un à sept ans', () {
      final w = vin('Ramato', type: 'orange', millesime: 2022, pays: 'Italie');
      expect(f(w).drinkStart - 2022, greaterThanOrEqualTo(1));
      expect(garde(w), lessThanOrEqualTo(7));
    });

    test('un porto tawny 10 ans et un whisky Balblair n\'ont pas d\'apogée, et sortent des statistiques', () {
      final tawny = vin('Porto Tawny 10 ans', type: 'fortified', millesime: 2014, pays: 'Portugal', appellation: 'Porto');
      final whisky = vin('Balblair 12', type: 'whisky', millesime: 2012, pays: 'Écosse');
      final rouge = vin('Château Potensac', millesime: 2011, appellation: 'Médoc');
      expect(tawny.statutEn(annee), DrinkWindowStatus.notApplicable);
      expect(whisky.statutEn(annee), DrinkWindowStatus.notApplicable);
      expect(bouteille(tawny).fenetreEffective, isNull);
      final stats = StatsRepository().computeStats([bouteille(tawny, quantite: 2), bouteille(whisky), bouteille(rouge, quantite: 3)]);
      expect(stats.byWindowStatus.containsKey(DrinkWindowStatus.notApplicable), isFalse);
      expect(stats.byWindowStatus.values.fold<int>(0, (a, b) => a + b), 3, reason: 'seul le Potensac compte');
    });
  });

  group('🌍 Les grands archétypes', () {
    test('un Barolo 2016 se garde vingt ans au moins', () {
      expect(garde(vin('Barolo', millesime: 2016, pays: 'Italie', appellation: 'Barolo')), greaterThanOrEqualTo(20));
    });

    test('un Beaujolais-Villages se boit dans ses cinq ou six ans', () {
      expect(garde(vin('Beaujolais-Villages', millesime: 2024, region: 'Beaujolais', appellation: 'Beaujolais-Villages')), lessThanOrEqualTo(6));
    });

    test('un Rioja Gran Reserva se garde plus qu\'un Rioja', () {
      final gr = vin('Rioja Gran Reserva', millesime: 2015, pays: 'Espagne', appellation: 'Rioja');
      final simple = vin('Rioja', millesime: 2015, pays: 'Espagne', appellation: 'Rioja');
      expect(garde(gr), greaterThan(garde(simple)));
    });

    test('un porto vintage a une garde de plusieurs décennies', () {
      final w = vin("Taylor's Vintage Port", type: 'fortified', millesime: 2017, pays: 'Portugal', appellation: 'Porto', producteur: "Taylor's");
      expect(w.statutEn(annee), isNot(DrinkWindowStatus.notApplicable));
      expect(garde(w), greaterThanOrEqualTo(40));
      // Son LBV, non.
      expect(garde(vin("Taylor's Late Bottled Vintage", type: 'fortified', millesime: 2019, pays: 'Portugal', appellation: 'Porto', producteur: "Taylor's")),
          lessThan(40));
    });

    test('un rosé cru classé de Côtes de Provence reste un vin de l\'année', () {
      expect(AgingReference.rangDe(nom: 'Clos Mireille', classification: 'Cru Classé', appellation: 'Côtes de Provence', type: 'rosé'),
          WineTier.standard);
      expect(garde(vin('Clos Mireille Rosé', type: 'rosé', millesime: 2024, region: 'Provence', appellation: 'Côtes de Provence', classification: 'Cru Classé')),
          lessThanOrEqualTo(4));
    });

    test('un Saperavi de Kakhétie a sa région', () {
      expect(AgingReference.regionDe(pays: 'Géorgie', region: 'Kakheti')?.id, 'ge_kakheti');
    });

    test('un champagne brut sans millésime compte depuis l\'achat : quatre ans', () {
      final w = vin('Champagne Brut Réserve', type: 'sparkling', region: 'Champagne', appellation: 'Champagne');
      final b = bouteille(w, achat: DateTime(2025, 6, 1));
      expect((b.fenetreEffective!.drinkStart, b.fenetreEffective!.drinkEnd), (2025, 2029));
      expect(b.fenetreEffective!.sansMillesime, isTrue);
      expect(b.statutEn(annee), DrinkWindowStatus.inPeak);
      expect(b.statutEn(2029), DrinkWindowStatus.drinkSoon);
      expect(b.statutEn(2030), DrinkWindowStatus.pastPeak);
      // La garde dite par le sommelier prime.
      final dite = vin('Champagne Brut', type: 'sparkling', appellation: 'Champagne', liens: const {'garde_nm_ans': 6});
      expect(bouteille(dite, achat: DateTime(2025)).fenetreEffective!.drinkEnd, 2031);
    });
  });

  group('🧭 La hiérarchie de vérité', () {
    test('la fenêtre écrite par la personne est sacrée : affichée telle quelle, jamais réécrite', () {
      final w = vin('Château X', millesime: 2015, region: 'Bordeaux', appellation: 'Pauillac', debut: 2016, fin: 2018, pic1: 2017, pic2: 2017,
          userOverrides: const ['ideal_drinking_start', 'ideal_drinking_end']);
      expect((f(w).drinkStart, f(w).drinkEnd, f(w).source), (2016, 2018, SourceApogee.utilisateur));
      expect(ApogeeBackfill.aCorriger([w], annee: annee), isEmpty);
      // Et pas de format qui la bouge.
      expect(bouteille(w, format: '1.5L').fenetreEffective!.drinkEnd, 2018);
    });

    test('une fenêtre « vérifiée en ligne » le dit', () {
      final w = vin('Château Y', millesime: 2015, appellation: 'Pauillac', debut: 2022, fin: 2045, liens: const {'apogee_source': 'sources_web', 'apogee_note': 'Grand millésime.'});
      expect(f(w).source, SourceApogee.sourcesWeb);
      expect(f(w).note, 'Grand millésime.');
    });

    test('une fenêtre absurde est rejetée : « 4–8 », avant la vendange, au-delà de la vie physique', () {
      for (final w in [
        vin('A', millesime: 2015, appellation: 'Pauillac', debut: 4, fin: 8),
        vin('B', millesime: 2020, appellation: 'Pauillac', debut: 2018, fin: 2030),
        vin('C', type: 'rosé', millesime: 2023, appellation: 'Côtes de Provence', debut: 2024, fin: 2040),
        vin('D', millesime: 2020, appellation: 'Pauillac', debut: 2021, fin: 2120),
      ]) {
        expect(f(w).source, SourceApogee.estimationStyle, reason: w.name);
        expect(f(w).drinkStart, greaterThanOrEqualTo(w.vintage!), reason: w.name);
      }
    });

    test('des bornes toujours rangées : millésime ≤ début ≤ pic ≤ fin du pic ≤ fin', () {
      final w = vin('Désordre', millesime: 2018, appellation: 'Pauillac', debut: 2020, fin: 2030, pic1: 2035, pic2: 2025);
      final x = f(w);
      expect(x.vintage <= x.drinkStart && x.drinkStart <= x.peakStart && x.peakStart <= x.peakEnd && x.peakEnd <= x.drinkEnd, isTrue,
          reason: '${x.drinkStart} ${x.peakStart} ${x.peakEnd} ${x.drinkEnd}');
    });
  });

  group('📐 Modulations', () {
    test('le format : 37,5 cl < 75 cl < magnum < 3 L', () {
      final w = vin('Château Lynch-Bages', millesime: 2016, region: 'Bordeaux', appellation: 'Pauillac');
      final fins = [for (final format in ['37.5cl', '75cl', '1.5L', '3L']) bouteille(w, format: format).fenetreEffective!.drinkEnd];
      for (var i = 0; i + 1 < fins.length; i++) {
        expect(fins[i], lessThan(fins[i + 1]), reason: '$fins');
      }
      expect(bouteille(w, format: '1.5L').fenetreEffective!.format, '1.5L');
      expect(bouteille(w).fenetreEffective!.format, isNull);
    });

    test('la qualité du millésime : un Bordeaux 2013 se garde moins qu\'un 2016', () {
      expect(QualiteMillesime.facteur('fr_medoc_crus', 2013), lessThan(QualiteMillesime.facteur('fr_medoc_crus', 2016)));
      final p13 = vin('Château Z', millesime: 2013, region: 'Bordeaux', appellation: 'Pauillac');
      final p16 = vin('Château Z', millesime: 2016, region: 'Bordeaux', appellation: 'Pauillac');
      expect(garde(p13), lessThan(garde(p16)));
    });

    test('l\'appartement : toujours plus tôt et plus court que la cave, même pour deux ans de garde', () {
      for (final w in [
        vin('Pauillac', millesime: 2016, appellation: 'Pauillac'),
        vin('Court', millesime: 2024, debut: 2024, fin: 2026, pic1: 2025, pic2: 2025),
        vin('Un an', millesime: 2024, debut: 2024, fin: 2025),
      ]) {
        final cave = f(w);
        final apt = cave.pourAppartement();
        expect(apt.drinkEnd, lessThan(cave.drinkEnd), reason: w.name);
        expect(apt.peakEnd, lessThanOrEqualTo(cave.peakEnd), reason: w.name);
        expect(apt.peakStart, lessThanOrEqualTo(cave.peakStart), reason: w.name);
        expect(apt.drinkStart, lessThanOrEqualTo(cave.drinkStart), reason: w.name);
        expect(
            apt.vintage <= apt.drinkStart && apt.drinkStart <= apt.peakStart && apt.peakStart <= apt.peakEnd && apt.peakEnd <= apt.drinkEnd,
            isTrue,
            reason: '${w.name} : ${apt.drinkStart} ${apt.peakStart} ${apt.peakEnd} ${apt.drinkEnd}');
      }
    });
  });

  group('🗓️ Le statut', () {
    test('pas de « À boire vite » quinze ans avant la fin', () {
      const w = WineDrinkingWindowData(vintage: 2000, drinkStart: 2008, peakStart: 2012, peakEnd: 2015, drinkEnd: 2045, maxYear: 2049, agingPotentialText: '');
      expect(w.statutEn(2030), DrinkWindowStatus.inPeak);
      expect(w.statutEn(2036), DrinkWindowStatus.drinkSoon, reason: 'le dernier tiers après le pic');
      expect(w.statutEn(2046), DrinkWindowStatus.pastPeak);
    });

    test('une garde de deux ans connaît aussi « en garde »', () {
      const w = WineDrinkingWindowData(vintage: 2024, drinkStart: 2024, peakStart: 2025, peakEnd: 2025, drinkEnd: 2026, maxYear: 2030, agingPotentialText: '');
      expect(w.statutEn(2024), DrinkWindowStatus.aging);
      expect(w.statutEn(2025), DrinkWindowStatus.inPeak);
    });
  });

  group('⏳ Le simulateur suit l\'âge réel', () {
    test('un Pauillac 1982 regardé aujourd\'hui est tuilé et tertiaire, jamais pourpre ni mordant', () {
      final w = vin('Château Lynch-Bages', millesime: 1982, region: 'Bordeaux', appellation: 'Pauillac');
      final s = AgingSimulatorEngine.simulateAging(wine: w, additionalYears: 0, annee: annee);
      expect(s.robeDescription, contains('tuilée'));
      expect(s.robeDescription, isNot(contains('pourpre')));
      expect(s.palateTexture, isNot(contains('mordants')));
      expect(s.tertiaryAromas, contains('cuir'));
      // La phase suit la courbe : après la fin de garde, le déclin ; pendant, l'apogée ou la maturité.
      final fen = f(w);
      expect(s.phaseName, annee > fen.drinkEnd ? contains('Déclin') : isNot(contains('Jeunesse')));
    });
  });

  group('🔎 Vérifier en ligne sans qu\'on le demande', () {
    for (final (nom, attendu, appel) in <(String, bool, bool Function())>[
      ('Musar 2001', true, () => Apogee.estUnVinAEnjeu(vintage: 2001, type: 'red', nom: 'Château Musar', pays: 'Liban', annee: annee)),
      ('Potensac 2011', true, () => Apogee.estUnVinAEnjeu(vintage: 2011, type: 'red', nom: 'Château Potensac', appellation: 'Médoc', annee: annee)),
      ('un vin à 40 €', true, () => Apogee.estUnVinAEnjeu(vintage: 2023, type: 'red', nom: 'Cuvée X', appellation: 'Côtes du Rhône', prix: 40, annee: annee)),
      ('Barolo 2022', true, () => Apogee.estUnVinAEnjeu(vintage: 2022, type: 'red', nom: 'Barolo', appellation: 'Barolo', annee: annee)),
      ('Rosé de Provence 2024 à 12 €', false,
          () => Apogee.estUnVinAEnjeu(vintage: 2024, type: 'rosé', nom: 'Rosé', appellation: 'Côtes de Provence', prix: 12, annee: annee)),
      ('Vin de France 2024', false, () => Apogee.estUnVinAEnjeu(vintage: 2024, type: 'red', nom: 'Glou', appellation: 'Vin de France', annee: annee)),
      ('sans millésime', false, () => Apogee.estUnVinAEnjeu(vintage: null, type: 'sparkling', nom: 'Champagne Brut', appellation: 'Champagne', annee: annee)),
    ]) {
      test('$nom → $attendu', () => expect(appel(), attendu));
    }
  });
}
