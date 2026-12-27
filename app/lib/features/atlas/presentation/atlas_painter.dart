import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';
import '../../../shared/utils/pays.dart';
import '../data/atlas_geometries.dart';
import '../domain/atlas_aggregator.dart';
import '../domain/atlas_models.dart';
import '../domain/atlas_projection.dart';

/// Palette complète d'une ambiance de « Mon Atlas » (Parchemin clair ou Ardoise & Or sombre).
class AtlasPalette {
  final bool estSombre;
  final Color ocean;
  final Color oceanVignette;
  final Color graticule;
  final Color terreNonGratte;
  final Color terreHachure;
  final Color bordureTerre;
  final Color bordureAopInexploree;
  final Color enCave;
  final Color goute;
  final Color lesDeux;
  final Color liseretLesDeux;
  final Color haloSelection;
  final Color texteLabel;
  final Color texteLabelDiscret;
  final Color boussole;
  final Color surfaceChrome;
  final Color bordureChrome;

  const AtlasPalette({
    required this.estSombre,
    required this.ocean,
    required this.oceanVignette,
    required this.graticule,
    required this.terreNonGratte,
    required this.terreHachure,
    required this.bordureTerre,
    required this.bordureAopInexploree,
    required this.enCave,
    required this.goute,
    required this.lesDeux,
    required this.liseretLesDeux,
    required this.haloSelection,
    required this.texteLabel,
    required this.texteLabelDiscret,
    required this.boussole,
    required this.surfaceChrome,
    required this.bordureChrome,
  });

  /// Direction A — « Ardoise & Or » (mode nuit / planisphère à gratter luxe).
  static const ardoise = AtlasPalette(
    estSombre: true,
    ocean: Color(0xFF0E0C12),
    oceanVignette: Color(0xFF17131E),
    graticule: Color(0x1AC9A84C),
    terreNonGratte: Color(0xFF231F29),
    terreHachure: Color(0x14C9A84C),
    bordureTerre: Color(0xFF473E4E),
    bordureAopInexploree: Color(0x40C9A84C),
    enCave: Color(0xFFD4AF37),
    goute: Color(0xFFA62B4D),
    lesDeux: Color(0xFF2D8A68),
    liseretLesDeux: Color(0xFFEBD07A),
    haloSelection: Color(0xFFF3DC8D),
    texteLabel: Color(0xFFF7F2E8),
    texteLabelDiscret: Color(0x99DFD3BC),
    boussole: Color(0x88C9A84C),
    surfaceChrome: Color(0xD9181420),
    bordureChrome: Color(0x44C9A84C),
  );

  /// Direction B — « Parchemin & Enluminure » (mode clair / atlas de sommelier).
  static const parchemin = AtlasPalette(
    estSombre: false,
    ocean: Color(0xFFF5EFE4),
    oceanVignette: Color(0xFFEBE1CF),
    graticule: Color(0x288C7553),
    terreNonGratte: Color(0xFFDDD1BC),
    terreHachure: Color(0x228C7553),
    bordureTerre: Color(0xFFB5A388),
    bordureAopInexploree: Color(0x558C7553),
    enCave: Color(0xFFD99B26),
    goute: Color(0xFF8B1E3F),
    lesDeux: Color(0xFF266D53),
    liseretLesDeux: Color(0xFFC9A84C),
    haloSelection: Color(0xFF8B1E3F),
    texteLabel: Color(0xFF2B211B),
    texteLabelDiscret: Color(0xD96E5B45),
    boussole: Color(0x998C7553),
    surfaceChrome: Color(0xEBFBF7F0),
    bordureChrome: Color(0x44A08A68),
  );

  Color couleurPour(AtlasStatut statut) => switch (statut) {
        AtlasStatut.inexplore => terreNonGratte,
        AtlasStatut.enCave => enCave,
        AtlasStatut.goute => goute,
        AtlasStatut.lesDeux => lesDeux,
      };
}

/// Peintre vectoriel haute-finition du planisphère à gratter (60 fps, 100 % hors-ligne).
class AtlasMapPainter extends CustomPainter {
  final AtlasGeometries geom;
  final AtlasSnapshot snapshot;
  final AtlasGranularite niveau;
  final AtlasPalette palette;
  final double zoom;
  final AtlasStatut? filtreStatut;
  final String? selectionId;

