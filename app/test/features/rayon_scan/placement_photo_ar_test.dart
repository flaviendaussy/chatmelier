import 'dart:math' as math;
import 'dart:typed_data';

import 'package:chatmelier/features/rayon_scan/domain/carte_rayon.dart';
import 'package:flutter_test/flutter_test.dart';

/// Un rayon où chaque vin occupe [facings] places : des bouteilles toutes pareilles, sauf leur étiquette.
///
/// [glisse] : de combien de points la vue s'est déplacée vers la droite.
Uint8List rayonRepete({int facings = 3, double pas = 17, double glisse = 0, int graine = 5, double bruit = 0}) {
  const w = 120, h = 160;
  final alea = math.Random(3), g = Uint8List(w * h);
  double teinte(int vin, int etagere, int bande) => math.Random(graine + vin * 97 + etagere * 13 + bande).nextDouble();
  for (var y = 0; y < h; y++) {
    final etagere = y ~/ 54, dansY = y % 54;
    for (var x = 0; x < w; x++) {
      final p = (x + glisse + 400) / pas, place = p.floor(), u = (p - place - 0.5).abs();
      final vin = place ~/ facings;
      double v;
      if (dansY > 48) {
        v = 200; // le rail
      } else if (dansY < 16) {
        v = u < 0.16 ? 60 + 150 * teinte(vin, etagere, 0) : 40; // le goulot et sa capsule
      } else if (dansY > 26 && dansY < 44) {
        // L'étiquette : un dessin propre à chaque vin.
        final colonne = ((p - place - 0.14) / 0.24).floor().clamp(0, 2);
        v = u < 0.36 ? 30 + 215 * teinte(vin, etagere, 1 + 3 * ((dansY - 26) ~/ 4) + colonne) : (u < 0.44 ? 55 : 30);
      } else {
        v = u < 0.44 ? 55 : 30;
      }
      g[y * w + x] = (v + bruit * (alea.nextDouble() - 0.5)).round().clamp(0, 255);
    }
  }
  return g;
}

void main() {
  /// Où la photo se pose-t-elle, en points de l'image, quand elle a glissé de [ecart] par rapport au viseur ?
  double? poser({required double ecart, int facings = 3, double pas = 17}) {
    final carte = CarteRayon(ratio: 4 / 3);
    for (var t = 0; t < 900; t += 60) {
      carte.trame(rayonRepete(facings: facings, pas: pas, bruit: 6), 120, 160, 1000 + t);
    }
    final s = carte.situer(rayonRepete(facings: facings, pas: pas, glisse: ecart, bruit: 10), 120, 160,
        depuisMs: 1500, jusquaMs: 1850);
    return s == null ? null : -(s.vue * carte.pose.inverse()).px(0, 0) * 60;
  }

  test('devant des bouteilles identiques, la photo ne se pose pas une bouteille à côté', () {
    for (final facings in [2, 3, 4]) {
      for (final ecart in [0.0, 4.0, -7.0, 12.0, -19.0, 23.0]) {
        final pose = poser(ecart: ecart, facings: facings);
        expect(pose, isNotNull, reason: '$facings bouteilles par vin, photo décalée de $ecart');
        expect(pose!, closeTo(ecart, 1.2), reason: '$facings bouteilles par vin, photo décalée de $ecart');
      }
    }
  });

  test('un seul vin sur toute la largeur : rien ne départage, la photo reste où le viseur regardait', () {
    for (final ecart in [0.0, 3.0, -4.0]) {
      expect(poser(ecart: ecart, facings: 40)!, closeTo(ecart, 1.2), reason: 'photo décalée de $ecart');
    }
  });

  // Prendre une photo prive parfois le suivi d'images : la main, elle, continue.
  test('après un trou dans les images, la carte sait où elle est, ou se tait', () {
    for (final facings in [2, 3, 4]) {
      for (final graine in [5, 6, 7]) {
        for (final saut in [6.0, 17.0, 34.0, 119.0, 153.0]) {
          final carte = CarteRayon(ratio: 4 / 3);
          var t = 1000;
          void voir(double g, [int dt = 60]) =>
              carte.trame(rayonRepete(facings: facings, graine: graine, glisse: g, bruit: 8), 120, 160, t += dt);
          for (var i = 0; i < 10; i++) {
            voir(0);
          }
          final pose = carte.pose, ile = carte.ile;
          voir(saut, 900);
          for (var i = 0; i < 3; i++) {
            voir(saut);
          }
          if (!carte.suivi || carte.ile != ile) continue;
          expect(-(carte.pose * pose.inverse()).px(0, 0) * 60, closeTo(saut, 4),
              reason: '$facings bouteilles par vin, rayon $graine, saut de $saut points');
        }
      }
    }
  });
}
