import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Position finale d'une bulle flottante après résolution 2D des collisions.
class PlacementBulle {
  final String id;
  final Offset ancre;
  final Rect rect;
  final bool miseEnAvant;

  const PlacementBulle({
    required this.id,
    required this.ancre,
    required this.rect,
    this.miseEnAvant = false,
  });
}

/// Entrée du solveur de placement anti-collision pour les vues Rayon Augmenté (V1/V2) et Loupe AR (V3).
class CibleBulleRayon {
  final String id;
  final Offset ancre;
  final bool deuxLignes;
  final bool miseEnAvant;

  const CibleBulleRayon({
    required this.id,
    required this.ancre,
    this.deuxLignes = false,
    this.miseEnAvant = false,
  });
}

/// Résout en 2D le placement des bulles autour des bouteilles sans jamais les laisser se chevaucher,
/// tout en restant strictement dans les marges de sécurité du viseur ou de la photo.
class SolveurBullesRayon {
  SolveurBullesRayon._();

  static List<PlacementBulle> resoudre({
    required List<CibleBulleRayon> cibles,
    required double largeur,
    required double hauteur,
    double margeHaut = 10.0,
    double margeBas = 12.0,
    double largeurBulle = 152.0,
    Map<String, Rect>? precedents,
  }) {
    if (cibles.isEmpty || largeur <= 0 || hauteur <= 0) return const [];
    final maxW = math.min(largeurBulle, math.max(96.0, largeur - 16.0));
    const minX = 6.0;
    final maxX = math.max(minX, largeur - maxW - 6.0);
    final minY = margeHaut.clamp(0.0, math.max(0.0, hauteur - 56.0));
    final maxYGlobal = math.max(minY + 36.0, hauteur - margeBas);
    const ecart = 6.0;

    final rects = <Rect>[];
    for (final c in cibles) {
      final pillH = c.deuxLignes ? 46.0 : 32.0;
      final xDroite = (c.ancre.dx + 14.0).clamp(minX, maxX).toDouble();
      final xGauche = (c.ancre.dx - maxW - 14.0).clamp(minX, maxX).toDouble();
      // Hystérésis gauche/droite : évite la téléportation d'une bulle près de la ligne médiane.
      final prevRect = precedents?[c.id];
      final bool prefDroite;
      if (prevRect != null) {
        final etaitADroite = prevRect.center.dx >= c.ancre.dx;
        prefDroite = etaitADroite ? c.ancre.dx <= largeur * 0.64 : c.ancre.dx < largeur * 0.44;
      } else {
        prefDroite = c.ancre.dx < largeur * 0.54;
      }
      final y = (c.ancre.dy - pillH / 2).clamp(minY, math.max(minY, maxYGlobal - pillH)).toDouble();

      final rectPref = Rect.fromLTWH(prefDroite ? xDroite : xGauche, y, maxW, pillH);
      final rectAlt = Rect.fromLTWH(prefDroite ? xGauche : xDroite, y, maxW, pillH);
      final chevPref = rects.any((r) => r.inflate(ecart / 2).overlaps(rectPref.inflate(ecart / 2)));
      final chevAlt = rects.any((r) => r.inflate(ecart / 2).overlaps(rectAlt.inflate(ecart / 2)));

      // Si le côté préféré est encombré mais le côté opposé est libre, bascule proprement !
      rects.add(chevPref && !chevAlt ? rectAlt : rectPref);
    }

    // Balayage vertical déterministe (haut → bas, puis bas → haut) sur chaque paire qui se chevauche en X.
    final ordre = List<int>.generate(rects.length, (i) => i)
      ..sort((a, b) => rects[a].top.compareTo(rects[b].top));

    for (var k = 0; k < ordre.length; k++) {
      final idx = ordre[k];
      var r = rects[idx];
      for (var p = 0; p < k; p++) {
        final prev = rects[ordre[p]];
        final chevX = r.left < prev.right + ecart && r.right + ecart > prev.left;
        if (chevX && r.top < prev.bottom + ecart) {
          final ny = (prev.bottom + ecart).clamp(minY, math.max(minY, maxYGlobal - r.height)).toDouble();
          r = Rect.fromLTWH(r.left, ny, r.width, r.height);
        }
      }
      rects[idx] = r;
    }

    // Passe retour si une bulle a atteint le bas : remonte en cascade les bulles au-dessus.
    for (var k = ordre.length - 2; k >= 0; k--) {
      final idx = ordre[k];
      var r = rects[idx];
      for (var p = k + 1; p < ordre.length; p++) {
        final next = rects[ordre[p]];
        final chevX = r.left < next.right + ecart && r.right + ecart > next.left;
        if (chevX && r.bottom + ecart > next.top) {
          final ny = (next.top - ecart - r.height).clamp(minY, math.max(minY, maxYGlobal - r.height)).toDouble();
          r = Rect.fromLTWH(r.left, ny, r.width, r.height);
        }
      }
      rects[idx] = r;
    }

    // Amortissement vertical léger (lerp 0.55) si la bulle reste du même côté sans chevauchement.
    if (precedents != null && precedents.isNotEmpty) {
      for (var i = 0; i < rects.length; i++) {
        final prevRect = precedents[cibles[i].id];
        if (prevRect == null) continue;
        final ancreX = cibles[i].ancre.dx;
        final memeCote = (prevRect.center.dx >= ancreX) == (rects[i].center.dx >= ancreX);
        if (!memeCote) continue;
        final deltaY = rects[i].top - prevRect.top;
        if (deltaY.abs() >= 64.0 || deltaY.abs() < 0.5) continue;
        final ny = (prevRect.top + deltaY * 0.55)
            .clamp(minY, math.max(minY, maxYGlobal - rects[i].height))
            .toDouble();
        final cand = Rect.fromLTWH(rects[i].left, ny, rects[i].width, rects[i].height);
        var chev = false;
        for (var j = 0; j < i; j++) {
          if (rects[j].inflate(ecart / 2).overlaps(cand.inflate(ecart / 2))) {
            chev = true;
            break;
          }
        }
        if (!chev) rects[i] = cand;
      }
    }

    return [
      for (var i = 0; i < cibles.length; i++)
        PlacementBulle(
          id: cibles[i].id,
          ancre: cibles[i].ancre,
          rect: rects[i],
          miseEnAvant: cibles[i].miseEnAvant,
        ),
    ];
  }
}

