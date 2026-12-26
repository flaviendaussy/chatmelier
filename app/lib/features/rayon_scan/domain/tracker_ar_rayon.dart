import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'rayon_scanne.dart';

/// Une bouteille ancrée dans le repère visuel courant du viseur Loupe AR (V3).
///
/// Ses coordonnées [boiteCourante] peuvent légèrement sortir de `[0..1]` lorsqu'on décale
/// le téléphone, puis revenir à l'écran si l'utilisateur revient sur la zone !
class AncreBouteilleAr {
  final BouteilleEnRayon bouteille;
  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;
  final int zoneId;

  const AncreBouteilleAr({
    required this.bouteille,
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
    required this.zoneId,
  });

  double get largeur => (xmax - xmin).clamp(0.01, 2.0);
  double get hauteur => (ymax - ymin).clamp(0.01, 2.0);
  Offset get centre => Offset((xmin + xmax) / 2, ymin + hauteur * 0.45);

  /// Vrai si le centre de la bouteille est actuellement visible dans le viseur.
  bool get estVisible =>
      centre.dx >= 0.02 && centre.dx <= 0.98 && centre.dy >= 0.04 && centre.dy <= 0.96;

  /// Boîte bornée à `[0..1]` pour les rendus ou la bascule « Figer l'écran » vers V1.
  BoiteBouteille get boiteBornee => BoiteBouteille(
        ymin: ymin.clamp(0.0, 1.0),
        xmin: xmin.clamp(0.0, 1.0),
        ymax: ymax.clamp(0.0, 1.0),
        xmax: xmax.clamp(0.0, 1.0),
      );

  AncreBouteilleAr translater(double dx, double dy, {double echelle = 1.0}) {
    if (echelle == 1.0) {
      return AncreBouteilleAr(
        bouteille: bouteille,
        ymin: ymin + dy,
        xmin: xmin + dx,
        ymax: ymax + dy,
        xmax: xmax + dx,
        zoneId: zoneId,
      );
    }
    double scaleCoord(double v, double delta) => 0.5 + (v - 0.5) * echelle + delta;
    return AncreBouteilleAr(
      bouteille: bouteille,
      ymin: scaleCoord(ymin, dy),
      xmin: scaleCoord(xmin, dx),
      ymax: scaleCoord(ymax, dy),
      xmax: scaleCoord(xmax, dx),
      zoneId: zoneId,
    );
  }
}

/// État temps réel du tracker hybride V3a (Gyroscope 50 Hz + Patchs NCC 15 Hz, 100 % Dart pur).
class EtatSuiviAr {
  final bool suiviValide;
  final int inliers;
  final bool zoneCouranteCouverte;
  final bool estStable;
  final double progressionStabilite;
  final double nettete;
  final List<AncreBouteilleAr> ancres;

  const EtatSuiviAr({
    required this.suiviValide,
    required this.inliers,
    required this.zoneCouranteCouverte,
    required this.estStable,
    required this.progressionStabilite,
    required this.nettete,
    required this.ancres,
  });

  List<AncreBouteilleAr> get ancresVisibles => [for (final a in ancres) if (a.estVisible) a];
}

/// Tracker planaire hybride 100 % Dart pur (`+0 ko` DEX) pour la V3 « Loupe AR Live » :
///
/// 1. **Gyroscope (`50 Hz`, `< 0,1 ms`)** : applique immédiatement les micro-rotations
///    `(ω_x, ω_y)` en déplacement écran `(dx, dy)` pour des bulles fluides à 60 fps ;
/// 2. **Recalage optique par 9 patchs NCC `11×11` (`15 Hz`, `~1–2 ms`)** : corrige toute
///    dérive du gyroscope et suit les translations latérales quand on marche devant le rayon ;
/// 3. **Compensation de latence (`T(t_capture → t_reponse)`)** : cumule le déplacement
///    pendant les `2–4 s` d'appel serveur pour poser les nouvelles bulles exactement sur les
///    bouteilles à leur position *actuelle* ;
/// 4. **Cache spatial & plafond 6 zones** : évite de relire une zone déjà ancrée.
class TrackerArRayon {
  static const int grilleW = 120;
  static const int grilleH = 160;
  static const int maxZonesParSession = 6;
  static const Duration dureeStabiliteRequise = Duration(milliseconds: 400);

  /// Champ de vision approximatif en radians (caméra dorsale grand-angle standard portrait).
  static const double fovHorizontalRad = 0.86; // ~49°
  static const double fovVerticalRad = 1.12; // ~64°