  const AtlasMapPainter({
    required this.geom,
    required this.snapshot,
    required this.niveau,
    required this.palette,
    required this.zoom,
    this.filtreStatut,
    this.selectionId,
  });

  bool _estVisible(AtlasStatut s) => s.correspondAuFiltre(filtreStatut);

  /// Couleur affichée pour un territoire visible : quand un filtre `En cave` ou `Goûté` est actif,
  /// tout territoire correspondant (y compris `lesDeux`) prend la teinte du filtre pour une lecture
  /// immédiate (« ma carte de cave » en or, « ma carte des dégustations » en bordeaux).
  Color _couleurVisible(AtlasStatut s) {
    if (filtreStatut != null && filtreStatut != AtlasStatut.lesDeux) {
      return palette.couleurPour(filtreStatut!);
    }
    return palette.couleurPour(s);
  }

  /// Regroupe les domaines trop proches en pixels à l'écran pour garder une carte aérée.
  static List<AtlasDomaineCluster> regrouperDomaines(
    List<AtlasDomainePoint> domaines,
    double largeurCarte,
    double zoom, {
    AtlasStatut? filtreStatut,
  }) {
    final filtres = [
      for (final d in domaines)
        if (d.statut.correspondAuFiltre(filtreStatut)) d,
    ];
    if (filtres.isEmpty) return const [];
    final pxSeuil = zoom >= 24.0 ? 10.0 : (zoom >= 18.0 ? 16.0 : 24.0);
    final seuilNorm = pxSeuil / (largeurCarte * zoom).clamp(1.0, 1e9);
    final seuil2 = seuilNorm * seuilNorm;
    final utilises = List<bool>.filled(filtres.length, false);
    final clusters = <AtlasDomaineCluster>[];
    for (var i = 0; i < filtres.length; i++) {
      if (utilises[i]) continue;
      utilises[i] = true;
      final groupe = <AtlasDomainePoint>[filtres[i]];
      var sx = filtres[i].position.dx;
      var sy = filtres[i].position.dy;
      for (var j = i + 1; j < filtres.length; j++) {
        if (utilises[j]) continue;
        final dx = filtres[j].position.dx - filtres[i].position.dx;
        final dy = filtres[j].position.dy - filtres[i].position.dy;
        if (dx * dx + dy * dy <= seuil2) {
          utilises[j] = true;
          groupe.add(filtres[j]);
          sx += filtres[j].position.dx;
          sy += filtres[j].position.dy;
        }
      }
      clusters.add(AtlasDomaineCluster(centre: Offset(sx / groupe.length, sy / groupe.length), domaines: groupe));
    }
    return clusters;
  }