/// Trace les filets fins (tether lines) reliant chaque point d'étiquette à sa bulle flottante,
/// pour une lecture instantanée et digne d'un viseur AR haut de gamme.
class LignesAncrageRayonPainter extends CustomPainter {
  final List<PlacementBulle> placements;
  final String? idFocalise;

  const LignesAncrageRayonPainter({
    required this.placements,
    this.idFocalise,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in placements) {
      final estFocus = idFocalise != null && p.id == idFocalise;
      final bordX = p.ancre.dx <= p.rect.left
          ? p.rect.left
          : (p.ancre.dx >= p.rect.right ? p.rect.right : p.rect.center.dx);
      final cible = Offset(bordX, p.rect.center.dy);

      final couleur = (p.miseEnAvant || estFocus)
          ? const Color(0xFFC9A84C)
          : Colors.white.withValues(alpha: 0.78);

      // Ombre discrète sous le filet pour rester net même sur une étiquette claire.
      canvas.drawLine(
        p.ancre,
        cible,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.55)
          ..strokeWidth = estFocus ? 3.2 : 2.6
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        p.ancre,
        cible,
        Paint()
          ..color = couleur
          ..strokeWidth = estFocus ? 1.8 : 1.3
          ..strokeCap = StrokeCap.round,
      );

      // Halo lumineux autour du point d'ancrage sur les pépites / envies / bouteille focalisée.
      if (p.miseEnAvant || estFocus) {
        canvas.drawCircle(
          p.ancre,
          estFocus ? 13.0 : 9.0,
          Paint()..color = const Color(0xFFC9A84C).withValues(alpha: estFocus ? 0.34 : 0.22),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant LignesAncrageRayonPainter old) =>
      old.placements != placements || old.idFocalise != idFocalise;
}
