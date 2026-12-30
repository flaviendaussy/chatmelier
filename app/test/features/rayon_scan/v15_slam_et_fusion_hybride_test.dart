import 'dart:math' as math;
import 'dart:typed_data';

import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/banque_images_cles_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _genererGrilleTexturee({
  int shiftX = 0,
  int shiftY = 0,
  int seed = 0,
}) {
  const w = TrackerArRayon.grilleW;
  const h = TrackerArRayon.grilleH;
  final g = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final sx = x - shiftX;
      final sy = y - shiftY;
      // Motifs distinctifs non répétitifs (bouteilles + étagères + contraste asymétrique).
      final v1 = math.sin((sx + seed * 17) * 0.14) * 55.0;
      final v2 = math.cos((sy + seed * 29) * 0.11) * 45.0;
      final v3 = ((sx > 22 && sx < 38 && sy > 36 && sy < 110) ? 75.0 : 0.0);
      final v4 = ((sx > 68 && sx < 84 && sy > 48 && sy < 126) ? -65.0 : 0.0);
      final v5 = math.sin((sx * 0.06 + sy * 0.09 + seed * 2.1)) * 30.0;
      g[y * w + x] = (128.0 + v1 + v2 + v3 + v4 + v5).clamp(0.0, 255.0).round();
    }
  }
  return g;
}

