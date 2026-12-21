import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/fiche_terroir_models.dart';

/// Carte visuelle de coupe géologique (Proposition 2 — Atlas Visuel).
///
/// Affiche une coupe aquarelle dédiée (WebP sans texte) pour les 6 archétypes illustrés,
/// ou une coupe stratigraphique vectorielle fidèle pour les 3 archétypes continentaux
/// (granit, argilo-calcaire, cône alluvial), avec les badges dynamiques et traduits
/// (altitude vérifiée et description précise du sol) superposés proprement par Flutter.
class CoupeGeologiqueCard extends StatelessWidget {
  final ArchetypeSol archetype;
  final String solDetail;
  final String? altitude;

  const CoupeGeologiqueCard({
    super.key,
    required this.archetype,
    required this.solDetail,
    this.altitude,
  });

  static const _parchemin = Color(0xFFFAF6F0);
  static const _bordure = Color(0xFFE4D8C5);
  static const _bordeaux = Color(0xFF6B1D2F);
  static const _encre = Color(0xFF231B1A);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final asset = archetype.assetPath;

    return Container(
      key: const ValueKey('coupe-geologique-card'),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF262022) : _parchemin,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? Colors.white12 : _bordure,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Zone illustration (fond parchemin clair pour préserver le rendu aquarelle fidèle)
          Container(
            color: _parchemin,
            height: 205,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (asset != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    child: Image.asset(
                      asset,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => CustomPaint(
                        painter: _CoupeGeologiquePainter(archetype),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    child: CustomPaint(
                      painter: _CoupeGeologiquePainter(archetype),
                    ),
                  ),
                if ((altitude ?? '').trim().isNotEmpty)
                  Positioned(
                    top: 10,
                    left: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _bordure),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.terrain_rounded, size: 13, color: _bordeaux),
                          const SizedBox(width: 4),
                          Text(
                            altitude!.trim(),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _encre,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Légende exacte de l'appellation (traduite, jamais figée dans l'image)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF211C1E) : const Color(0xFFF4EDE2),
              border: Border(
                top: BorderSide(color: isDark ? Colors.white10 : _bordure),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  archetype.libelle,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: isDark ? const Color(0xFFF3E5AB) : _bordeaux,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  solDetail,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: isDark ? Colors.white70 : const Color(0xFF4A3D39),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dessin stratigraphique éditorial sur mesure pour les 3 archétypes continentaux
/// (`granitPentes`, `argiloCalcaire`, `alluvialVallee`) et repli hors-assets.
class _CoupeGeologiquePainter extends CustomPainter {
  final ArchetypeSol archetype;
  _CoupeGeologiquePainter(this.archetype);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final ink = Paint()
      ..color = const Color(0xFF3E312D)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeJoin = StrokeJoin.round;

    // Soleil doré discret
    canvas.drawCircle(
      Offset(w * 0.80, h * 0.17),
      h * 0.065,
      Paint()..color = const Color(0xFFD9B262).withValues(alpha: 0.78),
    );
    canvas.drawCircle(
      Offset(w * 0.80, h * 0.17),
      h * 0.065,
      Paint()
        ..color = const Color(0xFFC0933D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Silhouette montagneuse douce pour les cônes alluviaux de vallée (Napa, Mendoza, Alsace…)
    if (archetype == ArchetypeSol.alluvialVallee) {
      final peak = Path()
        ..moveTo(w * 0.06, h * 0.36)
        ..lineTo(w * 0.22, h * 0.12)
        ..lineTo(w * 0.36, h * 0.28)
        ..lineTo(w * 0.50, h * 0.16)
        ..lineTo(w * 0.66, h * 0.38)
        ..close();
      canvas.drawPath(peak, Paint()..color = const Color(0xFFDCE3E8).withValues(alpha: 0.72));
      canvas.drawPath(
        peak,
        Paint()
          ..color = const Color(0xFF9EB0BD)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    // Brises légères
    final windPaint = Paint()
      ..color = const Color(0xFF8FB4C9).withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    final wind = Path()
      ..moveTo(w * 0.52, h * 0.22)
      ..cubicTo(w * 0.60, h * 0.17, w * 0.68, h * 0.28, w * 0.75, h * 0.24);
    canvas.drawPath(wind, windPaint);

    // Profil de pente selon l'archétype
    final double yL = switch (archetype) {
      ArchetypeSol.granitPentes => h * 0.26,
      ArchetypeSol.argiloCalcaire => h * 0.38,
      ArchetypeSol.alluvialVallee => h * 0.42,
      _ => h * 0.34,
    };
    final double yR = switch (archetype) {
      ArchetypeSol.granitPentes => h * 0.56,
      ArchetypeSol.argiloCalcaire => h * 0.48,
      ArchetypeSol.alluvialVallee => h * 0.52,
      _ => h * 0.50,
    };
    final xL = w * 0.10;
    final xR = w * 0.90;
    final yBot = h * 0.90;

    double surfaceY(double t) {
      final lin = yL + (yR - yL) * t;
      if (archetype == ArchetypeSol.argiloCalcaire) {
        return lin - math.sin(t * math.pi * 1.4) * h * 0.055;
      }
      return lin;
    }

    // Palette stratigraphique vérifiée
    final (topCol, midCol, baseCol) = switch (archetype) {
      ArchetypeSol.granitPentes => (
          const Color(0xFFCDB89D), // arène granitique
          const Color(0xFFD9C3B4), // granit altéré rosé
          const Color(0xFFA79C99), // socle granitique gris-rose
        ),
      ArchetypeSol.argiloCalcaire => (
          const Color(0xFFC29B6B), // argile ocre de surface
          const Color(0xFFB4BDC4), // marnes calcaires gris-bleu
          const Color(0xFFE7DEC9), // socle calcaire clair
        ),
      ArchetypeSol.alluvialVallee => (
          const Color(0xFFC8A97E), // limon / loess alluvial
          const Color(0xFFD6BE96), // graviers & galets de vallée
          const Color(0xFFB3ABA0), // socle ancien
        ),
      _ => (
          const Color(0xFFC5A47A),
          const Color(0xFFD3C3AA),
          const Color(0xFF9E948C),
        ),
    };

    Path buildBand(double offsetTop, double offsetBot) {
      final p = Path()..moveTo(xL, surfaceY(0) + offsetTop);
      const steps = 20;
      for (var i = 1; i <= steps; i++) {
        final t = i / steps;
        p.lineTo(xL + (xR - xL) * t, surfaceY(t) + offsetTop);
      }
      for (var i = steps; i >= 0; i--) {
        final t = i / steps;
        final yb = offsetBot < 0 ? yBot : math.min(yBot, surfaceY(t) + offsetBot);
        p.lineTo(xL + (xR - xL) * t, yb);
      }
      p.close();
      return p;
    }

    // 3 couches géologiques
    final band1 = buildBand(0, h * 0.11);
    final band2 = buildBand(h * 0.11, h * 0.27);
    final band3 = buildBand(h * 0.27, -1);

    canvas.drawPath(band3, Paint()..color = baseCol);
    canvas.drawPath(band2, Paint()..color = midCol);
    canvas.drawPath(band1, Paint()..color = topCol);

    // Textures géologiques distinctives
    final speck = Paint()..color = const Color(0xFF4A3D39).withValues(alpha: 0.35);
    final rand = math.Random(archetype.index + 42);
    if (archetype == ArchetypeSol.granitPentes) {
      // Mouchetures cristallines (quartz/mica) et fissures
      for (var i = 0; i < 65; i++) {
        final t = rand.nextDouble();
        final x = xL + 8 + (xR - xL - 16) * t;
        final sy = surfaceY(t);
        final y = sy + h * 0.14 + rand.nextDouble() * math.max(8, yBot - sy - h * 0.18);
        canvas.drawCircle(Offset(x, y), 1.3 + rand.nextDouble() * 1.4, speck);
      }
    } else if (archetype == ArchetypeSol.argiloCalcaire) {
      // Lits calcaires fracturés dans le socle
      final fracture = Paint()
        ..color = const Color(0xFF6B5C52).withValues(alpha: 0.38)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      for (var i = 0; i < 6; i++) {
        final t = 0.12 + i * 0.14;
        final x = xL + (xR - xL) * t;
        final y1 = math.min(yBot - 6, surfaceY(t) + h * 0.29);
        canvas.drawLine(Offset(x, y1), Offset(x + 4, yBot - 2), fracture);
      }
    } else {
      // Galets alluviaux dans la couche médiane
      final pebbleFill = Paint()..color = const Color(0xFFF2E9D8).withValues(alpha: 0.85);
      final pebbleInk = Paint()
        ..color = const Color(0xFF6E5C4F).withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9;
      for (var i = 0; i < 24; i++) {
        final t = 0.04 + rand.nextDouble() * 0.92;
        final x = xL + (xR - xL) * t;
        final y = surfaceY(t) + h * 0.14 + rand.nextDouble() * h * 0.10;
        final rx = 3.5 + rand.nextDouble() * 3.5;
        final ry = 2.0 + rand.nextDouble() * 1.8;
        final rect = Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2);
        canvas.drawOval(rect, pebbleFill);
        canvas.drawOval(rect, pebbleInk);
      }
    }

    // Contours propres des strates
    canvas.drawPath(band1, ink);
    canvas.drawPath(band2, ink);
    canvas.drawPath(band3, ink);

    // Rangée de ceps de vigne stylisés le long de la pente + fines racines
    final leafPaint = Paint()..color = const Color(0xFF7B9A5B);
    final leafInk = Paint()
      ..color = const Color(0xFF3E4E2D)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    final stemPaint = Paint()
      ..color = const Color(0xFF5A4032)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final rootPaint = Paint()
      ..color = const Color(0xFF5A4032).withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;

    const nbVignes = 9;
    for (var i = 0; i < nbVignes; i++) {
      final t = 0.08 + i * (0.84 / (nbVignes - 1));
      final x = xL + (xR - xL) * t;
      final y = surfaceY(t);
      // Tronc
      canvas.drawLine(Offset(x, y), Offset(x, y - 16), stemPaint);
      // Feuillage
      for (final dx in [-5.0, 0.0, 5.0]) {
        final dy = dx == 0 ? -20.0 : -16.0;
        canvas.drawCircle(Offset(x + dx, y + dy), 5.2, leafPaint);
        canvas.drawCircle(Offset(x + dx, y + dy), 5.2, leafInk);
      }
      // Petites racines plongeant dans la roche
      if (i % 2 == 0) {
        final r = Path()
          ..moveTo(x, y + 1)
          ..quadraticBezierTo(x - 4, y + 12, x - 7, y + 20)
          ..moveTo(x, y + 1)
          ..quadraticBezierTo(x + 3, y + 14, x + 5, y + 24);
        canvas.drawPath(r, rootPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CoupeGeologiquePainter oldDelegate) => oldDelegate.archetype != archetype;
}
