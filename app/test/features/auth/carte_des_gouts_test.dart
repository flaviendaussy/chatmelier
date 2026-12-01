import 'dart:math' as math;

import 'package:chatmelier/features/auth/domain/carte_des_gouts.dart';
import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/menu_scan/domain/explication_du_score.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_table_matcher_engine.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/features/auth/presentation/widgets/detail_de_l_axe_sheet.dart';
import 'package:chatmelier/features/auth/presentation/widgets/radar_du_palais.dart';
import 'package:chatmelier/features/auth/presentation/widgets/radar_legende.dart';
import 'package:chatmelier/features/auth/presentation/widgets/wine_taste_radar_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AxeDeLaCarte _boise(double prefere, List<(double, double)> vins) => AxeDeLaCarte.calculer(
      famille: FamillesDeVins.rouge,
      axe: AxesDuPalais.boise,
      prefere: prefere,
      vins: [for (final (x, note) in vins) VinSurLAxe(position: x, note: note, nom: 'vin $x')],
    );

void main() {
  setUp(() => Langue.estFr = true);

  group('La courbe du plaisir, axe par axe', () {
    test('préférer le peu boisé et aimer encore le très boisé : deux plaisirs', () {
      final axe = _boise(3, [(2, 9), (2.5, 8.5), (3, 9), (5, 5), (5.5, 5.5), (8, 8.5), (8.5, 9)]);
      expect(axe.zones, hasLength(2));
      expect(axe.zones.first.$1, lessThan(2.5));
      expect(axe.zones.first.$2, inInclusiveRange(3, 4.5));
      expect(axe.zones.last.$1, inInclusiveRange(6.5, 8));
      expect(axe.plaisirEn(8.5), greaterThan(axe.plaisirEn(5)));
      expect(axe.moinsAime, inInclusiveRange(4.5, 6));
      expect(axe.phrase, startsWith('Deux plaisirs : de '));
      expect(axe.phrase, contains('Moins aimé : autour de '));
    });

    test('n\'aimer que les boisés', () {
      final axe = _boise(7.5, [(1.5, 4), (2, 4.5), (3, 5), (7, 8.5), (8, 9), (8.5, 8.5), (9, 9)]);
      expect(axe.zones, hasLength(1));
      expect(axe.zones.single.$1, greaterThanOrEqualTo(5));
      expect(axe.phrase, startsWith('Ce qui vous plaît : de '));
      expect(axe.phrase, contains('plutôt boisé'));
      expect(axe.moinsAime, lessThan(3));
    });

    test('tout plaît : une plage large', () {
      final axe = _boise(4, [for (var x = 0.5; x <= 9.5; x += 1.5) (x, 8.0)]);
      expect(axe.zones.single.$2 - axe.zones.single.$1, greaterThanOrEqualTo(6));
      expect(axe.phrase, startsWith('Large : '));
    });

    test('sans vin goûté, la courbe suit le palais et le dit', () {
      final axe = _boise(3, const []);
      expect(axe.presence.every((p) => p == 0), isTrue);
      expect(axe.zones.single.$1, lessThanOrEqualTo(3));
      expect(axe.zones.single.$2, greaterThanOrEqualTo(3));
      expect(axe.phrase, startsWith('Aucun vin goûté'));
    });

    test('peu de vins : la phrase le dit', () {
      expect(_boise(3, [(3, 8)]).phrase, endsWith('Encore peu de vins pour en être sûr.'));
    });
  });

  group('Les plages comptent dans les accords', () {
    // Le palais des rouges de Flavien : il préfère le boisé à 3, et la carte des goûts a vu
    // qu'il aime aussi les très boisés (7 à 9).
    const avecPlages = PalaisDeFamille(
      famille: FamillesDeVins.rouge,
      valeurs: {AxesDuPalais.boise: 3, AxesDuPalais.corps: 6, AxesDuPalais.fraicheur: 5, AxesDuPalais.tanins: 5},
      confiance: {AxesDuPalais.boise: 1, AxesDuPalais.corps: 1, AxesDuPalais.fraicheur: 1, AxesDuPalais.tanins: 1},
      connus: {AxesDuPalais.boise, AxesDuPalais.corps, AxesDuPalais.fraicheur, AxesDuPalais.tanins},
      zones: {
        AxesDuPalais.boise: [(1.5, 4), (7, 9)],
      },
    );
    final sansPlages = PalaisDeFamille(
        famille: avecPlages.famille, valeurs: avecPlages.valeurs, confiance: avecPlages.confiance, connus: avecPlages.connus);

    test('dans une plage, presque rien ; hors des plages, la distance à la plus proche', () {
      expect(sansPlages.ecartA(AxesDuPalais.boise, 8), 5);
      expect(avecPlages.ecartA(AxesDuPalais.boise, 8), closeTo(1.5, 1e-9));
      expect(avecPlages.ecartA(AxesDuPalais.boise, 3), 0);
      // Entre les deux plaisirs, le creux : à la plage la plus proche, plus trois dixièmes.
      expect(avecPlages.ecartA(AxesDuPalais.boise, 5.5), closeTo(1.5 + 0.75, 1e-9));
      // Le signe dit le côté, comme avant.
      expect(avecPlages.ecartA(AxesDuPalais.boise, 0.5), lessThan(0));
      expect(avecPlages.ecartA(AxesDuPalais.corps, 8), 2, reason: 'un axe sans plage garde l\'écart au point');
    });

    test('à table, un rouge très boisé ne passe plus pour loin de ses goûts', () {
      const boise = MenuWine(
          id: 'rioja', name: 'Gran Reserva', producer: 'López de Heredia', wineType: 'red',
          metrics: MenuWineRadarMetrics(tannins: 5, body: 6, acidity: 5, oak: 8.5));
      double score(PalaisDeFamille p) => MenuTableMatcherEngine.classerLaCarte(
            menuWines: const [boise],
            guests: [GuestProfile(id: 'f', name: 'Flavien', palaisDistants: {FamillesDeVins.rouge: p})],
          ).single.guestScores['f']!;
      expect(score(avecPlages), greaterThan(score(sansPlages) + 3));
    });

    test('le score personnel le dit : « comme vous l\'aimez »', () {
      const profil = TasteProfile(
        id: 'moi',
        name: 'Moi',
        isPrimary: true,
        favoriteTypes: ['Rouge'],
        favoriteRegions: ['Rhône'],
        favoriteGrapes: ['Syrah'],
        questionnairesCompleted: 12,
        palais: {FamillesDeVins.rouge: {AxesDuPalais.boise: 0.3}},
        observationsPalais: {FamillesDeVins.rouge: {AxesDuPalais.boise: 12}},
        zonesPalais: {FamillesDeVins.rouge: {AxesDuPalais.boise: [(1.5, 4.0), (7.0, 9.0)]}},
      );
      const vin = MenuWine(id: 'v', name: 'Gran Reserva', producer: 'López de Heredia', wineType: 'red',
          metrics: MenuWineRadarMetrics(tannins: 5, body: 6, acidity: 5, oak: 8.5));
      final avec = ExplicationDuScore.expliquer(vin, profil)!;
      final sans = ExplicationDuScore.expliquer(vin, profil.copyWith(zonesPalais: const {}))!;
      expect(avec.score, greaterThan(sans.score));
      expect(avec.raisons.map((r) => r.phrase), isNot(contains(contains('plus boisé'))));
    });

    test('les plages voyagent avec le profil, et avec le palais envoyé à table', () {
      const profil = TasteProfile(
        id: 'moi',
        name: 'Moi',
        zonesPalais: {FamillesDeVins.rouge: {AxesDuPalais.boise: [(1.5, 4.0), (7.0, 9.0)]}},
      );
      final relu = TasteProfile.fromJson(profil.toJson());
      expect(relu.zonesPalais, profil.zonesPalais);
      final palais = PalaisDeFamille.fromJson(FamillesDeVins.rouge, relu.palaisPour(FamillesDeVins.rouge).toJson())!;
      expect(palais.zones[AxesDuPalais.boise], [(1.5, 4.0), (7.0, 9.0)]);
    });
  });

  group('Du journal à la carte', () {
    TastingEntry degustation(String id, String nom, String type, double note,
            {String? appellation, String region = 'Bordeaux', List<String> cepages = const [], String? defaut}) =>
        TastingEntry(
          id: id,
          wineId: 'w$id',
          wineName: nom,
          wineType: type,
          appellation: appellation,
          region: region,
          country: 'France',
          vintage: 2018,
          cepages: cepages,
          rating: note,
          fault: defaut,
          consumedAt: DateTime(2026, 9, 1),
        );

    final journal = [
      degustation('1', 'Morgon Côte du Py', 'red', 9, appellation: 'Morgon', region: 'Beaujolais', cepages: ['Gamay']),
      degustation('2', 'Fleurie', 'red', 8.5, appellation: 'Fleurie', region: 'Beaujolais', cepages: ['Gamay']),
      degustation('3', 'Pauillac', 'red', 6, appellation: 'Pauillac', cepages: ['Cabernet Sauvignon', 'Merlot']),
      degustation('4', 'Chablis', 'white', 9, appellation: 'Chablis', region: 'Bourgogne', cepages: ['Chardonnay']),
      degustation('5', 'Madiran bouchonné', 'red', 2, appellation: 'Madiran', region: 'Sud-Ouest', cepages: ['Tannat'], defaut: 'cork'),
    ];

    test('chaque vin à sa place sur les axes de sa famille, sans les bouteilles défectueuses', () {
      final rouges = CarteDesGouts.pour(const TasteProfile(id: 'moi', name: 'Moi'), FamillesDeVins.rouge, journal);
      final tanins = rouges[AxesDuPalais.tanins]!;
      expect(tanins.vins.map((v) => v.nom), unorderedEquals(['Morgon Côte du Py 2018', 'Fleurie 2018', 'Pauillac 2018']));
      final gamay = tanins.vins.firstWhere((v) => v.nom.startsWith('Fleurie')).position;
      final pauillac = tanins.vins.firstWhere((v) => v.nom.startsWith('Pauillac')).position;
      expect(gamay, lessThan(pauillac), reason: 'un gamay est plus souple qu\'un Pauillac');
      // Ce qui plaît : du côté des gamays.
      expect(tanins.plaisirEn(gamay), greaterThan(tanins.plaisirEn(pauillac)));
      final blancs = CarteDesGouts.pour(const TasteProfile(id: 'moi', name: 'Moi'), FamillesDeVins.blanc, journal);
      expect(blancs[AxesDuPalais.fraicheur]!.vins.single.nom, 'Chablis 2018');
    });

    test('seuls les axes renseignés par trois vins comptent dans les accords', () {
      final zones = CarteDesGouts.zones(const TasteProfile(id: 'moi', name: 'Moi'), journal);
      expect(zones.keys, [FamillesDeVins.rouge]);
      expect(zones[FamillesDeVins.rouge]!.keys, containsAll([AxesDuPalais.tanins, AxesDuPalais.boise]));
    });
  });

  group('Un seul graphique : le radar', () {
    final carte = {
      AxesDuPalais.boise: _boise(3, [(2, 9), (2.5, 8.5), (3, 9), (5, 5), (5.5, 5.5), (8, 8.5), (8.5, 9)]),
    };
    const profil = TasteProfile(id: 'moi', name: 'Moi', isPrimary: true);

    test('dès qu\'un vin est noté, le radar devient un nuage, calé sur la personne', () {
      final jeu = RadarDuPalais.jeu(profil, FamillesDeVins.rouge, label: 'Moi', color: Colors.red, carte: carte);
      final axes = AxesDuPalais.duRadar(FamillesDeVins.rouge);
      final i = axes.indexOf(AxesDuPalais.boise);
      expect(jeu.densites, hasLength(axes.length));
      expect(jeu.densites![i]!.vins, hasLength(7));
      // Un axe absent de la carte n'a pas de nuage à lui : il prend celui de ses voisins.
      expect([for (var k = 0; k < axes.length; k++) if (k != i) jeu.densites![k]], everyElement(isNull));
      // De 0 (son moins aimé) à 1 (son préféré), et doré là où les vins ont plu.
      final p = jeu.densites![i]!.plaisir;
      expect(p.reduce(math.max), 1.0);
      expect(p.every((v) => v >= 0 && v <= 1), isTrue);
      expect(p[12], greaterThan(p[22] + 0.3), reason: 'à 3, bien plus qu\'à 5,5');
      // Sans carte, à plusieurs sur un radar, ou sans aucun vin noté : le polygone d'avant.
      expect(RadarDuPalais.jeu(profil, FamillesDeVins.rouge, label: 'Moi', color: Colors.red).densites, isNull);
      expect(RadarDuPalais.jeu(profil, FamillesDeVins.rouge, label: 'Moi', color: Colors.red, carte: carte, avecConfiance: false).densites,
          isNull);
      expect(
          RadarDuPalais.jeu(profil, FamillesDeVins.rouge,
                  label: 'Moi', color: Colors.red, carte: {AxesDuPalais.boise: _boise(3, const [])}).densites,
          isNull);
    });

    test('la palette du nuage va de la nuit à l\'or, et pâlit là où l\'on devine', () {
      expect(CouleursDuPlaisir.de(0), CouleursDuPlaisir.rampe.first.$2);
      expect(CouleursDuPlaisir.de(1), CouleursDuPlaisir.rampe.last.$2);
      expect(CouleursDuPlaisir.opacite(1, 1), 1.0);
      expect(CouleursDuPlaisir.opacite(1, 0), lessThan(0.25));
      expect(CouleursDuPlaisir.opacite(0, 1), lessThan(CouleursDuPlaisir.opacite(1, 1)));
    });

    testWidgets('le radar se dessine en nuage, la légende le nomme', (tester) async {
      final jeu = RadarDuPalais.jeu(profil, FamillesDeVins.rouge, label: 'Moi', color: Colors.red, carte: carte);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Column(children: [
            WineTasteRadarChart(datasets: [jeu], customAxisLabels: RadarDuPalais.libelles(FamillesDeVins.rouge), anime: false),
            const LegendeDuRadar(densites: true),
          ]),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Sans traduction chargée, la légende parle anglais. Plus de polygone : ni observé, ni
      // deviné, ni marge.
      expect(find.textContaining('gold: loved'), findsOneWidget);
      expect(find.text('Uncertainty'), findsNothing);
      expect(find.text('Observed'), findsNothing);
    });

    testWidgets('toucher un axe : ce que les vins en disent, du bas au haut de l\'axe', (tester) async {
      final axe = _boise(3, [(8, 8.5), (2, 9), (5, 5)]);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DetailDeLAxeSheet(axe: axe, couleur: Colors.red))));
      await tester.pumpAndSettle();
      expect(find.text(axe.phrase), findsOneWidget);
      final noms = [
        for (final t in tester.widgetList<Text>(find.byType(Text)))
          if (t.data?.startsWith('vin ') ?? false) t.data,
      ];
      expect(noms, ['vin 2.0', 'vin 5.0', 'vin 8.0']);
    });
  });
}
