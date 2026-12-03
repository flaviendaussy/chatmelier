import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../domain/palais.dart';
import '../../domain/wine_taste_radar.dart';
import '../../../../shared/utils/app_motion.dart';

/// Ce qu'un vin goûté a laissé, au seuil de la personne. Chacun a sa forme autant que sa
/// couleur, un point plein, un anneau, une croix : le vert et le rouge se confondent pour un
/// homme sur douze (audit 1.3).
enum AvisDuVin {
  aPlu(Color(0xFF43A047)),
  tiede(Color(0xFFFFB300)),
  aDeplu(Color(0xFFE53935));

  final Color couleur;
  const AvisDuVin(this.couleur);

  /// Le signe, centré en [o], de rayon [r] : celui qui l'appelle peint le disque qui le détache.
  void peindre(Canvas canvas, Offset o, double r) {
    switch (this) {
      case AvisDuVin.aPlu:
        canvas.drawCircle(o, r, Paint()..color = couleur);
      case AvisDuVin.tiede:
        canvas.drawCircle(o, r * 0.72, Paint()
          ..color = couleur
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.56);
      case AvisDuVin.aDeplu:
        final trait = Paint()
          ..color = couleur
          ..strokeWidth = r * 0.55
          ..strokeCap = StrokeCap.round;
        final d = r * 0.62;
        canvas.drawLine(o + Offset(-d, -d), o + Offset(d, d), trait);
        canvas.drawLine(o + Offset(-d, d), o + Offset(d, -d), trait);
    }
  }
}

/// Le signe d'un vin goûté hors du radar (le détail d'un axe), à la taille d'une puce.
class GlypheDuVin extends StatelessWidget {
  final AvisDuVin avis;
  final double taille;
  const GlypheDuVin(this.avis, {super.key, this.taille = 10});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(taille), painter: _PeintreDuGlyphe(avis));
}

class _PeintreDuGlyphe extends CustomPainter {
  final AvisDuVin avis;
  _PeintreDuGlyphe(this.avis);

  @override
  void paint(Canvas canvas, Size size) => avis.peindre(canvas, size.center(Offset.zero), size.shortestSide / 2);

  @override
  bool shouldRepaint(_PeintreDuGlyphe oldDelegate) => oldDelegate.avis != avis;
}

/// Le plaisir le long d'un axe, tel que le radar le peint (la carte des goûts, 28/10).
///
/// Le radar d'un palais tiré du journal n'est plus un polygone : c'est un nuage continu,
/// sombre là où les vins ont moins plu, doré là où on les adore, pâle là où aucun vin ne le
/// dit encore ; entre deux axes, il passe de l'un à l'autre. Dessus, les vins goûtés.
class DensiteDAxe {
  /// Le plaisir, de 0 (le moins aimé de la personne) à 1 (son préféré), à intervalles
  /// réguliers de 0 à 10 sur l'axe.
  final List<double> plaisir;

  /// Ce que les vins goûtés en disent, de 0 (deviné) à 1, aux mêmes points.
  final List<double> presence;

  /// Les vins goûtés, du plus ancien au plus récent : leur place (0–10) et ce que leur note
  /// en dit.
  final List<(double, AvisDuVin)> vins;

  const DensiteDAxe({required this.plaisir, required this.presence, this.vins = const []});
}

/// La palette du nuage : du violet de la nuit (moins aimé) à l'or pâle (adoré), par le vin
/// et le corail.
class CouleursDuPlaisir {
  CouleursDuPlaisir._();

  static const List<(double, Color)> rampe = [
    (0.0, Color(0xFF1A0C24)),
    (0.28, Color(0xFF5C1650)),
    (0.52, Color(0xFFB0285C)),
    (0.74, Color(0xFFF0684C)),
    (0.9, Color(0xFFFCB660)),
    (1.0, Color(0xFFFFECA0)),
  ];

