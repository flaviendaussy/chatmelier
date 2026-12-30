import 'dart:math' as math;

import 'detecteur_contours_bouteilles.dart';

/// Piste persistante d'une bouteille suivie sur plusieurs trames (style ByteTrack 2 passes).
class PisteBouteilleAr {
  final int id;
  final double xmin;
  final double ymin;
  final double xmax;
  final double ymax;
  final double labelYmin;
  final double labelYmax;
  final double confiance;
  final bool estNeurale;
  final int hits;
  final int framesManquees;

  const PisteBouteilleAr({
    required this.id,
    required this.xmin,
    required this.ymin,
    required this.xmax,
    required this.ymax,
    required this.labelYmin,
    required this.labelYmax,
    required this.confiance,
    required this.estNeurale,
    required this.hits,
    required this.framesManquees,
  });

  double get largeur => (xmax - xmin).clamp(0.01, 2.0);
  double get hauteur => (ymax - ymin).clamp(0.01, 2.0);

  ContourBouteilleDetecte versContour() => ContourBouteilleDetecte(
        xmin: xmin.clamp(0.0, 1.0),
        ymin: ymin.clamp(0.0, 1.0),
        xmax: xmax.clamp(0.0, 1.0),
        ymax: ymax.clamp(0.0, 1.0),
        labelYmin: labelYmin.clamp(0.0, 1.0),
        labelYmax: labelYmax.clamp(0.0, 1.0),
        confiance: confiance.clamp(0.0, 1.0),
        estNeural: estNeurale,
      );

  PisteBouteilleAr copyWith({
    double? xmin,
    double? ymin,
    double? xmax,
    double? ymax,
    double? labelYmin,
    double? labelYmax,
    double? confiance,
    bool? estNeurale,
    int? hits,
    int? framesManquees,
  }) =>
      PisteBouteilleAr(
        id: id,
        xmin: xmin ?? this.xmin,
        ymin: ymin ?? this.ymin,
        xmax: xmax ?? this.xmax,
        ymax: ymax ?? this.ymax,
        labelYmin: labelYmin ?? this.labelYmin,
        labelYmax: labelYmax ?? this.labelYmax,
        confiance: confiance ?? this.confiance,
        estNeurale: estNeurale ?? this.estNeurale,
        hits: hits ?? this.hits,
        framesManquees: framesManquees ?? this.framesManquees,
      );
}

/// Suiveur multi-trames 100 % Dart pur inspiré de **ByteTrack** (association en 2 passes haute + basse
/// confiance par IoU décroissant, lissage EMA, prédiction par mouvement caméra et vieillissement).
class SuiveurBoitesBouteillesAr {
  static const double seuilHauteConfiance = 0.42;
  static const double seuilBasseConfiance = 0.24;
  static const double seuilCreationNeurale = 0.28;
  static const double seuilIouPasse1 = 0.28;
  static const double seuilIouPasse2 = 0.22;
  static const int maxPistes = 40;
  static const int maxContoursConfirmes = 24;

  final List<PisteBouteilleAr> _pistes = [];
  int _prochainId = 1;

  List<PisteBouteilleAr> get pistes => List.unmodifiable(_pistes);

  void reinitialiser() {
    _pistes.clear();
    _prochainId = 1;
  }

