import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/cache_collectif_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/boite_noire_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/detecteur_balayage_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/detecteur_contours_bouteilles.dart';
import 'package:chatmelier/features/rayon_scan/domain/empreinte_etiquette.dart';
import 'package:chatmelier/features/rayon_scan/domain/encodeur_trame_camera.dart';
import 'package:chatmelier/features/rayon_scan/domain/enrichisseur_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/tuileur_photo_rayon.dart';
import 'package:chatmelier/features/rayon_scan/presentation/loupe_ar_rayon_overlay.dart';
import 'package:chatmelier/features/rayon_scan/presentation/meuble_virtuel_rayon_sheet.dart';
import 'package:chatmelier/features/rayon_scan/presentation/placement_bulles_rayon.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';

/// Fabrique une grille 120×160 réaliste de 5 bouteilles sombres à étiquettes claires texturées
/// décalées de `(shiftX, shiftY)` pixels.
Uint8List _grilleRayonRealiste({int shiftX = 0, int shiftY = 0}) {
  const w = TrackerArRayon.grilleW;
  const h = TrackerArRayon.grilleH;
  final out = Uint8List(w * h);
  // Fond étagère sombre/gris doux
  for (var i = 0; i < out.length; i++) {
    out[i] = 48;
  }
  // 5 bouteilles côte à côte (largeur 15 px, espacées de 18 px)
  const centresX = [20, 38, 56, 74, 92];
  for (var bIdx = 0; bIdx < centresX.length; bIdx++) {
    final cx = centresX[bIdx] + shiftX;
    final topNeck = 56 + shiftY;
    final topLabel = 78 + shiftY;
    final botLabel = 114 + shiftY;
    final botBottle = 124 + shiftY;

    for (var y = math.max(0, topNeck); y < math.min(h, botBottle); y++) {
      final halfW = y < topLabel - 4 ? 3 : 7;
      for (var x = math.max(0, cx - halfW); x <= math.min(w - 1, cx + halfW); x++) {
        // Verre foncé (luminance ~22)
        out[y * w + x] = 22;
      }
    }
    // Étiquette claire avec motif graphique unique par bouteille (pour ZNCC discriminant)
    for (var y = math.max(0, topLabel); y < math.min(h, botLabel); y++) {
      for (var x = math.max(0, cx - 6); x <= math.min(w - 1, cx + 6); x++) {
        final lx = x - (cx - 6);
        final ly = y - topLabel;
        final motif = ((ly + bIdx * 3) % 5 == 0 || (lx + bIdx * 2) % 4 == 0) ? 135 : 215;
        final bande = (ly > 8 + bIdx * 4 && ly < 16 + bIdx * 4) ? -55 : 0;
        out[y * w + x] = (motif + bande).clamp(20, 245);
      }
    }
  }
  return out;
}

/// Fabrique une trame BGRA8888 couleur avec une étiquette colorée distinctive dans [boite].
TrameCameraBrute _trameCouleurEtiquette({
  required int w,
  required int h,
  required BoiteBouteille boite,
  required List<int> rgbFond,
  required List<int> rgbAccent,
}) {
  final buf = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    final ny = y / h;
    for (var x = 0; x < w; x++) {
      final nx = x / w;
      var r = 24, g = 28, b = 22;
      if (nx >= boite.xmin && nx <= boite.xmax && ny >= boite.ymin && ny <= boite.ymax) {
        final inLabel = ny >= boite.ymin + boite.hauteur * 0.34 && ny <= boite.ymax - boite.hauteur * 0.10;
        if (inLabel) {
          final relY = (ny - (boite.ymin + boite.hauteur * 0.34)) / (boite.hauteur * 0.56);
          final relX = (nx - boite.xmin) / boite.largeur;
          final estAccent = relY > 0.30 && relY < 0.62 && relX > 0.20 && relX < 0.80;
          r = estAccent ? rgbAccent[0] : rgbFond[0];
          g = estAccent ? rgbAccent[1] : rgbFond[1];
          b = estAccent ? rgbAccent[2] : rgbFond[2];
        }
      }
      final idx = (y * w + x) * 4;
      buf[idx] = b;
      buf[idx + 1] = g;
      buf[idx + 2] = r;
      buf[idx + 3] = 255;
    }
  }
  return TrameCameraBrute(
    largeur: w,
    hauteur: h,
    estBgra: true,
    rotationDegres: 0,
    plan0: buf,
    bytesPerRow0: w * 4,
  );
}