  /// La couleur d'un plaisir de 0 à 1.
  static Color de(double p) {
    final v = p.clamp(0.0, 1.0);
    for (var k = 1; k < rampe.length; k++) {
      final (t1, c1) = rampe[k];
      if (v <= t1) {
        final (t0, c0) = rampe[k - 1];
        return Color.lerp(c0, c1, (v - t0) / (t1 - t0))!;
      }
    }
    return rampe.last.$2;
  }

  /// L'opacité d'un point du nuage : pâle là où les vins se taisent, et ce qui plaît peu
  /// s'efface dans le fond.
  static double opacite(double plaisir, double presence) =>
      ((0.18 + 0.82 * presence.clamp(0.0, 1.0)) * math.min(1.0, 0.25 + plaisir.clamp(0.0, 1.0))).clamp(0.0, 1.0);
}

/// Single Profile Layer for Radar Chart Overlay
class RadarChartDataset {
  final String label;
  final WineTasteRadarMetrics? metrics;
  final List<double>? customValues;
  final Color color;
  final bool isVisible;

  /// Confiance du modele sur chaque axe, de 0 (aucune idee) a 1 (bien etabli), dans le
  /// meme ordre que [values].
  ///
  /// Quand elle est fournie, le trace dit ce qu'il sait : trait plein et point plein la
  /// ou le modele a observe, pointilles et point creux la ou il devine, et sur chaque axe
  /// une moustache d'autant plus longue que la marge est grande. Sans ca, les huit axes
  /// s'affichent avec la meme autorite qu'on ait 0 ou 50 degustations derriere -- une
  /// fausse precision, pas une simplification.
  final List<double>? confidences;

  /// Ce qui plaît sur chaque axe (la carte des goûts, 28/10), dans le même ordre que
  /// [values] : une bande épaisse le long de l'axe pour chaque plage. On peut aimer surtout
  /// les vins peu boisés et encore les très boisés : deux bandes sur le même axe. Une liste
  /// vide : l'axe n'a que son point.
  final List<List<Plage>>? plages;

  /// Le plaisir le long de chaque axe, dans le même ordre que [values] : le nuage de la
  /// carte des goûts. Donné, il remplace le polygone, ses moustaches et ses plages — il dit
  /// tout cela, et davantage.
  final List<DensiteDAxe?>? densites;

  const RadarChartDataset({
    required this.label,
    this.metrics,
    this.customValues,
    required this.color,
    this.isVisible = true,
    this.confidences,
    this.plages,
    this.densites,
  });

  List<double> get values =>
      customValues ?? metrics?.toList() ?? const [5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0];
}

/// 🕸️ Interactive Multi-Layer Spider / Radar Chart for Wine Taste Profiles
class WineTasteRadarChart extends StatefulWidget {
  /// Place réservée autour du tracé pour les libellés d'axes. Deux lignes de 9,5 px à
  /// `height: 1.1` font ~21 px ; on garde de la marge pour les libellés qui reviennent
  /// à la ligne.
  static const double labelBand = 34.0;

  /// Rayon du tracé pour une boîte donnée.
  ///
  /// Se déduit du plus **petit** côté, pas de la largeur. L'ancienne formule
  /// (`size.width / 2 * 0.70`) débordait dès que la boîte était plus large que haute :
  /// à 260 × 190 sur l'écran de profil, les libellés du haut et du bas tombaient 18 px
  /// **en dehors** de la zone de dessin — « Tannins & Grip » recouvrait le sous-titre de
  /// la carte et « Spice & Character » passait sous l'encadré suivant.
  ///
  /// Extrait de `paint` pour être vérifiable : c'est une règle géométrique, pas du rendu.
  /// Demi-longueur de la moustache d'un axe, en unites de l'echelle (sur 10), pour une
  /// confiance donnee. Confiance 1 => 0 : aucune marge.
  static double uncertaintyMargin(double confidence) =>
      (1.0 - confidence.clamp(0.0, 1.0)) * _RadarChartPainter.uncertaintyReach;

