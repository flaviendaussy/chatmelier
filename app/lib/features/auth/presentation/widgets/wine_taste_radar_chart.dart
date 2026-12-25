import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../domain/wine_taste_radar.dart';
import '../../../../shared/utils/app_motion.dart';

/// Single Profile Layer for Radar Chart Overlay
class RadarChartDataset {
  final String label;
  final WineTasteRadarMetrics? metrics;
  final List<double>? customValues;
  final Color color;
  final bool isVisible;

  const RadarChartDataset({
    required this.label,
    this.metrics,
    this.customValues,
    required this.color,
    this.isVisible = true,
  });

  List<double> get values =>
      customValues ?? metrics?.toList() ?? const [5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0, 5.0];
}

/// 🕸️ Le profil d'un vin (ou de quelques-uns) en radar : comparer deux bouteilles, voir un vin vieillir. Les goûts
/// d'une personne ont leurs courbes (`CourbesDeGout`) depuis le 24/12.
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

  const WineTasteRadarChart({
    super.key,
    required this.datasets,
    this.customAxisLabels,
    this.size = 280,
    this.showLabels = true,
    this.isInteractive = true,
    this.anime = true,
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
        // Le lecteur d'écran lit le radar axe par axe (03/12) : une forme ne se voit pas à l'oreille.
        return Semantics(
          image: true,
          label: WineTasteRadarChart.description(widget.datasets.where((d) => d.isVisible).toList(), resolvedAxisLabels),
          child: radar,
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

  @override
  void paint(Canvas canvas, Size size) {
    final labels = customAxisLabels ?? WineTasteRadarMetrics.axisLabels;
    final int numAxes = labels.length;
    final center = Offset(size.width / 2, size.height / 2);

    final radius = WineTasteRadarChart.radiusFor(size, showLabels);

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

        final textSpan = TextSpan(
          text: labels[i],
          style: TextStyle(
            color: textColor.withAlpha(210),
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

      // Semi-transparent Fill
      final fillPaint = Paint()
        ..color = ds.color.withAlpha(55)
        ..style = PaintingStyle.fill;
      canvas.drawPath(polyPath, fillPaint);

      canvas.drawPath(
        polyPath,
        Paint()
          ..color = ds.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      final dotPaint = Paint()..color = ds.color;
      final dotCenterPaint = Paint()..color = Colors.white;
      for (final pt in points) {
        canvas.drawCircle(pt, 4.0, dotPaint);
        canvas.drawCircle(pt, 2.0, dotCenterPaint);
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
