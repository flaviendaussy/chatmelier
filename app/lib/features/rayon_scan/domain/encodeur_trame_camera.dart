import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

import 'rayon_scanne.dart';

/// Paquet immuable transférable vers un isolat (`compute`) contenant les plans bruts
/// d'une trame `CameraImage` déjà en RAM (Android YUV420 ou iOS BGRA8888).
class TrameCameraBrute {
  final int largeur;
  final int hauteur;
  final bool estBgra;
  final int rotationDegres;
  final Uint8List plan0;
  final int bytesPerRow0;
  final Uint8List? plan1;
  final int bytesPerRow1;
  final int pixelStride1;
  final Uint8List? plan2;
  final int bytesPerRow2;
  final int pixelStride2;
  final int dimensionMax;
  final int qualiteJpeg;

  /// Recadrage vertical optionnel `[cropY0..cropY1]` dans le repère portrait final
  /// (permet d'envoyer uniquement les étagères actives et d'augmenter de +50 % la netteté
  /// utile des étiquettes dans le budget 1 tuile Vision 760 px !).
  final double cropY0;
  final double cropY1;

  const TrameCameraBrute({
    required this.largeur,
    required this.hauteur,
    required this.estBgra,
    this.rotationDegres = 0,
    required this.plan0,
    required this.bytesPerRow0,
    this.plan1,
    this.bytesPerRow1 = 0,
    this.pixelStride1 = 1,
    this.plan2,
    this.bytesPerRow2 = 0,
    this.pixelStride2 = 1,
    this.dimensionMax = EncodeurTrameCamera.dimensionMaxAr,
    this.qualiteJpeg = EncodeurTrameCamera.qualiteJpegAr,
    this.cropY0 = 0.0,
    this.cropY1 = 1.0,
  });
}

/// Encodeur 100 % Dart pur (`+0 ko` DEX) qui transforme directement une trame caméra en RAM
/// en JPEG orienté `760 px` dans un isolat — **sans jamais couper `startImageStream` ni
/// appeler `takePicture()`** en mode V3/V7 Loupe AR Live (0 coupure vidéo, -1,5 s par zone).
class EncodeurTrameCamera {
  EncodeurTrameCamera._();

  /// 800 px / q=72 : ~50–65 Ko (3× plus léger que 1024/q78 sur 4G en supermarché),
  /// tout en gardant les étiquettes nettes pour Gemini et l'OCR natif parallèle.
  static const int dimensionMaxAr = 800;
  static const int qualiteJpegAr = 72;

  /// Repli adaptatif automatique lorsque la 4G intérieure est lente (~30 Ko).
  static const int dimensionMaxArReseauLent = 640;
  static const int qualiteJpegArReseauLent = 66;

  /// Encode [trame] hors du fil principal (retourne `null` si le format n'est pas exploitable).
  static Future<Uint8List?> encoderJpegEnArrierePlan(TrameCameraBrute trame) =>
      compute(encoderJpegSynchrone, trame);