  /// Propage les boîtes suivies avec le mouvement caméra (gyro/NCC/zoom) et élague celles hors cadre.
  void predireMouvement(
    double dx,
    double dy, {
    double echelle = 1.0,
    double rotationRad = 0.0,
  }) {
    if (_pistes.isEmpty) return;
    final s = (echelle - 1.0).abs() < 0.002 ? 1.0 : echelle.clamp(0.35, 3.0);
    final r = rotationRad.abs() < 0.0015 ? 0.0 : rotationRad;
    if (dx == 0.0 && dy == 0.0 && s == 1.0 && r == 0.0) return;

    final ca = r != 0.0 ? math.cos(r) : 1.0;
    final sa = r != 0.0 ? math.sin(r) : 0.0;

    for (var i = _pistes.length - 1; i >= 0; i--) {
      final p = _pistes[i];
      var x0 = p.xmin;
      var x1 = p.xmax;
      var y0 = p.ymin;
      var y1 = p.ymax;
      var ly0 = p.labelYmin;
      var ly1 = p.labelYmax;

      if (r != 0.0) {
        final cx = (x0 + x1) * 0.5;
        final cy = (y0 + y1) * 0.5;
        final vx = cx - 0.5;
        final vy = cy - 0.5;
        final rcx = 0.5 + vx * ca - vy * sa;
        final rcy = 0.5 + vx * sa + vy * ca;
        final hw = (x1 - x0) * 0.5;
        final hh = (y1 - y0) * 0.5;
        final dyRot = rcy - cy;
        x0 = rcx - hw;
        x1 = rcx + hw;
        y0 = rcy - hh;
        y1 = rcy + hh;
        ly0 += dyRot;
        ly1 += dyRot;
      }

      if (s == 1.0) {
        x0 += dx;
        x1 += dx;
        y0 += dy;
        y1 += dy;
        ly0 += dy;
        ly1 += dy;
      } else {
        double sc(double v, double delta) => 0.5 + (v - 0.5) * s + delta;
        x0 = sc(x0, dx);
        x1 = sc(x1, dx);
        y0 = sc(y0, dy);
        y1 = sc(y1, dy);
        ly0 = sc(ly0, dy);
        ly1 = sc(ly1, dy);
      }

      // Élague toute piste entièrement sortie de l'écran.
      if (x1 < -0.15 || x0 > 1.15 || y1 < -0.15 || y0 > 1.15 || (x1 - x0) < 0.015 || (y1 - y0) < 0.04) {
        _pistes.removeAt(i);
        continue;
      }

      _pistes[i] = p.copyWith(
        xmin: x0,
        ymin: y0,
        xmax: x1,
        ymax: y1,
        labelYmin: ly0,
        labelYmax: ly1,
      );
    }
  }

  /// Fusionne une nouvelle série de détections (neurales ou heuristiques) via ByteTrack 2 passes.
  void fusionnerDetections(
    List<ContourBouteilleDetecte> detections, {
    required bool sourceNeurale,
  }) {
    final haute = <ContourBouteilleDetecte>[];
    final basse = <ContourBouteilleDetecte>[];
    for (final d in detections) {
      if (d.confiance >= seuilHauteConfiance) {
        haute.add(d);
      } else if (d.confiance >= seuilBasseConfiance) {
        basse.add(d);
      }
    }

    final pistesAppariees = <int>{};
    final hauteAppariees = <int>{};
    final alpha = sourceNeurale ? 0.58 : 0.35;

    // Passe 1 : détections haute confiance → toutes les pistes existantes (IoU ≥ 0,28).
    final paires1 = <({int pisteIdx, int detIdx, double iou})>[];
    for (var pi = 0; pi < _pistes.length; pi++) {
      for (var di = 0; di < haute.length; di++) {
        final iou = _iouPisteContour(_pistes[pi], haute[di]);
        if (iou >= seuilIouPasse1) {
          paires1.add((pisteIdx: pi, detIdx: di, iou: iou));
        }
      }
    }
    paires1.sort((a, b) => b.iou.compareTo(a.iou));
    for (final pair in paires1) {
      if (pistesAppariees.contains(pair.pisteIdx) || hauteAppariees.contains(pair.detIdx)) continue;
      pistesAppariees.add(pair.pisteIdx);
      hauteAppariees.add(pair.detIdx);
      _mettreAJourPiste(pair.pisteIdx, haute[pair.detIdx], alpha: alpha, sourceNeurale: sourceNeurale);
    }

    // Passe 2 : détections moyenne confiance → pistes non encore appariées (anti-clignotement).
    final paires2 = <({int pisteIdx, int detIdx, double iou})>[];
    final basseAppariees = <int>{};
    for (var pi = 0; pi < _pistes.length; pi++) {
      if (pistesAppariees.contains(pi)) continue;
      for (var di = 0; di < basse.length; di++) {
        final iou = _iouPisteContour(_pistes[pi], basse[di]);
        if (iou >= seuilIouPasse2) {
          paires2.add((pisteIdx: pi, detIdx: di, iou: iou));
        }
      }
    }
    paires2.sort((a, b) => b.iou.compareTo(a.iou));
    for (final pair in paires2) {
      if (pistesAppariees.contains(pair.pisteIdx) || basseAppariees.contains(pair.detIdx)) continue;
      pistesAppariees.add(pair.pisteIdx);
      basseAppariees.add(pair.detIdx);
      _mettreAJourPiste(pair.pisteIdx, basse[pair.detIdx], alpha: alpha * 0.75, sourceNeurale: sourceNeurale);
    }

    // Vieillissement et éviction des pistes non observées.
    for (var pi = _pistes.length - 1; pi >= 0; pi--) {
      if (pistesAppariees.contains(pi)) continue;
      final p = _pistes[pi];
      final manquees = p.framesManquees + 1;
      final maxManquees = p.estNeurale ? 6 : 3;
      if (manquees >= maxManquees) {
        _pistes.removeAt(pi);
      } else {
        _pistes[pi] = p.copyWith(framesManquees: manquees);
      }
    }

    // Création de nouvelles pistes pour les détections haute confiance (ou neurales ≥ 0,28) libres.
    for (var di = 0; di < haute.length; di++) {
      if (hauteAppariees.contains(di)) continue;
      _creerPiste(haute[di], sourceNeurale: sourceNeurale);
    }
    if (sourceNeurale) {
      for (var di = 0; di < basse.length; di++) {
        if (basseAppariees.contains(di)) continue;
        if (basse[di].confiance >= seuilCreationNeurale) {
          _creerPiste(basse[di], sourceNeurale: true);
        }
      }
    }

    // Borne mémoire stricte.
    if (_pistes.length > maxPistes) {
      _pistes.sort((a, b) {
        if (a.estNeurale != b.estNeurale) return a.estNeurale ? -1 : 1;
        final cmp = b.confiance.compareTo(a.confiance);
        return cmp != 0 ? cmp : b.hits.compareTo(a.hits);
      });
      _pistes.removeRange(maxPistes, _pistes.length);
    }
  }