  /// Détecte l'élément touché (en coordonnées normalisées de la carte).
  static AtlasSelection? detecterToucher({
    required Offset normPos,
    required AtlasGeometries geom,
    required AtlasSnapshot snapshot,
    required AtlasGranularite niveau,
    required double largeurCarte,
    required double zoom,
    AtlasStatut? filtreStatut,
  }) {
    bool ok(AtlasStatut s) => s.correspondAuFiltre(filtreStatut);

    // 1. Niveau Domaine : toucher un médaillon ou un cluster.
    if (niveau == AtlasGranularite.domaine) {
      final clusters = regrouperDomaines(snapshot.domaines, largeurCarte, zoom, filtreStatut: filtreStatut);
      final rayonTouch = 24.0 / (largeurCarte * zoom).clamp(1.0, 1e9);
      AtlasDomaineCluster? proche;
      var distMin = rayonTouch * rayonTouch;
      for (final c in clusters) {
        final d2 = (c.centre - normPos).distanceSquared;
        if (d2 < distMin) {
          distMin = d2;
          proche = c;
        }
      }
      if (proche != null) {
        return proche.estUnique ? AtlasSelectionDomaine(proche.domaines.first) : AtlasSelectionCluster(proche);
      }
      // Repli doux : toucher l'AOP dessous si on rate le pin.
    }

    // 2. Niveau Appellation (ou repli sous Domaine) : tester d'abord les AOP explorées visibles.
    if (niveau == AtlasGranularite.appellation || niveau == AtlasGranularite.domaine) {
      // Polygones EU réels explorés (plus petits d'abord pour privilégier les crus précis).
      final aopsExplorees = <AtlasAopGeom>[
        for (final entry in snapshot.appellations.entries)
          if (ok(entry.value.statut) && geom.aopParId[entry.key] != null) geom.aopParId[entry.key]!,
      ];
      aopsExplorees.sort((a, b) =>
          ((a.maxLon - a.minLon) * (a.maxLat - a.minLat)).compareTo((b.maxLon - b.minLon) * (b.maxLat - b.minLat)));
      for (final aop in aopsExplorees) {
        for (final ring in aop.anneaux) {
          if (AtlasProjection.pointInPolygon(normPos, ring)) {
            return AtlasSelectionTerritoire(snapshot.appellations[aop.id]!);
          }
        }
      }
      // Appellations hors Europe (silhouettes organiques).
      for (final entry in snapshot.polygonesHorsEu.entries) {
        final stats = snapshot.appellations[entry.key];
        if (stats != null && ok(stats.statut) && AtlasProjection.pointInPolygon(normPos, entry.value)) {
          return AtlasSelectionTerritoire(stats);
        }
      }
      // Tolérance au doigt pour les toutes petites AOP (Côte de Nuits, Pauillac…)
      final tol = 20.0 / (largeurCarte * zoom).clamp(1.0, 1e9);
      AtlasTerritoireStats? procheAop;
      var minD2 = tol * tol;
      for (final stats in snapshot.appellations.values) {
        if (!ok(stats.statut)) continue;
        final d2 = (stats.centre - normPos).distanceSquared;
        if (d2 < minD2) {
          minD2 = d2;
          procheAop = stats;
        }
      }
      if (procheAop != null) return AtlasSelectionTerritoire(procheAop);

      // Si on est assez zoomé pour voir les contours des AOP européennes non explorées,
      // toucher l'une d'elles l'ouvre vraiment au lieu de retomber sur le pays !
      if (zoom >= 5.0 && geom.aopEu.isNotEmpty) {
        final geo = AtlasProjection.unproject(normPos);
        AtlasAopGeom? meilleurInexplore;
        var minSurface = double.infinity;
        for (final aop in geom.aopEu) {
          if (geo.lon < aop.minLon || geo.lon > aop.maxLon || geo.lat < aop.minLat || geo.lat > aop.maxLat) continue;
          final surf = (aop.maxLon - aop.minLon) * (aop.maxLat - aop.minLat);
          if (surf >= minSurface) continue;
          var dedans = false;
          for (final ring in aop.anneaux) {
            if (AtlasProjection.pointInPolygon(normPos, ring)) {
              dedans = true;
              break;
            }
          }
          if (dedans) {
            minSurface = surf;
            meilleurInexplore = aop;
          }
        }
        if (meilleurInexplore != null) {
          final existant = snapshot.appellations[meilleurInexplore.id];
          if (existant != null) return AtlasSelectionTerritoire(existant);
          return AtlasSelectionTerritoire(AtlasTerritoireStats(
            id: meilleurInexplore.id,
            niveau: AtlasGranularite.appellation,
            nom: meilleurInexplore.nom,
            sousTitre: Pays.nom(meilleurInexplore.codePays),
            statut: AtlasStatut.inexplore,
            nbBouteillesCave: 0,
            nbDegustations: 0,
            lon: meilleurInexplore.lon,
            lat: meilleurInexplore.lat,
            centre: meilleurInexplore.centre,
          ));
        }
      }
    }

    // 3. Niveau Région viticole : d'abord les régions explorées (la plus proche en cas de chevauchement),
    // puis les silhouettes de régions non encore grattées.
    if (niveau == AtlasGranularite.region) {
      AtlasTerritoireStats? regionDedans;
      var bestD2 = double.infinity;
      for (final r in AtlasRegions.toutes) {
        final poly = geom.polygonesRegions[r.id];
        final stats = snapshot.regions[r.id];
        if (poly != null && stats != null && ok(stats.statut) && AtlasProjection.pointInPolygon(normPos, poly)) {
          final d2 = (stats.centre - normPos).distanceSquared;
          if (d2 < bestD2) {
            bestD2 = d2;
            regionDedans = stats;
          }
        }
      }
      if (regionDedans != null) return AtlasSelectionTerritoire(regionDedans);

      // Tolérance au centre d'une région explorée
      final tol = 22.0 / (largeurCarte * zoom).clamp(1.0, 1e9);
      AtlasTerritoireStats? procheReg;
      var minD2 = tol * tol;
      for (final stats in snapshot.regions.values) {
        if (!ok(stats.statut)) continue;
        final d2 = (stats.centre - normPos).distanceSquared;
        if (d2 < minD2) {
          minD2 = d2;
          procheReg = stats;
        }
      }
      if (procheReg != null) return AtlasSelectionTerritoire(procheReg);

      // Silhouette d'une région connue (même non encore explorée ou hors filtre actif)
      AtlasRegionDef? regInexploree;
      var bestInexpD2 = double.infinity;
      for (final r in AtlasRegions.toutes) {
        final poly = geom.polygonesRegions[r.id];
        if (poly != null && AtlasProjection.pointInPolygon(normPos, poly)) {
          final d2 = (r.centre - normPos).distanceSquared;
          if (d2 < bestInexpD2) {
            bestInexpD2 = d2;
            regInexploree = r;
          }
        }
      }
      if (regInexploree != null) {
        final existant = snapshot.regions[regInexploree.id];
        if (existant != null) return AtlasSelectionTerritoire(existant);
        return AtlasSelectionTerritoire(AtlasTerritoireStats(
          id: regInexploree.id,
          niveau: AtlasGranularite.region,
          nom: regInexploree.nomAffiche,
          sousTitre: Pays.nom(regInexploree.codePays),
          statut: AtlasStatut.inexplore,
          nbBouteillesCave: 0,
          nbDegustations: 0,
          lon: regInexploree.lon,
          lat: regInexploree.lat,
          centre: regInexploree.centre,
        ));
      }
    }

    // 4. Niveau Pays ou Continent (ray-casting sur les vrais polygones pays ; ne ment jamais sur un
    // territoire exploré même si un filtre de statut le masque temporairement).
    for (final p in geom.pays) {
      for (final ring in p.anneaux) {
        if (AtlasProjection.pointInPolygon(normPos, ring)) {
          if (niveau == AtlasGranularite.continent) {
            final st = snapshot.continents[p.continent];
            if (st != null) return AtlasSelectionTerritoire(st);
            final cm = AtlasAggregator.continentsMeta[p.continent];
            if (cm != null) {
              return AtlasSelectionTerritoire(AtlasTerritoireStats(
                id: p.continent,
                niveau: AtlasGranularite.continent,
                nom: tr(cm.fr, cm.en),
                statut: AtlasStatut.inexplore,
                nbBouteillesCave: 0,
                nbDegustations: 0,
                lon: cm.lon,
                lat: cm.lat,
                centre: AtlasProjection.project(cm.lon, cm.lat),
              ));
            }
          } else {
            final st = snapshot.pays[p.code];
            if (st != null) return AtlasSelectionTerritoire(st);
            return AtlasSelectionTerritoire(AtlasTerritoireStats(
              id: p.code,
              niveau: AtlasGranularite.pays,
              nom: p.nomAffiche,
              statut: AtlasStatut.inexplore,
              nbBouteillesCave: 0,
              nbDegustations: 0,
              lon: p.lon,
              lat: p.lat,
              centre: p.centre,
            ));
          }
        }
      }
    }

    // Tolérance au doigt pour les petits pays explorés (Suisse, Liban, Luxembourg, Chypre…)
    if (niveau == AtlasGranularite.pays) {
      final tolPays = 14.0 / (largeurCarte * zoom).clamp(1.0, 1e9);
      AtlasTerritoireStats? prochePays;
      var minD2 = tolPays * tolPays;
      for (final st in snapshot.pays.values) {
        if (!ok(st.statut)) continue;
        final d2 = (st.centre - normPos).distanceSquared;
        if (d2 < minD2) {
          minD2 = d2;
          prochePays = st;
        }
      }
      if (prochePays != null) return AtlasSelectionTerritoire(prochePays);
    }
    return null;
  }

