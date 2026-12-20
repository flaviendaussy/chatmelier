import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';
import '../data/atlas_geometries.dart';
import '../domain/atlas_models.dart';
import '../domain/atlas_projection.dart';
import 'atlas_painter.dart';

/// Génère un véritable poster éditorial haute définition (1200×1500, format 4:5 prêt pour
/// Instagram / WhatsApp) de « Mon Atlas » hors écran via `PictureRecorder`.
///
/// Fonctionne de façon identique sur Android, iOS et Web sans capturer les boutons d'interface.
class AtlasPosterRenderer {
  AtlasPosterRenderer._();

  static const double _width = 1200;
  static const double _height = 1500;

  static Future<Uint8List?> rendrePng({
    required AtlasGeometries geom,
    required AtlasSnapshot snapshot,
    required AtlasPalette palette,
    AtlasGranularite niveau = AtlasGranularite.pays,
    AtlasStatut? filtreStatut,
    String? filtreLibelle,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, _width, _height));

    // 1. Fond plein + léger halo radial
    canvas.drawRect(const Rect.fromLTWH(0, 0, _width, _height), Paint()..color = palette.ocean);
    final halo = RadialGradient(
      center: const Alignment(0, -0.15),
      radius: 0.9,
      colors: [
        palette.enCave.withValues(alpha: palette.estSombre ? 0.09 : 0.08),
        Colors.transparent,
      ],
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, _width, _height),
      Paint()..shader = halo.createShader(const Rect.fromLTWH(0, 0, _width, _height)),
    );

    // 2. Double filet éditorial doré
    final orCadre = palette.enCave.withValues(alpha: palette.estSombre ? 0.55 : 0.65);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(34, 34, _width - 68, _height - 68), const Radius.circular(24)),
      Paint()
        ..color = orCadre
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(46, 46, _width - 92, _height - 92), const Radius.circular(18)),
      Paint()
        ..color = orCadre.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // 3. En-tête éditorial
    _peindreTexte(
      canvas,
      tr('CHATMELIER · ATLAS VITICOLE', 'CHATMELIER · WINE ATLAS'),
      const Offset(_width / 2, 92),
      TextStyle(
        fontSize: 20,
        letterSpacing: 4.5,
        fontWeight: FontWeight.w700,
        color: palette.enCave,
      ),
      centrer: true,
    );

    _peindreTexte(
      canvas,
      tr('Mon Atlas à gratter', 'My Scratch-Off Atlas'),
      const Offset(_width / 2, 134),
      TextStyle(
        fontSize: 54,
        fontWeight: FontWeight.w700,
        fontFamily: 'serif',
        color: palette.texteLabel,
      ),
      centrer: true,
    );

    if (filtreLibelle != null && filtreLibelle.isNotEmpty) {
      _peindreTexte(
        canvas,
        filtreLibelle,
        const Offset(_width / 2, 206),
        TextStyle(
          fontSize: 22,
          fontStyle: FontStyle.italic,
          color: palette.texteLabelDiscret,
        ),
        centrer: true,
      );
    }

    // 4. Planisphère vectoriel Equal Earth pleine largeur (sans chrome UI)
    const mapMarginX = 64.0;
    const mapWidth = _width - mapMarginX * 2;
    final mapHeight = mapWidth / AtlasProjection.aspectRatio;
    const mapTop = 258.0;

    canvas.save();
    canvas.translate(mapMarginX, mapTop);
    canvas.clipRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, mapWidth, mapHeight), const Radius.circular(18)));
    final niveauCarte = niveau == AtlasGranularite.continent ? AtlasGranularite.continent : AtlasGranularite.pays;
    final painter = AtlasMapPainter(
      geom: geom,
      snapshot: snapshot,
      niveau: niveauCarte,
      palette: palette,
      zoom: 1.0,
      filtreStatut: filtreStatut,
    );
    painter.paint(canvas, Size(mapWidth, mapHeight));
    canvas.restore();

    // 5. Barre de 4 grands compteurs éditoriaux
    final kpiTop = mapTop + mapHeight + 52;
    final kpis = <(String, String)>[
      ('${snapshot.compter(AtlasGranularite.pays)}', tr('Pays', 'Countries')),
      ('${snapshot.compter(AtlasGranularite.region)}', tr('Régions', 'Regions')),
      ('${snapshot.compter(AtlasGranularite.appellation)}', tr('Appellations', 'Appellations')),
      ('${snapshot.compter(AtlasGranularite.domaine)}', tr('Domaines', 'Estates')),
    ];
    const cardGap = 20.0;
    const cardW = (_width - 128 - cardGap * 3) / 4;
    for (var i = 0; i < kpis.length; i++) {
      final left = 64.0 + i * (cardW + cardGap);
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(left, kpiTop, cardW, 132), const Radius.circular(18));
      canvas.drawRRect(rect, Paint()..color = palette.surfaceChrome.withValues(alpha: 0.92));
      canvas.drawRRect(
        rect,
        Paint()
          ..color = palette.bordureChrome
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      _peindreTexte(
        canvas,
        kpis[i].$1,
        Offset(left + cardW / 2, kpiTop + 26),
        TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: palette.enCave),
        centrer: true,
      );
      _peindreTexte(
        canvas,
        kpis[i].$2.toUpperCase(),
        Offset(left + cardW / 2, kpiTop + 86),
        TextStyle(fontSize: 16, letterSpacing: 1.6, fontWeight: FontWeight.w700, color: palette.texteLabelDiscret),
        centrer: true,
      );
    }

    // 6. Légende 3 états
    final legY = kpiTop + 172;
    final legItems = <(Color, String)>[
      (palette.enCave, tr('En cave', 'In cellar')),
      (palette.goute, tr('Goûté', 'Tasted')),
      (palette.lesDeux, tr('En cave & goûté', 'Cellar & tasted')),
    ];
    const totalLegW = 760.0;
    var cursorX = (_width - totalLegW) / 2;
    for (final (col, lib) in legItems) {
      canvas.drawCircle(Offset(cursorX + 16, legY + 14), 11, Paint()..color = col);
      if (col == palette.lesDeux) {
        canvas.drawCircle(
          Offset(cursorX + 16, legY + 14),
          11,
          Paint()
            ..color = palette.liseretLesDeux
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
      }
      _peindreTexte(
        canvas,
        lib,
        Offset(cursorX + 38, legY + 1),
        TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: palette.texteLabel),
      );
      cursorX += 265;
    }

    // 7. Top terroirs explorés (jusqu'à 5)
    final topTerritoires = [
      ...snapshot.regions.values,
      if (snapshot.regions.isEmpty) ...snapshot.pays.values,
    ]..sort((a, b) => (b.nbBouteillesCave + b.nbDegustations).compareTo(a.nbBouteillesCave + a.nbDegustations));

    if (topTerritoires.isNotEmpty) {
      final topY = legY + 64;
      _peindreTexte(
        canvas,
        tr('TERROIRS PHARES', 'SIGNATURE TERROIRS'),
        Offset(_width / 2, topY),
        TextStyle(fontSize: 16, letterSpacing: 2.8, fontWeight: FontWeight.w700, color: palette.texteLabelDiscret),
        centrer: true,
      );
      final noms = topTerritoires.take(5).map((t) => t.nom).join('  ·  ');
      _peindreTexte(
        canvas,
        noms,
        Offset(_width / 2, topY + 34),
        TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: palette.texteLabel),
        centrer: true,
        maxWidth: _width - 160,
      );
    }

    // 8. Pied de page signature
    _peindreTexte(
      canvas,
      'chatmelier.github.io',
      const Offset(_width / 2, _height - 86),
      TextStyle(fontSize: 18, letterSpacing: 2.0, color: palette.texteLabelDiscret),
      centrer: true,
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(_width.toInt(), _height.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  static void _peindreTexte(
    Canvas canvas,
    String text,
    Offset pos,
    TextStyle style, {
    bool centrer = false,
    double maxWidth = _width - 120,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: centrer ? TextAlign.center : TextAlign.left,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    final dx = centrer ? pos.dx - tp.width / 2 : pos.dx;
    tp.paint(canvas, Offset(dx, pos.dy));
  }
}
