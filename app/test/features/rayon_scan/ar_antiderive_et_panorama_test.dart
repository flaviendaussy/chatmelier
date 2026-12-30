import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:chatmelier/features/menu_scan/data/cellar_context_provider.dart';
import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/boite_noire_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_augmente_screen.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

BouteilleEnRayon _vin({
  required String id,
  required String nom,
  String producteur = '',
  String type = 'red',
  int photoIndex = 0,
  double ymin = 0.25,
  double xmin = 0.20,
  double ymax = 0.65,
  double xmax = 0.40,
}) =>
    BouteilleEnRayon(
      vin: MenuWine(
        id: id,
        name: nom,
        producer: producteur,
        wineType: type,
        bottlePrice: 15.0,
        devise: 'EUR',
      ),
      photoIndex: photoIndex,
      boite: BoiteBouteille(ymin: ymin, xmin: xmin, ymax: ymax, xmax: xmax),
    );

Uint8List _grilleTexturee({int seed = 1}) {
  final g = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH);
  for (var y = 0; y < TrackerArRayon.grilleH; y++) {
    for (var x = 0; x < TrackerArRayon.grilleW; x++) {
      // Motif riche non périodique selon `seed`
      g[y * TrackerArRayon.grilleW + x] = ((x * (17 + seed * 3) + y * (31 + seed * 5) + (x * y) ~/ (5 + seed)) % 256);
    }
  }
  return g;
}

Uint8List _jpegSynthetique(int w, int h) {
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      im.setPixelRgb(x, y, (x * 4) % 255, (y * 5) % 255, 90);
    }
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 75));
}