  /// Seuil a partir duquel un axe est « observe » : cinq degustations (confiance 0,5).
  ///
  /// Le halo flou qui portait l'incertitude ne se lisait pas (29/09) : a 6 % de palais
  /// connu, tout etait egalement flou, et sur la carte du profil le halo se voyait a
  /// peine. Deux etats francs se lisent d'un coup d'oeil ; la moustache garde la nuance.
  static const double seuilObserve = 0.5;

  static bool estObserve(double confidence) => confidence >= seuilObserve;

  /// Un axe jamais observe porte un « ? » : c'est la question que la prochaine
  /// degustation peut trancher.
  static String libelleAvecStatut(String label, double confidence) =>
      confidence <= 0 ? '$label ?' : label;

  static double radiusFor(Size size, bool showLabels) {
    final half = math.min(size.width, size.height) / 2;
    return showLabels ? math.max(half - labelBand, 20.0) : half * 0.90;
  }

  final List<RadarChartDataset> datasets;
  final List<String>? customAxisLabels;
  final double size;
  final bool showLabels;
  final bool isInteractive;

  /// Faux pour un tracé immédiatement complet : une image capturée pendant l'animation
  /// d'ouverture montrerait un radar à moitié déployé.
  final bool anime;

  /// Toucher le radar près d'un axe (audit 1.3) : son rang dans les libellés. Nul : rien ne réagit.
  final ValueChanged<int>? surAxe;

  /// L'axe le plus proche d'un point touché dans un radar de [taille], s'il tombe dans le cercle.
  static int? axeTouche(Offset point, double taille, int nombreDAxes) {
    final centre = Offset(taille / 2, taille / 2);
    final d = point - centre;
    if (nombreDAxes <= 0 || d.distance > taille / 2) return null;
    // Le premier axe est en haut, les suivants dans le sens des aiguilles d'une montre.
    var angle = math.atan2(d.dy, d.dx) + math.pi / 2;
    if (angle < 0) angle += 2 * math.pi;
    return (angle / (2 * math.pi / nombreDAxes)).round() % nombreDAxes;
  }

  const WineTasteRadarChart({
    super.key,
    required this.datasets,
    this.customAxisLabels,
    this.size = 280,
    this.showLabels = true,
    this.isInteractive = true,
    this.anime = true,
    this.surAxe,
  });

  /// Ce que le radar montre, en mots : chaque forme, ses axes et leur valeur sur 10.
  static String description(List<RadarChartDataset> jeux, List<String> axes) => [
        for (final j in jeux)
          '${j.label} : ${[
            for (var i = 0; i < axes.length && i < j.values.length; i++)
              tr('{axe} {v} sur 10', '{axe} {v} out of 10', {'axe': axes[i], 'v': j.values[i].round()}),
          ].join(', ')}',
      ].join(' ; ');

  @override
  State<WineTasteRadarChart> createState() => _WineTasteRadarChartState();
}

