import 'dart:io';
import 'dart:typed_data';

import 'package:chatmelier/features/journal/domain/degustations_a_noter.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/domain/boite_noire_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/enrichisseur_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_accords_plats.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/tuileur_photo_rayon.dart';
import 'package:chatmelier/features/rayon_scan/presentation/carte_bouteille_isolee.dart';
import 'package:chatmelier/features/rayon_scan/presentation/loupe_ar_rayon_overlay.dart';
import 'package:chatmelier/features/rayon_scan/presentation/meuble_virtuel_rayon_sheet.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

BouteilleEnRayon _vin(
  String id,
  String nom, {
  String producer = 'Domaine Test',
  String type = 'red',
  double? score = 88,
  double? prix = 14.50,
  double xmin = 0.25,
  double ymin = 0.25,
  double xmax = 0.36,
  double ymax = 0.55,
}) =>
    BouteilleEnRayon(
      vin: MenuWine(
        id: id,
        name: nom,
        producer: producer,
        vintage: 2022,
        wineType: type,
        appellation: type == 'white' ? 'Apremont' : 'Fitou',
        bottlePrice: prix,
        devise: 'EUR',
        userMatchScore: score,
        metrics: type == 'white'
            ? const MenuWineRadarMetrics(tannins: 0, acidity: 8.5, body: 5.0, fruit: 6.5, oak: 1.5, minerality: 8.5)
            : const MenuWineRadarMetrics(tannins: 7.5, acidity: 5.5, body: 8.0, fruit: 7.0, oak: 5.0, minerality: 4.5),
      ),
      boite: BoiteBouteille(ymin: ymin, xmin: xmin, ymax: ymax, xmax: xmax),
    );

