import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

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
  });
}

/// Encodeur 100 % Dart pur (`+0 ko` DEX) qui transforme directement une trame caméra en RAM
/// en JPEG orienté `1024 px` dans un isolat — **sans jamais couper `startImageStream` ni
/// appeler `takePicture()`** en mode V3 Loupe AR Live (0 coupure vidéo, -1,5 s par zone).
class EncodeurTrameCamera {
  EncodeurTrameCamera._();

  /// 800 px / q=72 : ~55 Ko sur 4G magasin (~3× plus rapide à envoyer et décoder, étiquettes nettes).
  static const int dimensionMaxAr = 800;
  static const int qualiteJpegAr = 72;

  /// Encode [trame] hors du fil principal (retourne `null` si le format n'est pas exploitable).
  static Future<Uint8List?> encoderJpegEnArrierePlan(TrameCameraBrute trame) =>
      compute(encoderJpegSynchrone, trame);

  /// Version synchrone (testable en unitaire sans isolat).
  static Uint8List? encoderJpegSynchrone(TrameCameraBrute t) {
    if (t.largeur <= 0 || t.hauteur <= 0 || t.plan0.isEmpty) return null;

    // Échantillonnage direct à la taille cible pendant le décodage couleur :
    // évite de décoder 12 MP puis de redimensionner -> ~6× plus rapide en Dart pur !
    final maxSrc = math.max(t.largeur, t.hauteur);
    final dimCible = t.dimensionMax.clamp(160, 1440);
    final echelle = maxSrc > dimCible ? (dimCible / maxSrc) : 1.0;
    final outW = math.max(1, (t.largeur * echelle).round());
    final outH = math.max(1, (t.hauteur * echelle).round());

    final im = img.Image(width: outW, height: outH);

    if (t.estBgra) {
      final len = t.plan0.length;
      for (var y = 0; y < outH; y++) {
        final sy = (y * t.hauteur) ~/ outH;
        final rowBase = sy * t.bytesPerRow0;
        for (var x = 0; x < outW; x++) {
          final sx = (x * t.largeur) ~/ outW;
          final idx = rowBase + sx * 4;
          if (idx + 2 < len) {
            final b = t.plan0[idx];
            final g = t.plan0[idx + 1];
            final r = t.plan0[idx + 2];
            im.setPixelRgb(x, y, r, g, b);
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

      for (var y = 0; y < outH; y++) {
        final sy = (y * t.hauteur) ~/ outH;
        final yRow = sy * t.bytesPerRow0;
        final uvY = sy >> 1;
        final uRow = uvY * t.bytesPerRow1;
        final vRow = uvY * t.bytesPerRow2;
        for (var x = 0; x < outW; x++) {
          final sx = (x * t.largeur) ~/ outW;
          final yIdx = yRow + sx;
          if (yIdx >= yLen) continue;
          final yp = t.plan0[yIdx];
          if (!hasUv) {
            im.setPixelRgb(x, y, yp, yp, yp);
            continue;
          }
          final uvX = sx >> 1;
          final uIdx = uRow + uvX * t.pixelStride1;
          final vIdx = vRow + uvX * t.pixelStride2;
          if (uIdx >= uLen || vIdx >= vLen) {
            im.setPixelRgb(x, y, yp, yp, yp);
            continue;
          }
          final up = uPlan[uIdx] - 128;
          final vp = vPlan[vIdx] - 128;
          final r = (yp + ((1436 * vp) >> 10)).clamp(0, 255);
          final g = (yp - ((352 * up + 731 * vp) >> 10)).clamp(0, 255);
          final b = (yp + ((1814 * up) >> 10)).clamp(0, 255);
          im.setPixelRgb(x, y, r, g, b);
        }
      }
    }

    final rot = ((t.rotationDegres % 360) + 360) % 360;
    final oriente = switch (rot) {
      90 => img.copyRotate(im, angle: 90),
      180 => img.copyRotate(im, angle: 180),
      270 => img.copyRotate(im, angle: 270),
      _ => im,
    };

    return Uint8List.fromList(img.encodeJpg(oriente, quality: t.qualiteJpeg.clamp(45, 92)));
  }
}