  Path _pathFromRing(List<Offset> ring, double scale) {
    final path = Path();
    if (ring.isEmpty) return path;
    path.moveTo(ring.first.dx * scale, ring.first.dy * scale);
    for (var i = 1; i < ring.length; i++) {
      path.lineTo(ring[i].dx * scale, ring[i].dy * scale);
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width; // coordonnées normalisées x ∈ [0, 1] → [0, s]

    // 1. Fond océan avec doux vignettage radial (effet papier / ardoise de galerie)
    final oceanRect = Offset.zero & size;
    final oceanPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, -0.05),
        radius: 0.92,
        colors: [palette.oceanVignette, palette.ocean],
      ).createShader(oceanRect);
    canvas.drawRect(oceanRect, oceanPaint);

    // 2. Quadrillage cartographique courbe Equal Earth (méridiens tous les 30°, parallèles tous les 20°)
    _dessinerGraticules(canvas, s);

    // 3. Rose des vents gravée dans l'Atlantique Sud-Ouest
    _dessinerBoussole(canvas, Offset(s * 0.13, size.height * 0.80), (s * 0.045) / math.sqrt(zoom.clamp(1.0, 4.0)));

    // 4. Couche de fond des pays (colorée au niveau Continent/Pays, ardoise/parchemin neutre au-delà)
    _dessinerPays(canvas, s);