class _WineTasteRadarChartState extends State<WineTasteRadarChart> with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
    );
    _animation = CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic);
    if (!widget.anime) _animController.value = 1.0;
  }

  /// Le premier dessin attend `MediaQuery` : mouvement réduit (03/12), la forme est là d'emblée.
  bool _premierDessin = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_premierDessin) return;
    _premierDessin = false;
    if (widget.anime && !AppMotion.reduit(context)) {
      _animController.forward();
    } else {
      _animController.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(covariant WineTasteRadarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Une liste neuve aux mêmes valeurs (chaque reconstruction de l'écran) ne relance pas
    // l'animation : seules les valeurs qui changent la rejouent.
    if (widget.anime && _empreinte(oldWidget.datasets) != _empreinte(widget.datasets)) {
      if (AppMotion.reduit(context)) {
        _animController.value = 1.0;
      } else {
        _animController.forward(from: 0.0);
      }
    }
  }

  static String _empreinte(List<RadarChartDataset> jeux) => [
        for (final j in jeux) '${j.label}|${j.isVisible}|${j.customValues?.join(',')}|${j.metrics?.toList().join(',')}',
      ].join(';');

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final langCode = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    final resolvedAxisLabels = widget.customAxisLabels ?? WineTasteRadarMetrics.localizedAxisLabels(langCode);

    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) {
        final radar = SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(
            size: Size(widget.size, widget.size),
            painter: _RadarChartPainter(
              datasets: widget.datasets.where((d) => d.isVisible).toList(),
              customAxisLabels: resolvedAxisLabels,
              animProgress: _animation.value,
              isDark: isDark,
              textColor: theme.colorScheme.onSurface,
              gridColor: isDark ? Colors.white.withAlpha(25) : Colors.black.withAlpha(20),
              showLabels: widget.showLabels,
            ),
          ),
        );
        final surAxe = widget.surAxe;
        // Le lecteur d'écran lit le radar axe par axe (03/12) : une forme ne se voit pas à l'oreille.
        final lu = Semantics(
          image: true,
          label: WineTasteRadarChart.description(widget.datasets.where((d) => d.isVisible).toList(), resolvedAxisLabels),
          child: radar,
        );
        if (surAxe == null) return lu;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            final i = WineTasteRadarChart.axeTouche(details.localPosition, widget.size, resolvedAxisLabels.length);
            if (i != null) surAxe(i);
          },
          child: lu,
        );
      },
    );
  }
}

class _RadarChartPainter extends CustomPainter {
  final List<RadarChartDataset> datasets;
  final List<String>? customAxisLabels;
  final double animProgress;
  final bool isDark;
  final Color textColor;
  final Color gridColor;
  final bool showLabels;

  _RadarChartPainter({
    required this.datasets,
    this.customAxisLabels,
    required this.animProgress,
    required this.isDark,
    required this.textColor,
    required this.gridColor,
    required this.showLabels,
  });

  static const double maxVal = 10.0;

  /// Demi-longueur de la moustache d'un axe totalement inconnu, en unites de l'echelle
  /// (sur 10). +/- 2,5 points : assez pour qu'on lise « je ne sais pas », assez borne
  /// pour que le trace reste lisible.
  static const double uncertaintyReach = 2.5;

  /// Un segment en pointilles : Flutter n'en dessine pas nativement.
  static void _pointilles(Canvas canvas, Offset a, Offset b, Paint p) {
    const trait = 4.5, vide = 3.5;
    final d = b - a;
    final longueur = d.distance;
    if (longueur == 0) return;
    final u = d / longueur;
    var t = 0.0;
    while (t < longueur) {
      final fin = math.min(t + trait, longueur);
      canvas.drawLine(a + u * t, a + u * fin, p);
      t = fin + vide;
    }
  }


