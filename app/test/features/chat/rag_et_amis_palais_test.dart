import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/cellar_gap_engine.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/domain/wine_food_matcher.dart';
import 'package:chatmelier/features/chat/domain/cellar_rag_retriever.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/menu_matchmaker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Bottle _bouteille(
  String id,
  Wine vin, {
  int quantity = 1,
  String status = 'in_cellar',
}) =>
    Bottle(
      id: id,
      cellarId: 'c1',
      wineId: vin.id,
      addedBy: 'u1',
      ownerId: 'u1',
      quantity: quantity,
      status: status,
      createdAt: DateTime(2025, 1, 1),
      wine: vin,
    );

void main() {
  const barolo = Wine(
    id: 'w-barolo',
    name: 'Barolo Serralunga',
    producer: 'Fontanafredda',
    type: 'red',
    country: 'Italie',
    region: 'Piémont',
    appellation: 'Barolo',
    vintage: 2019,
    grapes: [Grape(name: 'Nebbiolo', pct: 100)],
    drinkStart: 2024,
    drinkEnd: 2035,
    peakStart: 2025,
    peakEnd: 2030,
  );
  const morgon = Wine(
    id: 'w-morgon',
    name: 'Morgon Côte du Py',
    producer: 'Jean Foillard',
    type: 'red',
    country: 'France',
    region: 'Beaujolais',
    appellation: 'Morgon',
    vintage: 2022,
    grapes: [Grape(name: 'Gamay', pct: 100)],
    drinkStart: 2023,
    drinkEnd: 2030,
    peakStart: 2024,
    peakEnd: 2028,
  );
  const profilAntiTanins = TasteProfile(
    id: 'me',
    name: 'Moi',
    isPrimary: true,
    favoriteTypes: ['Rouge'],
    favoriteRegions: ['Beaujolais'],
    favoriteGrapes: ['Gamay'],
    dislikedCharacteristics: ['Tanins durs'],
    palais: {
      FamillesDeVins.rouge: {AxesDuPalais.tanins: 0.25, AxesDuPalais.corps: 0.4},
    },
    observationsPalais: {
      FamillesDeVins.rouge: {AxesDuPalais.tanins: 4, AxesDuPalais.corps: 4},
    },
  );

  group('RAG, Accords mets-vins, Lacunes cave & Matchmaker branchés au palais (Cycle 1 · W4 & W5)', () {
    test('CellarRagRetriever exclut les bouteilles gifted / quantity == 0 et départage par le palais', () {
      final bouteilles = [
        _bouteille('b-offerte', morgon, quantity: 1, status: 'gifted'),
        _bouteille('b-vide', morgon, quantity: 0, status: 'in_cellar'),
        _bouteille('b-barolo', barolo, quantity: 1),
        _bouteille('b-morgon', morgon, quantity: 1),
      ];

      final res = CellarRagRetriever.retrieve(
        query: 'Un rouge pour ce soir',
        bottles: bouteilles,
        profile: profilAntiTanins,
      );

      expect(res.selectedBottles.map((b) => b.id), isNot(contains('b-offerte')));
      expect(res.selectedBottles.map((b) => b.id), isNot(contains('b-vide')));
      expect(res.selectedBottles.first.id, 'b-morgon',
          reason: 'le Morgon correspond au palais et le Barolo heurte l\'aversion tanins');
    });

    test('WineFoodMatcher exclut gifted/quantity==0 et plafonne un vin heurtant une aversion', () {
      final bouteilles = [
        _bouteille('b-offerte', morgon, quantity: 1, status: 'gifted'),
        _bouteille('b-barolo', barolo, quantity: 1),
        _bouteille('b-morgon', morgon, quantity: 1),
      ];

      final matches = WineFoodMatcher.findMatches(
        bottles: bouteilles,
        dishQuery: 'Entrecôte grillée',
        profile: profilAntiTanins,
      );

      expect(matches.map((m) => m.bottle.id), isNot(contains('b-offerte')));
      final matchBarolo = matches.where((m) => m.bottle.id == 'b-barolo').firstOrNull;
      if (matchBarolo != null) {
        expect(matchBarolo.score, lessThanOrEqualTo(69),
            reason: 'un vin heurtant une aversion forte ne doit jamais afficher Accord idéal');
        expect(matchBarolo.matchLevel, isNot(FoodMatchLevel.ideal));
      }
    });

    test('CellarGapEngine respecte un profil rouge-only et filtre les appellations contre les aversions', () {
      final caveRouge = [
        _bouteille('b1', morgon, quantity: 4),
        _bouteille('b2', morgon, quantity: 2, status: 'gifted'),
      ];

      final analyse = CellarGapEngine.analyzeCellar(caveRouge, profil: profilAntiTanins);
      expect(analyse.totalBottles, 4, reason: 'les bouteilles gifted ne comptent pas en stock');
      expect(
        analyse.gaps.any((g) => g.title.contains('Hégémonie des Rouges')),
        isFalse,
        reason: 'ne pas alerter un amateur déclaré de rouges seuls',
      );
      expect(
        analyse.gaps.any((g) => g.title.contains('Zéro Effervescent')),
        isFalse,
        reason: 'ne pas alerter sur les bulles quand seul Rouge est déclaré',
      );
      final toutesRecos = [for (final g in analyse.gaps) ...g.recommendedAppellations];
      expect(toutesRecos, isNot(contains('Barolo')),
          reason: 'ne jamais recommander Barolo à qui fuit les tanins');
      expect(toutesRecos, isNot(contains('Pessac-Léognan')));
    });

    test('formatFriendsForSommelier inclut le palais d\'un ami déclaré sans questionnaire', () {
      const ami = Friend(
        id: 'f1',
        friendUserId: 'u2',
        displayName: 'Caro',
        username: 'caro',
        tasteProfile: TasteProfile(
          id: 'ami:u2',
          name: 'Caro',
          favoriteTypes: ['Blanc'],
          palaisDeDepart: {
            AxesDuPalais.fraicheur: 8.5,
            AxesDuPalais.boise: 1.5,
          },
        ),
      );
      final texte = TasteProfileService().formatFriendsForSommelier([ami]);
      expect(texte, contains('Caro'));
      expect(texte, contains('Palais de départ:'));
      expect(texte, contains('aime les vins vifs'));
    });

    testWidgets('MenuMatchmakerSheet fonctionne sans ProviderScope et trie son podium selon le palais', (tester) async {
      const vins = [
        MenuWine(
          id: 'w1',
          name: 'Barolo Riserva',
          producer: 'Pio Cesare',
          wineType: 'red',
          region: 'Piémont',
          metrics: MenuWineRadarMetrics(tannins: 9.0, body: 8.5, acidity: 7.0),
        ),
        MenuWine(
          id: 'w2',
          name: 'Morgon Côte du Py',
          producer: 'Foillard',
          wineType: 'red',
          region: 'Beaujolais',
          grapes: ['Gamay'],
          metrics: MenuWineRadarMetrics(tannins: 3.0, body: 4.5, acidity: 6.0),
        ),
      ];

      // Pompé volontairement SANS ProviderScope (vérifie la contrainte widget test).
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: MenuMatchmakerSheet(allWines: vins, profile: profilAntiTanins),
        ),
      ));
      await tester.pumpAndSettle();

      // Avec 2 vins, le matchmaker passe directement sur le podium : Morgon doit être avant Barolo.
      final yMorgon = tester.getTopLeft(find.textContaining('Morgon Côte du Py')).dy;
      final yBarolo = tester.getTopLeft(find.textContaining('Barolo Riserva')).dy;
      expect(yMorgon, lessThan(yBarolo));
    });
  });
}
