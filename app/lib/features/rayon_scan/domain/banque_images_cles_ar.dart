import 'dart:math' as math;
import 'dart:typed_data';

import 'tracker_ar_rayon.dart';

/// Ancre compacte mémorisée dans le repère d'une image-clé SLAM (`[0..1]`).
class AncreImageCleAr {
  final String vinId;
  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;

  const AncreImageCleAr({
    required this.vinId,
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
  });
}

/// Image-clé basse résolution (`30×40` floats normalisés L2, ~4,8 Ko) associée aux ancres visibles.
class ImageCleRayonAr {
  final int id;
  final Float32List signature;
  final List<AncreImageCleAr> ancres;
  final DateTime creeLe;

  const ImageCleRayonAr({
    required this.id,
    required this.signature,
    required this.ancres,
    required this.creeLe,
  });
}

/// Résultat d'une fermeture de boucle Visual SLAM (relocalisation instantanée `< 2 ms`, `0 €`).
class ResultatLoopClosureAr {
  final ImageCleRayonAr imageCle;
  final double dx;
  final double dy;
  final double zncc;

  const ResultatLoopClosureAr({
    required this.imageCle,
    required this.dx,
    required this.dy,
    required this.zncc,
  });
}

/// Banque d'images-clés Visual SLAM 100 % Dart pur pour la Loupe AR supermarché :
/// - Mémorise jusqu'à 16 étagères scannées (~77 Ko RAM au total) ;
/// - Si l'utilisateur baisse le téléphone, laisse passer quelqu'un ou revient du Meuble Virtuel,
///   re-verrouille en `< 2 ms` toutes les bouteilles de l'image-clé retrouvée (`ZNCC >= 0,78`).
class BanqueImagesClesAr {
  static const int sigW = 30;
  static const int sigH = 40;
  static const int sigLen = sigW * sigH;
  static const int maxImagesCles = 16;
  static const double seuilLoopClosureZncc = 0.78;
  static const double seuilDeduplicationDot = 0.90;

  final List<ImageCleRayonAr> _cles = [];
  int _prochainId = 1;

  int get taille => _cles.length;

  void reinitialiser() {
    _cles.clear();
    _prochainId = 1;
  }

  /// Construit une signature `30×40` moyennée par blocs `4×4`, centrée et normalisée L2
  /// depuis une grille luminance `120×160`. Retourne `null` sur une scène uniforme.
  static Float32List? construireSignature(
    Uint8List grille, {
    int largeur = TrackerArRayon.grilleW,
    int hauteur = TrackerArRayon.grilleH,
  }) {
    if (grille.length < largeur * hauteur || largeur < sigW || hauteur < sigH) return null;
    final blocW = largeur / sigW;
    final blocH = hauteur / sigH;
    final sig = Float32List(sigLen);

    var somme = 0.0;
    for (var sy = 0; sy < sigH; sy++) {
      final y0 = (sy * blocH).floor();
      final y1 = math.min(hauteur, ((sy + 1) * blocH).ceil());
      for (var sx = 0; sx < sigW; sx++) {
        final x0 = (sx * blocW).floor();
        final x1 = math.min(largeur, ((sx + 1) * blocW).ceil());
        var acc = 0;
        var nb = 0;
        for (var y = y0; y < y1; y++) {
          final row = y * largeur;
          for (var x = x0; x < x1; x++) {
            acc += grille[row + x];
            nb++;
          }
        }
        final v = nb > 0 ? acc / nb : 0.0;
        sig[sy * sigW + sx] = v;
        somme += v;
      }
    }

    final moyenne = somme / sigLen;
    var normSq = 0.0;
    for (var i = 0; i < sigLen; i++) {
      final c = sig[i] - moyenne;
      sig[i] = c;
      normSq += c * c;
    }
    if (normSq < 400.0) return null; // mur / sol uniforme sans texture
    final inv = 1.0 / math.sqrt(normSq);
    for (var i = 0; i < sigLen; i++) {
      sig[i] = (sig[i] * inv).toDouble();
    }
    return sig;
  }