  @override
  void paint(Canvas canvas, Size size) {
    final labels = customAxisLabels ?? WineTasteRadarMetrics.axisLabels;
    final int numAxes = labels.length;
    final center = Offset(size.width / 2, size.height / 2);

    final radius = WineTasteRadarChart.radiusFor(size, showLabels);
    final confLibelles = datasets.map((d) => d.confidences).whereType<List<double>>().firstOrNull;

    // 1. Draw Concentric Hexagonal Grids (levels 2, 4, 6, 8, 10)
    final gridPaint = Paint()
      ..color = gridColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final axisPaint = Paint()
      ..color = gridColor.withValues(alpha: (gridColor.a * 2).clamp(0.0, 1.0))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (int step = 2; step <= 10; step += 2) {
      final stepRadius = radius * (step / maxVal);
      final gridPath = Path();
      for (int i = 0; i < numAxes; i++) {
        final angle = (i * 2 * math.pi / numAxes) - (math.pi / 2);
        final x = center.dx + stepRadius * math.cos(angle);
        final y = center.dy + stepRadius * math.sin(angle);
        if (i == 0) {
          gridPath.moveTo(x, y);
        } else {
          gridPath.lineTo(x, y);
        }
      }
      gridPath.close();
      canvas.drawPath(gridPath, gridPaint);
    }

    // 2. Draw Spoke Axis Lines & Labels
    for (int i = 0; i < numAxes; i++) {
      final angle = (i * 2 * math.pi / numAxes) - (math.pi / 2);
      final endX = center.dx + radius * math.cos(angle);
      final endY = center.dy + radius * math.sin(angle);
      canvas.drawLine(center, Offset(endX, endY), axisPaint);

      if (showLabels) {
        // Label position slightly outside radius
        final labelRadius = radius + (WineTasteRadarChart.labelBand * 0.6);
        final lx = center.dx + labelRadius * math.cos(angle);
        final ly = center.dy + labelRadius * math.sin(angle);

        final c = confLibelles == null
            ? null
            : (i < confLibelles.length ? confLibelles[i] : 0.0).clamp(0.0, 1.0);
        final textSpan = TextSpan(
          text: c == null ? labels[i] : WineTasteRadarChart.libelleAvecStatut(labels[i], c),
          style: TextStyle(
            color: textColor.withAlpha(c == null
                ? 210
                : WineTasteRadarChart.estObserve(c)
                    ? 225
                    : (c > 0 ? 150 : 115)),
            fontSize: 9.5,
            fontWeight: FontWeight.bold,
            height: 1.1,
          ),
        );
        final textPainter = TextPainter(
          text: textSpan,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
        );
        textPainter.layout(maxWidth: 80);

        final offset = Offset(
          lx - (textPainter.width / 2),
          ly - (textPainter.height / 2),
        );
        textPainter.paint(canvas, offset);
      }
    }

    // 3. Draw Datasets (Polygons & Vertices)
    for (final ds in datasets) {
      final values = ds.values;
      final polyPath = Path();
      final points = <Offset>[];

      for (int i = 0; i < numAxes; i++) {
        final angle = (i * 2 * math.pi / numAxes) - (math.pi / 2);
        final rawVal = i < values.length ? values[i] : 5.0;
        final clampedVal = rawVal.clamp(0.5, maxVal);
        final r = radius * (clampedVal / maxVal) * animProgress;
        final x = center.dx + r * math.cos(angle);
        final y = center.dy + r * math.sin(angle);
        final pt = Offset(x, y);
        points.add(pt);

        if (i == 0) {
          polyPath.moveTo(x, y);
        } else {
          polyPath.lineTo(x, y);
        }
      }
      polyPath.close();

      final conf = ds.confidences;
      double confianceDe(int i) =>
          conf == null ? 1.0 : (i < conf.length ? conf[i] : 0.0).clamp(0.0, 1.0);
      double rayonPour(double v) => radius * (v.clamp(0.5, maxVal) / maxVal) * animProgress;

      final densites = ds.densites;
      if (densites != null) {
        _nuage(canvas, center, radius, numAxes, densites);
        _vins(canvas, center, radius, numAxes, densites);
        continue;
      }

      // Semi-transparent Fill
      final fillPaint = Paint()
        ..color = ds.color.withAlpha(55)
        ..style = PaintingStyle.fill;
      canvas.drawPath(polyPath, fillPaint);

      // Ce qui plait, axe par axe : une bande epaisse et translucide par plage, le long de
      // l'axe. Elle remplace la moustache de l'axe : la plage dit deja jusqu'ou l'on peut
      // aller, et d'apres des vins goutes plutot que d'apres un nombre de degustations.
      final plages = ds.plages;
      bool aDesPlages(int i) => plages != null && i < plages.length && plages[i].isNotEmpty;
      if (plages != null) {
        final bande = Paint()
          ..color = ds.color.withAlpha(isDark ? 115 : 90)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..strokeCap = StrokeCap.round;
        for (int i = 0; i < numAxes; i++) {
          if (!aDesPlages(i)) continue;
          final angle = (i * 2 * math.pi / numAxes) - (math.pi / 2);
          final dir = Offset(math.cos(angle), math.sin(angle));
          for (final (a, b) in plages[i]) {
            canvas.drawLine(center + dir * rayonPour(a), center + dir * rayonPour(b), bande);
          }
        }
      }

      // Moustaches d'incertitude : sur chaque axe, de la valeur moins la marge a la
      // valeur plus la marge, avec deux butees. Une barre d'erreur se lit sans legende
      // savante ; un halo flou a 18 % d'opacite ne se lisait pas.
      if (conf != null) {
        final moustache = Paint()
          ..color = ds.color.withAlpha(165)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        for (int i = 0; i < numAxes; i++) {
          final marge = WineTasteRadarChart.uncertaintyMargin(confianceDe(i));
          if (marge < 0.15 || aDesPlages(i)) continue;
          final angle = (i * 2 * math.pi / numAxes) - (math.pi / 2);
          final dir = Offset(math.cos(angle), math.sin(angle));
          final perp = Offset(-dir.dy, dir.dx);
          final rawVal = i < values.length ? values[i] : 5.0;
          final a = center + dir * rayonPour(rawVal - marge);
          final b = center + dir * rayonPour(rawVal + marge);
          canvas.drawLine(a, b, moustache);
          const demi = 3.5;
          canvas.drawLine(a - perp * demi, a + perp * demi, moustache);
          canvas.drawLine(b - perp * demi, b + perp * demi, moustache);
        }
      }

      // Contour : plein entre deux axes observes, en pointilles des qu'un bout est devine.
      final strokePaint = Paint()
        ..color = ds.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      if (conf == null) {
        canvas.drawPath(polyPath, strokePaint);
      } else {
        for (int i = 0; i < numAxes; i++) {
          final k = (i + 1) % numAxes;
          final plein = WineTasteRadarChart.estObserve(confianceDe(i)) &&
              WineTasteRadarChart.estObserve(confianceDe(k));
          if (plein) {
            canvas.drawLine(points[i], points[k], strokePaint);
          } else {
            _pointilles(canvas, points[i], points[k], strokePaint..strokeWidth = 2.0);
            strokePaint.strokeWidth = 2.4;
          }
        }
      }

      // Sommets : pleins la ou le modele a observe, creux la ou il devine.
      final dotPaint = Paint()
        ..color = ds.color
        ..style = PaintingStyle.fill;
      final dotCenterPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill;
      final fondCreux = Paint()
        ..color = isDark ? const Color(0xFF1E1A24) : Colors.white
        ..style = PaintingStyle.fill;
      final anneau = Paint()
        ..color = ds.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8;

      for (int i = 0; i < points.length; i++) {
        final pt = points[i];
        if (conf == null) {
          canvas.drawCircle(pt, 4.0, dotPaint);
          canvas.drawCircle(pt, 2.0, dotCenterPaint);
        } else if (WineTasteRadarChart.estObserve(confianceDe(i))) {
          // Plein, sans cœur blanc : avec un cœur, il ressemblait au point creux (29/09).
          canvas.drawCircle(pt, 4.3, dotPaint);
        } else {
          canvas.drawCircle(pt, 3.6, fondCreux);
          canvas.drawCircle(pt, 3.6, anneau);
        }
      }
    }
  }