  /// Seuil de rotation brusque (rad/s) au-delà duquel on considère le suivi temporairement perdu.
  static const double seuilMouvementBrusqueRadS = 2.6;
  static const double seuilNetteteAr = 7.0;
  static const int minInliersOptiques = 4;

  Uint8List? _precedente;
  DateTime? _derniereTrame;
  DateTime? _dernierGyro;
  DateTime? _debutStabilite;

  /// Déplacement accumulé par le gyroscope depuis la dernière trame optique (pour centrer NCC).
  double _gyroDxDepuisOptique = 0.0;
  double _gyroDyDepuisOptique = 0.0;

  /// Compensation de latence : déplacement cumulé depuis chaque capture IA encore en vol.
  final Map<int, ({double dx, double dy})> _capturesEnVol = {};
  int _prochaineCaptureId = 1;
  int _zonesAnalysees = 0;

  /// Rectangles de zones déjà lues dans le repère écran courant (translatés avec les ancres).
  final List<({double x0, double y0, double x1, double y1})> _zonesCouvertes = [];
  final List<AncreBouteilleAr> _ancres = [];

  bool _suiviValide = true;
  int _derniersInliers = 9;

  int get zonesAnalysees => _zonesAnalysees;
  bool get plafondAtteint => _zonesAnalysees >= maxZonesParSession;
  List<AncreBouteilleAr> get ancres => List.unmodifiable(_ancres);

  void reinitialiser() {
    _precedente = null;
    _derniereTrame = null;
    _dernierGyro = null;
    _debutStabilite = null;
    _gyroDxDepuisOptique = 0.0;
    _gyroDyDepuisOptique = 0.0;
    _capturesEnVol.clear();
    _zonesCouvertes.clear();
    _ancres.clear();
    _zonesAnalysees = 0;
    _suiviValide = true;
    _derniersInliers = 9;
  }

  /// Échantillonne un plan caméra brut (`YUV420` ou `BGRA8888`) en grille `120×160`.
  static Uint8List echantillonnerGrille(
    Uint8List plan, {
    required int largeur,
    required int hauteur,
    required int bytesPerRow,
    int pixelStride = 1,
    int offsetCanal = 0,
  }) {
    final out = Uint8List(grilleW * grilleH);
    if (largeur <= 0 || hauteur <= 0 || plan.isEmpty) return out;
    final len = plan.length;
    for (var gy = 0; gy < grilleH; gy++) {
      final sy = (gy * hauteur) ~/ grilleH;
      final rowBase = sy * bytesPerRow;
      final dstBase = gy * grilleW;
      for (var gx = 0; gx < grilleW; gx++) {
        final sx = (gx * largeur) ~/ grilleW;
        final idx = rowBase + sx * pixelStride + offsetCanal;
        if (idx >= 0 && idx < len) out[dstBase + gx] = plan[idx];
      }
    }
    return out;
  }

  /// Met à jour les ancres en temps réel (50–60 Hz) depuis le gyroscope (`omegaX` tangage, `omegaY` lacet).
  ///
  /// Retourne `true` si les ancres ont bougé et nécessitent un rafraîchissement visuel.
  bool integrerGyroscope({
    required double omegaX,
    required double omegaY,
    required DateTime maintenant,
  }) {
    final prec = _dernierGyro;
    _dernierGyro = maintenant;
    if (prec == null) return false;
    final dt = maintenant.difference(prec).inMicroseconds / 1e6;
    if (dt <= 0 || dt > 0.25) return false;

    final vitesseAngulaire = math.sqrt(omegaX * omegaX + omegaY * omegaY);
    if (vitesseAngulaire > seuilMouvementBrusqueRadS) {
      _suiviValide = false;
      _debutStabilite = null;
      return true;
    }

    // Pivoter à droite (omegaY < 0 sur téléphone portrait) fait glisser la scène vers la gauche (dx < 0).
    final dx = (omegaY * dt) / fovHorizontalRad;
    final dy = (-omegaX * dt) / fovVerticalRad;

    if (dx.abs() > 0.004 || dy.abs() > 0.004) {
      _debutStabilite = null;
    }
    if (dx.abs() < 0.0004 && dy.abs() < 0.0004) return false;

    _gyroDxDepuisOptique += dx;
    _gyroDyDepuisOptique += dy;
    _appliquerTranslation(dx, dy);
    return true;
  }

