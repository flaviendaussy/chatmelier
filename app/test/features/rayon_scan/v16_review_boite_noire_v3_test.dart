import 'dart:math' as math;
import 'dart:typed_data';

import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/detecteur_bouteilles_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _grilleTexturee() {
  const w = TrackerArRayon.grilleW;
  const h = TrackerArRayon.grilleH;
  final g = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final v1 = math.sin(x * 0.14) * 55.0;
      final v2 = math.cos(y * 0.11) * 45.0;
      final v3 = (x > 22 && x < 38 && y > 36 && y < 110) ? 75.0 : 0.0;
      final v4 = (x > 68 && x < 84 && y > 48 && y < 126) ? -65.0 : 0.0;
      g[y * w + x] = (128.0 + v1 + v2 + v3 + v4).clamp(0.0, 255.0).round();
    }
  }
  return g;
}

void main() {
  group('DetecteurBouteillesArService.detecterBouteillesAvecStatut', () {
    test('retourne actif: false hors plateforme native', () async {
      final svc = DetecteurBouteillesArService();
      final res = await svc.detecterBouteillesAvecStatut(Uint8List.fromList([1, 2, 3]));
      expect(res.actif, isFalse);
      expect(res.contours, isEmpty);
    });
  });

  group('TrackerArRayon — sortie du champ', () {
    test('un grand déplacement cache la bulle sans l’oublier', () {
      final tracker = TrackerArRayon();
      final evictions = <(String, String)>[];
      tracker.onEvictionAncre = (nom, raison, _) => evictions.add((nom, raison));

      final gRef = _grilleTexturee();
      final t0 = DateTime(2026, 12, 30, 12, 0, 0);
      tracker.traiterTrameOptique(gRef, t0);

      final cap = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cap, const [
        BouteilleEnRayon(
          vin: MenuWine(id: 'v1', name: 'Pibarnon', producer: 'Pibarnon', wineType: 'red'),
          boite: BoiteBouteille(ymin: 0.25, xmin: 0.20, ymax: 0.72, xmax: 0.35),
        ),
      ]);

      // On tourne le dos au rayon, images floues : rien à dessiner, mais le vin reste connu.
      final gFlou = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH)
        ..fillRange(0, TrackerArRayon.grilleW * TrackerArRayon.grilleH, 120);
      tracker.integrerGyroscope(omegaX: 0, omegaY: 0, omegaZ: 0, maintenant: t0.add(const Duration(milliseconds: 20)));
      for (var i = 1; i <= 30; i++) {
        tracker.integrerGyroscope(
          omegaX: 0,
          omegaY: -2.0,
          omegaZ: 0,
          maintenant: t0.add(Duration(milliseconds: 20 + i * 50)),
        );
        tracker.traiterTrameOptique(gFlou, t0.add(Duration(milliseconds: 25 + i * 50)));
      }
      expect(evictions, isEmpty);
      expect(tracker.ancres.single.bouteille.vin.name, 'Pibarnon');
      expect(tracker.traiterTrameOptique(gFlou, t0.add(const Duration(seconds: 2))).ancresVisibles, isEmpty);
    });
  });
}