  /// Le nuage : un maillage de triangles dont chaque sommet porte la couleur et l'opacité du
  /// plaisir en ce point. Entre deux axes, la valeur passe de l'un à l'autre en douceur, le
  /// long des droites du pentagone (une même valeur sur tous les axes trace un pentagone).
  void _nuage(Canvas canvas, Offset center, double radius, int numAxes, List<DensiteDAxe?> d) {
    const pas = 14;
    final sommets = <Offset>[];
    final couleurs = <Color>[];
    final indices = <int>[];
    for (int i = 0; i < numAxes; i++) {
      final j = (i + 1) % numAxes;
      final di = i < d.length ? d[i] : null;
      final dj = j < d.length ? d[j] : null;
      final n = di?.plaisir.length ?? dj?.plaisir.length ?? 41;
      double lire(List<double>? l, int k) => l == null || k >= l.length ? 0.0 : l[k];
      final ai = (i * 2 * math.pi / numAxes) - (math.pi / 2);
      final aj = (j * 2 * math.pi / numAxes) - (math.pi / 2);
      final ui0 = Offset(math.cos(ai), math.sin(ai));
      final uj0 = Offset(math.cos(aj), math.sin(aj));
      final base = sommets.length;
      for (int s = 0; s <= pas; s++) {
        final t = s / pas;
        final w = 0.5 - 0.5 * math.cos(math.pi * t);
        for (int k = 0; k < n; k++) {
          final x = k / (n - 1);
          sommets.add(center + (ui0 * (1 - t) + uj0 * t) * (radius * x * animProgress));
          final p = lire(di?.plaisir, k) * (1 - w) + lire(dj?.plaisir, k) * w;
          final pr = lire(di?.presence, k) * (1 - w) + lire(dj?.presence, k) * w;
          couleurs.add(CouleursDuPlaisir.de(p).withValues(alpha: CouleursDuPlaisir.opacite(p, pr)));
        }
      }
      for (int s = 0; s < pas; s++) {
        for (int k = 0; k < n - 1; k++) {
          final a = base + s * n + k;
          final c = a + n;
          indices.addAll([a, a + 1, c, a + 1, c + 1, c]);
        }
      }
    }
    canvas.drawVertices(
      ui.Vertices(ui.VertexMode.triangles, sommets, colors: couleurs, indices: indices),
      BlendMode.dst,
      Paint(),
    );
  }

