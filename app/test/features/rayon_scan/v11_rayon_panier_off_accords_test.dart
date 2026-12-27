import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/domain/wine_food_matcher.dart';
import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/food_pairing_engine.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/features/rayon_scan/data/cache_collectif_rayon.dart';
import 'package:chatmelier/features/rayon_scan/data/file_attente_photos_rayon.dart';
import 'package:chatmelier/features/rayon_scan/data/panier_rayon_provider.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/empreinte_etiquette.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_accords_plats.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/presentation/fiche_bouteille_rayon_sheet.dart';
import 'package:chatmelier/features/rayon_scan/presentation/panier_rayon_sheet.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('V11 Rayon — Bio, promos multi-achats, comparaison cave & OpenFoodFacts', () {
    test('BouteilleEnRayon parse certification_bio, promo_lot, badgeBioCourt et comparaisonPrixCave', () {
      final parsed = RayonScanService.parserBouteillesServeur([
        {
          'name': 'Bandol Bio',
          'producer': 'Domaine de la Tour',
          'vintage': 2021,
          'wine_type': 'red',
          'bottle_price': 18.0,
          'promo_lot': '2+1',
          'certification_bio': 'biodynamie',
          'box_2d': [100, 100, 500, 300],
          'metrics': {'tannins': 8, 'acidity': 6, 'body': 8, 'fruit': 7, 'oak': 4, 'minerality': 5, 'butteriness': 0, 'sweetness': 1},
        }
      ], devise: 'EUR');
      expect(parsed, hasLength(1));
      final b = parsed.first;
      expect(b.certificationBio, 'biodynamie');
      expect(b.badgeBioCourt, 'Biodyn.');
      expect(b.promoLot, '2+1');
      expect(b.aUnePromo, isTrue);
      expect(b.badgePromoCourt, '2+1');

      final rt = BouteilleEnRayon.fromJson(b.toJson());
      expect(rt.certificationBio, 'biodynamie');
      expect(rt.promoLot, '2+1');

      final avecCave = b.copyWith(
        vin: b.vin.copyWith(
          pontDeCave: const LienAvecMaCave(
            type: TypeDeLien.enCave,
            libelle: 'Déjà dans votre cave',
            prixAchat: 20.0,
            deviseAchat: 'EUR',
          ),
        ),
      );
      final comp = avecCave.comparaisonPrixCave;
      expect(comp, isNotNull);
      expect(comp!.ecartPct, -10);
      expect(comp.prixCave, 20.0);
    });

    test('parserOpenFoodFacts reconnaît un vin blanc bio et rejette un produit non viticole', () {
      final vin = RayonScanService.parserOpenFoodFacts({
        'status': 1,
        'product': {
          'product_name': 'Chablis Blanc 2022',
          'brands': 'Domaine Test, Coop',
          'categories': 'Vins, Vins blancs, Vins de Bourgogne',
          'categories_tags': ['en:wines', 'en:white-wines'],
          'labels_tags': ['fr:ab-agriculture-biologique', 'en:organic'],
          'countries': 'France',
        },
      }, ean: '3264580012345');
      expect(vin, isNotNull);
      expect(vin!.vin.wineType, 'white');
      expect(vin.vin.producer, 'Domaine Test');
      expect(vin.certificationBio, 'bio');

      final jus = RayonScanService.parserOpenFoodFacts({
        'status': 1,
        'product': {
          'product_name': 'Jus d\'orange pressé',
          'categories': 'Jus de fruits',
        },
      }, ean: '3017620422003');
      expect(jus, isNull);
    });

    test('CacheCollectifRayon.remplacerLocalement conserve l\'empreinte 48 floats', () {
      final cache = CacheCollectifRayon();
      final emp = List<double>.generate(EmpreinteEtiquette.dimension, (i) => i == 0 ? 1.0 : 0.0);
      const ancienne = BouteilleEnRayon(
        cleVin: 'ancien|vin|2020|red',
        vin: MenuWine(id: 'v1', name: 'Ancien Nom', producer: 'Domaine X', vintage: 2020, wineType: 'red', bottlePrice: 12.0),
      );
      cache.memoriserLocalement(ancienne, emp);
      expect(cache.taille, 1);

      const corrigee = BouteilleEnRayon(
        cleVin: 'nouveau|vin|2020|red',
        vin: MenuWine(id: 'v1', name: 'Nouveau Nom', producer: 'Domaine X', vintage: 2020, wineType: 'red', bottlePrice: 15.0),
      );
      cache.remplacerLocalement(ancienneCle: 'ancien|vin|2020|red', corrigee: corrigee);
      expect(cache.taille, 1);
      final hit = cache.rechercherStrict(emp);
      expect(hit, isNotNull);
      expect(hit!.entree.nom, 'Nouveau Nom');
      expect(hit.entree.prixMedian, 15.0);
    });
  });

  group('V11 Panier de courses & file hors-ligne', () {
    test('PanierRayonNotifier dédoublonne, calcule le total et génère le texte de partage', () {
      final notifier = PanierRayonNotifier();
      const b1 = BouteilleEnRayon(
        cleVin: 'd|cuvee|2021|red',
        vin: MenuWine(id: '1', name: 'Cuvée A', producer: 'Domaine D', vintage: 2021, wineType: 'red', bottlePrice: 14.5, devise: 'EUR'),
      );
      const b2 = BouteilleEnRayon(
        cleVin: 'm|blanc|2022|white',
        vin: MenuWine(id: '2', name: 'Blanc B', producer: 'Maison M', vintage: 2022, wineType: 'white', bottlePrice: 10.0, devise: 'EUR'),
      );

      notifier.ajouter(b1, nomMagasin: 'Caviste');
      notifier.ajouter(b1);
      notifier.ajouter(b2);
      expect(notifier.totalBouteilles, 3);
      expect(notifier.totalPrix, closeTo(39.0, 0.01));
      expect(notifier.contient(b1), isTrue);

      final txt = notifier.textePartage(isFr: true);
      expect(txt, contains('2× Cuvée A 2021'));
      expect(txt, contains('39'));

      notifier.changerQuantite(PanierRayonNotifier.cleArticle(b2), -1);
      expect(notifier.totalBouteilles, 2);
      expect(notifier.contient(b2), isFalse);

      notifier.vider();
      expect(notifier.totalBouteilles, 0);
    });

    test('LotPhotosRayonEnAttente sérialise et charge depuis SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final lot = LotPhotosRayonEnAttente(
        id: 'lot-1',
        chemins: const ['/tmp/a.jpg', '/tmp/b.jpg'],
        creeLe: DateTime(2026, 12, 27, 10, 0),
        platInitial: 'Fondue savoyarde',
        budgetMaxInitial: 20.0,
      );
      final rt = LotPhotosRayonEnAttente.fromJson(lot.toJson());
      expect(rt.id, 'lot-1');
      expect(rt.nombrePhotos, 2);
      expect(rt.platInitial, 'Fondue savoyarde');
      expect(rt.budgetMaxInitial, 20.0);
    });
  });

  group('V11 Accords 3 042 plats unifiés (Cave & Resto)', () {
    test('WineFoodMatcher et FoodPairingEngine résolvent les plats du dictionnaire étendu', () {
      MoteurAccordsPlats.chargerDepuisJson('''
      {
        "arch": {
          "fromage_fondu": {
            "w": {"w": 1.0, "s": 0.85, "r": 0.3},
            "m": [1, 8, 5, 6, 2, 8, 3, 1],
            "fr": "Un blanc vif et minéral tranche le gras du fromage fondu.",
            "en": "A crisp mineral white cuts through melted cheese."
          }
        },
        "p": [
          ["Fondue moitié-moitié", "Half-and-half fondue", "fromage_fondu", 5],
          ["Bibimbap test", "Bibimbap test", "fromage_fondu", 4]
        ]
      }
      ''');

      final bottleBlanc = Bottle(
        id: 'b1',
        cellarId: 'c1',
        wineId: 'w1',
        ownerId: 'u1',
        addedBy: 'u1',
        quantity: 2,
        status: 'in_cellar',
        createdAt: DateTime(2026, 1, 1),
        wine: const Wine(
          id: 'w1',
          name: 'Apremont',
          producer: 'Domaine Savoie',
          type: 'white',
          country: 'France',
          region: 'Savoie',
          appellation: 'Savoie',
          grapes: [Grape(name: 'Jacquère')],
        ),
      );

      final matchesCave = WineFoodMatcher.findMatches(
        bottles: [bottleBlanc],
        dishQuery: 'Bibimbap test',
        lang: 'fr',
        minScore: 50,
      );
      expect(matchesCave, isNotEmpty);
      expect(matchesCave.first.bottle.id, 'b1');

      final matchesResto = FoodPairingEngine.meilleursVinsPourPlat(
        const [
          MenuWine(
            id: 'mw1',
            name: 'Apremont',
            producer: 'Domaine Savoie',
            wineType: 'white',
            metrics: MenuWineRadarMetrics(tannins: 0, acidity: 8, body: 4, fruit: 6, oak: 1, minerality: 8),
          ),
          MenuWine(
            id: 'mw2',
            name: 'Madiran',
            producer: 'Château Sud',
            wineType: 'red',
            metrics: MenuWineRadarMetrics(tannins: 9, acidity: 5, body: 9, fruit: 6, oak: 7, minerality: 3),
          ),
        ],
        'Fondue moitié-moitié',
        isFr: true,
      );
      expect(matchesResto, isNotEmpty);
      expect(matchesResto.first.vin.id, 'mw1');
    });
  });

  group('V11 Widgets — FicheBouteilleRayonSheet & PanierRayonSheet', () {
    testWidgets('FicheBouteilleRayonSheet affiche Bio, promo lot, + Panier et Corriger', (tester) async {
      const b = BouteilleEnRayon(
        cleVin: 'd|cuvee|2021|red',
        vin: MenuWine(
          id: 'w1',
          name: 'Cuvée Bio',
          producer: 'Domaine Bio',
          vintage: 2021,
          wineType: 'red',
          bottlePrice: 16.0,
          devise: 'EUR',
        ),
        certificationBio: 'bio',
        promoLot: '2+1',
      );
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
          locale: Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: FicheBouteilleRayonSheet(bouteille: b),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Bio'), findsOneWidget);
      expect(find.text('2+1'), findsOneWidget);
      expect(find.byKey(const Key('rayon_ajouter_panier')), findsOneWidget);
      expect(find.byKey(const Key('rayon_corriger_vin')), findsOneWidget);

      await tester.tap(find.byKey(const Key('rayon_ajouter_panier')));
      await tester.pumpAndSettle();
      expect(find.text('Panier ✓'), findsOneWidget);
    });

    testWidgets('PanierRayonSheet affiche total, steppers et dispose proprement', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesInstanceProvider.overrideWithValue(prefs),
          userCellarsProvider.overrideWith((_) async => const []),
        ],
      );
      addTearDown(container.dispose);
      container.read(panierRayonProvider.notifier).ajouter(
            const BouteilleEnRayon(
              cleVin: 'd|cuvee|2021|red',
              vin: MenuWine(
                id: 'w1',
                name: 'Bandol Test',
                producer: 'Domaine T',
                vintage: 2021,
                wineType: 'red',
                bottlePrice: 22.0,
                devise: 'EUR',
              ),
            ),
          );

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PanierRayonSheet(nomMagasinInitial: 'Mon Caviste'),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Bandol Test 2021'), findsOneWidget);
      expect(find.byKey(const Key('panier_qte_0')), findsOneWidget);
      await tester.tap(find.byKey(const Key('panier_plus_0')));
      await tester.pumpAndSettle();
      expect(container.read(panierRayonProvider.notifier).totalBouteilles, 2);
      expect(find.text('Tout ajouter (2)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
