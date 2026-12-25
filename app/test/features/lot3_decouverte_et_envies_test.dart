import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chatmelier/features/auth/data/palais_v3_provider.dart';
import 'package:chatmelier/features/auth/domain/decouverte_terroirs_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/domain/v3/modele_palais_v3.dart';
import 'package:chatmelier/features/auth/presentation/widgets/onglet_a_decouvrir.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/envies/presentation/liste_envies_sheet.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';

TastingEntry _deg({
  required String id,
  required String nom,
  required String prod,
  required String app,
  required String pays,
  required String type,
  required double note,
  List<String> cepages = const [],
}) {
  return TastingEntry(
    id: id,
    wineId: 'w_$id',
    wineName: nom,
    producer: prod,
    appellation: app,
    country: pays,
    wineType: type,
    cepages: cepages,
    grapes: [for (final c in cepages) Grape(name: c)],
    rating: note,
    ratingScale: 10,
    consumedAt: DateTime(2026, 12, 1),
  );
}

TasteProfile _palaisRouge() => const TasteProfile(
      id: 'p1',
      name: 'Test',
      isPrimary: true,
      avgAcidityPreference: 0.72,
      avgTanninPreference: 0.78,
      avgBodyPreference: 0.78,
      avgOakPreference: 0.35,
      avgRipeFruitPreference: 0.72,
      avgMineralityPreference: 0.68,
      favoriteGrapes: ['Mourvèdre', 'Syrah'],
      favoriteRegions: ['Bandol', 'Côte-Rôtie'],
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Lot 3 — DecouverteTerroirsService (100 % local)', () {
    test('honnêteté stricte : sous 3 dégustations notées dans une couleur, aucun pourcentage affiché', () {
      final journal = [
        _deg(
          id: '1',
          nom: 'Bandol Rouge',
          prod: 'Domaine de la Tour du Bon',
          app: 'Bandol',
          pays: 'France',
          type: 'red',
          note: 9.0,
          cepages: ['Mourvèdre'],
        ),
        _deg(
          id: '2',
          nom: 'Côte-Rôtie',
          prod: 'Domaine Jamet',
          app: 'Côte-Rôtie',
          pays: 'France',
          type: 'red',
          note: 8.8,
          cepages: ['Syrah'],
        ),
      ];

      final res = DecouverteTerroirsService.calculer(
        palais: _palaisRouge(),
        modeleV3: null,
        journal: journal,
        cave: const [],
        filtreCouleur: 'red',
      );
      expect(res.scoresAffichables, isFalse);
      expect(res.degustationsManquantes, 1);
      expect(res.recommandations, isNotEmpty);
      for (final r in res.recommandations) {
        expect(r.score, isNull);
        expect(r.scoreAffiche, isNull);
      }
    });

    test('avec >= 3 dégustations notées, recommande des appellations par pays (Portugal) avec ponts gustatifs, domaines vérifiés et Mémo Voyage', () {
      final journal = [
        _deg(
          id: '1',
          nom: 'Bandol Rouge Saint-Ferréol',
          prod: 'Domaine de la Tour du Bon',
          app: 'Bandol',
          pays: 'France',
          type: 'red',
          note: 9.2,
          cepages: ['Mourvèdre', 'Grenache'],
        ),
        _deg(
          id: '2',
          nom: 'Côte-Rôtie',
          prod: 'Domaine Jamet',
          app: 'Côte-Rôtie',
          pays: 'France',
          type: 'red',
          note: 9.0,
          cepages: ['Syrah'],
        ),
        _deg(
          id: '3',
          nom: 'Châteauneuf-du-Pape',
          prod: 'Château de Beaucastel',
          app: 'Châteauneuf-du-Pape',
          pays: 'France',
          type: 'red',
          note: 8.6,
          cepages: ['Mourvèdre', 'Grenache', 'Syrah'],
        ),
        _deg(
          id: '4',
          nom: 'Barolo',
          prod: 'Giacomo Conterno',
          app: 'Barolo',
          pays: 'Italie',
          type: 'red',
          note: 8.9,
          cepages: ['Nebbiolo'],
        ),
      ];
      final palais = _palaisRouge();
      final modeleV3 = ModelePalaisV3.entrainer(journal: journal, profil: palais);

      final resPortugal = DecouverteTerroirsService.calculer(
        palais: palais,
        modeleV3: modeleV3,
        journal: journal,
        cave: const [],
        filtrePays: 'Portugal',
        filtreCouleur: 'red',
      );

      expect(resPortugal.scoresAffichables, isTrue);
      expect(resPortugal.degustationsManquantes, 0);
      expect(resPortugal.recommandations, isNotEmpty);
      expect(resPortugal.recommandations.every((r) => r.fiche.pays == 'Portugal'), isTrue);
      expect(resPortugal.recommandations.every((r) => r.score != null && r.scoreAffiche != null), isTrue);
      expect(resPortugal.recommandations.any((r) => r.vinsProches.isNotEmpty && r.phrasePont != null), isTrue);
      expect(resPortugal.recommandations.any((r) => r.domainesVerifies.isNotEmpty), isTrue);

      // Mémo Voyage Portugal renseigné
      expect(resPortugal.memoVoyage, isNotNull);
      expect(resPortugal.memoVoyage!.pays, 'Portugal');
      expect(resPortugal.memoVoyage!.cepagesAReperer, isNotEmpty);
      expect(resPortugal.memoVoyage!.domainesAReperer, isNotEmpty);

      // En mode Tous pays, les appellations déjà goûtées (Bandol, Côte-Rôtie) sont exclues par défaut.
      final resTous = DecouverteTerroirsService.calculer(
        palais: palais,
        modeleV3: modeleV3,
        journal: journal,
        cave: const [],
        filtreCouleur: 'red',
      );
      expect(resTous.recommandations.any((r) => r.fiche.id == 'fr_bandol'), isFalse);
      expect(resTous.recommandations.any((r) => r.fiche.id == 'fr_cote_rotie'), isFalse);

      // En blanc (< 3 blancs notés), aucun pourcentage n'est inventé même si le rouge en a 4 !
      final resBlanc = DecouverteTerroirsService.calculer(
        palais: palais,
        modeleV3: modeleV3,
        journal: journal,
        cave: const [],
        filtreCouleur: 'white',
      );
      expect(resBlanc.scoresAffichables, isFalse);
      expect(resBlanc.degustationsManquantes, 3);
      expect(resBlanc.recommandations.every((r) => r.score == null), isTrue);
    });
  });

  group('Lot 3 — Liste d\'envies étendue (Vins, Domaines & Appellations)', () {
    test('sérialisation JSON rétrocompatible et rapprochement précis sans faux positifs', () {
      final envieDom = EnvieVin(
        id: 'e_dom',
        typeEnvie: TypeEnvie.domaine,
        domaineId: 'it_planeta',
        pays: 'Italie',
        nomLibre: 'Planeta',
        producteur: 'Planeta',
        region: 'Sicile',
        source: 'decouverte',
        createdAt: DateTime(2026, 12, 25),
      );
      final envieDom2 = EnvieVin(
        id: 'e_villaine',
        typeEnvie: TypeEnvie.domaine,
        domaineId: 'fr_domaine_de_villaine',
        pays: 'France',
        nomLibre: 'Domaine A. & P. de Villaine',
        producteur: 'Domaine A. & P. de Villaine',
        region: 'Bourgogne — Bouzeron',
        source: 'terroir',
        createdAt: DateTime(2026, 12, 25),
      );
      final envieApp = EnvieVin(
        id: 'e_app',
        typeEnvie: TypeEnvie.appellation,
        terroirId: 'pt_dao',
        pays: 'Portugal',
        nomLibre: 'Dão DOC',
        couleur: 'red',
        source: 'atlas',
        createdAt: DateTime(2026, 12, 25),
      );

      // Round-trip JSON
      final rt = EnvieVin.fromJson(envieDom.toJson());
      expect(rt.typeEnvie, TypeEnvie.domaine);
      expect(rt.domaineId, 'it_planeta');
      expect(rt.pays, 'Italie');

      // Ancien JSON sans type_envie -> TypeEnvie.vin par défaut
      final ancien = EnvieVin.fromJson({'id': 'old', 'nom_libre': 'Tempier Bandol', 'created_at': '2026-12-01T00:00:00Z'});
      expect(ancien.typeEnvie, TypeEnvie.vin);

      final envies = [envieDom, envieDom2, envieApp];

      // Match domaine officiel Planeta (l'un des 7 domaines corrigés !)
      const vinPlaneta = Wine(
        id: 'w1',
        name: 'Cometa Fiano',
        producer: 'Planeta',
        type: 'white',
        country: 'Italy',
        region: 'Sicily',
      );
      expect(CorrespondanceEnvie.pourVin(vinPlaneta, envies)?.id, 'e_dom');

      // Match domaine A. & P. de Villaine (corrigé aussi !)
      const vinVillaine = Wine(
        id: 'w2',
        name: 'Bouzeron Aligoté',
        producer: 'Domaine A. & P. de Villaine',
        type: 'white',
        country: 'France',
        region: 'Bourgogne',
        appellation: 'Bouzeron',
      );
      expect(CorrespondanceEnvie.pourVin(vinVillaine, envies)?.id, 'e_villaine');

      // Match appellation Dão rouge sur carte de restaurant, mais PAS Dão blanc (car envie = red)
      const carteDaoRouge = MenuWine(
        id: 'm1',
        name: 'Quinta dos Roques Reserva',
        producer: 'Quinta dos Roques',
        wineType: 'red',
        appellation: 'Dão',
        country: 'Portugal',
      );
      const carteDaoBlanc = MenuWine(
        id: 'm2',
        name: 'Quinta dos Roques Encruzado',
        producer: 'Quinta dos Roques',
        wineType: 'white',
        appellation: 'Dão',
        country: 'Portugal',
      );
      expect(CorrespondanceEnvie.pourVinDeCarte(carteDaoRouge, envies)?.id, 'e_app');
      expect(CorrespondanceEnvie.pourVinDeCarte(carteDaoBlanc, envies), isNull);

      // Zéro faux positif sur un autre domaine sicilien
      const autreSicile = Wine(
        id: 'w3',
        name: 'Mille e Una Notte',
        producer: 'Donnafugata',
        type: 'red',
        country: 'Italy',
        region: 'Sicily',
      );
      expect(CorrespondanceEnvie.pourVin(autreSicile, envies), isNull);
    });
  });

  group('Lot 3 — Widgets OngletADecouvrir & ListeEnviesSheet', () {
    testWidgets('OngletADecouvrir affiche le Mémo Voyage Portugal et permet de filtrer sans crash', (tester) async {
      final journal = [
        _deg(id: '1', nom: 'Bandol', prod: 'Tour du Bon', app: 'Bandol', pays: 'France', type: 'red', note: 9.0, cepages: ['Mourvèdre']),
        _deg(id: '2', nom: 'Côte-Rôtie', prod: 'Jamet', app: 'Côte-Rôtie', pays: 'France', type: 'red', note: 9.0, cepages: ['Syrah']),
        _deg(id: '3', nom: 'Gigondas', prod: 'Santa Duc', app: 'Gigondas', pays: 'France', type: 'red', note: 8.5, cepages: ['Grenache']),
      ];
      final palais = _palaisRouge();

      await tester.pumpWidget(ProviderScope(
        overrides: [
          mesDegustationsProvider.overrideWith((_) async => journal),
          bouteillesDeMesCavesProvider.overrideWith((_) async => const <Bottle>[]),
          enviesProvider.overrideWith((_) async => const <EnvieVin>[]),
          modelePalaisV3Provider.overrideWithValue(ModelePalaisV3.entrainer(journal: journal, profil: palais)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: OngletADecouvrir(palais: palais, initialPays: 'Portugal'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('onglet-a-decouvrir')), findsOneWidget);
      expect(find.byKey(const ValueKey('decouvrir-memo-voyage')), findsOneWidget);
      expect(find.textContaining('PORTUGAL'), findsWidgets);
    });

    testWidgets('ListeEnviesSheet filtre par Vins, Domaines et Appellations', (tester) async {
      final envies = [
        EnvieVin(id: '1', typeEnvie: TypeEnvie.vin, nomLibre: 'Tempier Bandol', createdAt: DateTime(2026, 12, 20)),
        EnvieVin(id: '2', typeEnvie: TypeEnvie.domaine, domaineId: 'it_planeta', nomLibre: 'Planeta', pays: 'Italie', createdAt: DateTime(2026, 12, 21)),
        EnvieVin(id: '3', typeEnvie: TypeEnvie.appellation, terroirId: 'pt_dao', nomLibre: 'Dão DOC', pays: 'Portugal', createdAt: DateTime(2026, 12, 22)),
      ];

      await tester.pumpWidget(ProviderScope(
        overrides: [
          enviesProvider.overrideWith((_) async => envies),
        ],
        child: const MaterialApp(home: Scaffold(body: ListeEnviesSheet())),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Tempier Bandol'), findsOneWidget);
      expect(find.text('Planeta'), findsOneWidget);
      expect(find.text('Dão DOC'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('envies-filtre-domaine')));
      await tester.pumpAndSettle();
      expect(find.text('Planeta'), findsOneWidget);
      expect(find.text('Tempier Bandol'), findsNothing);
      expect(find.text('Dão DOC'), findsNothing);
    });
  });
}
