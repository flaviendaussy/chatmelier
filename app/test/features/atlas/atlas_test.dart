import 'dart:io';

import 'package:chatmelier/features/atlas/data/atlas_geometries.dart';
import 'package:chatmelier/features/atlas/data/atlas_providers.dart';
import 'package:chatmelier/features/atlas/domain/atlas_aggregator.dart';
import 'package:chatmelier/features/atlas/domain/atlas_models.dart';
import 'package:chatmelier/features/atlas/domain/atlas_projection.dart';
import 'package:chatmelier/features/atlas/presentation/atlas_painter.dart';
import 'package:chatmelier/features/atlas/presentation/atlas_poster_renderer.dart';
import 'package:chatmelier/features/atlas/presentation/atlas_preview_card.dart';
import 'package:chatmelier/features/atlas/presentation/atlas_screen.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

Bottle _bouteille(
  String id, {
  required String name,
  String? producer,
  String type = 'red',
  String country = 'France',
  String region = 'Bordeaux',
  String? appellation,
  int? vintage,
  int quantity = 1,
}) =>
    Bottle(
      id: id,
      cellarId: 'c1',
      wineId: 'w-$id',
      addedBy: 'u1',
      ownerId: 'u1',
      createdAt: DateTime(2026, 12, 1),
      quantity: quantity,
      status: 'in_cellar',
      wine: Wine(
        id: 'w-$id',
        name: name,
        producer: producer,
        type: type,
        country: country,
        region: region,
        appellation: appellation,
        vintage: vintage,
      ),
    );