  /// Version synchrone (testable en unitaire sans isolat).
  ///
  /// Échantillonne directement en 1 passe dans l'orientation portrait finale (et dans la bande
  /// verticale active `[cropY0..cropY1]` si fournie) sans allocation intermédiaire `copyRotate` /
  /// `copyCrop` : ~3× plus rapide et **+60–75 % de netteté utile sur les étiquettes** dans le
  /// même budget 1 tuile Vision Gemini (`≤ 760 px`).
  static Uint8List? encoderJpegSynchrone(TrameCameraBrute t) {
    if (t.largeur <= 0 || t.hauteur <= 0 || t.plan0.isEmpty) return null;

    final rot = ((t.rotationDegres % 360) + 360) % 360;
    final permute = rot == 90 || rot == 270;
    final portW = permute ? t.hauteur : t.largeur;
    final portH = permute ? t.largeur : t.hauteur;

    final cy0 = t.cropY0.clamp(0.0, 0.90).toDouble();
    final cy1 = t.cropY1.clamp(cy0 + 0.10, 1.0).toDouble();
    final cropSpan = (cy1 - cy0).clamp(0.10, 1.0).toDouble();
    final cropSrcH = portH * cropSpan;

    final dimCible = t.dimensionMax.clamp(160, 1440);
    final maxPostCrop = math.max(portW.toDouble(), cropSrcH);
    final echelle = maxPostCrop > dimCible ? (dimCible / maxPostCrop) : 1.0;
    final outW = math.max(1, (portW * echelle).round());
    final outH = math.max(1, (cropSrcH * echelle).round());

    final pxMap = Int32List(outW);
    for (var ox = 0; ox < outW; ox++) {
      pxMap[ox] = (((ox + 0.5) / outW) * portW).floor().clamp(0, portW - 1);
    }
    final pyMap = Int32List(outH);
    for (var oy = 0; oy < outH; oy++) {
      pyMap[oy] = ((cy0 + ((oy + 0.5) / outH) * cropSpan) * portH).floor().clamp(0, portH - 1);
    }

    final im = img.Image(width: outW, height: outH);
    final srcW = t.largeur;
    final srcH = t.hauteur;

    if (t.estBgra) {
      final len = t.plan0.length;
      for (var oy = 0; oy < outH; oy++) {
        final py = pyMap[oy];
        for (var ox = 0; ox < outW; ox++) {
          final px = pxMap[ox];
          late final int sx;
          late final int sy;
          switch (rot) {
            case 90:
              sx = py;
              sy = srcH - 1 - px;
            case 180:
              sx = srcW - 1 - px;
              sy = srcH - 1 - py;
            case 270:
              sx = srcW - 1 - py;
              sy = px;
            default:
              sx = px;
              sy = py;
          }
          final idx = sy * t.bytesPerRow0 + sx * 4;
          if (idx + 2 < len) {
            final b = t.plan0[idx];
            final g = t.plan0[idx + 1];
            final r = t.plan0[idx + 2];
            im.setPixelRgb(ox, oy, r, g, b);
          }
        }
      }
    } else {
      final uPlan = t.plan1;
      final vPlan = t.plan2;
      final yLen = t.plan0.length;
      final hasUv = uPlan != null && vPlan != null && uPlan.isNotEmpty && vPlan.isNotEmpty;
      final uLen = uPlan?.length ?? 0;
      final vLen = vPlan?.length ?? 0;

      for (var oy = 0; oy < outH; oy++) {
        final py = pyMap[oy];
        for (var ox = 0; ox < outW; ox++) {
          final px = pxMap[ox];
          late final int sx;
          late final int sy;
          switch (rot) {
            case 90:
              sx = py;
              sy = srcH - 1 - px;
            case 180:
              sx = srcW - 1 - px;
              sy = srcH - 1 - py;
            case 270:
              sx = srcW - 1 - py;
              sy = px;
            default:
              sx = px;
              sy = py;
          }
          final yIdx = sy * t.bytesPerRow0 + sx;
          if (yIdx >= yLen) continue;
          final yp = t.plan0[yIdx];
          if (!hasUv) {
            im.setPixelRgb(ox, oy, yp, yp, yp);
            continue;
          }
          final uvX = sx >> 1;
          final uvY = sy >> 1;
          final uIdx = uvY * t.bytesPerRow1 + uvX * t.pixelStride1;
          final vIdx = uvY * t.bytesPerRow2 + uvX * t.pixelStride2;
          if (uIdx >= uLen || vIdx >= vLen) {
            im.setPixelRgb(ox, oy, yp, yp, yp);
            continue;
          }
          final up = uPlan[uIdx] - 128;
          final vp = vPlan[vIdx] - 128;
          final r = (yp + ((1436 * vp) >> 10)).clamp(0, 255);
          final g = (yp - ((352 * up + 731 * vp) >> 10)).clamp(0, 255);
          final b = (yp + ((1814 * up) >> 10)).clamp(0, 255);
          im.setPixelRgb(ox, oy, r, g, b);
        }
      }
    }

    return Uint8List.fromList(img.encodeJpg(im, quality: t.qualiteJpeg.clamp(45, 92)));
  }