void main() {
  group('TrackerArRayon — anti-dérive (27/12)', () {
    test('les boîtes ne peuvent ni exploser ni disparaître sous échelles radiales répétées', () {
      const a = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: '1', name: 'Test', producer: 'Domaine', wineType: 'red'),
          photoIndex: 0,
        ),
        ymin: 0.25,
        xmin: 0.30,
        ymax: 0.65,
        xmax: 0.45,
        zoneId: 1,
      );
      var agrandie = a;
      var retrecie = a;
      for (var i = 0; i < 40; i++) {
        agrandie = agrandie.translater(0, 0, echelle: 1.08);
        retrecie = retrecie.translater(0, 0, echelle: 0.92);
      }
      expect(agrandie.largeur, lessThanOrEqualTo(0.4201));
      expect(agrandie.hauteur, lessThanOrEqualTo(0.7801));
      expect(retrecie.largeur, greaterThanOrEqualTo(0.0299));
      expect(retrecie.hauteur, greaterThanOrEqualTo(0.0599));
    });

    test('déduplication floue : Menuda et Menude fusionnent en une seule ancre', () {
      final tracker = TrackerArRayon();
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        _vin(id: '1', nom: 'Menuda', xmin: 0.10, xmax: 0.28),
      ]);
      final c2 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c2, [
        _vin(id: '2', nom: 'Menude', xmin: 0.45, xmax: 0.63),
      ]);
      expect(tracker.ancres.length, 1);
    });

    test('un nouveau scan balaie les anciennes ancres obsolètes recouvertes ou hors bande', () {
      final tracker = TrackerArRayon();
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        _vin(id: 'old_overlap', nom: 'Ancien Vin', xmin: 0.25, xmax: 0.42, ymin: 0.30, ymax: 0.65),
        _vin(id: 'old_far', nom: 'Autre Etagere', xmin: 0.25, xmax: 0.42, ymin: -0.50, ymax: -0.20),
      ]);
      expect(tracker.ancres.length, 2);
      final c2 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c2, [
        _vin(id: 'fresh', nom: 'Nouveau Vin', xmin: 0.20, xmax: 0.45, ymin: 0.28, ymax: 0.66),
      ]);
      expect(tracker.ancres.map((a) => a.bouteille.vin.id).toList(), ['fresh']);
    });

    test('évince une ancre obsolète après 6 échecs consécutifs de template sur une scène nette différente', () {
      final tracker = TrackerArRayon();
      final g1 = _grilleTexturee(seed: 1);
      final g2 = _grilleTexturee(seed: 19);
      final t0 = DateTime(2026, 12, 27, 23, 40, 0);
      tracker.traiterTrameOptique(g1, t0);
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        _vin(id: 'stale', nom: 'Bandol', xmin: 0.30, xmax: 0.48, ymin: 0.25, ymax: 0.65),
      ]);
      expect(tracker.ancres.length, 1);
      expect(tracker.ancres.first.templateLabel, isNotNull);

      // Passe la scène à g2 et alimente des trames stables jusqu'à éviction.
      for (var i = 1; i <= 16; i++) {
        tracker.traiterTrameOptique(g2, t0.add(Duration(milliseconds: i * 120)));
      }
      expect(tracker.ancres, isEmpty);
    });

    test('une lecture IA fraîche sans prix remplace une ancienne ancre obsolète d’un autre vin', () {
      final tracker = TrackerArRayon();
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        _vin(id: 'old', nom: "Perles d'Or", xmin: 0.45, xmax: 0.60, ymin: 0.30, ymax: 0.65),
      ]);
      final c2 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c2, [
        const BouteilleEnRayon(
          vin: MenuWine(id: 'fresh', name: 'Coteaux Bourguignons', producer: '', wineType: 'red'),
          photoIndex: 0,
          boite: BoiteBouteille(ymin: 0.32, xmin: 0.46, ymax: 0.64, xmax: 0.59),
        ),
      ]);
      expect(tracker.ancres.length, 1);
      expect(tracker.ancres.first.bouteille.vin.name, 'Coteaux Bourguignons');
    });

    test('deux bouteilles serrées de la même capture (Soft Dry et Menude) sont toutes deux conservées', () {
      final tracker = TrackerArRayon();
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        _vin(id: 'sd', nom: 'Soft Dry', xmin: 0.369, xmax: 0.442, ymin: 0.304, ymax: 0.527),
        _vin(id: 'me', nom: 'Menude', xmin: 0.399, xmax: 0.521, ymin: 0.279, ymax: 0.556),
      ]);
      expect(tracker.ancres.map((a) => a.bouteille.vin.name).toList(), ['Soft Dry', 'Menude']);
    });

    test('« Bandol » n’absorbe pas « Château la Rouvière Bandol » voisin', () {
      final tracker = TrackerArRayon();
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        _vin(id: 'rouviere', nom: 'Château la Rouvière Bandol', xmin: 0.311, xmax: 0.497, ymin: 0.281, ymax: 0.663),
        _vin(id: 'bandol', nom: 'Bandol', xmin: 0.510, xmax: 0.683, ymin: 0.278, ymax: 0.660),
      ]);
      expect(tracker.ancres.map((a) => a.bouteille.vin.name).toList(), [
        'Château la Rouvière Bandol',
        'Bandol',
      ]);
    });

    test('translation latérale pure : correction optique intégrale (alpha = 1.0) sans retard', () {
      final tracker = TrackerArRayon();
      final g1 = _grilleTexturee(seed: 3);
      // Crée g2 décalée de -6 px horizontalement par rapport à g1 (la caméra a glissé à droite).
      const shiftX = -6;
      final g2 = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH);
      for (var y = 0; y < TrackerArRayon.grilleH; y++) {
        for (var x = 0; x < TrackerArRayon.grilleW; x++) {
          final sx = (x - shiftX).clamp(0, TrackerArRayon.grilleW - 1);
          g2[y * TrackerArRayon.grilleW + x] = g1[y * TrackerArRayon.grilleW + sx];
        }
      }
      final t0 = DateTime(2026, 12, 29, 13, 0, 0);
      tracker.traiterTrameOptique(g1, t0);
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        _vin(id: 'lat', nom: 'Bandol', xmin: 0.40, xmax: 0.58, ymin: 0.25, ymax: 0.65),
      ]);
      final xAvant = tracker.ancres.first.centre.dx;
      tracker.traiterTrameOptique(g2, t0.add(const Duration(milliseconds: 67)));
      final xApres = tracker.ancres.first.centre.dx;
      expect(xApres - xAvant, closeTo(shiftX / TrackerArRayon.grilleW, 0.015));
    });

    test('snap template immédiat sur la grille capturée au départ d’une requête IA en vol', () {
      final tracker = TrackerArRayon();
      final g1 = _grilleTexturee(seed: 7);
      // Glisse g2 de +8 px horizontalement et -4 px verticalement pendant la latence IA.
      const shiftX = 8;
      const shiftY = -4;
      final g2 = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH);
      for (var y = 0; y < TrackerArRayon.grilleH; y++) {
        final sy = (y - shiftY).clamp(0, TrackerArRayon.grilleH - 1);
        for (var x = 0; x < TrackerArRayon.grilleW; x++) {
          final sx = (x - shiftX).clamp(0, TrackerArRayon.grilleW - 1);
          g2[y * TrackerArRayon.grilleW + x] = g1[sy * TrackerArRayon.grilleW + sx];
        }
      }
      final t0 = DateTime(2026, 12, 29, 13, 1, 0);
      tracker.traiterTrameOptique(g1, t0);
      final c1 = tracker.demarrerCaptureZone();
      // La trame courante avance à g2 (le template de g1 reste mémorisé dans _grillesCapture[c1]).
      tracker.traiterTrameOptique(g2, t0.add(const Duration(milliseconds: 100)));
      // La réponse IA renvoie la boîte dans le repère de g1.
      tracker.integrerResultatCapture(c1, [
        _vin(id: 'snap1', nom: 'Pur Ju', xmin: 0.35, xmax: 0.53, ymin: 0.25, ymax: 0.65),
      ]);
      expect(tracker.ancres.length, 1);
      final a = tracker.ancres.first;
      expect(a.templateLabel, isNotNull);
      // La position finale doit suivre le glissement réel de g1 vers g2.
      expect(a.centre.dx, closeTo(0.44 + shiftX / TrackerArRayon.grilleW, 0.02));
      expect(a.centre.dy, closeTo(0.25 + 0.40 * 0.45 + shiftY / TrackerArRayon.grilleH, 0.025));
    });

    test('dédup inter-scans tolère un millésime OCR différent proche sans fusionner deux voisins de même scan', () {
      final tracker = TrackerArRayon();
      BouteilleEnRayon vinMill({
        required String id,
        required String nom,
        required int millesime,
        required double xmin,
        required double xmax,
        String producteur = 'Domaine Thevenot Le Brun',
      }) =>
          BouteilleEnRayon(
            vin: MenuWine(
              id: id,
              name: nom,
              producer: producteur,
              vintage: millesime,
              wineType: 'white',
              bottlePrice: 16.0,
              devise: 'GBP',
            ),
            photoIndex: 0,
            boite: BoiteBouteille(ymin: 0.26, xmin: xmin, ymax: 0.64, xmax: xmax),
          );

      // Deux bouteilles distinctes dans la MÊME capture avec millésime différent restent séparées.
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        vinMill(id: 'a1', nom: "Perles d'Or", millesime: 2020, xmin: 0.20, xmax: 0.36),
        vinMill(id: 'a2', nom: "Perles d'Or", millesime: 2022, xmin: 0.42, xmax: 0.58),
      ]);
      expect(tracker.ancres.length, 2);

      // Nouveau scan proche avec millésime OCR erroné (2020 ↔ 2022) : fusionne sur l'ancre proche.
      final tracker2 = TrackerArRayon();
      final s1 = tracker2.demarrerCaptureZone();
      tracker2.integrerResultatCapture(s1, [
        vinMill(id: 'p1', nom: "Perles d'Or", millesime: 2020, xmin: 0.45, xmax: 0.61),
      ]);
      final s2 = tracker2.demarrerCaptureZone();
      tracker2.integrerResultatCapture(s2, [
        vinMill(id: 'p2', nom: "Perles d'Or", millesime: 2022, xmin: 0.52, xmax: 0.68),
      ]);
      expect(tracker2.ancres.length, 1);
      expect(tracker2.ancres.first.bouteille.vin.vintage, 2022);
    });
  });

  group('RayonAugmenteScreen — panorama assemblé (Balayage)', () {
    testWidgets('affiche les photos côte à côte dans un panorama scrollable avec pastilles actives', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final j1 = _jpegSynthetique(240, 320);
      final j2 = _jpegSynthetique(240, 320);
      const p1 = 'mem://pano_test_1';
      const p2 = 'mem://pano_test_2';
      RayonScanService.enregistrerApercuMemoire(p1, j1);
      RayonScanService.enregistrerApercuMemoire(p2, j2);
      final rayon = RayonScanne(
        id: 'pano_test',
        scanneLe: DateTime(2026, 12, 27),
        photos: const [
          PhotoDuRayon(index: 0, cheminLocal: p1, largeur: 240, hauteur: 320),
          PhotoDuRayon(index: 1, cheminLocal: p2, largeur: 240, hauteur: 320),
        ],
        bouteilles: [
          _vin(id: 'v1', nom: 'Bandol Gauche', photoIndex: 0, xmin: 0.2, xmax: 0.5),
          _vin(id: 'v2', nom: 'Chablis Droite', photoIndex: 1, xmin: 0.3, xmax: 0.6, type: 'white'),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tasteProfilesListProvider.overrideWith((_) async => const <TasteProfile>[]),
            palaisDesAmisProvider.overrideWith((_) async => const <TasteProfile>[]),
            cellarContextProvider.overrideWith((_) async => const ContexteDeCave()),
            enviesProvider.overrideWith((_) async => const <EnvieVin>[]),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: kAppLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: RayonAugmenteScreen(rayon: rayon),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rayon_panorama_assemble')), findsOneWidget);
      expect(find.byKey(const Key('rayon_panorama_section_1')), findsOneWidget);
      expect(find.byKey(const Key('rayon_panorama_section_2')), findsOneWidget);
      expect(find.byKey(const Key('rayon_pastille_v1')), findsOneWidget);
      expect(find.byKey(const Key('rayon_pastille_v2')), findsOneWidget);
    });
  });

  group('FriendsRepository — cache-first instantané', () {
    test('getCachedFriends retourne les amis enregistrés sans appel réseau', () async {
      final f = Friend(
        id: 'f1',
        friendUserId: 'u1',
        displayName: 'Caro',
        username: 'caro',
        tasteProfile: const TasteProfile(id: 'u1', name: 'Caro'),
        status: 'accepted',
        createdAt: DateTime(2026, 12, 1),
      );
      SharedPreferences.setMockInitialValues({
        'chatmelier_friends_cache_v2': jsonEncode([f.toJson()]),
      });
      final client = SupabaseClient('https://example.supabase.co', 'anon-test-key');
      final repo = FriendsRepository(client);
      final cached = await repo.getCachedFriends();
      expect(cached.length, 1);
      expect(cached.first.displayName, 'Caro');
    });
  });

  group('BoiteNoireAr V2 — capture bit-exacte pour rejeu', () {
    test('roundtrip zip V2 conserve gyro.bin, grids.bin octet pour octet et événements riches', () {
      final bn = BoiteNoireAr();
      final ancreInit = AncreBouteilleAr(
        bouteille: _vin(id: 'init1', nom: 'Pur Ju', producteur: 'Domaine Test', type: 'red'),
        ymin: 0.25,
        xmin: 0.15,
        ymax: 0.65,
        xmax: 0.35,
        zoneId: 1,
      );
      bn.demarrer(
        screenW: 450,
        screenH: 1000,
        previewW: 1920,
        previewH: 1080,
        sensorOrientation: 90,
        ratioPreview: 0.5625,
        ancresInitiales: [ancreInit],
        zoomInitial: 1.0,
        fovHInitial: 0.82,
        fovVInitial: 1.08,
      );

      bn.noterGyroscope(omegaX: 0.125, omegaY: -0.25, omegaZ: 0.5, tMs: 10);
      bn.noterGyroscope(omegaX: 0.0, omegaY: 0.75, omegaZ: -0.125, tMs: 30);

      final g1 = _grilleTexturee(seed: 2);
      final g2 = _grilleTexturee(seed: 5);
      bn.noterGrilleOptique(g1, tMs: 15);
      bn.noterGrilleOptique(g2, tMs: 80);

      bn.noterZoom(ratio: 1.5, zoomCourant: 1.5, tMs: 100);
      bn.noterVinFlux(
        captureId: 7,
        bouteille: _vin(id: 'vf1', nom: 'Bandol', producteur: 'Tempier', type: 'red'),
        dureeMs: 1420,
        tMs: 150,
      );
      bn.noterScanIa(
        captureId: 7,
        phase: 'fin',
        dureeMs: 1600,
        nbVins: 1,
        masques: const [BoiteBouteille(ymin: 0.3, xmin: 0.6, ymax: 0.7, xmax: 0.8)],
      );
      bn.noterReset(raison: 'manuel', tMs: 200);

      expect(bn.nbSamplesGyro, 2);
      expect(bn.nbGrillesOptiques, 2);

      final zipBytes = bn.encoderArchiveBytes();
      final archive = ZipDecoder().decodeBytes(zipBytes);
      final parNom = {for (final f in archive.files) f.name: f};

      expect(parNom.containsKey('telemetry.json'), isTrue);
      expect(parNom.containsKey('gyro.bin'), isTrue);
      expect(parNom.containsKey('grids.bin'), isTrue);

      final telemetry = jsonDecode(utf8.decode(parNom['telemetry.json']!.content as List<int>)) as Map<String, dynamic>;
      expect(telemetry['format'], BoiteNoireAr.formatVersion);
      expect(telemetry['nb_grilles'], 2);
      expect(telemetry['nb_samples_gyro'], 2);
      expect((telemetry['grids_meta'] as Map)['t_ms'], [15, 80]);
      final meta = telemetry['meta'] as Map<String, dynamic>;
      expect(meta['zoom_initial'], 1.0);
      expect(meta['fov_h_initial'], 0.82);
      expect((meta['ancres_initiales'] as List).length, 1);

      final evTypes = [for (final e in (telemetry['evenements'] as List)) (e as Map)['type']];
      expect(evTypes, containsAll(['zoom', 'vin_flux', 'scan_ia', 'reset']));

      final scanFin = (telemetry['evenements'] as List)
          .cast<Map>()
          .firstWhere((e) => e['type'] == 'scan_ia' && e['phase'] == 'fin');
      expect((scanFin['masques'] as List).length, 1);

      final gyro = Uint8List.fromList(parNom['gyro.bin']!.content as List<int>);
      expect(gyro.length, 32);
      final bd = ByteData.sublistView(gyro);
      expect(bd.getInt32(0, Endian.little), 10);
      expect(bd.getFloat32(4, Endian.little), closeTo(0.125, 1e-6));
      expect(bd.getFloat32(8, Endian.little), closeTo(-0.25, 1e-6));
      expect(bd.getInt32(16, Endian.little), 30);
      expect(bd.getFloat32(20, Endian.little), closeTo(0.0, 1e-6));
      expect(bd.getFloat32(24, Endian.little), closeTo(0.75, 1e-6));

      final grids = Uint8List.fromList(parNom['grids.bin']!.content as List<int>);
      const tailleGrille = TrackerArRayon.grilleW * TrackerArRayon.grilleH;
      expect(grids.length, tailleGrille * 2);
      expect(Uint8List.sublistView(grids, 0, tailleGrille), orderedEquals(g1));
      expect(Uint8List.sublistView(grids, tailleGrille, tailleGrille * 2), orderedEquals(g2));

      bn.annuler();
      expect(bn.estActive, isFalse);
      expect(bn.nbSamplesGyro, 0);
      expect(bn.nbGrillesOptiques, 0);
    });
  });
}
