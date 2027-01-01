import 'dart:typed_data';

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/menu_scan/data/cellar_context_provider.dart';
import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/data/rayons_recents_store.dart';
import 'package:chatmelier/features/rayon_scan/domain/enrichisseur_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tuileur_photo_rayon.dart';
import 'package:chatmelier/features/rayon_scan/presentation/fiche_bouteille_rayon_sheet.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_augmente_screen.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/services/fonctions_ia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _jpegSynthetique(int w, int h) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: img.ColorRgb8(40, 28, 32));
  return Uint8List.fromList(img.encodeJpg(image, quality: 75));
}

TasteProfile _palaisAvecDegustations(int nbRouges) => TasteProfile(
      id: 'p1',
      name: 'Test',
      isPrimary: true,
      avgTanninPreference: 0.75,
      avgAcidityPreference: 0.60,
      avgBodyPreference: 0.75,
      avgRipeFruitPreference: 0.65,
      avgOakPreference: 0.55,
      questionnairesCompleted: nbRouges,
      palais: const {
        'rouge': {
          'tannin': 0.75,
          'body': 0.75,
          'oak': 0.55,
          'acidity': 0.60,
          'ripeFruit': 0.65,
        },
      },
      observationsPalais: {
        'rouge': {
          'tannin': nbRouges,
          'body': nbRouges,
          'oak': nbRouges,
          'acidity': nbRouges,
        },
      },
    );

BouteilleEnRayon _bouteilleTest({
  required String id,
  required String nom,
  String producteur = 'Domaine Test',
  int? millesime = 2020,
  String type = 'red',
  String? appellation = 'Gigondas',
  String? region = 'Vallée du Rhône',
  String? pays = 'France',
  double? prix = 14.30,
  double? prixBarre,
  String? mentionPromo,
  BoiteBouteille? boite,
  bool mdd = false,
  int facings = 1,
  List<String> accords = const ['Poulet rôti', 'Agneau'],
}) =>
    BouteilleEnRayon(
      vin: MenuWine(
        id: id,
        name: nom,
        producer: producteur,
        vintage: millesime,
        wineType: type,
        appellation: appellation,
        region: region,
        country: pays,
        bottlePrice: prix,
        devise: 'EUR',
        metrics: const MenuWineRadarMetrics(tannins: 7, acidity: 6, body: 7, fruit: 7, oak: 5),
        foodPairings: accords,
        sommelierComment: 'Rouge épicé et structuré.',
      ),
      boite: boite ?? const BoiteBouteille(ymin: 0.12, xmin: 0.20, ymax: 0.36, xmax: 0.32),
      prixBarre: prixBarre,
      mentionPromo: mentionPromo,
      nbFacings: facings,
      estMarqueDistributeur: mdd,
    );

