import 'package:chatmelier/features/auth/domain/aversion.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/menu_scan/domain/explication_du_score.dart';
import 'package:chatmelier/features/menu_scan/domain/fin_de_soiree.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_table_matcher_engine.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/table_en_quatre_temps.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MenuWine _vin(
  String id,
  String nom, {
  double? prix,
  double? verre,
  String? region,
  double? alcoholPct,
  String type = 'red',
  double tannins = 5.0,
}) =>
    MenuWine(
      id: id,
      name: nom,
      producer: 'Domaine Test',
      wineType: type,
      region: region,
      bottlePrice: prix,
      glassPrices: verre != null ? [MenuWineGlassPrice(format: 'Verre', price: verre)] : const [],
      metrics: MenuWineRadarMetrics(tannins: tannins, acidity: 5.5, body: 6.0),
      alcoholPct: alcoholPct,
    );

void main() {
  group('Budget dans le consensus de table (Cycle 1 · W6)', () {
    final carte = [
      _vin('1', 'Côtes du Rhône', prix: 28),
      _vin('2', 'Morgon', prix: 38),
      _vin('3', 'Saint-Joseph', prix: 55),
      _vin('4', 'Gevrey-Chambertin', prix: 95),
      _vin('5', 'Pauillac Grand Cru', prix: 160),
      _vin('6', 'Vin mystère sans prix'),
    ];
    final convive = GuestProfile.fromTasteProfile(
      const TasteProfile(id: 'u1', name: 'Flavien', favoriteTypes: ['Rouge']),
    );

    test('filtrerParBudget conserve tout sans plafond et écarte hors budget + sans prix avec plafond', () {
      expect(MenuTableMatcherEngine.filtrerParBudget(carte, null), hasLength(6));
      final sous60 = MenuTableMatcherEngine.filtrerParBudget(carte, 60);
      expect(sous60.map((w) => w.id), ['1', '2', '3']);
      expect(MenuTableMatcherEngine.filtrerParBudget(carte, 20), isEmpty);
    });

    test('filtrerParBudget utilise le prix au verre si le prix bouteille est absent', () {
      final verre = _vin('v', 'Chablis au verre', verre: 11, type: 'white');
      expect(MenuTableMatcherEngine.filtrerParBudget([verre], 12), hasLength(1));
      expect(MenuTableMatcherEngine.filtrerParBudget([verre], 10), isEmpty);
    });

    test('paliersDeBudget retourne 1 à 3 paliers arrondis aux 5 unités, vides si carte sans prix', () {
      final paliers = MenuTableMatcherEngine.paliersDeBudget(carte);
      expect(paliers, isNotEmpty);
      expect(paliers.length, lessThanOrEqualTo(3));
      for (final p in paliers) {
        expect(p % 5, 0);
        expect(p, greaterThanOrEqualTo(28));
        expect(p, lessThan(160));
      }
      expect(MenuTableMatcherEngine.paliersDeBudget([_vin('a', 'Sans prix')]), isEmpty);
    });

    test('rankTop3WinesForTable respecte prixMax', () {
      final podium = MenuTableMatcherEngine.rankTop3WinesForTable(
        menuWines: carte,
        guests: [convive],
        prixMax: 40,
      );
      expect(podium, hasLength(2));
      for (final r in podium) {
        expect(r.menuWine.bottlePrice, lessThanOrEqualTo(40));
      }
      expect(
        MenuTableMatcherEngine.rankTop3WinesForTable(menuWines: carte, guests: [convive], prixMax: 10),
        isEmpty,
      );
    });

    test('ResultatDeTable.publier émet le budget uniquement quand il est posé', () {
      final podium = MenuTableMatcherEngine.rankTop3WinesForTable(menuWines: carte, guests: [convive], prixMax: 60);
      final sans = ResultatDeTable.publier(restaurant: 'Le Zinc', langue: 'fr', convives: [convive], podium: podium);
      expect(sans.containsKey('budget'), isFalse);

      final avec = ResultatDeTable.publier(
        restaurant: 'Le Zinc',
        langue: 'fr',
        convives: [convive],
        podium: podium,
        budget: '≤ 60 €',
      );
      expect(avec['budget'], '≤ 60 €');
    });

    testWidgets('LeChoixDeLaTable affiche la pastille budget sans altérer le surtitre exact', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          backgroundColor: Color(0xFF140F1A),
          body: LeChoixDeLaTable(
            heros: ChoixAffiche(cle: 'k1', nom: 'Morgon 2022', accord: 86, raison: 'Parfait pour tous.'),
            isFr: false,
            budget: '≤ 50 €',
          ),
        ),
      ));
      expect(find.text("The table's choice"), findsOneWidget);
      expect(find.text('≤ 50 €'), findsOneWidget);
    });
  });

  group('Alignement table : régions favorites & aversion alcool (Cycle 1 · W5)', () {
    test('GuestProfile sérialise favoriteRegions et le consensus donne le bonus région', () {
      const tp = TasteProfile(
        id: 'u1',
        name: 'Caro',
        favoriteTypes: ['Rouge'],
        favoriteRegions: ['Bourgogne'],
      );
      final guest = GuestProfile.fromTasteProfile(tp);
      final relu = GuestProfile.fromJson('u1', guest.toJson());
      expect(relu.favoriteRegions, ['Bourgogne']);

      final bourgogne = _vin('b', 'Volnay', region: 'Bourgogne', prix: 60);
      final autre = _vin('a', 'Rioja', region: 'Rioja', prix: 60);
      final res = MenuTableMatcherEngine.classerLaCarte(menuWines: [autre, bourgogne], guests: [relu]);
      expect(res.first.menuWine.id, 'b');
      expect(res.first.harmonyScore, greaterThan(res.last.harmonyScore));
    });

    test('Aversion.partPourAlcool pénalise un vin à 15 % vol sans casser partReveillee', () {
      expect(Aversion.alcool.partReveillee(9), 0.0);
      expect(Aversion.partPourAlcool(13.0), 0.0);
      expect(Aversion.partPourAlcool(14.5), closeTo(0.5, 0.01));
      expect(Aversion.partPourAlcool(15.5), 1.0);

      const profil = TasteProfile(
        id: 'u1',
        name: 'Flavien',
        favoriteTypes: ['Rouge'],
        favoriteRegions: ['Beaujolais'],
        favoriteGrapes: ['Gamay'],
        dislikedCharacteristics: ['Vins trop alcoolisés'],
      );
      final frais = _vin('f', 'Morgon', alcoholPct: 12.5);
      final chaud = _vin('c', 'Amarone', alcoholPct: 15.5);
      final eFrais = ExplicationDuScore.expliquer(frais, profil)!;
      final eChaud = ExplicationDuScore.expliquer(chaud, profil)!;
      expect(eChaud.score, lessThan(eFrais.score));

      final convive = GuestProfile.fromTasteProfile(profil);
      final table = MenuTableMatcherEngine.classerLaCarte(menuWines: [chaud, frais], guests: [convive]);
      expect(table.first.menuWine.id, 'f');
    });
  });
}