void main() {
  group('V5 AR — Géométrie Android 90°, BoxFit.cover, dédup et streaming SSE', () {
    test('echantillonnerGrille applique exactement la rotation capteur 90° Android', () {
      // Image capteur paysage 16×12 : colonne sx=0 blanche (255), le reste noir (0).
      // Après rotation 90° horaire en portrait (120×160), le bord gauche du capteur (sx=0)
      // devient le bord HAUT du portrait (gy=0) !
      const w = 16;
      const h = 12;
      final yPlan = Uint8List(w * h);
      for (var sy = 0; sy < h; sy++) {
        yPlan[sy * w + 0] = 255;
      }

      final g90 = TrackerArRayon.echantillonnerGrille(
        yPlan,
        largeur: w,
        hauteur: h,
        bytesPerRow: w,
        rotationDegres: 90,
      );
      expect(g90[0], 255, reason: 'gy=0 doit lire sx=0 après rotation 90° horaire');
      expect(g90[TrackerArRayon.grilleW - 1], 255);
      expect(g90[(TrackerArRayon.grilleH - 1) * TrackerArRayon.grilleW], 0);
    });

    test('ProjectionPreviewAr.pourBoxFitCover corrige le rognage horizontal Android 20:9 vs 4:3', () {
      // Écran 400×880 (~20:9), preview portrait 4:3 (ratioImage = 0.75)
      // Hauteur rendue = 880, largeur rendue = 880 * 0.75 = 660, décalage X = (400 - 660) / 2 = -130
      final proj = ProjectionPreviewAr.pourBoxFitCover(
        largeurEcran: 400,
        hauteurEcran: 880,
        ratioImage: 0.75,
      );
      expect(proj.largeurRendue, closeTo(660, 0.1));
      expect(proj.hauteurRendue, closeTo(880, 0.1));
      expect(proj.offsetX, closeTo(-130, 0.1));
      expect(proj.offsetY, 0.0);
      // Le centre (0.5, 0.5) reste bien au centre exact de l'écran (200, 440)
      final centre = proj.point(const Offset(0.5, 0.5));
      expect(centre.dx, closeTo(200, 0.1));
      expect(centre.dy, closeTo(440, 0.1));
      // Un point à x=0.05 (rogné hors écran sur Android 20:9) est bien détecté hors champ !
      expect(proj.pointVisible(const Offset(0.05, 0.5), 400, 880), isFalse);
    });

    test('déduplique les variantes de nom sur la même scène et intègre les vins SSE + masques', () {
      final tracker = TrackerArRayon();
      final cid1 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(
        cid1,
        _vin('v1', 'Château Musset Chevalier', producer: 'Château Musset Chevalier', xmin: 0.18, ymin: 0.35, xmax: 0.32, ymax: 0.70),
      );
      tracker.finaliserCaptureFlux(
        cid1,
        masques: const [BoiteBouteille(ymin: 0.35, xmin: 0.70, ymax: 0.68, xmax: 0.80)],
      );
      expect(tracker.ancres.length, 1);
      expect(tracker.masques.length, 1);

      // Deuxième capture légèrement dérivée du même vin -> doit fusionner, pas empiler de doublons !
      final cid2 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(
        cid2,
        _vin('v2', 'Musset Chevalier Grand Cru', producer: 'Château Musset', xmin: 0.28, ymin: 0.38, xmax: 0.42, ymax: 0.72),
      );
      // Le masque à x=0.75 est maintenant lu -> le masque doit disparaître !
      tracker.integrerVinEnFlux(
        cid2,
        _vin('v3', 'Château Mazeau', producer: 'Mazeau', xmin: 0.68, ymin: 0.35, xmax: 0.82, ymax: 0.68),
      );
      tracker.finaliserCaptureFlux(cid2);

      expect(tracker.ancres.length, 2);
      expect(tracker.masques, isEmpty);
    });

    test('serrerBoiteUneBouteille resserre une méga-boîte multi-bouteilles autour de son centre', () {
      const large = BoiteBouteille(ymin: 0.25, xmin: 0.20, ymax: 0.55, xmax: 0.62); // w=0.42 > 0.18
      final serree = TuileurPhotoRayon.serrerBoiteUneBouteille(large);
      expect(serree.largeur, lessThanOrEqualTo(0.181));
      expect(serree.centre.dx, closeTo(large.centre.dx, 0.01));
    });
  });

  group('V5 Accords exhaustifs — 3 000+ plats dont Fondue savoyarde', () {
    test('charge le dictionnaire complet (3 000+ plats), trouve Fondue et score mieux le blanc vif', () {
      final raw = File('assets/data/accords_plats.json').readAsStringSync();
      MoteurAccordsPlats.chargerDepuisJson(raw);

      expect(MoteurAccordsPlats.nombreDePlats, greaterThan(2500));
      final suggs = MoteurAccordsPlats.rechercherSuggestions('fondue', isFr: true);
      expect(suggs.any((s) => s.toLowerCase().contains('fondue savoyarde')), isTrue);

      final profil = MoteurAccordsPlats.resoudreLocalement('fondue');
      expect(profil, isNotNull);

      final blancSavoie = _vin('w1', 'Apremont', type: 'white');
      final rougeTannique = _vin('r1', 'Fitou', type: 'red');
      final rayon = RayonScanne(
        id: 'r_test',
        scanneLe: DateTime(2026, 12, 26),
        photos: const [],
        bouteilles: [blancSavoie, rougeTannique],
      );
      final enrichi = EnrichisseurRayon.enrichir(rayon, plat: 'fondue', isFr: true);
      final scoreBlanc = enrichi.bouteilles.firstWhere((b) => b.vin.id == 'w1').scoreAccordPlat!;
      final scoreRouge = enrichi.bouteilles.firstWhere((b) => b.vin.id == 'r1').scoreAccordPlat!;
      expect(scoreBlanc, greaterThan(85));
      expect(scoreBlanc, greaterThan(scoreRouge + 15));
    });
  });

  group('V5 Anti-masquage (Fitou en bas), pastille cliquable, Meuble Virtuel & À noter', () {
    test('CarteBouteilleIsolee bascule automatiquement EN HAUT pour une bouteille en bas du rayon', () {
      final fitouBas = CarteBouteilleIsolee(
        bouteille: _vin('fitou', 'Fitou Réserve', ymin: 0.65, ymax: 0.90),
        ancreNormY: 0.76,
        onOuvrirFiche: () {},
        onFermer: () {},
      );
      final chablisHaut = CarteBouteilleIsolee(
        bouteille: _vin('chablis', 'Chablis', type: 'white', ymin: 0.12, ymax: 0.35),
        ancreNormY: 0.22,
        onOuvrirFiche: () {},
        onFermer: () {},
      );
      expect(fitouBas.afficherEnHaut, isTrue);
      expect(chablisHaut.afficherEnHaut, isFalse);
    });

    testWidgets('LoupeArRayonOverlay : clic direct sur la pastille ronde + bouton REC admin', (tester) async {
      final ancre = AncreBouteilleAr(
        bouteille: _vin('fitou', 'Fitou Réserve', xmin: 0.35, ymin: 0.65, xmax: 0.48, ymax: 0.88),
        ymin: 0.65,
        xmin: 0.35,
        ymax: 0.88,
        xmax: 0.48,
        zoneId: 1,
      );
      AncreBouteilleAr? cliquee;
      var recTape = false;

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          backgroundColor: Colors.black,
          body: LoupeArRayonOverlay(
            etat: EtatSuiviAr(
              suiviValide: true,
              inliers: 9,
              zoneCouranteCouverte: true,
              estStable: false,
              progressionStabilite: 0,
              nettete: 25,
              ancres: [ancre],
            ),
            ancresFiltrees: [ancre],
            nbMasques: 2,
            analyseEnCours: false,
            plafondAtteint: false,
            reseauLent: false,
            zonesAnalysees: 1,
            filtre: FiltreLoupeAr.tout,
            selection: null,
            afficherBoutonRec: true,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (a) => cliquee = a,
            onOuvrirFiche: (_) {},
            onFermerSelection: () {},
            onBasculerPhoto: () {},
            onBasculerRec: () => recTape = true,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Clic DIRECT sur la pastille ronde de la bouteille (sans toucher l'étiquette !)
      await tester.tap(find.byKey(const Key('ar_pastille_fitou')));
      expect(cliquee?.bouteille.vin.id, 'fitou');

      // Bouton admin REC Boîte noire AR présent et cliquable
      await tester.tap(find.byKey(const Key('ar_rec_boite_noire')));
      expect(recTape, isTrue);
    });

    testWidgets('MeubleVirtuelRayonSheet affiche la couverture honnête X/Y et les emplacements masqués', (tester) async {
      final ancre = AncreBouteilleAr(
        bouteille: _vin('g1', 'Gigondas', xmin: 0.2, ymin: 0.2, xmax: 0.32, ymax: 0.5),
        ymin: 0.2,
        xmin: 0.2,
        ymax: 0.5,
        xmax: 0.32,
        zoneId: 1,
      );
      const masque = AncreMasqueeAr(ymin: 0.2, xmin: 0.55, ymax: 0.5, xmax: 0.65, zoneId: 1);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MeubleVirtuelRayonSheet(
            ancres: [ancre],
            masques: const [masque],
            onOuvrirFiche: (_) {},
            onCompleterManquantes: () {},
            onChoisirPlat: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('1 / 2'), findsOneWidget);
      expect(find.byKey(const Key('meuble_completer_manquantes')), findsOneWidget);
    });

    test('degustationsANoter exclut les dégustations ignorées manuellement', () {
      final now = DateTime(2026, 12, 26, 15, 0);
      final e1 = TastingEntry(
        id: 't1',
        userId: 'u1',
        wineId: 'w1',
        wineName: 'Bandol',
        consumedAt: now.subtract(const Duration(days: 1)),
      );
      final e2 = TastingEntry(
        id: 't2',
        userId: 'u1',
        wineId: 'w2',
        wineName: 'Chablis',
        consumedAt: now.subtract(const Duration(days: 2)),
      );
      final sansFiltre = degustationsANoter([e1, e2], moi: 'u1', maintenant: now);
      expect(sansFiltre.length, 2);

      final apresSuppression = degustationsANoter([e1, e2], moi: 'u1', maintenant: now, ignorees: {'t1'});
      expect(apresSuppression.map((e) => e.id).toList(), ['t2']);
    });

    test('BoiteNoireAr enregistre la télémétrie et les snapshots sans exception', () {
      final rec = BoiteNoireAr();
      rec.demarrer(screenW: 412, screenH: 915, previewW: 1280, previewH: 720, sensorOrientation: 90, ratioPreview: 0.5625);
      expect(rec.estActive, isTrue);
      rec.noterOptique(dx: 0.01, dy: -0.005, inliers: 8, nettete: 22, stable: true, couverte: false, nbAncres: 2);
      rec.ajouterImage(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]));
      expect(rec.nbImages, 1);
      rec.annuler();
      expect(rec.estActive, isFalse);
    });
  });
}