  /// Retourne les pistes confirmées (`estNeurale || hits >= 2`, `framesManquees <= 2`), max 24.
  List<ContourBouteilleDetecte> get contoursConfirmes {
    final out = <ContourBouteilleDetecte>[
      for (final p in _pistes)
        if ((p.estNeurale || p.hits >= 2) && p.framesManquees <= 2) p.versContour(),
    ]..sort((a, b) => b.confiance.compareTo(a.confiance));
    if (out.length > maxContoursConfirmes) {
      return out.sublist(0, maxContoursConfirmes);
    }
    return out;
  }

  void _mettreAJourPiste(
    int idx,
    ContourBouteilleDetecte det, {
    required double alpha,
    required bool sourceNeurale,
  }) {
    final p = _pistes[idx];
    double lerp(double a, double b) => a + (b - a) * alpha;
    // Une piste neurale ne perd jamais son statut ni ses coordonnées face à une détection heuristique.
    final a = (p.estNeurale && !sourceNeurale) ? 0.15 : alpha;
    double l(double oldV, double newV) => oldV + (newV - oldV) * a;
    _pistes[idx] = p.copyWith(
      xmin: l(p.xmin, det.xmin),
      ymin: l(p.ymin, det.ymin),
      xmax: l(p.xmax, det.xmax),
      ymax: l(p.ymax, det.ymax),
      labelYmin: l(p.labelYmin, det.labelYmin),
      labelYmax: l(p.labelYmax, det.labelYmax),
      confiance: sourceNeurale ? lerp(p.confiance, det.confiance) : math.max(p.confiance * 0.9, det.confiance),
      estNeurale: p.estNeurale || sourceNeurale,
      hits: p.hits + 1,
      framesManquees: 0,
    );
  }

  void _creerPiste(ContourBouteilleDetecte det, {required bool sourceNeurale}) {
    _pistes.add(PisteBouteilleAr(
      id: _prochainId++,
      xmin: det.xmin,
      ymin: det.ymin,
      xmax: det.xmax,
      ymax: det.ymax,
      labelYmin: det.labelYmin,
      labelYmax: det.labelYmax,
      confiance: det.confiance,
      estNeurale: sourceNeurale,
      hits: 1,
      framesManquees: 0,
    ));
  }

  static double _iouPisteContour(PisteBouteilleAr a, ContourBouteilleDetecte b) {
    final ix0 = math.max(a.xmin, b.xmin);
    final iy0 = math.max(a.ymin, b.ymin);
    final ix1 = math.min(a.xmax, b.xmax);
    final iy1 = math.min(a.ymax, b.ymax);
    if (ix1 <= ix0 || iy1 <= iy0) return 0.0;
    final inter = (ix1 - ix0) * (iy1 - iy0);
    final union = a.largeur * a.hauteur + b.largeur * b.hauteur - inter;
    return union > 0 ? inter / union : 0.0;
  }
}
