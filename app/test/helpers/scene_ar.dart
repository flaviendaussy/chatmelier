import 'dart:math' as math;
import 'dart:typed_data';

import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';

/// Une scène texturée et lissée comme une vraie photo, sans motif répété : chaque étiquette y est unique.
///
/// Du bruit pur, pixel par pixel, ne ressemble à aucune image de caméra : réduit, il devient gris, et le suivi n'a
/// plus rien à suivre.
///
/// [decalageX], [decalageY] : la scène a glissé d'autant de points. [prise] : une bouteille autour de (0,44 ; 0,39) a
/// laissé un trou sombre dans le rayon.
Uint8List sceneAr({int graine = 7, int decalageX = 0, int decalageY = 0, bool prise = false}) {
  const w = TrackerArRayon.grilleW, h = TrackerArRayon.grilleH;
  final alea = math.Random(graine);
  const pas = 6;
  const lw = 80;
  final noeuds = List<double>.generate(lw * lw, (_) => 30.0 + alea.nextInt(200));
  final g = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    final sy = y - decalageY + 60;
    final iy = sy ~/ pas;
    final v = (sy % pas) / pas;
    for (var x = 0; x < w; x++) {
      final sx = x - decalageX + 60;
      final ix = sx ~/ pas;
      final u = (sx % pas) / pas;
      final haut = noeuds[iy * lw + ix] * (1 - u) + noeuds[iy * lw + ix + 1] * u;
      final bas = noeuds[(iy + 1) * lw + ix] * (1 - u) + noeuds[(iy + 1) * lw + ix + 1] * u;
      g[y * w + x] = (haut * (1 - v) + bas * v).round();
    }
  }
  if (prise) {
    for (var y = 34; y < 92; y++) {
      g.fillRange(y * w + 34, y * w + 72, 25);
    }
  }
  return g;
}