TastingEntry _degustation(
  String id, {
  required String name,
  String? producer,
  String wineType = 'red',
  String country = 'France',
  String region = 'Vallée du Rhône',
  String? appellation,
  double rating = 8.5,
}) =>
    TastingEntry(
      id: id,
      wineId: 'tw-$id',
      wineName: name,
      producer: producer,
      wineType: wineType,
      country: country,
      region: region,
      appellation: appellation,
      rating: rating,
      consumedAt: DateTime(2026, 12, 10),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => Langue.code = 'fr');

  group('AtlasProjection (Equal Earth)', () {
    test('projection aller-retour fidèle sur plusieurs continents', () {
      for (final (lon, lat) in [(-0.75, 45.20), (4.84, 44.08), (-68.92, -33.18), (173.45, -41.95), (18.98, -33.82)]) {
        final norm = AtlasProjection.project(lon, lat);
        expect(norm.dx, inInclusiveRange(0.0, 1.0));
        expect(norm.dy, inInclusiveRange(0.0, 1.0));
        final retour = AtlasProjection.unproject(norm);
        expect(retour.lon, closeTo(lon, 0.01));
        expect(retour.lat, closeTo(lat, 0.01));
      }
    });

    test('pointInPolygon détecte intérieur et extérieur', () {
      const carre = [Offset(0, 0), Offset(1, 0), Offset(1, 1), Offset(0, 1)];
      expect(AtlasProjection.pointInPolygon(const Offset(0.5, 0.5), carre), isTrue);
      expect(AtlasProjection.pointInPolygon(const Offset(1.5, 0.5), carre), isFalse);
    });
  });

  group('AtlasGranulariteX.pourZoom (hystérésis)', () {
    test('suit la progression continent → pays → région → AOP → domaine sans retour arrière', () {
      expect(AtlasGranulariteX.pourZoom(0.80), AtlasGranularite.continent);
      expect(AtlasGranulariteX.pourZoom(1.0), AtlasGranularite.pays);
      expect(AtlasGranulariteX.pourZoom(1.15, precedent: AtlasGranularite.pays), AtlasGranularite.pays);
      expect(AtlasGranulariteX.pourZoom(4.2), AtlasGranularite.region);
      expect(AtlasGranulariteX.pourZoom(8.5), AtlasGranularite.appellation);
      expect(AtlasGranulariteX.pourZoom(15.0), AtlasGranularite.domaine);
      // Hystérésis : légèrement au-dessus du seuil (0.92) depuis continent reste en continent
      expect(AtlasGranulariteX.pourZoom(0.98, precedent: AtlasGranularite.continent), AtlasGranularite.continent);
      expect(AtlasGranulariteX.pourZoom(1.10, precedent: AtlasGranularite.continent), AtlasGranularite.pays);
    });
  });

  group('AtlasRegions & filtres inclusifs (anti-bugs sélection)', () {
    test('Bourgogne ne collide jamais avec Côtes de Bourg (Bordeaux)', () {
      final bourg = AtlasRegions.trouver(region: 'Bourgogne', appellation: 'Bourgogne', codePays: 'FR');
      expect(bourg?.id, 'fr_bourgogne');
      final cotesDeBourg = AtlasRegions.trouver(region: 'Bordeaux', appellation: 'Côtes de Bourg', codePays: 'FR');
      expect(cotesDeBourg?.id, 'fr_bordeaux');
    });

    test('correspondAuFiltre inclut lesDeux pour En cave et Goûté (jamais Goûté (0) sur carte goûtée)', () {
      expect(AtlasStatut.lesDeux.correspondAuFiltre(AtlasStatut.enCave), isTrue);
      expect(AtlasStatut.lesDeux.correspondAuFiltre(AtlasStatut.goute), isTrue);
      expect(AtlasStatut.lesDeux.correspondAuFiltre(AtlasStatut.lesDeux), isTrue);
      expect(AtlasStatut.enCave.correspondAuFiltre(AtlasStatut.goute), isFalse);
      expect(AtlasStatut.goute.correspondAuFiltre(AtlasStatut.enCave), isFalse);
    });

    test('detecterToucher ne prétend jamais qu\'un territoire exploré est inexploré sous filtre actif', () async {
      final geom = await AtlasGeometries.charger();
      final snapshot = AtlasAggregator.construire(
        paysGeoms: geom.pays,
        aopEuGeoms: geom.aopEu,
        bottles: [
          _bouteille('b1', name: 'Pichon Baron', producer: 'Pichon', country: 'France', region: 'Bordeaux', appellation: 'Pauillac'),
        ],
        tastings: const [],
      );
      final frCentre = geom.paysParCode['FR']!.centre;
      final hit = AtlasMapPainter.detecterToucher(
        normPos: frCentre,
        geom: geom,
        snapshot: snapshot,
        niveau: AtlasGranularite.pays,
        largeurCarte: 400,
        zoom: 1.0,
        filtreStatut: AtlasStatut.goute,
      );
      expect(hit, isA<AtlasSelectionTerritoire>());
      final stats = (hit as AtlasSelectionTerritoire).stats;
      expect(stats.id, 'FR');
      expect(stats.statut, AtlasStatut.enCave);
      expect(stats.nbBouteillesCave, 1);
    });

    test('Atlas V2 : filtre noteMin, recherche multi-niveaux et poster HD PNG', () async {
      final geom = await AtlasGeometries.charger();
      final snapshot = AtlasAggregator.construire(
        paysGeoms: geom.pays,
        aopEuGeoms: geom.aopEu,
        bottles: [
          _bouteille('b1', name: 'Rayas', producer: 'Château Rayas', country: 'France', region: 'Vallée du Rhône', appellation: 'Châteauneuf-du-Pape'),
        ],
        tastings: [
          _degustation('t1', name: 'Rayas', producer: 'Château Rayas', country: 'France', region: 'Vallée du Rhône', appellation: 'Châteauneuf-du-Pape', rating: 9.5),
          _degustation('t2', name: 'Vin simple', producer: 'Coop', country: 'Espagne', region: 'Rioja', appellation: 'Rioja', rating: 6.5),
        ],
        noteMin: 9.0,
      );
      expect(snapshot.pays.containsKey('FR'), isTrue);
      expect(snapshot.pays.containsKey('ES'), isFalse);

      // Recherche rapide (insensible aux accents) trouve terroirs explorés et AOP EU non explorées
      final resRayas = AtlasAggregator.rechercher(
        requete: 'rayas',
        snapshot: snapshot,
        paysGeoms: geom.pays,
        aopEuGeoms: geom.aopEu,
      );
      expect(resRayas.any((r) => r.niveau == AtlasGranularite.domaine && r.nom == 'Château Rayas'), isTrue);

      final resBarolo = AtlasAggregator.rechercher(
        requete: 'barolo',
        snapshot: snapshot,
        paysGeoms: geom.pays,
        aopEuGeoms: geom.aopEu,
      );
      expect(resBarolo.any((r) => r.niveau == AtlasGranularite.appellation && r.nom == 'Barolo'), isTrue);

      // Poster HD PNG valide
      final png = await AtlasPosterRenderer.rendrePng(
        geom: geom,
        snapshot: snapshot,
        palette: AtlasPalette.ardoise,
        filtreLibelle: 'Coups de cœur ≥ 9/10',
      );
      expect(png, isNotNull);
      expect(png!.length, greaterThan(5000));
      expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    });
  });

  group('AtlasGeometries & AtlasAggregator (176 pays + 1 177 AOP européennes)', () {
    test('charge les assets locaux (monde + 1 177 AOP EU) et agrège les 3 états sur 5 niveaux', () async {
      final geom = await AtlasGeometries.charger();
      expect(geom.pays.length, greaterThanOrEqualTo(170));
      expect(geom.paysParCode['FR'], isNotNull);
      expect(geom.aopEu.length, greaterThanOrEqualTo(1150));

      final snapshot = AtlasAggregator.construire(
        paysGeoms: geom.pays,
        aopEuGeoms: geom.aopEu,
        bottles: [
          _bouteille('b1', name: 'Pichon Baron', producer: 'Château Pichon Baron', country: 'France', region: 'Bordeaux', appellation: 'Pauillac', vintage: 2018, quantity: 3),
          _bouteille('b2', name: 'Rayas', producer: 'Château Rayas', country: 'France', region: 'Vallée du Rhône', appellation: 'Châteauneuf-du-Pape', vintage: 2016, quantity: 2),
          _bouteille('b3', name: 'Cannubi', producer: 'Giacomo Fenocchio', country: 'Italie', region: 'Piémont', appellation: 'Barolo', vintage: 2019, quantity: 1),
        ],
        tastings: [
          _degustation('t1', name: 'Rayas', producer: 'Château Rayas', country: 'France', region: 'Vallée du Rhône', appellation: 'Châteauneuf-du-Pape', rating: 9.5),
          _degustation('t2', name: 'Catena Zapata', producer: 'Catena Zapata', country: 'Argentine', region: 'Mendoza', appellation: 'Mendoza', rating: 8.8),
        ],
      );

      // Continents : Europe (lesDeux) + Amérique du Sud (goute)
      expect(snapshot.continents['europe']?.statut, AtlasStatut.lesDeux);
      expect(snapshot.continents['amerique_sud']?.statut, AtlasStatut.goute);

      // Pays : FR = lesDeux, IT = enCave, AR = goute
      expect(snapshot.pays['FR']?.statut, AtlasStatut.lesDeux);
      expect(snapshot.pays['IT']?.statut, AtlasStatut.enCave);
      expect(snapshot.pays['AR']?.statut, AtlasStatut.goute);

      // Régions viticoles : Bordeaux = enCave, Vallée du Rhône = lesDeux, Piémont = enCave, Mendoza = goute
      expect(snapshot.regions['fr_bordeaux']?.statut, AtlasStatut.enCave);
      expect(snapshot.regions['fr_rhone']?.statut, AtlasStatut.lesDeux);
      expect(snapshot.regions['it_piemont']?.statut, AtlasStatut.enCave);
      expect(snapshot.regions['ar_mendoza']?.statut, AtlasStatut.goute);

      // Appellations réelles EU PDO matchées (Châteauneuf-du-Pape = lesDeux, Pauillac = enCave, Barolo = enCave)
      final cdp = snapshot.appellations.values.where((a) => a.nom == 'Châteauneuf-du-Pape').firstOrNull;
      expect(cdp, isNotNull);
      expect(cdp!.statut, AtlasStatut.lesDeux);
      expect(cdp.nbBouteillesCave, 2);
      expect(cdp.nbDegustations, 1);

      final pauillac = snapshot.appellations.values.where((a) => a.nom == 'Pauillac').firstOrNull;
      expect(pauillac?.statut, AtlasStatut.enCave);

      final barolo = snapshot.appellations.values.where((a) => a.nom == 'Barolo').firstOrNull;
      expect(barolo?.statut, AtlasStatut.enCave);

      // Domaines : Rayas = lesDeux, Fenocchio = enCave, Catena Zapata = goute
      expect(snapshot.domaines.any((d) => d.nom == 'Château Rayas' && d.statut == AtlasStatut.lesDeux), isTrue);
      expect(snapshot.domaines.any((d) => d.nom == 'Catena Zapata' && d.statut == AtlasStatut.goute), isTrue);

      // Filtre couleur : filtrer par blanc exclut nos rouges
      final blancs = AtlasAggregator.construire(
        paysGeoms: geom.pays,
        aopEuGeoms: geom.aopEu,
        bottles: [
          _bouteille('b1', name: 'Pichon Baron', type: 'red', country: 'France', region: 'Bordeaux', appellation: 'Pauillac'),
        ],
        tastings: const [],
        filtreCouleur: 'white',
      );
      expect(blancs.pays, isEmpty);
    });

    test('regrouperDomaines fusionne les domaines superposés au dézoom et les sépare au fort zoom', () {
      const p1 = AtlasDomainePoint(
        id: 'd1', nom: 'Domaine A', statut: AtlasStatut.enCave, nbBouteillesCave: 2, nbDegustations: 0,
        lon: 4.95, lat: 47.22, position: Offset(0.51, 0.25),
      );
      const p2 = AtlasDomainePoint(
        id: 'd2', nom: 'Domaine B', statut: AtlasStatut.goute, nbBouteillesCave: 0, nbDegustations: 1,
        lon: 4.96, lat: 47.23, position: Offset(0.5105, 0.2505),
      );
      final dezoome = AtlasMapPainter.regrouperDomaines([p1, p2], 400, 1.0);
      expect(dezoome, hasLength(1));
      expect(dezoome.first.domaines, hasLength(2));
      expect(dezoome.first.statutDominant, AtlasStatut.lesDeux);

      final zoome = AtlasMapPainter.regrouperDomaines([p1, p2], 400, 120.0);
      expect(zoome, hasLength(2));
    });
  });

  testWidgets('AtlasScreen s\'affiche avec ses 5 granularités et sa légende interactive', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    // Lue pour de vrai (runAsync) : seul, cet essai se figeait, faute d'un autre pour l'avoir chargée avant lui.
    final geom = (await tester.runAsync(AtlasGeometries.charger))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          atlasGeometriesProvider.overrideWith((_) async => geom),
          bottlesProvider(null).overrideWith((_) async => [
                _bouteille('b1', name: 'Rayas', producer: 'Château Rayas', country: 'France', region: 'Vallée du Rhône', appellation: 'Châteauneuf-du-Pape', quantity: 2),
              ]),
          mesDegustationsProvider.overrideWith((_) async => [
                _degustation('t1', name: 'Rayas', producer: 'Château Rayas', country: 'France', region: 'Vallée du Rhône', appellation: 'Châteauneuf-du-Pape', rating: 9.5),
              ]),
        ],
        child: const MaterialApp(home: AtlasScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mon Atlas'), findsOneWidget);
    expect(find.text('Auto ✦'), findsOneWidget);
    expect(find.text('Continent'), findsOneWidget);
    expect(find.text('Pays'), findsOneWidget);
    expect(find.text('Région'), findsOneWidget);
    expect(find.text('AOP'), findsOneWidget);
    expect(find.text('Domaine'), findsOneWidget);
    expect(find.text('Les deux (1)'), findsOneWidget);

    // Verrouiller sur AOP puis basculer l'ambiance
    await tester.tap(find.text('AOP'));
    await tester.pumpAndSettle();
    expect(find.text('Les deux (1)'), findsOneWidget);
  });

  test('aucun appel GoogleFonts dans lib/ ne demande une graisse non embarquée (PlayfairDisplay-Bold…)', () {
    // Seuls PlayfairDisplay-Regular.ttf et Inter-Regular.ttf sont embarqués avec allowRuntimeFetching=false.
    final interdit = RegExp(r'GoogleFonts\.(playfairDisplay|inter)\s*\([^)]*(fontWeight|fontStyle)\s*:');
    final coupables = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final contenu = entity.readAsStringSync();
      if (interdit.hasMatch(contenu)) coupables.add(entity.path);
    }
    expect(coupables, isEmpty, reason: 'Utiliser GoogleFonts.playfairDisplay().copyWith(fontWeight: ...) pour éviter le crash hors ligne');
  });

  testWidgets('AtlasPreviewCard se rend sans exception quand allowRuntimeFetching est false', (tester) async {
    final prev = GoogleFonts.config.allowRuntimeFetching;
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = prev);

    final geom = (await tester.runAsync(AtlasGeometries.charger))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          atlasGeometriesProvider.overrideWith((_) async => geom),
          bottlesProvider(null).overrideWith((_) async => const []),
          mesDegustationsProvider.overrideWith((_) async => const []),
        ],
        child: const MaterialApp(home: Scaffold(body: AtlasPreviewCard())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mon Atlas à gratter'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