void main() {
  group('V1 Rayon — Tuileur & Boîtes 2D', () {
    test('planDeBandes découpe en 3 bandes portrait, 2 bandes paysage, 1 bande petite photo', () {
      final portrait = TuileurPhotoRayon.planDeBandes(largeur: 3072, hauteur: 4080, maxBandes: 3);
      expect(portrait.length, 3);
      expect(portrait[0].$2, greaterThan(portrait[1].$1), reason: 'recouvrement vertical entre bandes 0 et 1');
      expect(portrait[1].$2, greaterThan(portrait[2].$1), reason: 'recouvrement vertical entre bandes 1 et 2');

      final paysage = TuileurPhotoRayon.planDeBandes(largeur: 4080, hauteur: 3072, maxBandes: 3);
      expect(paysage.length, 2);
      expect(paysage[0].$2, greaterThan(paysage[1].$1));

      final petite = TuileurPhotoRayon.planDeBandes(largeur: 800, hauteur: 900, maxBandes: 3);
      expect(petite.length, 1);
    });

    test('tuiler produit un aperçu et des bandes JPEG valides, et reprojette box_2d proprement', () {
      final bytes = _jpegSynthetique(1400, 1900);
      final res = TuileurPhotoRayon.tuiler(bytes, photoIndex: 0, maxBandes: 3);
      expect(res.bandes.length, 3);
      expect(res.apercuJpeg.isNotEmpty, isTrue);
      for (final b in res.bandes) {
        expect(b.jpegBytes.isNotEmpty, isTrue);
      }

      const local = BoiteBouteille(ymin: 0.25, xmin: 0.10, ymax: 0.75, xmax: 0.20);
      final full = local.reprojeterDepuisBande(y0: 0.30, y1: 0.70);
      expect(full.ymin, closeTo(0.40, 0.001));
      expect(full.ymax, closeTo(0.60, 0.001));
      expect(full.xmin, closeTo(0.10, 0.001));
    });

    test('dedupliquer fusionne les doublons de chevauchement et les facings identiques sans perdre la promo', () {
      final b1 = _bouteilleTest(
        id: '1',
        nom: 'Roc des Dentelles',
        producteur: 'Domaine Test',
        prix: 14.30,
        boite: const BoiteBouteille(ymin: 0.32, xmin: 0.20, ymax: 0.50, xmax: 0.30),
      );
      final b2 = _bouteilleTest(
        id: '2',
        nom: 'Roc des Dentelles',
        producteur: 'Domaine Test',
        prix: 14.30,
        prixBarre: 19.05,
        mentionPromo: '-25 %',
        boite: const BoiteBouteille(ymin: 0.33, xmin: 0.31, ymax: 0.51, xmax: 0.41),
      );
      final b3 = _bouteilleTest(
        id: '3',
        nom: 'Chablis 1er Cru',
        producteur: 'Domaine Fèvre',
        type: 'white',
        appellation: 'Chablis',
        prix: 24.0,
        boite: const BoiteBouteille(ymin: 0.60, xmin: 0.55, ymax: 0.80, xmax: 0.65),
      );

      final uniques = TuileurPhotoRayon.dedupliquer([b1, b2, b3]);
      expect(uniques.length, 2);
      final gigondas = uniques.firstWhere((b) => b.vin.name.contains('Roc'));
      expect(gigondas.prixBarre, 19.05);
      expect(gigondas.badgePromoCourt, '-25 %');
      expect(gigondas.nbFacings, 2);
    });
  });

  group('V1 Rayon — EnrichisseurRayon (100 % local, honnêteté & Lot 3)', () {
    test('honnêteté stricte : sous 3 dégustations notées dans la couleur, aucun pourcentage calculé', () {
      final rayon = RayonScanne(
        id: 'r1',
        scanneLe: DateTime(2026, 12, 25),
        devise: 'EUR',
        photos: const [],
        bouteilles: [_bouteilleTest(id: '1', nom: 'Gigondas')],
      );
      final sansAssez = EnrichisseurRayon.enrichir(rayon, palais: _palaisAvecDegustations(2), anneeCourante: 2026);
      expect(sansAssez.bouteilles.single.vin.userMatchScore, isNull);

      final avecAssez = EnrichisseurRayon.enrichir(rayon, palais: _palaisAvecDegustations(5), anneeCourante: 2026);
      expect(avecAssez.bouteilles.single.vin.userMatchScore, isNotNull);
    });

    test('reconnaît les envies d\'appellation (Lot 3), la cave, l\'apogée et les accords plats', () {
      final gigondas = _bouteilleTest(
        id: 'g1',
        nom: 'Roc des Dentelles',
        producteur: 'Domaine des Dentelles',
        millesime: 2021,
        appellation: 'Gigondas',
        prix: 14.30,
        prixBarre: 19.05,
      );
      final meursaultJeune = _bouteilleTest(
        id: 'm1',
        nom: 'Meursault Les Vireuils',
        producteur: 'Domaine Prunier',
        millesime: 2026,
        type: 'white',
        appellation: 'Meursault',
        region: 'Bourgogne',
        prix: 75.0,
        accords: const ['Turbot', 'Saint-Jacques'],
      );
      final rayon = RayonScanne(
        id: 'r2',
        scanneLe: DateTime(2026, 12, 25),
        devise: 'EUR',
        photos: const [],
        bouteilles: [gigondas, meursaultJeune],
      );

      final envies = [
        EnvieVin(
          id: 'e1',
          nomLibre: 'Gigondas',
          region: 'Gigondas',
          typeEnvie: TypeEnvie.appellation,
          createdAt: DateTime(2026, 12, 20),
        ),
      ];
      const cave = ContexteDeCave(
        cave: [VinDeMaCave(nom: 'Meursault Les Vireuils', producteur: 'Domaine Prunier', quantite: 1)],
      );

      final enrichi = EnrichisseurRayon.enrichir(
        rayon,
        palais: _palaisAvecDegustations(6),
        contexteCave: cave,
        envies: envies,
        plat: 'Côte de bœuf',
        anneeCourante: 2026,
      );

      final g = enrichi.bouteilles.firstWhere((b) => b.vin.id == 'g1');
      final m = enrichi.bouteilles.firstWhere((b) => b.vin.id == 'm1');
      expect(g.envie, isNotNull);
      expect(g.envie!.typeEnvie, TypeEnvie.appellation);
      expect(g.apogee!.estPretPourCeSoir, isTrue);
      expect(m.vin.pontDeCave?.type, TypeDeLien.enCave);
      expect(m.apogee!.statut, StatutApogeeRayon.aEncaver);
      expect(g.scoreAccordPlat!, greaterThan(m.scoreAccordPlat!));
    });

    test('selectionnerBullesVisibles plafonne à 6 bulles non chevauchantes par photo', () {
      final nombreuses = [
        for (var i = 0; i < 12; i++)
          _bouteilleTest(
            id: 'w$i',
            nom: 'Vin $i',
            boite: BoiteBouteille(
              ymin: 0.08 + (i ~/ 4) * 0.28,
              xmin: 0.05 + (i % 4) * 0.23,
              ymax: 0.28 + (i ~/ 4) * 0.28,
              xmax: 0.18 + (i % 4) * 0.23,
            ),
          ),
      ];
      final bulles = EnrichisseurRayon.selectionnerBullesVisibles(nombreuses, photoIndex: 0);
      expect(bulles.length, 6);
    });
  });

  group('V1 Rayon — Service & Persistance locale', () {
    test('analyserPhotos appelle scan-menu avec mode rayon et parse prix/promo/box_2d', () async {
      SharedPreferences.setMockInitialValues({'accord_ia_v1:appareil': true});
      Map<String, dynamic>? corpsRecu;
      final ia = FonctionsIa.pourEssai((fonction, corps) async {
        expect(fonction, 'scan-menu');
        corpsRecu = corps;
        return {
          'restaurant_name': 'Waitrose',
          'currency': 'GBP',
          'wines': [
            {
              'name': 'Gigondas Roc des Dentelles',
              'producer': 'Domaine des Dentelles',
              'vintage': 2022,
              'wine_type': 'red',
              'appellation': 'Gigondas',
              'region': 'Vallée du Rhône',
              'country': 'France',
              'bottle_price': 14.30,
              'original_price': 19.05,
              'promo_label': 'Save 25%',
              'facings': 2,
              'is_private_label': false,
              'box_2d': {'ymin': 0.2, 'xmin': 0.3, 'ymax': 0.4, 'xmax': 0.42},
              'photo_index': 0,
              'metrics': {'tannins': 7, 'acidity': 6, 'body': 7, 'fruit': 7, 'oak': 4, 'minerality': 5, 'butteriness': 0, 'sweetness': 1},
            },
          ],
        };
      });

      final service = RayonScanService(ia);
      final rayon = await service.analyserPhotos(
        sources: [SourcePhotoRayon(octets: _jpegSynthetique(600, 800))],
        languageCode: 'fr',
        platInitial: 'Poulet rôti',
        budgetMaxInitial: 18,
      );

      expect(corpsRecu?['mode'], 'rayon');
      expect((corpsRecu?['bandes'] as List).length, 1);
      expect(rayon.nomMagasin, 'Waitrose');
      expect(rayon.devise, 'GBP');
      expect(rayon.bouteilles.length, 1);
      expect(rayon.bouteilles.single.prixBarre, 19.05);
      expect(rayon.bouteilles.single.nbFacings, 2);
      expect(rayon.bouteilles.single.boite, isNotNull);
    });

    test('RayonsRecentsStore retient au plus 3 rayons et les relit', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await RayonsRecentsStore.ouvrir();
      for (var i = 1; i <= 4; i++) {
        await store.enregistrer(RayonScanne(
          id: 'r$i',
          nomMagasin: 'Magasin $i',
          scanneLe: DateTime(2026, 12, 25, 10 + i),
          photos: const [],
          bouteilles: [_bouteilleTest(id: 'b$i', nom: 'Vin $i')],
        ));
      }
      final lus = store.lire();
      expect(lus.length, 3);
      expect(lus.first.id, 'r4');
    });
  });

  group('V1 Rayon — Widgets RayonAugmenteScreen & FicheBouteilleRayonSheet', () {
    testWidgets('affiche la liste, filtre par Promos et ouvre la fiche bouteille avec Je la prends', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final rayon = RayonScanne(
        id: 'ui1',
        nomMagasin: 'Waitrose',
        scanneLe: DateTime(2026, 12, 25),
        devise: 'EUR',
        photos: const [],
        bouteilles: [
          _bouteilleTest(
            id: 'w1',
            nom: 'Roc des Dentelles',
            appellation: 'Gigondas',
            prix: 14.30,
            prixBarre: 19.05,
            mentionPromo: '-25 %',
          ),
          _bouteilleTest(
            id: 'w2',
            nom: 'Chablis Village',
            type: 'white',
            appellation: 'Chablis',
            prix: 22.0,
          ),
        ],
      );

      await tester.pumpWidget(ProviderScope(
        overrides: [
          tasteProfilesListProvider.overrideWith((ref) async => [_palaisAvecDegustations(5)]),
          cellarContextProvider.overrideWith((ref) async => const ContexteDeCave()),
          enviesProvider.overrideWith((ref) async => const <EnvieVin>[]),
        ],
        child: MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RayonAugmenteScreen(rayon: rayon),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('Roc des Dentelles'), findsOneWidget);
      expect(find.textContaining('Chablis Village'), findsOneWidget);

      // Filtre Promos : ne garde que la bouteille en promotion.
      await tester.tap(find.byKey(const Key('filtre_promos')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Roc des Dentelles'), findsOneWidget);
      expect(find.textContaining('Chablis Village'), findsNothing);

      // Tap sur la bouteille -> ouvre FicheBouteilleRayonSheet avec « Je la prends » et « + Envie ».
      await tester.tap(find.textContaining('Roc des Dentelles'));
      await tester.pumpAndSettle();
      expect(find.byType(FicheBouteilleRayonSheet), findsOneWidget);
      expect(find.byKey(const Key('rayon_je_la_prends')), findsOneWidget);
      expect(find.byKey(const Key('rayon_ajouter_envie')), findsOneWidget);

      // Tap sur « Je la prends » -> ouvre le choix cave / déguster.
      await tester.tap(find.byKey(const Key('rayon_je_la_prends')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rayon_action_cave')), findsOneWidget);
      expect(find.byKey(const Key('rayon_action_deguster')), findsOneWidget);
    });

    testWidgets('« Save £3 » sans l’ancien prix, et des pence mal lus : la promotion se voit quand même', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final avecAncien = _bouteilleTest(id: 'p1', nom: 'Roc Perrival', appellation: 'Gigondas', prix: 14.3, prixBarre: 19.05);
      final remiseSeule = _bouteilleTest(id: 'p2', nom: 'Clos Montvaillant', appellation: 'Chablis', prix: 13.97)
          .copyWith(prixApproche: true, remise: 3);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          tasteProfilesListProvider.overrideWith((ref) async => [_palaisAvecDegustations(5)]),
          cellarContextProvider.overrideWith((ref) async => const ContexteDeCave()),
          enviesProvider.overrideWith((ref) async => const <EnvieVin>[]),
        ],
        child: MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RayonAugmenteScreen(
            rayon: RayonScanne(
              id: 'ui2',
              nomMagasin: 'Essai',
              scanneLe: DateTime(2027),
              devise: 'EUR',
              photos: const [],
              bouteilles: [avecAncien, remiseSeule],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('au lieu de 19'), findsOneWidget);
      expect(find.textContaining(RegExp(r'~14 €.*-3 €')), findsOneWidget);

      await tester.tap(find.textContaining('Clos Montvaillant'));
      await tester.pumpAndSettle();
      expect(find.byType(FicheBouteilleRayonSheet), findsOneWidget);
      expect(find.text('-3 €'), findsOneWidget);
    });
  });
}