void main() {
  group('V6 DetecteurContoursBouteilles — détection physique 60 fps', () {
    test('détecte les bouteilles d\'un rayon réaliste et ignore un mur vide', () {
      final murVide = Uint8List.fromList(List.filled(TrackerArRayon.grilleW * TrackerArRayon.grilleH, 128));
      expect(DetecteurContoursBouteilles.detecter(murVide), isEmpty);

      final rayon = _grilleRayonRealiste();
      final contours = DetecteurContoursBouteilles.detecter(rayon);
      expect(contours.length, greaterThanOrEqualTo(3));
      for (final c in contours) {
        expect(c.largeur, inInclusiveRange(0.06, 0.25));
        expect(c.confiance, greaterThanOrEqualTo(0.45));
      }

      // 0 ancre -> toutes les bouteilles détectées sont comptées non ancrées
      expect(DetecteurContoursBouteilles.compterNonAncrees(contours, const []), greaterThanOrEqualTo(3));
    });
  });

  group('V6 TrackerArRayon — templates 15×19, re-localisation après regard détourné & cache local', () {
    test('extrait un template 15×19 et re-localise instantanément après coupure gyro + décalage', () {
      final tracker = TrackerArRayon();
      final g0 = _grilleRayonRealiste(shiftX: 0, shiftY: 0);
      var t = DateTime(2026, 12, 26, 22, 0, 0);

      tracker.traiterTrameOptique(g0, t);
      final cid = tracker.demarrerCaptureZone();
      // Ancre sur la bouteille #3 (cx=56 -> 0.467, y=[56..124] -> [0.35..0.775])
      tracker.integrerResultatCapture(cid, [
        const BouteilleEnRayon(
          vin: MenuWine(id: 'b3', name: 'Fixin Blanc', producer: 'Huguenot', wineType: 'white'),
          boite: BoiteBouteille(ymin: 0.35, xmin: 0.40, ymax: 0.78, xmax: 0.53),
        ),
      ]);
      expect(tracker.ancres.first.templateLabel, isNotNull);

      // Simule un regard détourné brusque (rotation > 2.6 rad/s -> coupure de suivi)
      t = t.add(const Duration(milliseconds: 80));
      tracker.integrerGyroscope(omegaX: 3.4, omegaY: 0.0, maintenant: t);
      t = t.add(const Duration(milliseconds: 80));
      tracker.integrerGyroscope(omegaX: 3.4, omegaY: 0.0, maintenant: t);

      // Retour sur le rayon décalé de +12 px en X et -6 px en Y (sans passer par des trames intermédiaires)
      final gDecalee = _grilleRayonRealiste(shiftX: 12, shiftY: -6);
      t = t.add(const Duration(milliseconds: 120));
      // 1re trame après retour (établit la nouvelle référence optique)
      tracker.traiterTrameOptique(gDecalee, t);
      // 2e trame nette stable -> déclenche `_relocaliserDepuisTemplates` !
      t = t.add(const Duration(milliseconds: 80));
      tracker.traiterTrameOptique(gDecalee, t);

      // La position cible attendue du centre étiquette est (56+12)/120 = 0.567 !
      final ancre = tracker.ancres.first;
      expect(ancre.centreEtiquette.dx, closeTo(68 / 120, 0.04));
      expect(ancre.centreEtiquette.dy, closeTo((95 - 6) / 160, 0.05));
    });

    test('integrerAncreCacheLocal ancre en < 1 ms puis laisse Gemini raffiner sans doublon', () {
      final tracker = TrackerArRayon();
      final g0 = _grilleRayonRealiste();
      tracker.traiterTrameOptique(g0, DateTime(2026, 12, 26, 22, 5, 0));

      final ajout = tracker.integrerAncreCacheLocal(
        const BouteilleEnRayon(
          vin: MenuWine(id: 'cache_1', name: 'QM Alvarinho', producer: 'Quintas de Melgaço', wineType: 'white'),
          boite: BoiteBouteille(ymin: 0.35, xmin: 0.25, ymax: 0.78, xmax: 0.38),
          cleVin: 'quintas de melgaco|qm alvarinho|2024|white',
        ),
      );
      expect(ajout, isTrue);
      expect(tracker.ancres.length, 1);
      expect(tracker.ancres.first.depuisCache, isTrue);
      expect(tracker.zonesAnalysees, 0); // 0 quota IA consommé !

      // Puis Gemini passe et lit le prix exact en magasin -> remplace proprement sans doublon
      final cid = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cid, [
        const BouteilleEnRayon(
          vin: MenuWine(
            id: 'ia_1',
            name: 'QM Alvarinho',
            producer: 'Quintas de Melgaço',
            wineType: 'white',
            bottlePrice: 12.90,
          ),
          boite: BoiteBouteille(ymin: 0.36, xmin: 0.26, ymax: 0.77, xmax: 0.37),
          cleVin: 'quintas de melgaco|qm alvarinho|2024|white',
        ),
      ]);
      expect(tracker.ancres.length, 1);
      expect(tracker.ancres.first.depuisCache, isFalse);
      expect(tracker.ancres.first.bouteille.vin.bottlePrice, 12.90);
    });
  });

  group('V6 EmpreinteEtiquette v2 & CacheCollectifRayon — Shazam cross-utilisateurs', () {
    test('extraireDepuisTrameCamera correspond à extraireDepuisImage et fusionnerMoyenneL2 reste unitaire', () {
      const box = BoiteBouteille(ymin: 0.20, xmin: 0.20, ymax: 0.85, xmax: 0.50);
      final trame = _trameCouleurEtiquette(
        w: 160,
        h: 220,
        boite: box,
        rgbFond: [52, 168, 162], // turquoise QM Alvarinho
        rgbAccent: [220, 145, 42], // monogramme or
      );
      final empTrame = EmpreinteEtiquette.extraireDepuisTrameCamera(trame, box);
      expect(empTrame, isNotNull);
      expect(empTrame!.length, EmpreinteEtiquette.dimension);

      // Compare avec l'extraction sur image encodée JPEG
      final jpg = EncodeurTrameCamera.encoderJpegSynchrone(trame)!;
      final decoded = img.decodeImage(jpg)!;
      final empImg = EmpreinteEtiquette.extraireDepuisImage(decoded, box);
      expect(empImg, isNotNull);
      expect(EmpreinteEtiquette.similariteCosinus(empTrame, empImg!), greaterThan(0.95));

      final fusion = EmpreinteEtiquette.fusionnerMoyenneL2(empTrame, empImg);
      final norm = math.sqrt(fusion.fold<double>(0, (s, x) => s + x * x));
      expect(norm, closeTo(1.0, 0.01));
    });

    test('reconnaît instantanément une bouteille déjà scannée par un autre utilisateur et rejette les ambiguës', () async {
      SharedPreferences.setMockInitialValues({});
      const box = BoiteBouteille(ymin: 0.20, xmin: 0.20, ymax: 0.85, xmax: 0.45);
      final trameTurquoise = _trameCouleurEtiquette(
        w: 160,
        h: 220,
        boite: box,
        rgbFond: [52, 168, 162],
        rgbAccent: [220, 145, 42],
      );
      final trameRouge = _trameCouleurEtiquette(
        w: 160,
        h: 220,
        boite: box,
        rgbFond: [175, 40, 60],
        rgbAccent: [240, 230, 210],
      );
      final empTurquoise = EmpreinteEtiquette.extraireDepuisTrameCamera(trameTurquoise, box)!;
      final empRouge = EmpreinteEtiquette.extraireDepuisTrameCamera(trameRouge, box)!;

      final cache = CacheCollectifRayon();
      cache.chargerEntreesEnMemoire([
        EntreeCacheVisuelRayon(
          cleVin: 'quintas de melgaco|qm alvarinho|2024|white',
          nom: 'QM Alvarinho',
          producteur: 'Quintas de Melgaço',
          millesime: 2024,
          typeVin: 'white',
          prixMedian: 11.90,
          devise: 'EUR',
          nbObservations: 5,
          empreinte: empTurquoise,
        ),
        EntreeCacheVisuelRayon(
          cleVin: 'domaine rouge|cuvee rubis|2022|red',
          nom: 'Cuvée Rubis',
          producteur: 'Domaine Rouge',
          millesime: 2022,
          typeVin: 'red',
          prixMedian: 16.50,
          devise: 'EUR',
          nbObservations: 3,
          empreinte: empRouge,
        ),
      ]);

      final contours = [
        const ContourBouteilleDetecte(
          xmin: 0.20,
          ymin: 0.20,
          xmax: 0.45,
          ymax: 0.85,
          labelYmin: 0.42,
          labelYmax: 0.78,
          confiance: 0.85,
        ),
      ];

      final reconnues = cache.reconnaitreDepuisTrame(trameTurquoise, contours, const []);
      expect(reconnues.length, 1);
      expect(reconnues.first.vin.name, 'QM Alvarinho');
      expect(reconnues.first.prixConstateMedian, 11.90);

      // Si deux entrées quasi identiques coexistent (marge < 0,04) -> la barrière anti-hallucination refuse !
      cache.chargerEntreesEnMemoire([
        EntreeCacheVisuelRayon(
          cleVin: 'clone|etiquette beige sosie|2023|white',
          nom: 'Sosie',
          typeVin: 'white',
          empreinte: empTurquoise,
        ),
      ]);
      expect(cache.reconnaitreDepuisTrame(trameTurquoise, contours, const []), isEmpty);
    });

    testWidgets('LoupeArRayonOverlay affiche le pré-verrouillage contour et l\'éclair cache collectif', (tester) async {
      const ancreCache = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(
            id: 'c_fast',
            name: 'QM Alvarinho',
            producer: 'Quintas de Melgaço',
            wineType: 'white',
            userMatchScore: 86,
          ),
          boite: BoiteBouteille(ymin: 0.35, xmin: 0.15, ymax: 0.78, xmax: 0.30),
        ),
        ymin: 0.35,
        xmin: 0.15,
        ymax: 0.78,
        xmax: 0.30,
        zoneId: 0,
        depuisCache: true,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: LoupeArRayonOverlay(
            etat: const EtatSuiviAr(
              suiviValide: true,
              inliers: 9,
              zoneCouranteCouverte: false,
              estStable: false,
              progressionStabilite: 0,
              nettete: 20,
              ancres: [ancreCache],
              contoursDetectes: [
                ContourBouteilleDetecte(
                  xmin: 0.55,
                  ymin: 0.35,
                  xmax: 0.70,
                  ymax: 0.78,
                  labelYmin: 0.50,
                  labelYmax: 0.72,
                  confiance: 0.80,
                ),
              ],
              nbBouteillesNonAncrees: 1,
            ),
            ancresFiltrees: const [ancreCache],
            analyseEnCours: false,
            plafondAtteint: false,
            reseauLent: false,
            zonesAnalysees: 0,
            filtre: FiltreLoupeAr.tout,
            selection: null,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (_) {},
            onOuvrirFiche: (_) {},
            onFermerSelection: () {},
            onBasculerPhoto: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ar_bulle_c_fast')), findsOneWidget);
      expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('V7 Zoom optique 3-DOF, recadrage intelligent 760 px & boussole hors-champ', () {
    test('appliquerChangementZoom redimensionne les ancres exactement autour de (0.5, 0.5)', () {
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cid, [
        const BouteilleEnRayon(
          vin: MenuWine(id: 'z1', name: 'Pauillac', producer: 'Château Test', wineType: 'red', userMatchScore: 93),
          boite: BoiteBouteille(ymin: 0.40, xmin: 0.60, ymax: 0.60, xmax: 0.70),
        ),
      ]);
      // Passage zoom 1.0x -> 1.5x : xmin 0.60 -> 0.5 + (0.60-0.5)*1.5 = 0.65, xmax 0.70 -> 0.80
      tracker.appliquerChangementZoom(1.5);
      expect(tracker.ancres.first.xmin, closeTo(0.65, 0.001));
      expect(tracker.ancres.first.xmax, closeTo(0.80, 0.001));
      // Retour 1.5x -> 1.0x (ratio 1/1.5)
      tracker.appliquerChangementZoom(1.0 / 1.5);
      expect(tracker.ancres.first.xmin, closeTo(0.60, 0.002));
      expect(tracker.ancres.first.xmax, closeTo(0.70, 0.002));

      // Compensation 3-DOF même pendant une capture IA en vol :
      final cid2 = tracker.demarrerCaptureZone();
      tracker.appliquerChangementZoom(1.5);
      tracker.integrerResultatCapture(cid2, [
        const BouteilleEnRayon(
          vin: MenuWine(id: 'z2', name: 'Margaux', producer: 'Château B', wineType: 'red', userMatchScore: 91),
          boite: BoiteBouteille(ymin: 0.40, xmin: 0.30, ymax: 0.60, xmax: 0.40),
        ),
      ]);
      final z2 = tracker.ancres.firstWhere((a) => a.bouteille.vin.id == 'z2');
      // 0.5 + (0.30 - 0.5) * 1.5 = 0.20 ; 0.5 + (0.40 - 0.5) * 1.5 = 0.35
      expect(z2.xmin, closeTo(0.20, 0.002));
      expect(z2.xmax, closeTo(0.35, 0.002));
    });

    test('meilleureAncreHorsChamp indique la direction gauche/droite vers une pépite sortie de l\'écran', () {
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cid, [
        const BouteilleEnRayon(
          vin: MenuWine(id: 'g1', name: 'Pépite Gauche', producer: 'Domaine Or', wineType: 'red', userMatchScore: 94),
          boite: BoiteBouteille(ymin: 0.35, xmin: 0.08, ymax: 0.75, xmax: 0.20),
        ),
      ]);
      // Visible -> pas de boussole
      expect(tracker.meilleureAncreHorsChamp(), isNull);
      // Panoramique vers la droite -> la pépite sort à gauche (< 0.02)
      tracker.integrerGyroscope(omegaX: 0, omegaY: 0, maintenant: DateTime(2026, 12, 26, 22, 30, 0));
      tracker.integrerGyroscope(omegaX: 0, omegaY: -1.8, maintenant: DateTime(2026, 12, 26, 22, 30, 0, 200));
      final boussole = tracker.meilleureAncreHorsChamp();
      expect(boussole, isNotNull);
      expect(boussole!.aGauche, isTrue);
      expect(boussole.ancre.bouteille.vin.id, 'g1');
    });

    test('calculerRecadrageVerticalActif recadre autour d\'une rangée unique et conserve 100 % sur 4 étagères', () {
      const uneRangee = [
        ContourBouteilleDetecte(xmin: 0.15, ymin: 0.42, xmax: 0.28, ymax: 0.74, labelYmin: 0.55, labelYmax: 0.70, confiance: 0.8),
        ContourBouteilleDetecte(xmin: 0.32, ymin: 0.44, xmax: 0.45, ymax: 0.76, labelYmin: 0.56, labelYmax: 0.71, confiance: 0.85),
      ];
      final crop = DetecteurContoursBouteilles.calculerRecadrageVerticalActif(uneRangee);
      expect(crop, isNotNull);
      expect(crop!.y0, greaterThan(0.20));
      expect(crop.y1, lessThan(0.96));

      // Encodeur avec recadrage actif produit un JPEG plus compact verticalement
      final trame = _trameCouleurEtiquette(
        w: 200,
        h: 360,
        boite: const BoiteBouteille(ymin: 0.42, xmin: 0.15, ymax: 0.76, xmax: 0.45),
        rgbFond: [52, 168, 162],
        rgbAccent: [220, 145, 42],
      );
      final trameCrop = TrameCameraBrute(
        largeur: trame.largeur,
        hauteur: trame.hauteur,
        estBgra: trame.estBgra,
        plan0: trame.plan0,
        bytesPerRow0: trame.bytesPerRow0,
        cropY0: crop.y0,
        cropY1: crop.y1,
      );
      final jpgFull = img.decodeImage(EncodeurTrameCamera.encoderJpegSynchrone(trame)!)!;
      final jpgCrop = img.decodeImage(EncodeurTrameCamera.encoderJpegSynchrone(trameCrop)!)!;
      expect(jpgCrop.height, lessThan(jpgFull.height));

      // Sur flux 1920×1080 capteur 90°, le recadrage vertical augmente nettement la largeur utile
      // tout en restant dans le budget 1 tuile Vision Gemini (≤ 760 px).
      final planHd = Uint8List(1920 * 1080);
      final hdFull = img.decodeImage(EncodeurTrameCamera.encoderJpegSynchrone(TrameCameraBrute(
        largeur: 1920,
        hauteur: 1080,
        estBgra: false,
        rotationDegres: 90,
        plan0: planHd,
        bytesPerRow0: 1920,
      ))!)!;
      final hdCrop = img.decodeImage(EncodeurTrameCamera.encoderJpegSynchrone(TrameCameraBrute(
        largeur: 1920,
        hauteur: 1080,
        estBgra: false,
        rotationDegres: 90,
        plan0: planHd,
        bytesPerRow0: 1920,
        cropY0: 0.25,
        cropY1: 0.75,
      ))!)!;
      expect(hdFull.width, lessThan(650));
      expect(hdFull.height, equals(EncodeurTrameCamera.dimensionMaxAr));
      expect(hdCrop.width, equals(EncodeurTrameCamera.dimensionMaxAr));
      expect(hdCrop.height, lessThanOrEqualTo(EncodeurTrameCamera.dimensionMaxAr));

      // 4 étagères remplissant tout l'écran -> pas de recadrage (null)
      const quatreEtageres = [
        ContourBouteilleDetecte(xmin: 0.15, ymin: 0.08, xmax: 0.28, ymax: 0.28, labelYmin: 0.15, labelYmax: 0.25, confiance: 0.8),
        ContourBouteilleDetecte(xmin: 0.15, ymin: 0.72, xmax: 0.28, ymax: 0.94, labelYmin: 0.80, labelYmax: 0.90, confiance: 0.8),
      ];
      expect(DetecteurContoursBouteilles.calculerRecadrageVerticalActif(quatreEtageres), isNull);
    });

    testWidgets('LoupeArRayonOverlay affiche boussole hors-champ, bouton Reset et conseil torche', (tester) async {
      var resetClique = false;
      var torcheClique = false;
      const pepiteHorsChamp = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: 'off1', name: 'Bandol Or', producer: 'Tempier', wineType: 'red', userMatchScore: 95),
          boite: BoiteBouteille(ymin: 0.35, xmin: -0.35, ymax: 0.75, xmax: -0.20),
        ),
        ymin: 0.35,
        xmin: -0.35,
        ymax: 0.75,
        xmax: -0.20,
        zoneId: 1,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: LoupeArRayonOverlay(
            etat: const EtatSuiviAr(
              suiviValide: true,
              inliers: 9,
              zoneCouranteCouverte: false,
              estStable: false,
              progressionStabilite: 0,
              nettete: 3,
              ancres: [pepiteHorsChamp],
            ),
            ancresFiltrees: const [pepiteHorsChamp],
            analyseEnCours: false,
            plafondAtteint: false,
            reseauLent: false,
            zonesAnalysees: 1,
            filtre: FiltreLoupeAr.tout,
            selection: null,
            ancreHorsChamp: (ancre: pepiteHorsChamp, aGauche: true),
            conseillerTorche: true,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (_) {},
            onOuvrirFiche: (_) {},
            onFermerSelection: () {},
            onBasculerPhoto: () {},
            onReinitialiserRayon: () => resetClique = true,
            onActiverTorche: () => torcheClique = true,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ar_boussole_hors_champ')), findsOneWidget);
      expect(find.byKey(const Key('ar_reinitialiser')), findsOneWidget);
      expect(find.byKey(const Key('ar_conseil_torche')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ar_reinitialiser')));
      await tester.tap(find.byKey(const Key('ar_conseil_torche')));
      expect(resetClique, isTrue);
      expect(torcheClique, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('V8 Fluidité 60 fps, hystérésis, auto-récupération & WOW AR/Meuble', () {
    test('SolveurBullesRayon applique l\'hystérésis gauche/droite autour du centre', () {
      const w = 400.0;
      const h = 800.0;
      // Ancre à 48 % -> côté droit par défaut (< 54 %)
      final p0 = SolveurBullesRayon.resoudre(
        cibles: const [CibleBulleRayon(id: 'b1', ancre: Offset(w * 0.48, 360), deuxLignes: true)],
        largeur: w,
        hauteur: h,
      );
      final prev = {for (final p in p0) p.id: p.rect};
      expect(prev['b1']!.center.dx, greaterThan(w * 0.48));

      // Décalage à 60 % (dans la bande d'hystérésis <= 64 %) -> reste à droite sans téléportation !
      final p1 = SolveurBullesRayon.resoudre(
        cibles: const [CibleBulleRayon(id: 'b1', ancre: Offset(w * 0.60, 360), deuxLignes: true)],
        largeur: w,
        hauteur: h,
        precedents: prev,
      );
      expect(p1.first.rect.center.dx, greaterThan(w * 0.60));

      // Décalage franchement à droite (70 % > 64 %) -> bascule proprement à gauche !
      final p2 = SolveurBullesRayon.resoudre(
        cibles: const [CibleBulleRayon(id: 'b1', ancre: Offset(w * 0.70, 360), deuxLignes: true)],
        largeur: w,
        hauteur: h,
        precedents: {for (final p in p1) p.id: p.rect},
      );
      expect(p2.first.rect.center.dx, lessThan(w * 0.70));
    });

    test('TrackerArRayon.calculerLuminanceMoyenne distingue scène sombre et surexposée', () {
      const total = TrackerArRayon.grilleW * TrackerArRayon.grilleH;
      final sombre = Uint8List(total)..fillRange(0, total, 30);
      final claire = Uint8List(total)..fillRange(0, total, 210);
      expect(TrackerArRayon.calculerLuminanceMoyenne(sombre), closeTo(30.0, 0.01));
      expect(TrackerArRayon.calculerLuminanceMoyenne(claire), closeTo(210.0, 0.01));
    });

    test('finaliserCaptureFlux ne bloque pas une zone vide (0 vin, 0 masque)', () {
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      tracker.finaliserCaptureFlux(cid, masques: const [], nbVinsRecus: 0);
      expect(tracker.zonesAnalysees, 0);
      expect(tracker.zoneCentraleDejaCouverte(), isFalse);

      // En revanche, une capture avec au moins 1 vin compte bien la zone.
      final cid2 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(
        cid2,
        const BouteilleEnRayon(
          vin: MenuWine(id: 'v_ok', name: 'Cassis Blanc', producer: 'Domaine Test', wineType: 'white'),
          boite: BoiteBouteille(ymin: 0.35, xmin: 0.30, ymax: 0.75, xmax: 0.45),
        ),
      );
      tracker.finaliserCaptureFlux(cid2, nbVinsRecus: 1);
      expect(tracker.zonesAnalysees, 1);
      expect(tracker.zoneCentraleDejaCouverte(), isTrue);
    });

    test('appliquerEnrichissementCollectif (clé secours) et appliquerDeviseManquante fonctionnent', () {
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cid, [
        const BouteilleEnRayon(
          vin: MenuWine(id: 'e1', name: 'Fixin', producer: 'Domaine Gelin', vintage: 2021, wineType: 'red'),
          boite: BoiteBouteille(ymin: 0.35, xmin: 0.25, ymax: 0.75, xmax: 0.40),
        ),
      ]);
      final cle = EmpreinteEtiquette.cleVin(
        nom: 'Fixin',
        producteur: 'Domaine Gelin',
        millesime: 2021,
        typeVin: 'red',
      );
      tracker.appliquerEnrichissementCollectif({
        cle: (prixMedian: 24.5, prixMin: 21.0, nbObs: 5),
      });
      tracker.appliquerDeviseManquante('GBP');
      final maj = tracker.ancres.first.bouteille;
      expect(maj.cleVin, cle);
      expect(maj.prixConstateMedian, 24.5);
      expect(maj.prixConstateMin, 21.0);
      expect(maj.nbObservationsComm, 5);
      expect(maj.vin.devise, 'GBP');
    });

    test('CacheCollectifRayon reconnait une étiquette décalée horizontalement (±4 %) et rejette le sosie', () {
      const refBox = BoiteBouteille(ymin: 0.30, xmin: 0.25, ymax: 0.80, xmax: 0.55);
      const decBox = BoiteBouteille(ymin: 0.30, xmin: 0.262, ymax: 0.80, xmax: 0.562); // +4 % de largeur
      final trameRef = _trameCouleurEtiquette(
        w: 240,
        h: 320,
        boite: refBox,
        rgbFond: [44, 152, 168],
        rgbAccent: [228, 178, 52],
      );
      final trameAutre = _trameCouleurEtiquette(
        w: 240,
        h: 320,
        boite: refBox,
        rgbFond: [176, 48, 62],
        rgbAccent: [236, 226, 200],
      );
      final empRef = EmpreinteEtiquette.extraireDepuisTrameCamera(trameRef, refBox)!;
      final empAutre = EmpreinteEtiquette.extraireDepuisTrameCamera(trameAutre, refBox)!;

      final cache = CacheCollectifRayon();
      cache.chargerEntreesEnMemoire([
        EntreeCacheVisuelRayon(cleVin: 'ref|1', nom: 'Turquoise', typeVin: 'white', empreinte: empRef),
        EntreeCacheVisuelRayon(cleVin: 'autre|1', nom: 'Rubis', typeVin: 'red', empreinte: empAutre),
      ]);

      final contours = [
        ContourBouteilleDetecte(
          xmin: decBox.xmin,
          ymin: decBox.ymin,
          xmax: decBox.xmax,
          ymax: decBox.ymax,
          labelYmin: 0.48,
          labelYmax: 0.74,
          confiance: 0.9,
        ),
      ];
      final hits = cache.reconnaitreDepuisTrame(trameRef, contours, const []);
      expect(hits.length, 1);
      expect(hits.first.cleVin, 'ref|1');

      // Deux entrées quasi identiques -> rejet strict (marge insuffisante)
      final cacheAmbigu = CacheCollectifRayon();
      cacheAmbigu.chargerEntreesEnMemoire([
        EntreeCacheVisuelRayon(cleVin: 'a|1', nom: 'A', typeVin: 'white', empreinte: empRef),
        EntreeCacheVisuelRayon(cleVin: 'b|1', nom: 'B', typeVin: 'white', empreinte: empRef),
      ]);
      expect(cacheAmbigu.reconnaitreDepuisTrame(trameRef, contours, const []), isEmpty);
    });

    testWidgets('LoupeArRayonOverlay affiche budget max, bannière Duel + vs #1 et action Duel', (tester) async {
      var budgetClique = false;
      var vsTopClique = false;
      const a1 = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: 'd1', name: 'Saint-Émilion', producer: 'Château A', wineType: 'red', bottlePrice: 18, userMatchScore: 88),
          boite: BoiteBouteille(ymin: 0.35, xmin: 0.15, ymax: 0.75, xmax: 0.30),
        ),
        ymin: 0.35,
        xmin: 0.15,
        ymax: 0.75,
        xmax: 0.30,
        zoneId: 1,
      );
      const a2 = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: 'd2', name: 'Bandol Rouge', producer: 'Domaine B', wineType: 'red', bottlePrice: 28, userMatchScore: 95),
          boite: BoiteBouteille(ymin: 0.35, xmin: 0.60, ymax: 0.75, xmax: 0.75),
        ),
        ymin: 0.35,
        xmin: 0.60,
        ymax: 0.75,
        xmax: 0.75,
        zoneId: 1,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: LoupeArRayonOverlay(
            etat: const EtatSuiviAr(
              suiviValide: true,
              inliers: 9,
              zoneCouranteCouverte: false,
              estStable: false,
              progressionStabilite: 0,
              nettete: 20,
              ancres: [a1, a2],
            ),
            ancresFiltrees: const [a1, a2],
            analyseEnCours: false,
            plafondAtteint: false,
            reseauLent: false,
            zonesAnalysees: 1,
            filtre: FiltreLoupeAr.tout,
            selection: null,
            budgetMax: 20,
            devise: 'GBP',
            duelGauche: a1,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (_) {},
            onOuvrirFiche: (_) {},
            onFermerSelection: () {},
            onBasculerPhoto: () {},
            onChangerBudget: () => budgetClique = true,
            onLancerDuel: () {},
            onAnnulerDuel: () {},
            onDuelContreTop: () => vsTopClique = true,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ar_choisir_budget')), findsOneWidget);
      expect(find.text('≤ 20 £'), findsOneWidget);
      expect(find.byKey(const Key('ar_banniere_duel')), findsOneWidget);
      expect(find.byKey(const Key('ar_duel_vs_top')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ar_choisir_budget')));
      await tester.tap(find.byKey(const Key('ar_duel_vs_top')));
      expect(budgetClique, isTrue);
      expect(vsTopClique, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MeubleVirtuelRayonSheet affiche le podium Top 3, le filtre budget et le badge Bon prix', (tester) async {
      const a1 = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: 'm1', name: 'Pauillac', producer: 'Château M', wineType: 'red', bottlePrice: 12, userMatchScore: 94, devise: 'EUR'),
          boite: BoiteBouteille(ymin: 0.30, xmin: 0.15, ymax: 0.65, xmax: 0.30),
          prixConstateMedian: 16.0,
        ),
        ymin: 0.30,
        xmin: 0.15,
        ymax: 0.65,
        xmax: 0.30,
        zoneId: 1,
      );
      const a2 = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: 'm2', name: 'Côtes du Rhône', producer: 'Domaine R', wineType: 'red', bottlePrice: 9, userMatchScore: 81, devise: 'EUR'),
          boite: BoiteBouteille(ymin: 0.30, xmin: 0.45, ymax: 0.65, xmax: 0.60),
        ),
        ymin: 0.30,
        xmin: 0.45,
        ymax: 0.65,
        xmax: 0.60,
        zoneId: 1,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MeubleVirtuelRayonSheet(
            ancres: const [a1, a2],
            masques: const [],
            devise: 'EUR',
            onOuvrirFiche: (_) {},
            onCompleterManquantes: () {},
            onChoisirPlat: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('meuble_podium_top3')), findsOneWidget);
      expect(find.byKey(const Key('meuble_filtre_budget')), findsOneWidget);
      expect(find.text('Bon prix'), findsOneWidget);

      // Filtre budget : 1er tap -> ≤ 10 € (exclut Pauillac à 12 €, masque le podium car < 2 vins)
      await tester.tap(find.byKey(const Key('meuble_filtre_budget')));
      await tester.pumpAndSettle();
      expect(find.text('≤ 10 €'), findsOneWidget);
      expect(find.byKey(const Key('meuble_podium_top3')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('V9 Balayage Android 90°, tuilage 1536 px, accord plat & mémoire dégustation', () {
    test('DetecteurBalayageRayon.echantillonnerPlanY tourne correctement un flux capteur 90°', () {
      const w = 160;
      const h = 120;
      // En capteur paysage (Android 90°), des bandes horizontales (selon Y capteur)
      // deviennent des bandes VERTICALES dans l'image portrait affichée !
      final planA = Uint8List(w * h);
      final planB = Uint8List(w * h);
      for (var sy = 0; sy < h; sy++) {
        final vA = ((sy ~/ 12) % 2 == 0) ? 220 : 30;
        // Décalage de 6 px vers sy croissant -> décalage horizontal en portrait 90°
        final vB = (((sy + 6) ~/ 12) % 2 == 0) ? 220 : 30;
        for (var sx = 0; sx < w; sx++) {
          planA[sy * w + sx] = vA;
          planB[sy * w + sx] = vB;
        }
      }
      final gA = DetecteurBalayageRayon.echantillonnerPlanY(
        planA,
        largeur: w,
        hauteur: h,
        bytesPerRow: w,
        rotationDegres: 90,
      );
      final gB = DetecteurBalayageRayon.echantillonnerPlanY(
        planB,
        largeur: w,
        hauteur: h,
        bytesPerRow: w,
        rotationDegres: 90,
      );
      final dx = DetecteurBalayageRayon.estimerDeplacementHorizontal(gA, gB);
      expect(dx.abs(), greaterThan(0.02));
    });

    test('TuileurPhotoRayon.tuiler réutilise apercuJpeg (≤ 1536 px) en mono-bande sans double encodage', () {
      final source = img.Image(width: 2000, height: 2600);
      img.fill(source, color: img.ColorRgb8(60, 40, 45));
      final raw = Uint8List.fromList(img.encodeJpg(source, quality: 75));
      final res = TuileurPhotoRayon.tuiler(raw, photoIndex: 0, maxBandes: 1);
      expect(res.bandes.length, 1);
      expect(res.bandes.single.largeur, lessThanOrEqualTo(1536));
      expect(res.bandes.single.hauteur, lessThanOrEqualTo(1536));
      expect(identical(res.bandes.single.jpegBytes, res.apercuJpeg), isTrue);
    });

    test('CellarBridgeEngine renseigne noteSur10/etaitAime/etaitDecevant et pilote scoreComposite + platActif', () {
      const vinAime = MenuWine(id: 'l1', name: 'Clos Saint-Jean', producer: 'Domaine A', wineType: 'red', userMatchScore: 76);
      const vinDecu = MenuWine(id: 'l2', name: 'Mauvaise Pioche', producer: 'Domaine B', wineType: 'red', userMatchScore: 92);
      const vinNeutre = MenuWine(id: 'l3', name: 'Accord Parfait', producer: 'Domaine C', wineType: 'white', userMatchScore: 70);

      const ctx = ContexteDeCave(
        journal: [
          VinDejaGoute(nom: 'Clos Saint-Jean', producteur: 'Domaine A', note: 9.0, couleur: 'red'),
          VinDejaGoute(nom: 'Mauvaise Pioche', producteur: 'Domaine B', note: 4.0, couleur: 'red'),
        ],
      );
      final lies = CellarBridgeEngine.lier([vinAime, vinDecu, vinNeutre], ctx);
      expect(lies[0].pontDeCave?.noteSur10, 9.0);
      expect(lies[0].pontDeCave?.etaitAime, isTrue);
      expect(lies[1].pontDeCave?.noteSur10, 4.0);
      expect(lies[1].pontDeCave?.etaitDecevant, isTrue);

      final bAime = BouteilleEnRayon(vin: lies[0], scoreAccordPlat: 60.0);
      final bDecu = BouteilleEnRayon(vin: lies[1], scoreAccordPlat: 75.0);
      final bAccord = BouteilleEnRayon(vin: lies[2], scoreAccordPlat: 96.0);

      expect(
        EnrichisseurRayon.scoreComposite(bAime),
        greaterThan(EnrichisseurRayon.scoreComposite(bDecu)),
      );
      expect(
        EnrichisseurRayon.scoreComposite(bAccord, platActif: true),
        greaterThan(EnrichisseurRayon.scoreComposite(bAime, platActif: true)),
      );

      // Boussole hors-champ exclut un vin décevant même avec score théorique élevé.
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cid, [
        BouteilleEnRayon(
          vin: lies[1],
          boite: const BoiteBouteille(ymin: 0.35, xmin: 0.08, ymax: 0.75, xmax: 0.20),
        ),
      ]);
      tracker.integrerGyroscope(omegaX: 0, omegaY: 0, maintenant: DateTime(2026, 12, 27, 9, 25, 0));
      tracker.integrerGyroscope(omegaX: 0, omegaY: -1.8, maintenant: DateTime(2026, 12, 27, 9, 25, 0, 200));
      expect(tracker.meilleureAncreHorsChamp(), isNull);
    });

    testWidgets('LoupeArRayonOverlay affiche pilule Champion #1, badge ⚠ 4/10 et ferme au tap sur le fond', (tester) async {
      var selectionFermee = false;
      const decevant = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(
            id: 'bad1',
            name: 'Décevant',
            producer: 'Cave X',
            wineType: 'red',
            userMatchScore: 90,
            pontDeCave: LienAvecMaCave(type: TypeDeLien.dejaGoute, libelle: 'Déjà goûté', noteSur10: 4.0),
          ),
          boite: BoiteBouteille(ymin: 0.35, xmin: 0.15, ymax: 0.75, xmax: 0.30),
        ),
        ymin: 0.35,
        xmin: 0.15,
        ymax: 0.75,
        xmax: 0.30,
        zoneId: 1,
      );
      const champion = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(
            id: 'top1',
            name: 'Bandol Tempier',
            producer: 'Tempier',
            wineType: 'red',
            bottlePrice: 36,
            userMatchScore: 86,
            pontDeCave: LienAvecMaCave(type: TypeDeLien.dejaGoute, libelle: 'Déjà goûté', noteSur10: 9.0),
          ),
          boite: BoiteBouteille(ymin: 0.35, xmin: 0.58, ymax: 0.75, xmax: 0.74),
        ),
        ymin: 0.35,
        xmin: 0.58,
        ymax: 0.75,
        xmax: 0.74,
        zoneId: 1,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: LoupeArRayonOverlay(
            etat: const EtatSuiviAr(
              suiviValide: true,
              inliers: 9,
              zoneCouranteCouverte: false,
              estStable: false,
              progressionStabilite: 0,
              nettete: 20,
              ancres: [decevant, champion],
            ),
            ancresFiltrees: const [decevant, champion],
            analyseEnCours: false,
            plafondAtteint: false,
            reseauLent: false,
            zonesAnalysees: 1,
            filtre: FiltreLoupeAr.tout,
            selection: null,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (_) {},
            onOuvrirFiche: (_) {},
            onFermerSelection: () => selectionFermee = true,
            onBasculerPhoto: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ar_champion_pill')), findsOneWidget);
      expect(find.textContaining('#1 · Bandol Tempier'), findsOneWidget);
      expect(find.textContaining('⚠ 4/10'), findsOneWidget);
      expect(find.textContaining('♥ 9/10'), findsOneWidget);

      // Quand une bouteille est sélectionnée, taper le fond ferme la carte.
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: LoupeArRayonOverlay(
            etat: const EtatSuiviAr(
              suiviValide: true,
              inliers: 9,
              zoneCouranteCouverte: false,
              estStable: false,
              progressionStabilite: 0,
              nettete: 20,
              ancres: [decevant, champion],
            ),
            ancresFiltrees: const [decevant, champion],
            analyseEnCours: false,
            plafondAtteint: false,
            reseauLent: false,
            zonesAnalysees: 1,
            filtre: FiltreLoupeAr.tout,
            selection: champion,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (_) {},
            onOuvrirFiche: (_) {},
            onFermerSelection: () => selectionFermee = true,
            onBasculerPhoto: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 420));
      expect(selectionFermee, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MeubleVirtuelRayonSheet affiche chip Bulles, badge ⚠ 4/10 et trie par plat actif', (tester) async {
      const a1 = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(
            id: 's1',
            name: 'Déjà Bu Décevant',
            producer: 'Cave A',
            wineType: 'red',
            userMatchScore: 90,
            pontDeCave: LienAvecMaCave(type: TypeDeLien.dejaGoute, libelle: 'Déjà goûté', noteSur10: 4.0),
          ),
          boite: BoiteBouteille(ymin: 0.30, xmin: 0.12, ymax: 0.65, xmax: 0.28),
          scoreAccordPlat: 50.0,
        ),
        ymin: 0.30,
        xmin: 0.12,
        ymax: 0.65,
        xmax: 0.28,
        zoneId: 1,
      );
      const a2 = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(
            id: 's2',
            name: 'Champagne Accord',
            producer: 'Maison B',
            wineType: 'sparkling',
            userMatchScore: 78,
          ),
          boite: BoiteBouteille(ymin: 0.30, xmin: 0.45, ymax: 0.65, xmax: 0.60),
          scoreAccordPlat: 96.0,
        ),
        ymin: 0.30,
        xmin: 0.45,
        ymax: 0.65,
        xmax: 0.60,
        zoneId: 1,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MeubleVirtuelRayonSheet(
            ancres: const [a1, a2],
            masques: const [],
            platActif: 'Huîtres',
            onOuvrirFiche: (_) {},
            onCompleterManquantes: () {},
            onChoisirPlat: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Bulles'), findsOneWidget);
      expect(find.text('⚠ 4/10'), findsOneWidget);
      await tester.ensureVisible(find.text('Bulles'));
      await tester.tap(find.text('Bulles'));
      await tester.pumpAndSettle();
      expect(find.text('Champagne Accord'), findsOneWidget);
      expect(find.text('Déjà Bu Décevant'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('V10 FOV auto-calibré, roulis 4-DOF, anti-vide, Boîte noire USB & Domaines indépendants AR', () {
    test('TrackerArRayon auto-calibre le FOV horizontal selon le ratio gyro/optique', () {
      final tracker = TrackerArRayon();
      final fovInitial = tracker.fovHorizontalEstime;
      const w = TrackerArRayon.grilleW;
      const h = TrackerArRayon.grilleH;
      // Texture lissée multi-blocs (non périodique, autocorrélation ~4 px comme de vraies étiquettes).
      int cellVal(int gx, int gy) {
        var hash = ((gx + 500) * 374761393 + (gy + 500) * 668265263) & 0x7FFFFFFF;
        hash = ((hash ^ (hash >> 13)) * 1274126177) & 0x7FFFFFFF;
        return (hash >> 16) & 0xFF;
      }

      Uint8List scene(int shiftX) {
        final out = Uint8List(w * h);
        const step = 4;
        for (var r = 0; r < h; r++) {
          final gy = r ~/ step;
          final fy = (r % step) / step;
          for (var c = 0; c < w; c++) {
            final sx = c - shiftX + 400;
            final gx = sx ~/ step;
            final fx = (sx % step) / step;
            final v00 = cellVal(gx, gy);
            final v10 = cellVal(gx + 1, gy);
            final v01 = cellVal(gx, gy + 1);
            final v11 = cellVal(gx + 1, gy + 1);
            final top = v00 * (1 - fx) + v10 * fx;
            final bot = v01 * (1 - fx) + v11 * fx;
            out[r * w + c] = (top * (1 - fy) + bot * fy).round().clamp(0, 255);
          }
        }
        return out;
      }

      var t = DateTime(2026, 12, 27, 9, 40, 0);
      tracker.traiterTrameOptique(scene(0), t);
      // Simule 5 trames où 10 % de décalage optique (-12 px) correspond à un angle plus petit (FOV ~0.62 < 0.86)
      for (var i = 1; i <= 5; i++) {
        tracker.integrerGyroscope(omegaX: 0, omegaY: 0, maintenant: t);
        t = t.add(const Duration(milliseconds: 100));
        tracker.integrerGyroscope(omegaX: 0, omegaY: -0.62, maintenant: t);
        tracker.traiterTrameOptique(scene(-12 * i), t);
      }
      expect(tracker.fovHorizontalEstime, lessThan(fovInitial - 0.02));
    });

    test('roulis 4-DOF (omegaZ) déplace une ancre excentrée sans déformer sa taille', () {
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cid, [
        const BouteilleEnRayon(
          vin: MenuWine(id: 'r1', name: 'Roulis Test', producer: 'Domaine Z', wineType: 'red'),
          boite: BoiteBouteille(ymin: 0.15, xmin: 0.45, ymax: 0.25, xmax: 0.55),
        ),
      ]);
      final avant = tracker.ancres.first;
      final t0 = DateTime(2026, 12, 27, 9, 42, 0);
      tracker.integrerGyroscope(omegaX: 0, omegaY: 0, omegaZ: 0, maintenant: t0);
      tracker.integrerGyroscope(
        omegaX: 0,
        omegaY: 0,
        omegaZ: 0.5,
        maintenant: t0.add(const Duration(milliseconds: 100)),
      );
      final apres = tracker.ancres.first;
      // Ancre au-dessus du centre (vy < 0) + omegaZ > 0 -> cos/sin : vx' = -vy*sin > 0 -> part à droite
      expect(apres.centre.dx, greaterThan(avant.centre.dx));
      expect(apres.largeur, closeTo(avant.largeur, 0.001));
      expect(apres.hauteur, closeTo(avant.hauteur, 0.001));
    });

    test('garde anti-vide coupe sceneContientBouteilles après 6 trames uniformes', () {
      final tracker = TrackerArRayon();
      final vide = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH)..fillRange(0, TrackerArRayon.grilleW * TrackerArRayon.grilleH, 120);
      var t = DateTime(2026, 12, 27, 9, 45, 0);
      late EtatSuiviAr etat;
      for (var i = 0; i < 14; i++) {
        t = t.add(const Duration(milliseconds: 80));
        etat = tracker.traiterTrameOptique(vide, t);
      }
      expect(etat.sceneContientBouteilles, isFalse);
    });

    test('BoiteNoireAr accepte jpegEnvoye, bande, zoom et cache_hit sans erreur', () {
      final bn = BoiteNoireAr();
      bn.demarrer(screenW: 400, screenH: 850, sensorOrientation: 90);
      bn.noterOptique(dx: 0, dy: 0, inliers: 9, nettete: 18, stable: true, couverte: false, nbAncres: 2, fovH: 0.78, nbContours: 5, zoom: 1.5);
      bn.noterCacheHit(nbHits: 2, noms: const ['Fixin', 'Bandol']);
      bn.noterScanIa(captureId: 1, phase: 'envoi', bytesEnvoyes: 42, jpegEnvoye: Uint8List.fromList([1, 2, 3]), bande: (y0: 0.2, y1: 0.8), zoom: 1.5);
      expect(bn.estActive, isTrue);
      bn.annuler();
      expect(bn.estActive, isFalse);
    });

    testWidgets('LoupeArRayonOverlay affiche Domaines indépendants et 👥 +2', (tester) async {
      var indepClique = false;
      var convivesClique = false;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: LoupeArRayonOverlay(
            etat: const EtatSuiviAr(
              suiviValide: true,
              inliers: 9,
              zoneCouranteCouverte: false,
              estStable: false,
              progressionStabilite: 0,
              nettete: 20,
              ancres: [],
            ),
            ancresFiltrees: const [],
            analyseEnCours: false,
            plafondAtteint: false,
            reseauLent: false,
            zonesAnalysees: 0,
            filtre: FiltreLoupeAr.tout,
            selection: null,
            nbConvives: 2,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (_) {},
            onOuvrirFiche: (_) {},
            onFermerSelection: () {},
            onBasculerPhoto: () {},
            onBasculerDomainesIndependants: () => indepClique = true,
            onChoisirConvives: () => convivesClique = true,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Domaines indépendants'), findsOneWidget);
      expect(find.text('👥 +2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ar_domaines_independants')));
      await tester.tap(find.byKey(const Key('ar_choisir_convives')));
      expect(indepClique, isTrue);
      expect(convivesClique, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MeubleVirtuelRayonSheet filtre les marques magasin via Domaines indépendants', (tester) async {
      const mdd = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: 'mdd1', name: 'Sélection Magasin', producer: 'Enseigne', wineType: 'red', userMatchScore: 80),
          boite: BoiteBouteille(ymin: 0.30, xmin: 0.12, ymax: 0.65, xmax: 0.28),
          estMarqueDistributeur: true,
        ),
        ymin: 0.30,
        xmin: 0.12,
        ymax: 0.65,
        xmax: 0.28,
        zoneId: 1,
      );
      const indep = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: 'ind1', name: 'Domaine Indépendant', producer: 'Vigneron Libre', wineType: 'red', userMatchScore: 88),
          boite: BoiteBouteille(ymin: 0.30, xmin: 0.45, ymax: 0.65, xmax: 0.60),
        ),
        ymin: 0.30,
        xmin: 0.45,
        ymax: 0.65,
        xmax: 0.60,
        zoneId: 1,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MeubleVirtuelRayonSheet(
            ancres: const [mdd, indep],
            masques: const [],
            onOuvrirFiche: (_) {},
            onCompleterManquantes: () {},
            onChoisirPlat: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Sélection Magasin'), findsWidgets);
      await tester.tap(find.byKey(const Key('meuble_domaines_independants')));
      await tester.pumpAndSettle();
      expect(find.text('Sélection Magasin'), findsNothing);
      expect(find.text('Domaine Indépendant'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