void main() {
  group('BanqueImagesClesAr (Visual SLAM Loop Closure)', () {
    test('relocalise une image-clé décalée (+10% X, -5% Y) et rejette une scène différente', () {
      final banque = BanqueImagesClesAr();
      final gRef = _genererGrilleTexturee();
      final t0 = DateTime(2026, 12, 30, 12, 0, 0);
      const ancre = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: 'v1', name: 'Pibarnon', producer: 'Pibarnon', wineType: 'red'),
          boite: BoiteBouteille(ymin: 0.25, xmin: 0.20, ymax: 0.72, xmax: 0.34),
        ),
        ymin: 0.25,
        xmin: 0.20,
        ymax: 0.72,
        xmax: 0.34,
        zoneId: 1,
      );

      banque.enregistrerImageCle(gRef, const [ancre], t0);
      expect(banque.taille, 1);

      // Trame décalée de +12 px (+10 % de 120) en X et -8 px (-5 % de 160) en Y.
      final gShift = _genererGrilleTexturee(shiftX: 12, shiftY: -8);
      final hit = banque.relocaliser(gShift);
      expect(hit, isNotNull);
      expect(hit!.zncc, greaterThanOrEqualTo(BanqueImagesClesAr.seuilLoopClosureZncc));
      expect(hit.dx, closeTo(0.10, 0.04));
      expect(hit.dy, closeTo(-0.05, 0.04));

      // Scène totalement différente → rejetée.
      final gAutre = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH);
      for (var y = 0; y < TrackerArRayon.grilleH; y++) {
        for (var x = 0; x < TrackerArRayon.grilleW; x++) {
          gAutre[y * TrackerArRayon.grilleW + x] =
              ((x % 16 < 8 ? 220 : 35) * ((y ~/ 20).isEven ? 1 : -1) + 255).clamp(0, 255);
        }
      }
      expect(banque.relocaliser(gAutre), isNull);
    });

    test('respecte le plafond de 16 images-clés', () {
      final banque = BanqueImagesClesAr();
      final t0 = DateTime(2026, 12, 30, 12, 0, 0);
      const ancre = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: 'v1', name: 'Test', producer: 'Domaine Test', wineType: 'red'),
          boite: BoiteBouteille(ymin: 0.25, xmin: 0.20, ymax: 0.72, xmax: 0.34),
        ),
        ymin: 0.25,
        xmin: 0.20,
        ymax: 0.72,
        xmax: 0.34,
        zoneId: 1,
      );
      for (var i = 0; i < 22; i++) {
        banque.enregistrerImageCle(
          _genererGrilleTexturee(seed: i * 5),
          const [ancre],
          t0.add(Duration(seconds: i)),
        );
      }
      expect(banque.taille, lessThanOrEqualTo(BanqueImagesClesAr.maxImagesCles));
    });
  });

  group('TrackerArRayon (SLAM + Horizon gravitaire)', () {
    test('re-verrouille via la banque SLAM après perte de suivi', () {
      final tracker = TrackerArRayon();
      final gRef = _genererGrilleTexturee();
      final t0 = DateTime(2026, 12, 30, 12, 0, 0);
      tracker.traiterTrameOptique(gRef, t0);

      final cap = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cap, const [
        BouteilleEnRayon(
          vin: MenuWine(id: 'v_slam', name: 'La Rouvière', producer: 'Bunan', wineType: 'red'),
          boite: BoiteBouteille(ymin: 0.25, xmin: 0.30, ymax: 0.75, xmax: 0.45),
        ),
      ]);
      expect(tracker.nbImagesClesSlam, 1);

      // Force une coupure de suivi via un mouvement gyroscopique brusque puis une trame uniforme.
      tracker.integrerGyroscope(omegaX: 0, omegaY: 0, omegaZ: 0, maintenant: t0.add(const Duration(milliseconds: 50)));
      tracker.integrerGyroscope(omegaX: 0, omegaY: 4.0, omegaZ: 0, maintenant: t0.add(const Duration(milliseconds: 80)));
      final gFlou = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH)..fillRange(0, TrackerArRayon.grilleW * TrackerArRayon.grilleH, 120);
      tracker.traiterTrameOptique(gFlou, t0.add(const Duration(milliseconds: 150)));

      // Retour sur une trame décalée de +12 px (+0.10 > 0.08) → fermeture de boucle SLAM.
      final gShift = _genererGrilleTexturee(shiftX: 12, shiftY: -8);
      tracker.traiterTrameOptique(gShift, t0.add(const Duration(milliseconds: 900)));
      expect(tracker.nbRelocSlam, greaterThanOrEqualTo(1));
    });

    test('integrerAccelerometre ignore une secousse et filtre doucement un léger roulis', () {
      final tracker = TrackerArRayon();
      final cap = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cap, const [
        BouteilleEnRayon(
          vin: MenuWine(id: 'v_h', name: 'Bandol', producer: 'Tempier', wineType: 'red'),
          boite: BoiteBouteille(ymin: 0.25, xmin: 0.40, ymax: 0.75, xmax: 0.55),
        ),
      ]);
      // Initialisation horizon vertical propre.
      expect(tracker.integrerAccelerometre(ax: 0.0, ay: 9.81, az: 0.0), isFalse);
      // Secousse de marche (|g| = 14 m/s²) → ignorée.
      expect(tracker.integrerAccelerometre(ax: 2.0, ay: 13.8, az: 1.0), isFalse);
      // Léger roulis stable (~0,15 rad) → correction douce appliquée.
      final corrige = tracker.integrerAccelerometre(ax: 1.5, ay: 9.69, az: 0.0);
      expect(corrige, isTrue);
    });
  });

  group('RayonScanService.construirePayloadOcrAr', () {
    test('joint les 48 floats visuels arrondis à 3 décimales quand valides', () {
      const col = ColonneOcrBouteille(
        boite: BoiteBouteille(ymin: 0.2, xmin: 0.3, ymax: 0.7, xmax: 0.45),
        lignes: [LigneOcrAr(texte: 'Tempier Bandol', ymin: 0.4, xmin: 0.31, ymax: 0.46, xmax: 0.44)],
        texte: 'Tempier Bandol',
        millesime: 2020,
      );
      final vecOk = List<double>.filled(48, 0.123456);
      final payload = RayonScanService.construirePayloadOcrAr(
        colonnes: const [(index: 0, colonne: col), (index: 1, colonne: col)],
        languageCode: 'fr',
        empreintesVisuelles: {
          0: vecOk,
          1: const [0.1, 0.2], // invalide → omis
        },
      );
      final cols = payload['colonnes'] as List<dynamic>;
      final c0 = cols[0] as Map<String, dynamic>;
      final c1 = cols[1] as Map<String, dynamic>;
      expect((c0['v'] as List<dynamic>).length, 48);
      expect((c0['v'] as List<dynamic>).first, 0.123);
      expect(c1.containsKey('v'), isFalse);
    });
  });
}