  /// Recale le suivi par corrélation optique multi-patchs NCC (`15 Hz`) et évalue la stabilité
  /// (`0,4 s`) pour auto-déclencher la lecture d'une zone non couverte.
  EtatSuiviAr traiterTrameOptique(Uint8List grille, DateTime maintenant) {
    final nettete = calculerNettete(grille);

    var vitesseNorm = 0.0;
    if (_precedente != null && _derniereTrame != null) {
      final dt = maintenant.difference(_derniereTrame!).inMilliseconds / 1000.0;
      if (dt > 0.01 && dt < 1.0) {
        final priorPxX = (_gyroDxDepuisOptique * grilleW).round().clamp(-24, 24);
        final priorPxY = (_gyroDyDepuisOptique * grilleH).round().clamp(-24, 24);
        final match = estimerDecalageNcc(
          _precedente!,
          grille,
          priorDxPx: priorPxX,
          priorDyPx: priorPxY,
        );
        _derniersInliers = match.inliers;

        if (match.inliers >= minInliersOptiques) {
          _suiviValide = true;
          final totalDx = match.dxPx / grilleW;
          final totalDy = match.dyPx / grilleH;
          // Applique la correction optique par rapport au gyroscope :
          // - si le gyroscope est actif (mouvement suivi à 50 Hz), lissage doux (0.62) pour supprimer
          //   tout micro-tremblement visuel ;
          // - sinon (optique pur ou appareil sans gyro), correction complète immédiate.
          final corrDx = totalDx - _gyroDxDepuisOptique;
          final corrDy = totalDy - _gyroDyDepuisOptique;
          final alpha = (_gyroDxDepuisOptique.abs() > 0.0005 || _gyroDyDepuisOptique.abs() > 0.0005) ? 0.62 : 1.0;
          _appliquerTranslation(corrDx * alpha, corrDy * alpha);
          vitesseNorm = math.sqrt(totalDx * totalDx + totalDy * totalDy) / dt;
        } else {
          _suiviValide = false;
          vitesseNorm = 1.0;
        }
      }
    }

    _gyroDxDepuisOptique = 0.0;
    _gyroDyDepuisOptique = 0.0;
    _precedente = grille;
    _derniereTrame = maintenant;

    // Évaluation de la micro-pause nette (0,4 s) pour déclenchement auto.
    final immobileEtNet = _suiviValide && vitesseNorm < 0.075 && nettete >= seuilNetteteAr;
    if (immobileEtNet) {
      _debutStabilite ??= maintenant;
    } else {
      _debutStabilite = null;
    }

    final prog = _debutStabilite == null
        ? 0.0
        : (maintenant.difference(_debutStabilite!).inMilliseconds / dureeStabiliteRequise.inMilliseconds)
            .clamp(0.0, 1.0);

    return EtatSuiviAr(
      suiviValide: _suiviValide,
      inliers: _derniersInliers,
      zoneCouranteCouverte: zoneCentraleDejaCouverte(),
      estStable: prog >= 1.0,
      progressionStabilite: prog,
      nettete: nettete,
      ancres: List.unmodifiable(_ancres),
    );
  }

  /// Enregistre le départ d'une capture IA afin de compenser tout mouvement pendant la latence réseau.
  int demarrerCaptureZone() {
    final id = _prochaineCaptureId++;
    _capturesEnVol[id] = (dx: 0.0, dy: 0.0);
    _debutStabilite = null;
    return id;
  }

  /// Annule une capture en vol (en cas d'erreur réseau ou annulation).
  void annulerCaptureZone(int captureId) {
    _capturesEnVol.remove(captureId);
  }

  /// Intègre les bouteilles lues pour [captureId] en compensant exactement le déplacement
  /// survenu entre `t_capture` et `t_reponse`, puis fusionne les doublons.
  void integrerResultatCapture(int captureId, List<BouteilleEnRayon> nouvelles) {
    final delta = _capturesEnVol.remove(captureId) ?? (dx: 0.0, dy: 0.0);
    _zonesAnalysees++;
    _zonesCouvertes.add((
      x0: 0.12 + delta.dx,
      y0: 0.12 + delta.dy,
      x1: 0.88 + delta.dx,
      y1: 0.88 + delta.dy,
    ));

    for (final b in nouvelles) {
      final box = b.boite;
      if (box == null) continue;
      final cand = AncreBouteilleAr(
        bouteille: b,
        ymin: box.ymin + delta.dy,
        xmin: box.xmin + delta.dx,
        ymax: box.ymax + delta.dy,
        xmax: box.xmax + delta.dx,
        zoneId: captureId,
      );
      final idxExistant = _ancres.indexWhere((a) => _memeAncre(a, cand));
      if (idxExistant == -1) {
        _ancres.add(cand);
      } else {
        // Met à jour la position et conserve le prix/promo le plus riche.
        final ancien = _ancres[idxExistant];
        final garde = (b.vin.bottlePrice != null || b.aUnePromo) ? b : ancien.bouteille;
        _ancres[idxExistant] = AncreBouteilleAr(
          bouteille: garde,
          ymin: cand.ymin,
          xmin: cand.xmin,
          ymax: cand.ymax,
          xmax: cand.xmax,
          zoneId: captureId,
        );
      }
    }
    // Élagage des ancres très loin hors champ (> 2 largeurs d'écran) pour garder la mémoire légère.
    _ancres.removeWhere((a) => a.centre.dx < -2.0 || a.centre.dx > 3.0 || a.centre.dy < -1.5 || a.centre.dy > 2.5);
  }