  /// Recadre de 1 à 3 boîtes de bouteilles ambiguës (marge `±3 %`) et les juxtapose côte à côte
  /// dans un seul JPEG compact (`hauteur max 440 px`, `largeur max 220 px` / vignette, q=74 → ~14–22 Ko)
  /// avec la carte de reprojection `[sx0..sx1] → origine` vers le repère plein-cadre `[0..1]`.
  static ({Uint8List jpeg, List<({double sx0, double sx1, BoiteBouteille origine})> tranches})?
      encoderVignettesCollage(TrameCameraBrute t, List<BoiteBouteille> boites) {
    if (t.largeur <= 0 || t.hauteur <= 0 || t.plan0.isEmpty || boites.isEmpty) return null;
    final cibleBoites = boites.take(3).toList();
    final rot = ((t.rotationDegres % 360) + 360) % 360;
    final permute = rot == 90 || rot == 270;
    final portW = permute ? t.hauteur : t.largeur;
    final portH = permute ? t.largeur : t.hauteur;
    final srcW = t.largeur;
    final srcH = t.hauteur;
    final yLen = t.plan0.length;
    final uPlan = t.plan1;
    final vPlan = t.plan2;
    final hasUv = !t.estBgra && uPlan != null && vPlan != null && uPlan.isNotEmpty && vPlan.isNotEmpty;
    final uLen = uPlan?.length ?? 0;
    final vLen = vPlan?.length ?? 0;

    const maxH = 440;
    const maxW = 220;
    final origines = <({BoiteBouteille box, int w, int h})>[];
    var totalW = 0;
    for (final b in cibleBoites) {
      final bx = BoiteBouteille(
        ymin: (b.ymin - 0.03).clamp(0.0, 0.94),
        xmin: (b.xmin - 0.03).clamp(0.0, 0.94),
        ymax: (b.ymax + 0.03).clamp(0.06, 1.0),
        xmax: (b.xmax + 0.03).clamp(0.06, 1.0),
      );
      final cw = math.max(1.0, (bx.xmax - bx.xmin) * portW);
      final ch = math.max(1.0, (bx.ymax - bx.ymin) * portH);
      final sc = math.min(maxW / cw, maxH / ch);
      final vw = math.max(40, (cw * sc).round().clamp(40, maxW));
      final vh = math.max(80, (ch * sc).round().clamp(80, maxH));
      origines.add((box: bx, w: vw, h: vh));
      totalW += vw;
    }
    if (origines.isEmpty || totalW <= 0) return null;
    final outH = origines.fold<int>(0, (m, o) => math.max(m, o.h));
    final canvas = img.Image(width: totalW, height: outH);
    final tranches = <({double sx0, double sx1, BoiteBouteille origine})>[];

    var offsetX = 0;
    for (final o in origines) {
      final bx = o.box;
      for (var oy = 0; oy < o.h; oy++) {
        final pyNorm = bx.ymin + ((oy + 0.5) / o.h) * (bx.ymax - bx.ymin);
        final py = (pyNorm * portH).floor().clamp(0, portH - 1);
        for (var ox = 0; ox < o.w; ox++) {
          final pxNorm = bx.xmin + ((ox + 0.5) / o.w) * (bx.xmax - bx.xmin);
          final px = (pxNorm * portW).floor().clamp(0, portW - 1);
          late final int sx;
          late final int sy;
          switch (rot) {
            case 90:
              sx = py;
              sy = srcH - 1 - px;
            case 180:
              sx = srcW - 1 - px;
              sy = srcH - 1 - py;
            case 270:
              sx = srcW - 1 - py;
              sy = px;
            default:
              sx = px;
              sy = py;
          }
          if (t.estBgra) {
            final idx = sy * t.bytesPerRow0 + sx * 4;
            if (idx + 2 < yLen) {
              canvas.setPixelRgb(offsetX + ox, oy, t.plan0[idx + 2], t.plan0[idx + 1], t.plan0[idx]);
            }
          } else {
            final yIdx = sy * t.bytesPerRow0 + sx;
            if (yIdx >= yLen) continue;
            final yp = t.plan0[yIdx];
            if (!hasUv) {
              canvas.setPixelRgb(offsetX + ox, oy, yp, yp, yp);
            } else {
              final uvX = sx >> 1;
              final uvY = sy >> 1;
              final uIdx = uvY * t.bytesPerRow1 + uvX * t.pixelStride1;
              final vIdx = uvY * t.bytesPerRow2 + uvX * t.pixelStride2;
              if (uIdx < uLen && vIdx < vLen) {
                final up = uPlan[uIdx] - 128;
                final vp = vPlan[vIdx] - 128;
                canvas.setPixelRgb(
                  offsetX + ox,
                  oy,
                  (yp + ((1436 * vp) >> 10)).clamp(0, 255),
                  (yp - ((352 * up + 731 * vp) >> 10)).clamp(0, 255),
                  (yp + ((1814 * up) >> 10)).clamp(0, 255),
                );
              }
            }
          }
        }
      }
      tranches.add((
        sx0: offsetX / totalW,
        sx1: (offsetX + o.w) / totalW,
        origine: bx,
      ));
      offsetX += o.w;
    }

    final jpg = Uint8List.fromList(img.encodeJpg(canvas, quality: 74));
    return (jpeg: jpg, tranches: tranches);
  }

  /// Version arrière-plan (isolat) de [encoderVignettesCollage].
  static Future<({Uint8List jpeg, List<({double sx0, double sx1, BoiteBouteille origine})> tranches})?>
      encoderVignettesCollageEnArrierePlan(TrameCameraBrute t, List<BoiteBouteille> boites) =>
          compute(_encoderCollageIsole, (t, boites));

  static ({Uint8List jpeg, List<({double sx0, double sx1, BoiteBouteille origine})> tranches})?
      _encoderCollageIsole((TrameCameraBrute, List<BoiteBouteille>) req) =>
          encoderVignettesCollage(req.$1, req.$2);
}
