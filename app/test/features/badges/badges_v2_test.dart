import 'dart:io';

import 'package:chatmelier/features/badges/data/badge_catalog.dart';
import 'package:chatmelier/features/badges/data/badge_evaluator.dart';
import 'package:chatmelier/features/badges/data/badge_preferences.dart';
import 'package:chatmelier/features/badges/data/badge_unlock_tracker.dart';
import 'package:chatmelier/features/badges/data/badges_provider.dart';
import 'package:chatmelier/features/badges/data/compteur_de_scans.dart';
import 'package:chatmelier/features/badges/domain/badge.dart';
import 'package:chatmelier/features/badges/domain/fetes_calendrier.dart';
import 'package:chatmelier/shared/theme/saison_festive.dart';
import 'package:chatmelier/features/badges/presentation/badge_unlock_celebration_dialog.dart';
import 'package:chatmelier/features/badges/presentation/badges_gallery_sheet.dart';
import 'package:chatmelier/features/badges/presentation/widgets/badges_profile_card.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/shared/services/nettoyage_de_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Wine _wine({
  String id = 'w1',
  String name = 'Château Test',
  String type = 'red',
  String country = 'France',
  String region = 'Bordeaux',
  String? appellation = 'Saint-Émilion',
  String? classification,
  int? vintage = 2020,
  List<Grape> grapes = const [Grape(name: 'Merlot')],
  int? drinkStart,
  int? peakStart,
  int? peakEnd,
  int? drinkEnd,
}) {
  return Wine(
    id: id,
    name: name,
    type: type,
    country: country,
    region: region,
    appellation: appellation,
    classification: classification,
    vintage: vintage,
    grapes: grapes,
    drinkStart: drinkStart,
    peakStart: peakStart,
    peakEnd: peakEnd,
    drinkEnd: drinkEnd,
  );
}

Bottle _bottle({
  String id = 'b1',
  String wineId = 'w1',
  int quantity = 1,
  double? purchasePrice,
  String? rack,
  String? furnitureSlot,
  String status = 'in_cellar',
  DateTime? consumedAt,
  String bottleSize = '75cl',
  Wine? wine,
}) {
  return Bottle(
    id: id,
    cellarId: 'c1',
    wineId: wineId,
    addedBy: 'u1',
    ownerId: 'u1',
    quantity: quantity,
    purchasePrice: purchasePrice,
    rack: rack,
    furnitureSlot: furnitureSlot,
    status: status,
    consumedAt: consumedAt,
    createdAt: DateTime(2026, 1, 1),
    bottleSize: bottleSize,
    wine: wine ?? _wine(id: wineId),
  );
}

TastingEntry _tasting({
  String id = 't1',
  String wineId = 'w1',
  String? bottleId,
  String wineName = 'Vin Test',
  String? wineType = 'red',
  String? country = 'France',
  String? region = 'Bordeaux',
  String? appellation,
  String? classification,
  int? vintage = 2020,
  List<String> cepages = const [],
  double? rating,
  int ratingScale = 10,
  String? tastingNotes,
  List<String> coTasters = const [],
  bool isExternal = false,
  bool isBlind = false,
  String? fault,
  double? predictedMatchScore,
  DateTime? consumedAt,
}) {
  return TastingEntry(
    id: id,
    wineId: wineId,
    bottleId: bottleId,
    wineName: wineName,
    wineType: wineType,
    country: country,
    region: region,
    appellation: appellation,
    classification: classification,
    vintage: vintage,
    cepages: cepages,
    rating: rating,
    ratingScale: ratingScale,
    tastingNotes: tastingNotes,
    coTasters: coTasters,
    isExternal: isExternal,
    isBlind: isBlind,
    fault: fault,
    predictedMatchScore: predictedMatchScore,
    consumedAt: consumedAt ?? DateTime(2026, 6, 1),
  );
}