  /// Enregistre ou met à jour une image-clé pour la zone actuellement visible.
  void enregistrerImageCle(
    Uint8List grille120x160,
    List<AncreBouteilleAr> ancres,
    DateTime maintenant,
  ) {
    final visibles = [
      for (final a in ancres)
        if (a.estVisible)
          AncreImageCleAr(
            vinId: a.bouteille.vin.id,
            ymin: a.ymin,
            xmin: a.xmin,
            ymax: a.ymax,
            xmax: a.xmax,
          ),
    ];
    if (visibles.isEmpty) return;

    final sig = construireSignature(grille120x160);
    if (sig == null) return;

    // Évite les doublons quasi identiques : met à jour la clé existante la plus proche.
    for (var i = 0; i < _cles.length; i++) {
      final exist = _cles[i];
      var dot = 0.0;
      for (var k = 0; k < sigLen; k++) {
        dot += sig[k] * exist.signature[k];
      }
      if (dot >= seuilDeduplicationDot) {
        _cles[i] = ImageCleRayonAr(
          id: exist.id,
          signature: sig,
          ancres: visibles,
          creeLe: maintenant,
        );
        return;
      }
    }

    _cles.add(ImageCleRayonAr(
      id: _prochainId++,
      signature: sig,
      ancres: visibles,
      creeLe: maintenant,
    ));

    if (_cles.length > maxImagesCles) {
      var oldestIdx = 0;
      for (var i = 1; i < _cles.length; i++) {
        if (_cles[i].creeLe.isBefore(_cles[oldestIdx].creeLe)) {
          oldestIdx = i;
        }
      }
      _cles.removeAt(oldestIdx);
    }
  }

  /// Cherche la meilleure image-clé correspondant à [grille120x160] avec décalage 2D grossier→fin.
  ResultatLoopClosureAr? relocaliser(Uint8List grille120x160) {
    if (_cles.isEmpty) return null;
    final cur = construireSignature(grille120x160);
    if (cur == null) return null;

    ImageCleRayonAr? meilleureCle;
    var bestZncc = -1.0;
    var bestDx = 0;
    var bestDy = 0;

    for (var i = _cles.length - 1; i >= 0; i--) {
      final cle = _cles[i];
      final ref = cle.signature;

      // Passe grossière : dx ∈ [-8..8] pas 2, dy ∈ [-6..6] pas 2.
      var cBest = -1.0;
      var cDx = 0;
      var cDy = 0;
      for (var dy = -6; dy <= 6; dy += 2) {
        for (var dx = -8; dx <= 8; dx += 2) {
          final z = _znccDecale(ref, cur, dx, dy);
          if (z > cBest) {
            cBest = z;
            cDx = dx;
            cDy = dy;
          }
        }
      }

      // Raffinement ±1 autour du pic.
      final bx = cDx;
      final by = cDy;
      for (var dy = by - 1; dy <= by + 1; dy++) {
        for (var dx = bx - 1; dx <= bx + 1; dx++) {
          final z = _znccDecale(ref, cur, dx, dy);
          if (z > cBest) {
            cBest = z;
            cDx = dx;
            cDy = dy;
          }
        }
      }

      if (cBest > bestZncc) {
        bestZncc = cBest;
        bestDx = cDx;
        bestDy = cDy;
        meilleureCle = cle;
      }
    }

    if (meilleureCle == null || bestZncc < seuilLoopClosureZncc) return null;
    return ResultatLoopClosureAr(
      imageCle: meilleureCle,
      dx: bestDx / sigW,
      dy: bestDy / sigH,
      zncc: bestZncc,
    );
  }

  /// ZNCC sur la zone de recouvrement `>= 60 %` entre [ref] et [cur] décalée de `(dx, dy)`
  /// (où un point `(x, y)` de [ref] se retrouve en `(x + dx, y + dy)` dans [cur]).
  static double _znccDecale(Float32List ref, Float32List cur, int dx, int dy) {
    final x0 = math.max(0, -dx);
    final x1 = math.min(sigW, sigW - dx);
    final y0 = math.max(0, -dy);
    final y1 = math.min(sigH, sigH - dy);
    if (x1 <= x0 || y1 <= y0) return -1.0;

    final n = (x1 - x0) * (y1 - y0);
    if (n < (sigLen * 0.60).round()) return -1.0;

    var sumR = 0.0;
    var sumC = 0.0;
    for (var y = y0; y < y1; y++) {
      final rowR = y * sigW;
      final rowC = (y + dy) * sigW + dx;
      for (var x = x0; x < x1; x++) {
        sumR += ref[rowR + x];
        sumC += cur[rowC + x];
      }
    }
    final meanR = sumR / n;
    final meanC = sumC / n;

    var num = 0.0;
    var varR = 0.0;
    var varC = 0.0;
    for (var y = y0; y < y1; y++) {
      final rowR = y * sigW;
      final rowC = (y + dy) * sigW + dx;
      for (var x = x0; x < x1; x++) {
        final dr = ref[rowR + x] - meanR;
        final dc = cur[rowC + x] - meanC;
        num += dr * dc;
        varR += dr * dr;
        varC += dc * dc;
      }
    }
    final den = math.sqrt(varR * varC);
    if (den < 1e-6) return -1.0;
    return num / den;
  }
}