  /// Les vins goûtés, en brin serré le long de chaque axe : trois rangs au plus de part et
  /// d'autre, au-delà ils se chevauchent. Les quarante derniers en points, d'autant plus
  /// petits qu'ils sont nombreux ; les plus anciens en grains.
  void _vins(Canvas canvas, Offset center, double radius, int numAxes, List<DensiteDAxe?> d) {
    final echelle = radius / 118;
    final fond = Paint()..color = isDark ? const Color(0xFF1E1A24) : Colors.white;
    for (int i = 0; i < numAxes && i < d.length; i++) {
      final dd = d[i];
      if (dd == null || dd.vins.isEmpty) continue;
      final angle = (i * 2 * math.pi / numAxes) - (math.pi / 2);
      final dir = Offset(math.cos(angle), math.sin(angle));
      final perp = Offset(-dir.dy, dir.dx);
      Offset place(double x) => center + dir * (radius * (x.clamp(0.0, maxVal) / maxVal) * animProgress);
      const plafond = 40;
      final tous = dd.vins;
      final montres = tous.length > plafond ? tous.sublist(tous.length - plafond) : tous;
      // Les grains sont trop petits pour une forme : la couleur seule.
      for (final (x, avis) in tous.length > plafond ? tous.sublist(0, tous.length - plafond) : const <(double, AvisDuVin)>[]) {
        canvas.drawCircle(place(x), 0.9 * echelle, Paint()..color = avis.couleur.withAlpha(110));
      }
      final r = (4.2 * math.sqrt(6 / math.max(montres.length, 6))).clamp(1.5, 4.2) * echelle;
      final places = <Offset>[];
      for (final (x, avis) in [...montres]..sort((a, b) => a.$1.compareTo(b.$1))) {
        final base = place(x);
        var choix = base;
        for (int k = 0; k < 7; k++) {
          final ecart = k == 0 ? 0.0 : ((k + 1) ~/ 2) * (2 * r + 0.4 * echelle) * (k.isOdd ? 1 : -1);
          final o = base + perp * ecart;
          if (places.every((q) => (o - q).distance >= 2 * r + 0.3 * echelle)) {
            choix = o;
            break;
          }
        }
        places.add(choix);
        canvas.drawCircle(choix, r + 0.9 * echelle, fond);
        avis.peindre(canvas, choix, r);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RadarChartPainter oldDelegate) {
    return oldDelegate.animProgress != animProgress ||
        oldDelegate.datasets != datasets ||
        oldDelegate.isDark != isDark;
  }
}