Map<String, BadgeProgress> _byId(List<BadgeProgress> list) => {for (final b in list) b.badge.id: b};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BadgeCatalog — intégrité & assets', () {
    test('contient exactement 76 paliers répartis sur 31 familles aux IDs uniques', () {
      expect(BadgeCatalog.allBadges.length, 76);
      expect(BadgeCatalog.familyIds.length, 31);

      final ids = BadgeCatalog.allBadges.map((b) => b.id).toSet();
      expect(ids.length, BadgeCatalog.allBadges.length);

      // Chaque catégorie est peuplée et tous les badges d'autodérision sont marqués négatifs.
      for (final cat in BadgeCategory.values) {
        final inCat = BadgeCatalog.allBadges.where((b) => b.category == cat).toList();
        expect(inCat, isNotEmpty, reason: 'Catégorie vide : $cat');
        if (cat == BadgeCategory.autoderision) {
          expect(inCat.every((b) => b.isNegative), isTrue);
        }
      }
    });

    test('chaque médaillon et chaque cadre métallique existe sur disque et ne contient jamais « flacon »', () {
      for (final tier in BadgeTier.values) {
        expect(File(tier.frameAssetPath).existsSync(), isTrue, reason: 'Cadre manquant : ${tier.frameAssetPath}');
      }
      for (final b in BadgeCatalog.allBadges) {
        expect(File(b.assetPath).existsSync(), isTrue, reason: 'Asset manquant : ${b.assetPath}');
        for (final text in [
          b.familyTitle.fr,
          b.familyTitle.en,
          b.title.fr,
          b.title.en,
          b.description.fr,
          b.description.en,
          b.lore.fr,
          b.lore.en,
        ]) {
          expect(text.toLowerCase().contains('flacon'), isFalse, reason: 'Mot interdit dans ${b.id}: $text');
        }
      }
    });
  });

  group('BadgeEvaluator — personas & règles métier', () {
    test('débutant sans cave : débloque carnet, sorties, scans et envies sans aucune bouteille en cave', () {
      final result = _byId(
        BadgeEvaluator.evaluate(
          bottles: const [],
          tastings: [
            _tasting(id: 't1', isExternal: true, rating: 8.0),
          ],
          localScanCount: 3,
          scannedMenusCount: 2,
          wishlistCount: 1,
          currentYear: 2026,
        ),
      );

      expect(result['cave_stock_bronze']!.isUnlocked, isFalse);
      expect(result['degust_carnet_bronze']!.isUnlocked, isTrue);
      expect(result['degust_dehors_bronze']!.isUnlocked, isTrue);
      expect(result['degust_dehors_bronze']!.currentCount, 3); // 1 external + 2 menus
      expect(result['cave_scans_bronze']!.isUnlocked, isTrue);
      expect(result['cave_envies_bronze']!.isUnlocked, isTrue);
    });

    test('amateur & collectionneur : cave, meubles, magnum, excellence, aveugle, terroirs, bulles & grands crus', () {
      final bottles = [
        _bottle(
          id: 'b1',
          wineId: 'w1',
          quantity: 18,
          rack: 'Cave principale',
          bottleSize: '1.5L',
          wine: _wine(
            id: 'w1',
            name: 'Dom Pérignon',
            type: 'sparkling',
            country: 'FR',
            region: 'Champagne',
            classification: 'Grand Cru',
            vintage: 1995, // 31 ans en 2026
            grapes: const [Grape(name: 'Chardonnay'), Grape(name: 'Pinot Noir')],
          ),
        ),
        _bottle(
          id: 'b2',
          wineId: 'w2',
          quantity: 10,
          furnitureSlot: 'A1',
          wine: _wine(
            id: 'w2',
            name: 'Barolo Riserva',
            type: 'red',
            country: 'Italie',
            region: 'Piémont',
            vintage: 2014,
            grapes: const [Grape(name: 'Nebbiolo')],
          ),
        ),
        _bottle(
          id: 'b3',
          wineId: 'w3',
          quantity: 1,
          status: 'consumed',
          consumedAt: DateTime(2026, 4, 1),
          wine: _wine(
            id: 'w3',
            name: 'Meursault 1er Cru',
            type: 'white',
            country: 'France',
            region: 'Bourgogne',
            classification: '1er Cru',
            vintage: 2020,
            drinkStart: 2023,
            peakStart: 2025,
            peakEnd: 2028,
            drinkEnd: 2030,
          ),
        ),
        _bottle(
          id: 'b4',
          wineId: 'w4',
          quantity: 1,
          status: 'gifted',
          wine: _wine(
            id: 'w4',
            name: 'Bandol Rosé',
            type: 'rose',
            country: 'Spain',
            region: 'Rioja',
            grapes: const [Grape(name: 'Tempranillo')],
          ),
        ),
      ];

      final tastings = [
        _tasting(
          id: 't1',
          wineId: 'w5',
          wineType: 'sweet',
          country: 'USA',
          region: 'Napa Valley',
          rating: 10.0,
          isBlind: true,
          coTasters: const ['Caro'],
          cepages: const ['Cabernet Sauvignon'],
        ),
        _tasting(
          id: 't2',
          wineId: 'w6',
          wineType: 'red',
          country: 'Argentina',
          region: 'Mendoza',
          rating: 9.5,
          fault: 'cork', // vin bouchonné : ne compte PAS pour degust_excellence !
        ),
        _tasting(
          id: 't3',
          wineId: 'w7',
          wineType: 'red',
          country: 'Italy', // doublon avec 'Italie' -> dédupliqué
          region: 'Toscane',
          rating: 9.2,
        ),
      ];

      final progress = BadgeEvaluator.evaluate(bottles: bottles, tastings: tastings, currentYear: 2026);
      final map = _byId(progress);
      final families = BadgeEvaluator.groupByFamily(progress);

      expect(families.length, 31);
      expect(map['cave_stock_argent']!.isUnlocked, isTrue); // 18 + 10 = 28 bouteilles en stock
      expect(map['cave_rangement_argent']!.isUnlocked, isTrue); // 18 + 10 = 28 rangées
      expect(map['cave_grands_formats_or']!.isUnlocked, isTrue); // 1.5L magnum
      expect(map['degust_excellence_bronze']!.currentCount, 2); // t1 + t3 (t2 exclu car fault)
      expect(map['degust_perfection_diamant']!.isUnlocked, isTrue); // t1 = 10/10
      expect(map['degust_convive_bronze']!.currentCount, 2); // t1 coTasters + b4 gifted
      expect(map['degust_aveugle_bronze']!.isUnlocked, isTrue);
      expect(map['explo_pays_argent']!.currentCount, 5); // FR, IT, ES, US, AR (FR/France et Italie/Italy dédupliqués)
      expect(map['explo_regions_bronze']!.currentCount, 7); // Champagne, Piémont, Bourgogne, Rioja, Napa, Mendoza, Toscane
      expect(map['explo_cepages_bronze']!.currentCount, 6); // Chardonnay, Pinot Noir, Nebbiolo, Merlot, Tempranillo, Cab Sauv
      expect(map['explo_vieux_diamant']!.isUnlocked, isTrue); // 1995 -> 31 ans >= 30
      expect(map['explo_palette_or']!.isUnlocked, isTrue); // sparkling, red, white, rose, sweet = 5
      expect(map['explo_apogee_bronze']!.isUnlocked, isTrue); // b3 bu en 2026 dans [2025..2028]
      expect(map['explo_grands_crus_bronze']!.currentCount, 3); // Grand Cru + Barolo + 1er Cru
      expect(map['explo_bulles_bronze']!.isUnlocked, isTrue);
    });

    test('les 6 familles autodérision (négatifs) se débloquent selon leurs critères exacts', () {
      final bottles = [
        _bottle(id: 'cheap', wineId: 'wc', quantity: 2, purchasePrice: 3.49),
        _bottle(id: 'free', wineId: 'wf', quantity: 1, purchasePrice: 0.0), // ignoré
        _bottle(
          id: 'vinegar',
          wineId: 'wv',
          wine: _wine(id: 'wv', vintage: 2005, drinkStart: 2008, drinkEnd: 2015),
        ),
        _bottle(
          id: 'impatient',
          wineId: 'wi',
          status: 'consumed',
          consumedAt: DateTime(2026, 2, 1),
          wine: _wine(id: 'wi', vintage: 2024, drinkStart: 2030, drinkEnd: 2040),
        ),
      ];

      final tastings = [
        _tasting(id: 'fiasco', wineId: 'w1', rating: 2.5),
        _tasting(id: 'cork_fault', wineId: 'w2', fault: 'cork', rating: 4.0),
        _tasting(id: 'cork_notes', wineId: 'w3', tastingNotes: 'Goût de bouchon très marqué', rating: 5.0),
        _tasting(id: 'miss', wineId: 'w4', predictedMatchScore: 88.0, rating: 4.0),
        _tasting(id: 'miss_faulty', wineId: 'w5', predictedMatchScore: 90.0, rating: 3.0, fault: 'oxidation'),
      ];

      final map = _byId(BadgeEvaluator.evaluate(bottles: bottles, tastings: tastings, currentYear: 2026));

      expect(map['neg_piquette_bronze']!.currentCount, 2);
      expect(map['neg_fiasco_bronze']!.currentCount, 2); // fiasco (2.5) + miss_faulty (3.0)
      expect(map['neg_bouchonne_bronze']!.currentCount, 3); // cork_fault + cork_notes + miss_faulty
      expect(map['neg_vinaigre_argent']!.isUnlocked, isTrue);
      expect(map['neg_impatient_bronze']!.isUnlocked, isTrue);
      expect(map['neg_plantage_bronze']!.currentCount, 1); // seul miss (miss_faulty exclu car fault != null)
    });
  });

  group('BadgeUnlockTracker, préférences & isolation de compte', () {
    test('NettoyageDeSession isole les 4 clés locales des badges', () {
      expect(NettoyageDeSession.clesDuCompte, contains(BadgeUnlockTracker.cleVus));
      expect(NettoyageDeSession.clesDuCompte, contains(BadgeUnlockTracker.cleInitialise));
      expect(NettoyageDeSession.clesDuCompte, contains(BadgePreferences.cleVisibles));
      expect(NettoyageDeSession.clesDuCompte, contains(CompteurDeScans.cle));
    });

    testWidgets('initialisation silencieuse au premier lancement, puis détection des nouveaux paliers sans doublon',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      var currentList = <BadgeProgress>[
        BadgeProgress(badge: BadgeCatalog.allBadges.first, currentCount: 3),
      ];

      final badgesTestProvider = StateProvider<List<BadgeProgress>>((ref) => currentList);
      late WidgetRef capturedRef;
      late BuildContext capturedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userBadgesProgressProvider.overrideWith((ref) => ref.watch(badgesTestProvider)),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (ctx, ref, _) {
                capturedContext = ctx;
                capturedRef = ref;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      // 1er passage : initialise en silence, ne retourne rien.
      final first = await BadgeUnlockTracker.verifierEtCelebrer(capturedContext, capturedRef, celebrer: false);
      expect(first, isEmpty);

      // 2e passage avec un nouveau palier débloqué : détecté une seule fois.
      currentList = [
        BadgeProgress(badge: BadgeCatalog.allBadges[0], currentCount: 25),
        BadgeProgress(badge: BadgeCatalog.allBadges[1], currentCount: 25),
      ];
      capturedRef.read(badgesTestProvider.notifier).state = currentList;
      await tester.pump();

      final second = await BadgeUnlockTracker.verifierEtCelebrer(capturedContext, capturedRef, celebrer: false);
      expect(second.map((b) => b.badge.id), [BadgeCatalog.allBadges[1].id]);

      // 3e passage identique : déjà vu, rien de nouveau.
      final third = await BadgeUnlockTracker.verifierEtCelebrer(capturedContext, capturedRef, celebrer: false);
      expect(third, isEmpty);
    });
  });

  group('Widgets Badges V2 — opt-out, carte profil & galerie', () {
    testWidgets('BadgeUnlockCelebrationDialog affiche « Ne plus voir les badges » et désactive la fonctionnalité',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final negBadge = BadgeCatalog.allBadges.firstWhere((b) => b.id == 'neg_piquette_bronze');
      final progress = BadgeProgress(badge: negBadge, currentCount: 1);
      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return MaterialApp(
                home: Scaffold(
                  body: Builder(
                    builder: (innerCtx) => ElevatedButton(
                      onPressed: () => BadgeUnlockCelebrationDialog.show(innerCtx, progress),
                      child: const Text('Ouvrir'),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Ouvrir'));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text(negBadge.title.fr), findsOneWidget);
      expect(find.text("J'assume !"), findsOneWidget);
      expect(find.text('Ne plus voir les badges'), findsOneWidget);

      await tester.tap(find.text('Ne plus voir les badges'));
      await tester.pump(const Duration(milliseconds: 350));

      expect(container.read(badgesVisiblesProvider), isFalse);
      expect(await BadgePreferences.sontVisibles(), isFalse);
      expect(find.text(negBadge.title.fr), findsNothing);
    });

    testWidgets('BadgesProfileCard est visible par défaut et disparaît complètement après opt-out', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final sampleProgress = BadgeEvaluator.evaluate(bottles: const [], tastings: const []);
      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userBadgesProgressProvider.overrideWithValue(sampleProgress),
          ],
          child: Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return const MaterialApp(
                home: Scaffold(body: BadgesProfileCard()),
              );
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Badges'), findsOneWidget);
      expect(find.text('0 / 76'), findsOneWidget);

      await container.read(badgesVisiblesProvider.notifier).definir(false);
      await tester.pump();

      expect(find.text('Badges'), findsNothing);
      expect(find.text('0 / 76'), findsNothing);
    });

    testWidgets('BadgesGallerySheet filtre sur Autodérision et ouvre le détail des paliers', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final sampleProgress = BadgeEvaluator.evaluate(
        bottles: [_bottle(purchasePrice: 3.5, wine: _wine(vintage: 2025))],
        tastings: const [],
        currentYear: 2026,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userBadgesProgressProvider.overrideWithValue(sampleProgress),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => BadgesGallerySheet.show(ctx),
                  child: const Text('Galerie'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Galerie'));
      await tester.pumpAndSettle();

      expect(find.text('Mes Badges'), findsOneWidget);
      expect(find.text('1 / 76'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Autodérision'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Autodérision'));
      await tester.pumpAndSettle();

      expect(find.text('Chasseur de Piquette'), findsOneWidget);
      await tester.tap(find.text('Chasseur de Piquette'));
      await tester.pumpAndSettle();

      expect(find.text('Paliers'), findsOneWidget);
      expect(find.text('Promo du Rayon Bas'), findsOneWidget);
    });
  });

  group('Fêtes & Saisons + Thème léger Noël', () {
    test('FetesCalendrier détecte Noël, Nouvel An, Saint-Valentin, Pâques, Halloween et Beaujolais Nouveau', () {
      expect(FetesCalendrier.famillesPourDate(DateTime(2026, 12, 24)), {FetesCalendrier.noel});
      expect(FetesCalendrier.famillesPourDate(DateTime(2026, 12, 25)), {FetesCalendrier.noel});
      expect(FetesCalendrier.famillesPourDate(DateTime(2026, 12, 26)), {FetesCalendrier.noel});
      expect(FetesCalendrier.famillesPourDate(DateTime(2026, 12, 31)), {FetesCalendrier.nouvelAn});
      expect(FetesCalendrier.famillesPourDate(DateTime(2027, 1, 1)), {FetesCalendrier.nouvelAn});
      expect(FetesCalendrier.famillesPourDate(DateTime(2026, 2, 14)), {FetesCalendrier.saintValentin});
      expect(FetesCalendrier.famillesPourDate(DateTime(2026, 10, 31)), {FetesCalendrier.halloween});
      // Pâques : 5–6 avril 2026, 20–21 avril 2025, 28–29 mars 2027
      expect(FetesCalendrier.dimancheDePaques(2025), DateTime(2025, 4, 20));
      expect(FetesCalendrier.dimancheDePaques(2026), DateTime(2026, 4, 5));
      expect(FetesCalendrier.dimancheDePaques(2027), DateTime(2027, 3, 28));
      expect(FetesCalendrier.famillesPourDate(DateTime(2026, 4, 5)), {FetesCalendrier.paques});
      expect(FetesCalendrier.famillesPourDate(DateTime(2026, 4, 6)), {FetesCalendrier.paques});
      // Beaujolais Nouveau : ne se déclenche plus sur la seule date du 3ᵉ jeudi de nov.
      expect(FetesCalendrier.jeudiBeaujolaisNouveau(2026), DateTime(2026, 11, 19));
      expect(FetesCalendrier.famillesPourDate(DateTime(2026, 11, 19)), isEmpty);
      expect(FetesCalendrier.estBeaujolaisNouveau(nom: 'Beaujolais Nouveau'), isTrue);
      expect(FetesCalendrier.estBeaujolaisNouveau(nom: 'Georges Duboeuf', appellation: 'Beaujolais-Villages Nouveau'), isTrue);
      expect(FetesCalendrier.estBeaujolaisNouveau(nom: 'Cuvée Primeur', region: 'Beaujolais'), isTrue);
      expect(FetesCalendrier.estBeaujolaisNouveau(nom: 'Morgon Côte du Py', region: 'Beaujolais'), isFalse);
      expect(FetesCalendrier.estBeaujolaisNouveau(nom: 'Château Margaux', region: 'Bordeaux'), isFalse);
      // Jour ordinaire : aucune fête
      expect(FetesCalendrier.famillesPourDate(DateTime(2026, 7, 10)), isEmpty);
    });

    test('BadgeEvaluator débloque les badges festifs dès la première dégustation (et Beaujolais Nouveau uniquement sur un vin primeur)', () {
      final resSansPrimeur = _byId(BadgeEvaluator.evaluate(
        bottles: const [],
        tastings: [
          _tasting(id: 'n1', consumedAt: DateTime(2026, 12, 25, 20, 0)),
          _tasting(id: 'h1', consumedAt: DateTime(2026, 10, 31, 22, 0)),
          // Un Bordeaux ou un Morgon bu le 3ᵉ jeudi de novembre ne doit PAS débloquer le badge Beaujolais Nouveau.
          _tasting(id: 'b1', wineName: 'Château Margaux', region: 'Bordeaux', consumedAt: DateTime(2026, 11, 19, 20, 0)),
          _tasting(id: 'm1', wineName: 'Morgon Côte du Py', region: 'Beaujolais', consumedAt: DateTime(2026, 11, 19, 21, 0)),
        ],
      ));
      expect(resSansPrimeur['fete_noel_bronze']!.isUnlocked, isTrue);
      expect(resSansPrimeur['fete_noel_or']!.isUnlocked, isFalse);
      expect(resSansPrimeur['fete_halloween_bronze']!.isUnlocked, isTrue);
      expect(resSansPrimeur['fete_saint_valentin_bronze']!.isUnlocked, isFalse);
      expect(resSansPrimeur['fete_beaujolais_bronze']!.isUnlocked, isFalse);

      final resAvecPrimeur = _byId(BadgeEvaluator.evaluate(
        bottles: const [],
        tastings: [
          _tasting(
            id: 'bn1',
            wineName: 'Beaujolais-Villages Nouveau',
            region: 'Beaujolais',
            consumedAt: DateTime(2026, 11, 22, 13, 0),
          ),
        ],
      ));
      expect(resAvecPrimeur['fete_beaujolais_bronze']!.isUnlocked, isTrue);
    });

    test('SaisonFestive active Noël du 15 décembre au 6 janvier et bascule les assets chameau', () {
      expect(SaisonFestive.estPeriodeNoel(DateTime(2026, 12, 14)), isFalse);
      expect(SaisonFestive.estPeriodeNoel(DateTime(2026, 12, 15)), isTrue);
      expect(SaisonFestive.estPeriodeNoel(DateTime(2026, 12, 25)), isTrue);
      expect(SaisonFestive.estPeriodeNoel(DateTime(2027, 1, 6)), isTrue);
      expect(SaisonFestive.estPeriodeNoel(DateTime(2027, 1, 7)), isFalse);
      expect(SaisonFestive.logoTransparent(noel: true, taille: 128), 'assets/images/logo_noel_128.png');
      expect(SaisonFestive.iconeApp(noel: true), 'assets/icons/app_icon_noel_512.png');
      expect(File('assets/icons/app_icon_noel_512.png').existsSync(), isTrue);
      expect(File('assets/images/logo_noel_transparent.png').existsSync(), isTrue);
    });
  });
}