  /// Vrai si au moins 60 % de la zone centrale `[0.15..0.85]` est déjà couverte par une zone lue.
  bool zoneCentraleDejaCouverte() {
    if (_zonesCouvertes.isEmpty) return false;
    const rx0 = 0.15, ry0 = 0.15, rx1 = 0.85, ry1 = 0.85;
    const aireCible = (rx1 - rx0) * (ry1 - ry0);
    var meilleurRecouvrement = 0.0;
    for (final z in _zonesCouvertes) {
      final ix0 = math.max(rx0, z.x0);
      final iy0 = math.max(ry0, z.y0);
      final ix1 = math.min(rx1, z.x1);
      final iy1 = math.min(ry1, z.y1);
      if (ix1 > ix0 && iy1 > iy0) {
        final frac = ((ix1 - ix0) * (iy1 - iy0)) / aireCible;
        if (frac > meilleurRecouvrement) meilleurRecouvrement = frac;
      }
    }
    return meilleurRecouvrement >= 0.60;
  }

  void _appliquerTranslation(double dx, double dy) {
    if (dx == 0 && dy == 0) return;
    for (var i = 0; i < _ancres.length; i++) {
      _ancres[i] = _ancres[i].translater(dx, dy);
    }
    for (var i = 0; i < _zonesCouvertes.length; i++) {
      final z = _zonesCouvertes[i];
      _zonesCouvertes[i] = (x0: z.x0 + dx, y0: z.y0 + dy, x1: z.x1 + dx, y1: z.y1 + dy);
    }
    for (final id in _capturesEnVol.keys.toList()) {
      final c = _capturesEnVol[id]!;
      _capturesEnVol[id] = (dx: c.dx + dx, dy: c.dy + dy);
    }
  }

  static bool _memeAncre(AncreBouteilleAr a, AncreBouteilleAr b) {
    final dx = (a.centre.dx - b.centre.dx).abs();
    final dy = (a.centre.dy - b.centre.dy).abs();
    if (dx <= 0.08 && dy <= 0.10) return true;
    final sameName = a.bouteille.vin.name.toLowerCase().trim() == b.bouteille.vin.name.toLowerCase().trim();
    return sameName && dx <= 0.20 && dy <= 0.14;
  }

  /// Netteté spatiale moyenne sur la grille `120×160`.
  static double calculerNettete(Uint8List grille) {
    if (grille.length < grilleW * grilleH) return 0.0;
    var somme = 0;
    var compte = 0;
    for (var r = 8; r < grilleH - 8; r += 2) {
      final base = r * grilleW;
      final suiv = (r + 1) * grilleW;
      for (var c = 8; c < grilleW - 8; c += 2) {
        final v = grille[base + c];
        somme += (grille[base + c + 1] - v).abs() + (grille[suiv + c] - v).abs();
        compte++;
      }
    }
    return compte > 0 ? somme / compte : 0.0;
  }

