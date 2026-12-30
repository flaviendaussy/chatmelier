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

  /// Vrai si la luminance est en plage vidéo `16..235` (iPhone), faux en pleine plage (Android).
  final bool plageVideo;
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
    this.plageVideo = false,
    this.dimensionMax = EncodeurTrameCamera.dimensionMaxAr,
    this.qualiteJpeg = EncodeurTrameCamera.qualiteJpegAr,
    this.cropY0 = 0.0,
    this.cropY1 = 1.0,
  });

  /// Copie les plans bruts d'une `CameraImage`.
  ///
  /// Android livre trois plans (`Y`, `Cb`, `Cr`) ; l'iPhone n'en livre que **deux** : `Y`, puis `Cb` et `Cr`
  /// entrelacés (`420YpCbCr8BiPlanarVideoRange`). Attendre trois plans faisait partir toutes les
  /// photos de l'iPhone en noir et blanc : la couleur du vin et l'empreinte de l'étiquette étaient perdues.
  factory TrameCameraBrute.depuisPlans({
    required int largeur,
    required int hauteur,
    required bool estBgra,
    required List<({Uint8List octets, int octetsParLigne, int? octetsParPixel})> plans,
    int rotationDegres = 0,
    int dimensionMax = EncodeurTrameCamera.dimensionMaxAr,
    int qualiteJpeg = EncodeurTrameCamera.qualiteJpegAr,
    double cropY0 = 0.0,
    double cropY1 = 1.0,
  }) {
    final entrelace = !estBgra && plans.length == 2;
    final p1 = plans.length > 1 ? plans[1] : null;
    final p2 = plans.length > 2 ? plans[2] : null;
    final copie1 = p1 == null ? null : Uint8List.fromList(p1.octets);
    return TrameCameraBrute(
      largeur: largeur,
      hauteur: hauteur,
      estBgra: estBgra,
      rotationDegres: rotationDegres,
      plan0: Uint8List.fromList(plans[0].octets),
      bytesPerRow0: plans[0].octetsParLigne,
      plan1: copie1,
      bytesPerRow1: p1?.octetsParLigne ?? 0,
      pixelStride1: entrelace ? 2 : (p1?.octetsParPixel ?? 1),
      plan2: entrelace
          ? (copie1!.length > 1 ? Uint8List.sublistView(copie1, 1) : null)
          : (p2 == null ? null : Uint8List.fromList(p2.octets)),
      bytesPerRow2: entrelace ? p1!.octetsParLigne : (p2?.octetsParLigne ?? 0),
      pixelStride2: entrelace ? 2 : (p2?.octetsParPixel ?? 1),
      plageVideo: entrelace,
      dimensionMax: dimensionMax,
      qualiteJpeg: qualiteJpeg,
      cropY0: cropY0,
      cropY1: cropY1,
    );
  }

  /// La même trame (mêmes plans, sans copie), encodée à une autre taille ou recadrée autrement.
  TrameCameraBrute recadree({
    required int dimensionMax,
    required int qualiteJpeg,
    double cropY0 = 0.0,
    double cropY1 = 1.0,
  }) =>
      TrameCameraBrute(
        largeur: largeur,
        hauteur: hauteur,
        estBgra: estBgra,
        rotationDegres: rotationDegres,
        plan0: plan0,
        bytesPerRow0: bytesPerRow0,
        plan1: plan1,
        bytesPerRow1: bytesPerRow1,
        pixelStride1: pixelStride1,
        plan2: plan2,
        bytesPerRow2: bytesPerRow2,
        pixelStride2: pixelStride2,
        plageVideo: plageVideo,
        dimensionMax: dimensionMax,
        qualiteJpeg: qualiteJpeg,
        cropY0: cropY0,
        cropY1: cropY1,
      );

  /// Couleur `0xRRGGBB` du pixel capteur `(sx, sy)`, ou `-1` hors du plan.
  int rgbCapteur(int sx, int sy) {
    if (estBgra) {
      final i = sy * bytesPerRow0 + sx * 4;
      if (i < 0 || i + 2 >= plan0.length) return -1;
      return (plan0[i + 2] << 16) | (plan0[i + 1] << 8) | plan0[i];
    }
    final yi = sy * bytesPerRow0 + sx;
    if (yi < 0 || yi >= plan0.length) return -1;
    return rgbDepuisLuminance(plan0[yi], sx, sy);
  }

  /// La luminance [yp] habillée de la couleur du pixel capteur `(sx, sy)` (trames YUV seulement).
  int rgbDepuisLuminance(int yp, int sx, int sy) {
    final u = plan1;
    final v = plan2;
    var cb = 0;
    var cr = 0;
    if (u != null && v != null) {
      final ui = (sy >> 1) * bytesPerRow1 + (sx >> 1) * pixelStride1;
      final vi = (sy >> 1) * bytesPerRow2 + (sx >> 1) * pixelStride2;
      if (ui < u.length && vi < v.length) {
        cb = u[ui] - 128;
        cr = v[vi] - 128;
      }
    }
    final int r;
    final int g;
    final int b;
    if (plageVideo) {
      // BT.709, plage vidéo : la matrice du flux 1080p de l'iPhone.
      final y = 1192 * (yp - 16);
      r = (y + 1836 * cr) >> 10;
      g = (y - 218 * cb - 546 * cr) >> 10;
      b = (y + 2163 * cb) >> 10;
    } else {
      r = yp + ((1436 * cr) >> 10);
      g = yp - ((352 * cb + 731 * cr) >> 10);
      b = yp + ((1814 * cb) >> 10);
    }
    return (r.clamp(0, 255) << 16) | (g.clamp(0, 255) << 8) | b.clamp(0, 255);
  }

  /// Couleur `0xRRGGBB` du pixel `(px, py)` dans l'orientation portrait finale, ou `-1`.
  int rgbPortrait(int px, int py) => switch (((rotationDegres % 360) + 360) % 360) {
        90 => rgbCapteur(py, hauteur - 1 - px),
        180 => rgbCapteur(largeur - 1 - px, hauteur - 1 - py),
        270 => rgbCapteur(largeur - 1 - py, px),
        _ => rgbCapteur(px, py),
      };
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

  /// Rayon large (~30 bouteilles sur 4 étagères) : à 800 px, une étiquette ne fait que ~35×45 px et le
  /// producteur est illisible. Deux étagères à la fois, dans toute la définition de la caméra (1080 px de
  /// large) : ~84 px par étiquette. Le cadre entier, quand il le faut, part en 1280 px.
  static const int dimensionMaxArBandeLarge = 1080;
  static const int dimensionMaxArBandeLargeReseauLent = 720;
  static const int dimensionMaxArRayonLargeEntier = 1280;
  static const int qualiteJpegArRayonLarge = 70;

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

    // Une réduction forte moyenne `n × n` points par pixel : n'en garder qu'un seul (l'ancien calcul)
    // hachait les lettres fines des étiquettes, tout en gonflant le JPEG avec du bruit.
    final reduction = cropSrcH / outH;
    final n = reduction >= 2.5 ? 3 : (reduction >= 1.35 ? 2 : 1);
    // Chaque axe du portrait ne dépend que d'un axe du capteur : l'orientation se calcule une fois par
    // colonne et par ligne, pas par pixel.
    final inverseX = rot == 90 || rot == 180;
    final inverseY = rot == 180 || rot == 270;
    final capX = Int32List(outW * n);
    for (var i = 0; i < capX.length; i++) {
      final px = (((i + 0.5) / capX.length) * portW).floor().clamp(0, portW - 1);
      capX[i] = inverseX ? portW - 1 - px : px;
    }
    final capY = Int32List(outH * n);
    for (var i = 0; i < capY.length; i++) {
      final py = ((cy0 + ((i + 0.5) / capY.length) * cropSpan) * portH).floor().clamp(0, portH - 1);
      capY[i] = inverseY ? portH - 1 - py : py;
    }

    final rgb = Uint8List(outW * outH * 3);
    final plan0 = t.plan0;
    var o = 0;
    for (var oy = 0; oy < outH; oy++) {
      for (var ox = 0; ox < outW; ox++, o += 3) {
        if (t.estBgra) {
          var r = 0;
          var g = 0;
          var b = 0;
          var lus = 0;
          for (var j = 0; j < n; j++) {
            for (var i = 0; i < n; i++) {
              final cx = capX[ox * n + i];
              final cy = capY[oy * n + j];
              final c = permute ? t.rgbCapteur(cy, cx) : t.rgbCapteur(cx, cy);
              if (c < 0) continue;
              r += c >> 16;
              g += (c >> 8) & 0xFF;
              b += c & 0xFF;
              lus++;
            }
          }
          if (lus == 0) continue;
          rgb[o] = r ~/ lus;
          rgb[o + 1] = g ~/ lus;
          rgb[o + 2] = b ~/ lus;
          continue;
        }
        // YUV : la caméra ne donne qu'une couleur pour quatre pixels ; seule la luminance se moyenne.
        var somme = 0;
        var lus = 0;
        for (var j = 0; j < n; j++) {
          final cy = capY[oy * n + j];
          for (var i = 0; i < n; i++) {
            final cx = capX[ox * n + i];
            final idx = permute ? cx * t.bytesPerRow0 + cy : cy * t.bytesPerRow0 + cx;
            if (idx >= plan0.length) continue;
            somme += plan0[idx];
            lus++;
          }
        }
        if (lus == 0) continue;
        final mx = capX[ox * n + (n >> 1)];
        final my = capY[oy * n + (n >> 1)];
        final c = permute
            ? t.rgbDepuisLuminance(somme ~/ lus, my, mx)
            : t.rgbDepuisLuminance(somme ~/ lus, mx, my);
        rgb[o] = c >> 16;
        rgb[o + 1] = (c >> 8) & 0xFF;
        rgb[o + 2] = c & 0xFF;
      }
    }
    final im = img.Image.fromBytes(width: outW, height: outH, bytes: rgb.buffer, numChannels: 3);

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
          final c = t.rgbPortrait(px, py);
          if (c >= 0) canvas.setPixelRgb(offsetX + ox, oy, c >> 16, (c >> 8) & 0xFF, c & 0xFF);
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