    // 5. Couche Régions viticoles (niveau Région, et en filigrane sous AOP pour ne jamais perdre
    //    un terroir hors Europe lorsqu'on zoome en mode Auto ✦)
    if (niveau == AtlasGranularite.region) {
      _dessinerRegions(canvas, s);
    } else if (niveau == AtlasGranularite.appellation) {
      _dessinerRegions(canvas, s, filigrane: true);
    }

    // 6. Couche Appellations réelles (niveau AOP, et en filigrane sous Domaine)
    if (niveau == AtlasGranularite.appellation || niveau == AtlasGranularite.domaine) {
      _dessinerAppellations(canvas, s, filigrane: niveau == AtlasGranularite.domaine);
    }

    // 7. Couche Domaines (médaillons + clusters numérotés)
    if (niveau == AtlasGranularite.domaine) {
      _dessinerDomaines(canvas, s);
    }
  }

  void _dessinerGraticules(Canvas canvas, double s) {
    final paint = Paint()
      ..color = palette.graticule
      ..style = PaintingStyle.stroke
      ..strokeWidth = (0.7 / zoom).clamp(0.15, 0.8);

    // Parallèles (-40° à +60°)
    for (var lat = -40.0; lat <= 60.0; lat += 20.0) {
      final path = Path();
      for (var lon = -180.0; lon <= 180.0; lon += 10.0) {
        final p = AtlasProjection.project(lon, lat);
        if (lon == -180.0) {
          path.moveTo(p.dx * s, p.dy * s);
        } else {
          path.lineTo(p.dx * s, p.dy * s);
        }
      }
      canvas.drawPath(path, paint);
    }
    // Méridiens (-150° à +150°)
    for (var lon = -150.0; lon <= 150.0; lon += 30.0) {
      final path = Path();
      for (var lat = -56.0; lat <= 76.0; lat += 8.0) {
        final p = AtlasProjection.project(lon, lat);
        if (lat == -56.0) {
          path.moveTo(p.dx * s, p.dy * s);
        } else {
          path.lineTo(p.dx * s, p.dy * s);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  void _dessinerBoussole(Canvas canvas, Offset centre, double rayon) {
    if (zoom > 3.5) return; // discrète : s'efface en zoomant sur les terroirs
    final stroke = Paint()
      ..color = palette.boussole
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8 / zoom;
    final fill = Paint()
      ..color = palette.boussole
      ..style = PaintingStyle.fill;

    canvas.drawCircle(centre, rayon, stroke);
    canvas.drawCircle(centre, rayon * 0.65, stroke);
    for (var i = 0; i < 8; i++) {
      final ang = i * math.pi / 4.0 - math.pi / 2.0;
      final r = i.isEven ? rayon * 1.18 : rayon * 0.72;
      final w = i.isEven ? rayon * 0.16 : rayon * 0.09;
      final tip = centre + Offset(math.cos(ang) * r, math.sin(ang) * r);
      final left = centre + Offset(math.cos(ang + math.pi / 2) * w, math.sin(ang + math.pi / 2) * w);
      final right = centre + Offset(math.cos(ang - math.pi / 2) * w, math.sin(ang - math.pi / 2) * w);
      final half1 = Path()
        ..moveTo(centre.dx, centre.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(left.dx, left.dy)
        ..close();
      final half2 = Path()
        ..moveTo(centre.dx, centre.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(right.dx, right.dy)
        ..close();
      canvas.drawPath(half1, fill);
      canvas.drawPath(half2, stroke);
    }
  }

  void _dessinerPays(Canvas canvas, double s) {
    final modeCouleur = niveau == AtlasGranularite.continent || niveau == AtlasGranularite.pays;
    final strokeW = (0.75 / math.sqrt(zoom)).clamp(0.12, 0.85);
    final borderPaint = Paint()
      ..color = palette.bordureTerre
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW;

    for (final p in geom.pays) {
      AtlasStatut statut = AtlasStatut.inexplore;
      AtlasStatut? statutFiligrane;
      var estSelectionne = false;
      if (modeCouleur) {
        if (niveau == AtlasGranularite.continent) {
          final st = snapshot.continents[p.continent];
          if (st != null && _estVisible(st.statut)) statut = st.statut;
          estSelectionne = selectionId == p.continent;
        } else {
          final st = snapshot.pays[p.code];
          if (st != null && _estVisible(st.statut)) statut = st.statut;
          estSelectionne = selectionId == p.code;
        }
      } else {
        // Aux niveaux Région / AOP / Domaine, garder une douce teinte d'arrière-plan sur les pays
        // explorés pour qu'un pays sans polygone fin (ex. vin sans région renseignée) ne devienne
        // jamais gris vide lorsqu'on zoome !
        final st = snapshot.pays[p.code];
        if (st != null && _estVisible(st.statut)) {
          statutFiligrane = st.statut;
        }
        estSelectionne = selectionId == p.code;
      }

      final fillColor = statut.estExplore
          ? _couleurVisible(statut)
          : (statutFiligrane != null
              ? Color.lerp(palette.terreNonGratte, _couleurVisible(statutFiligrane), palette.estSombre ? 0.24 : 0.20)!
              : (modeCouleur ? palette.terreNonGratte : palette.terreNonGratte.withValues(alpha: palette.estSombre ? 0.88 : 0.72)));
      final fillPaint = Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill;

      for (final ring in p.anneaux) {
        final path = _pathFromRing(ring, s);
        canvas.drawPath(path, fillPaint);
        // Au niveau Continent, frontières internes très adoucies pour l'effet bloc continental.
        if (niveau == AtlasGranularite.continent && statut.estExplore) {
          canvas.drawPath(
            path,
            Paint()
              ..color = fillColor.withValues(alpha: 0.45)
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeW * 0.5,
          );
        } else {
          canvas.drawPath(path, borderPaint);
        }
        if (statut == AtlasStatut.lesDeux && modeCouleur && (filtreStatut == null || filtreStatut == AtlasStatut.lesDeux)) {
          canvas.drawPath(
            path,
            Paint()
              ..color = palette.liseretLesDeux
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeW * 1.45,
          );
        }
        if (estSelectionne) {
          canvas.drawPath(
            path,
            Paint()
              ..color = palette.haloSelection
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeW * 2.4,
          );
        }
      }
    }

    // Étiquettes discrètes de continents au niveau Continent
    if (niveau == AtlasGranularite.continent) {
      for (final entry in AtlasAggregator.continentsMeta.entries) {
        final st = snapshot.continents[entry.key];
        final centre = AtlasProjection.project(entry.value.lon, entry.value.lat) * s;
        final actif = st != null && _estVisible(st.statut);
        _dessinerEtiquette(
          canvas,
          st?.nom ?? tr(entry.value.fr, entry.value.en),
          centre,
          taille: 9.5 / math.sqrt(zoom),
          couleur: actif ? (palette.estSombre ? Colors.white : const Color(0xFF1F1713)) : palette.texteLabelDiscret,
          gras: actif,
        );
      }
    }
  }

  void _dessinerRegions(Canvas canvas, double s, {bool filigrane = false}) {
    final strokeW = (1.0 / zoom).clamp(0.14, 0.9);
    for (final r in AtlasRegions.toutes) {
      final poly = geom.polygonesRegions[r.id];
      if (poly == null) continue;
      final st = snapshot.regions[r.id];
      final actif = st != null && _estVisible(st.statut);
      final path = _pathFromRing(poly, s);

      if (!actif) {
        if (filigrane) continue;
        // Silhouette gravée discrète des grandes régions viticoles prêtes à être « grattées »
        canvas.drawPath(
          path,
          Paint()
            ..color = palette.bordureAopInexploree
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeW * 0.7,
        );
        continue;
      }

      final col = _couleurVisible(st.statut);
      if (!filigrane) {
        // Doux halo de profondeur sous le terroir
        canvas.drawPath(
          path,
          Paint()
            ..color = col.withValues(alpha: palette.estSombre ? 0.32 : 0.22)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, (4.0 / zoom).clamp(0.6, 4.0)),
        );
      }
      canvas.drawPath(path, Paint()..color = col.withValues(alpha: filigrane ? 0.24 : 0.90));
      canvas.drawPath(
        path,
        Paint()
          ..color = (st.statut == AtlasStatut.lesDeux ? palette.liseretLesDeux : col)
              .withValues(alpha: filigrane ? 0.55 : 1.0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = selectionId == r.id ? strokeW * 2.5 : strokeW * (filigrane ? 0.85 : 1.2),
      );
      if (!filigrane && zoom >= 3.2) {
        _dessinerEtiquette(
          canvas,
          r.nomAffiche,
          r.centre * s,
          taille: (10.5 / zoom).clamp(1.6, 5.5),
          couleur: palette.texteLabel,
          gras: true,
        );
      }
    }
  }

  void _dessinerAppellations(Canvas canvas, double s, {required bool filigrane}) {
    final strokeW = (0.9 / zoom).clamp(0.08, 0.55);

    // 1. Contours gravés très discrets des AOP européennes non explorées (quand on est assez zoomé)
    if (zoom >= 5.5) {
      final outlinePaint = Paint()
        ..color = palette.bordureAopInexploree.withValues(alpha: filigrane ? 0.16 : 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW * 0.55;
      for (final aop in geom.aopEu) {
        if (snapshot.appellations.containsKey(aop.id)) continue;
        for (final ring in aop.anneaux) {
          canvas.drawPath(_pathFromRing(ring, s), outlinePaint);
        }
      }
    }

    // 2. Vrais polygones colorés des AOP européennes explorées
    for (final entry in snapshot.appellations.entries) {
      final st = entry.value;
      if (!_estVisible(st.statut)) continue;
      final aopEu = geom.aopParId[entry.key];
      final rings = aopEu != null
          ? aopEu.anneaux
          : (snapshot.polygonesHorsEu[entry.key] != null ? [snapshot.polygonesHorsEu[entry.key]!] : const <List<Offset>>[]);
      if (rings.isEmpty) continue;

      final col = _couleurVisible(st.statut);
      final sel = selectionId == entry.key;
      final fillAlpha = filigrane ? 0.24 : 0.88;
      final strokeCol = sel
          ? palette.haloSelection
          : (st.statut == AtlasStatut.lesDeux ? palette.liseretLesDeux : col);

      for (final ring in rings) {
        final path = _pathFromRing(ring, s);
        if (!filigrane && (sel || palette.estSombre)) {
          canvas.drawPath(
            path,
            Paint()
              ..color = (sel ? palette.haloSelection : col).withValues(alpha: sel ? 0.55 : 0.28)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, (sel ? 6.0 : 3.0) / zoom),
          );
        }
        canvas.drawPath(path, Paint()..color = col.withValues(alpha: fillAlpha));
        canvas.drawPath(
          path,
          Paint()
            ..color = strokeCol.withValues(alpha: filigrane ? 0.65 : 1.0)
            ..style = PaintingStyle.stroke
            ..strokeWidth = sel ? strokeW * 2.6 : strokeW * (st.statut == AtlasStatut.lesDeux ? 1.5 : 1.0),
        );
      }

      if (zoom >= 8.5 || sel) {
        _dessinerEtiquette(
          canvas,
          st.nom,
          st.centre * s,
          taille: (10.5 / zoom).clamp(0.75, 2.6),
          couleur: filigrane ? palette.texteLabelDiscret : palette.texteLabel,
          gras: !filigrane,
        );
      }
    }
  }

  void _dessinerDomaines(Canvas canvas, double s) {
    final clusters = regrouperDomaines(snapshot.domaines, s, zoom, filtreStatut: filtreStatut);
    final rayonBase = (7.2 / zoom).clamp(0.35, 3.0);

    for (final c in clusters) {
      final pos = c.centre * s;
      final col = _couleurVisible(c.statutDominant);
      final sel = c.estUnique && selectionId == c.domaines.first.id;

      // Halo lumineux
      canvas.drawCircle(
        pos,
        rayonBase * (sel ? 2.1 : 1.45),
        Paint()
          ..color = (sel ? palette.haloSelection : col).withValues(alpha: sel ? 0.42 : 0.24)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, rayonBase * 0.7),
      );

      if (c.estUnique) {
        // Médaillon de domaine (cercle bijou + liseré or + reflet)
        canvas.drawCircle(pos, rayonBase * (sel ? 1.25 : 1.0), Paint()..color = col);
        canvas.drawCircle(
          pos,
          rayonBase * (sel ? 1.25 : 1.0),
          Paint()
            ..color = sel || c.statutDominant == AtlasStatut.lesDeux ? palette.liseretLesDeux : Colors.white.withValues(alpha: 0.75)
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.3 / zoom).clamp(0.08, 0.6),
        );
        // Petit point spéculaire façon pierre polie
        canvas.drawCircle(
          pos - Offset(rayonBase * 0.28, rayonBase * 0.28),
          rayonBase * 0.24,
          Paint()..color = Colors.white.withValues(alpha: 0.55),
        );
        if (zoom >= 13.5 || sel) {
          _dessinerEtiquette(
            canvas,
            c.domaines.first.nom,
            pos + Offset(0, rayonBase * 2.1),
            taille: (10.0 / zoom).clamp(0.45, 1.5),
            couleur: palette.texteLabel,
            gras: sel,
          );
        }
      } else {
        // Pastille de regroupement (cluster numéroté)
        final rCluster = rayonBase * 1.35;
        canvas.drawCircle(pos, rCluster, Paint()..color = palette.surfaceChrome);
        canvas.drawCircle(
          pos,
          rCluster,
          Paint()
            ..color = col
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.8 / zoom).clamp(0.1, 0.8),
        );
        _dessinerEtiquette(
          canvas,
          '${c.domaines.length}',
          pos,
          taille: (10.5 / zoom).clamp(0.45, 1.6),
          couleur: palette.texteLabel,
          gras: true,
        );
      }
    }
  }

  void _dessinerEtiquette(
    Canvas canvas,
    String texte,
    Offset centre, {
    required double taille,
    required Color couleur,
    bool gras = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: texte,
        style: TextStyle(
          color: couleur,
          fontSize: taille,
          fontWeight: gras ? FontWeight.w600 : FontWeight.w500,
          letterSpacing: 0.3,
          shadows: [
            Shadow(
              color: palette.ocean.withValues(alpha: 0.85),
              blurRadius: taille * 0.4,
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, centre - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant AtlasMapPainter old) =>
      old.geom != geom ||
      old.snapshot != snapshot ||
      old.niveau != niveau ||
      old.palette != palette ||
      (old.zoom - zoom).abs() > 0.02 ||
      old.filtreStatut != filtreStatut ||
      old.selectionId != selectionId;
}