  /// Suit 9 patchs `11×11` (3×3) entre [g1] et [g2] autour du prior gyroscopique, avec filtrage
  /// médian des outliers (RANSAC simplifié ultra-rapide, ~1–2 ms en Dart AOT).
  static ({double dxPx, double dyPx, int inliers}) estimerDecalageNcc(
    Uint8List g1,
    Uint8List g2, {
    int priorDxPx = 0,
    int priorDyPx = 0,
    int rayonRechercheX = 12,
    int rayonRechercheY = 8,
  }) {
    if (g1.length < grilleW * grilleH || g2.length < grilleW * grilleH) {
      return (dxPx: 0.0, dyPx: 0.0, inliers: 0);
    }
    const half = 5;
    const cols = [32, 60, 88];
    const rows = [42, 80, 118];
    final candidats = <({int dx, int dy, double ncc})>[];

    for (final cy in rows) {
      for (final cx in cols) {
        final m = _suivreUnPatch(
          g1,
          g2,
          cx: cx,
          cy: cy,
          half: half,
          priorDx: priorDxPx,
          priorDy: priorDyPx,
          rx: rayonRechercheX,
          ry: rayonRechercheY,
        );
        if (m.ncc >= 0.65) candidats.add(m);
      }
    }

    if (candidats.isEmpty) return (dxPx: priorDxPx.toDouble(), dyPx: priorDyPx.toDouble(), inliers: 0);

    final dxs = [for (final c in candidats) c.dx]..sort();
    final dys = [for (final c in candidats) c.dy]..sort();
    final medX = dxs[dxs.length ~/ 2];
    final medY = dys[dys.length ~/ 2];

    // Garde uniquement les inliers cohérents à ±3 px autour de la médiane.
    final inliers = [
      for (final c in candidats)
        if ((c.dx - medX).abs() <= 3 && (c.dy - medY).abs() <= 3) c,
    ];
    if (inliers.isEmpty) {
      return (dxPx: medX.toDouble(), dyPx: medY.toDouble(), inliers: 1);
    }
    final avgX = inliers.fold<int>(0, (s, c) => s + c.dx) / inliers.length;
    final avgY = inliers.fold<int>(0, (s, c) => s + c.dy) / inliers.length;
    return (dxPx: avgX, dyPx: avgY, inliers: inliers.length);
  }

  static ({int dx, int dy, double ncc}) _suivreUnPatch(
    Uint8List g1,
    Uint8List g2, {
    required int cx,
    required int cy,
    required int half,
    required int priorDx,
    required int priorDy,
    required int rx,
    required int ry,
  }) {
    final cote = half * 2 + 1;
    final n = cote * cote;
    final tmpl = Float64List(n);
    var sumT = 0.0;
    var k = 0;
    for (var dy = -half; dy <= half; dy++) {
      final row = (cy + dy) * grilleW;
      for (var dx = -half; dx <= half; dx++) {
        final v = g1[row + cx + dx].toDouble();
        tmpl[k++] = v;
        sumT += v;
      }
    }
    final meanT = sumT / n;
    var normT2 = 0.0;
    for (var i = 0; i < n; i++) {
      final d = tmpl[i] - meanT;
      tmpl[i] = d;
      normT2 += d * d;
    }
    if (normT2 < 200.0) return (dx: priorDx, dy: priorDy, ncc: 0.0); // zone uniforme sans texture
    final normT = math.sqrt(normT2);

    double scoreA(int sx, int sy) {
      if (cx + sx - half < 0 || cx + sx + half >= grilleW || cy + sy - half < 0 || cy + sy + half >= grilleH) {
        return -2.0;
      }
      var sumS = 0.0;
      var dot = 0.0;
      var sumS2 = 0.0;
      var idx = 0;
      for (var dy = -half; dy <= half; dy++) {
        final row = (cy + sy + dy) * grilleW + (cx + sx);
        for (var dx = -half; dx <= half; dx++) {
          final v = g2[row + dx].toDouble();
          sumS += v;
          sumS2 += v * v;
          dot += tmpl[idx++] * v;
        }
      }
      final varS = sumS2 - (sumS * sumS) / n;
      if (varS < 200.0) return -2.0;
      return dot / (normT * math.sqrt(varS));
    }

    var bestNcc = -2.0;
    var bestDx = priorDx;
    var bestDy = priorDy;
    // Passe grossière pas de 2 px autour du prior gyroscopique.
    for (var sy = priorDy - ry; sy <= priorDy + ry; sy += 2) {
      for (var sx = priorDx - rx; sx <= priorDx + rx; sx += 2) {
        final sc = scoreA(sx, sy);
        if (sc > bestNcc) {
          bestNcc = sc;
          bestDx = sx;
          bestDy = sy;
        }
      }
    }
    // Raffinement ±1 px autour du pic.
    final bx = bestDx;
    final by = bestDy;
    for (var sy = by - 1; sy <= by + 1; sy++) {
      for (var sx = bx - 1; sx <= bx + 1; sx++) {
        final sc = scoreA(sx, sy);
        if (sc > bestNcc) {
          bestNcc = sc;
          bestDx = sx;
          bestDy = sy;
        }
      }
    }
    return (dx: bestDx, dy: bestDy, ncc: bestNcc);
  }
}
