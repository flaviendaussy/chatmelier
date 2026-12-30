import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'rayon_scanne.dart';

/// Silhouette physique d'une bouteille + de son étiquette détectée directement sur le téléphone
/// depuis la grille luminance `120×160` (`~1,2 ms`, 100 % Dart pur, `+0 ko` DEX).
class ContourBouteilleDetecte {
  final double xmin;
  final double ymin;
  final double xmax;
  final double ymax;
  final double labelYmin;
  final double labelYmax;
  final double confiance;
  final bool estNeural;

  const ContourBouteilleDetecte({
    required this.xmin,
    required this.ymin,
    required this.xmax,
    required this.ymax,
    required this.labelYmin,
    required this.labelYmax,
    required this.confiance,
    this.estNeural = false,
  });

  double get largeur => (xmax - xmin).clamp(0.01, 1.0);
  double get hauteur => (ymax - ymin).clamp(0.01, 1.0);
  Offset get centre => Offset((xmin + xmax) * 0.5, ymin + hauteur * 0.45);
  Offset get centreEtiquette => Offset((xmin + xmax) * 0.5, (labelYmin + labelYmax) * 0.5);

  BoiteBouteille get boite => BoiteBouteille(
        ymin: ymin.clamp(0.0, 1.0),
        xmin: xmin.clamp(0.0, 1.0),
        ymax: ymax.clamp(0.0, 1.0),
        xmax: xmax.clamp(0.0, 1.0),
      );
}

/// Détecteur temps réel de contours de bouteilles et d'étiquettes sur la grille caméra `120×160`.
///
/// Trois rôles en Loupe AR Live :
/// 1. **Feedback instantané 0 ms** : verrouille visuellement les bouteilles avant même la réponse IA ;
/// 2. **Aimantage anti-dérive** : recale doucement les ancres horizontales sur l'axe réel des bouteilles ;
/// 3. **Détection des bouteilles non lues + pré-verrouillage cache collectif** : repère les nouvelles
///    bouteilles entrées à gauche/droite lors d'un panoramique et permet leur reconnaissance locale.
class DetecteurContoursBouteilles {
  DetecteurContoursBouteilles._();

  static const int maxContours = 24;

  /// Détecte les silhouettes de bouteilles et leurs zones d'étiquettes en `~1–1,5 ms`.
  static List<ContourBouteilleDetecte> detecter(
    Uint8List grille, {
    int largeur = 120,
    int hauteur = 160,
  }) {
    final totalPx = largeur * hauteur;
    if (grille.length < totalPx || largeur < 40 || hauteur < 60) return const [];

    final vx = Float32List(totalPx);
    final hy = Float32List(totalPx);

    // 1. Gradients verticaux (bords de bouteilles) et horizontaux (texte d'étiquette + étagères).
    for (var y = 1; y < hauteur - 1; y++) {
      final row = y * largeur;
      final rowUp = (y - 1) * largeur;
      final rowDn = (y + 1) * largeur;
      for (var x = 1; x < largeur - 1; x++) {
        vx[row + x] = (grille[row + x + 1] - grille[row + x - 1]).abs().toDouble();
        hy[row + x] = (grille[rowDn + x] - grille[rowUp + x]).abs().toDouble();
      }
    }

    // 2. Projection horizontale pour isoler les rangées d'étagères actives.
    const margeY = 10;
    const margeX = 6;
    final rowEnergy = Float32List(hauteur);
    final invSpanX = 1.0 / (largeur - margeX * 2);
    for (var y = margeY; y < hauteur - margeY; y++) {
      final row = y * largeur;
      var s = 0.0;
      for (var x = margeX; x < largeur - margeX; x++) {
        s += vx[row + x] + hy[row + x] * 0.7;
      }
      rowEnergy[y] = s * invSpanX;
    }

    final smoothR = Float32List(hauteur);
    var sumR = 0.0;
    var countR = 0;
    for (var y = margeY; y < hauteur - margeY; y++) {
      final a = math.max(margeY, y - 3);
      final b = math.min(hauteur - margeY - 1, y + 3);
      var s = 0.0;
      for (var k = a; k <= b; k++) {
        s += rowEnergy[k];
      }
      final val = s / (b - a + 1);
      smoothR[y] = val;
      sumR += val;
      countR++;
    }
    if (countR == 0) return const [];
    final meanR = sumR / countR;
    if (meanR < 4.5) return const []; // mur/sol uniforme sans bouteilles
    final seuilR = math.max(8.0, meanR * 0.90);

    // Extraction des bandes horizontales (avec découpe automatique aux séparateurs d'étagères).
    final bandes = <(int, int)>[];
    var dansBande = false;
    var b0 = margeY;
    for (var y = margeY; y < hauteur - margeY; y++) {
      final actif = smoothR[y] >= seuilR;
      if (actif && !dansBande) {
        dansBande = true;
        b0 = y;
      } else if ((!actif || y == hauteur - margeY - 1) && dansBande) {
        dansBande = false;
        final b1 = y;
        if (b1 - b0 < 14) continue;
        final pile = <(int, int)>[(b0, b1)];
        while (pile.isNotEmpty) {
          final (a, b) = pile.removeLast();
          if (b - a > 48) {
            final m0 = a + (b - a) ~/ 3;
            final m1 = a + (2 * (b - a)) ~/ 3;
            var splitY = m0;
            var minVal = smoothR[m0];
            var maxVal = smoothR[a];
            for (var yy = a; yy < b; yy++) {
              if (smoothR[yy] > maxVal) maxVal = smoothR[yy];
            }
            for (var yy = m0; yy < m1; yy++) {
              if (smoothR[yy] < minVal) {
                minVal = smoothR[yy];
                splitY = yy;
              }
            }
            if (minVal < maxVal * 0.82 && splitY - a >= 14 && b - splitY >= 14) {
              pile.add((splitY, b));
              pile.add((a, splitY));
              continue;
            }
          }
          if (b - a >= 14) bandes.add((a, b));
        }
      }
    }

    if (bandes.isEmpty) return const [];

    // 3. Dans chaque rangée, détection des bords verticaux de bouteilles + validation d'étiquette.
    final resultats = <ContourBouteilleDetecte>[];
    final colVe = Float32List(largeur);
    final colHy = Float32List(largeur);
    final sveS = Float32List(largeur);

    for (final (by0, by1) in bandes) {
      final bh = by1 - by0;
      final invBh = 1.0 / bh;
      for (var x = 4; x < largeur - 4; x++) {
        var sVe = 0.0;
        var sHy = 0.0;
        for (var y = by0; y < by1; y++) {
          final idx = y * largeur + x;
          sVe += vx[idx];
          sHy += hy[idx];
        }
        colVe[x] = sVe * invBh;
        colHy[x] = sHy * invBh;
      }

      var sumC = 0.0;
      for (var x = 6; x < largeur - 6; x++) {
        final v = (colVe[x - 1] + 2.0 * colVe[x] + colVe[x + 1]) * 0.25;
        sveS[x] = v;
        sumC += v;
      }
      final meanC = sumC / (largeur - 12);
      final seuilPic = math.max(6.5, meanC * 0.88);

      final pics = <int>[];
      for (var x = 6; x < largeur - 6; x++) {
        final v = sveS[x];
        if (v >= seuilPic && v >= sveS[x - 1] && v >= sveS[x + 1]) {
          if (pics.isEmpty || x - pics.last >= 7) {
            pics.add(x);
          } else if (v > sveS[pics.last]) {
            pics[pics.length - 1] = x;
          }
        }
      }

      for (var i = 0; i < pics.length - 1; i++) {
        final x0 = pics[i];
        final x1 = pics[i + 1];
        final bw = x1 - x0;
        if (bw < 8 || bw > 24) continue;

        final innerCount = math.max(1, bw - 3);
        var sumHy = 0.0;
        var sumVe = 0.0;
        for (var x = x0 + 2; x < x1 - 1; x++) {
          sumHy += colHy[x];
          sumVe += colVe[x];
        }
        final innerHy = sumHy / innerCount;
        final innerVe = sumVe / innerCount;

        // Compare le contraste goulot/épaule (haut) vs étiquette (milieu-bas) pour rejeter
        // les carreaux de fenêtres, rideaux ou fonds vides.
        final topY0 = math.max(4, by0 - (bh * 0.35).round());
        final topY1 = by0 + (bh * 0.18).round();
        final labY0 = by0 + (bh * 0.20).round();
        final labY1 = math.min(hauteur - 4, by1 - (bh * 0.08).round());
        final cx0 = x0 + 2;
        final cx1 = x1 - 2;
        if (cx1 <= cx0 || topY1 <= topY0 || labY1 <= labY0) continue;

        var sTop = 0.0;
        for (var y = topY0; y < topY1; y++) {
          final row = y * largeur;
          for (var x = cx0; x < cx1; x++) {
            sTop += grille[row + x];
          }
        }
        final lumTop = sTop / ((topY1 - topY0) * (cx1 - cx0));

        var sLab = 0.0;
        for (var y = labY0; y < labY1; y++) {
          final row = y * largeur;
          for (var x = cx0; x < cx1; x++) {
            sLab += grille[row + x];
          }
        }
        final lumLab = sLab / ((labY1 - labY0) * (cx1 - cx0));

        final aContrasteEtiquette = (lumLab - lumTop) >= 8.0;
        final aTexteEtiquette = innerHy >= 6.8 && innerVe >= 5.5;
        if (!aContrasteEtiquette && !aTexteEtiquette) continue;
        if (lumTop > 150.0 && lumLab > 150.0 && innerHy < 12.0) continue;

        final cy0 = math.max(4, by0 - (bh * 0.38).round());
        final cy1 = math.min(hauteur - 4, by1 + (bh * 0.08).round());
        final borderVe = (sveS[x0] + sveS[x1]) * 0.5;
        final conf = (borderVe * 0.03 + innerHy * 0.04 + math.max(0.0, lumLab - lumTop) * 0.015).clamp(0.1, 1.0);

        resultats.add(ContourBouteilleDetecte(
          xmin: x0 / largeur,
          ymin: cy0 / hauteur,
          xmax: x1 / largeur,
          ymax: cy1 / hauteur,
          labelYmin: labY0 / hauteur,
          labelYmax: labY1 / hauteur,
          confiance: conf,
        ));
      }
    }

    if (resultats.length > maxContours) {
      resultats.sort((a, b) => b.confiance.compareTo(a.confiance));
      return resultats.sublist(0, maxContours);
    }
    return resultats;
  }

  /// Compte les contours physiques visibles dans la fenêtre active `[0.06..0.94] × [0.12..0.92]`
  /// qui ne sont encore couverts ni par une ancre existante, ni (en option) par une zone déjà lue.
  static int compterNonAncrees(
    List<ContourBouteilleDetecte> contours,
    Iterable<Offset> centresAncres, {
    Iterable<({double x0, double y0, double x1, double y1})> zonesCouvertes = const [],
  }) {
    var count = 0;
    for (final c in contours) {
      if (c.confiance < 0.45) continue;
      final pt = c.centre;
      if (pt.dx < 0.06 || pt.dx > 0.94 || pt.dy < 0.12 || pt.dy > 0.92) continue;
      final dansZoneLue = zonesCouvertes.any(
        (z) => pt.dx >= z.x0 && pt.dx <= z.x1 && pt.dy >= z.y0 && pt.dy <= z.y1,
      );
      if (dansZoneLue) continue;
      final couverte = centresAncres.any(
        (a) => (a.dx - pt.dx).abs() <= 0.065 && (a.dy - pt.dy).abs() <= 0.14,
      );
      if (!couverte) count++;
    }
    return count;
  }

  /// Calcule un recadrage vertical serré `[y0..y1]` autour des étagères actives détectées
  /// lorsque celles-ci n'occupent qu'une partie du viseur (ex. 1–2 rangées sur table ou rayon
  /// à hauteur d'yeux : élimine plafond/sol/table vide → +50 % de résolution utile sur les étiquettes).
  /// Retourne `null` si tout le cadre est rempli (rayon 4–5 étagères) ou si trop peu de contours.
  static ({double y0, double y1})? calculerRecadrageVerticalActif(
    List<ContourBouteilleDetecte> contours,
  ) {
    final fiables = [for (final c in contours) if (c.confiance >= 0.48) c];
    if (fiables.length < 2) return null;
    var minY = 1.0;
    var maxY = 0.0;
    for (final c in fiables) {
      if (c.ymin < minY) minY = c.ymin;
      if (c.ymax > maxY) maxY = c.ymax;
    }
    final y0 = (minY - 0.14).clamp(0.0, 0.45);
    final y1 = (maxY + 0.16).clamp(0.55, 1.0);
    final span = y1 - y0;
    // Ne recadre que si on gagne au moins 18 % de pixels utiles tout en gardant un cadre confortable.
    if (span < 0.38 || span > 0.82) return null;
    return (y0: y0, y1: y1);
  }

  /// Les rangées de bouteilles visibles, de haut en bas (deux rangées sont séparées par un vide de plus
  /// de 6 % entre les centres). Les rangées de moins de 3 contours sont du bruit : un carrelage, une affiche.
  static List<List<ContourBouteilleDetecte>> rangees(List<ContourBouteilleDetecte> contours) {
    final tries = [...contours]..sort((a, b) => a.centre.dy.compareTo(b.centre.dy));
    final out = <List<ContourBouteilleDetecte>>[];
    for (final c in tries) {
      if (out.isEmpty || c.centre.dy - out.last.last.centre.dy > 0.06) out.add([]);
      out.last.add(c);
    }
    return [for (final r in out) if (r.length >= 3) r];
  }

  /// Un rayon de magasin pris de loin : au moins 14 petites bouteilles sur au moins 3 étagères.
  ///
  /// Le nombre seul ne suffit pas : devant six bouteilles sur un plan de travail, les joints du carrelage
  /// donnent 14 contours et plus une fois sur trois (mesuré sur les sessions Android).
  static bool estRayonLarge(List<ContourBouteilleDetecte> contours) {
    if (contours.length < 14 || rangees(contours).length < 3) return false;
    final hauteurs = [for (final c in contours) c.hauteur]..sort();
    return hauteurs[hauteurs.length ~/ 2] <= 0.25;
  }

  /// Sur un rayon large, les **deux étagères voisines** à photographier maintenant : celles qui ont le plus
  /// de bouteilles [aLire], et à nombre voisin les plus proches du centre.
  ///
  /// `bande` est `null` si plus rien ne vaut une photo : moins de 3 bouteilles à lire, ou moins d'un quart
  /// de la paire (deux bouteilles qui entrent par le bord ne relancent pas un scan des mêmes étagères).
  /// `paireLisible` est faux si aucune paire ne tient dans 68 % du cadre : la règle ordinaire s'applique.
  static ({bool paireLisible, ({double y0, double y1})? bande}) choisirEtageres(
    List<ContourBouteilleDetecte> contours, {
    required bool Function(ContourBouteilleDetecte) aLire,
  }) {
    final r = rangees(contours);
    ({double y0, double y1})? choix;
    var paireLisible = false;
    var meilleur = 0.0;
    for (var i = 0; i + 1 < r.length; i++) {
      final paire = [...r[i], ...r[i + 1]];
      // 2 % au-dessus des goulots, 6 % sous les bouteilles : l'étiquette de prix est sur la tablette.
      final y0 = paire.map((c) => c.ymin).reduce(math.min) - 0.02;
      final y1 = paire.map((c) => c.ymax).reduce(math.max) + 0.06;
      if (y1 - y0 > 0.68) continue;
      paireLisible = true;
      final nb = paire.where(aLire).length;
      if (nb < 3 || nb < paire.length * 0.25) continue;
      final note = nb * (1.0 - ((y0 + y1) * 0.5 - 0.5).abs());
      if (note > meilleur) {
        meilleur = note;
        // Jamais moins de 40 % de la hauteur : au-delà, la caméra n'a plus de détail à donner.
        final manque = math.max(0.0, 0.40 - (y1 - y0)) * 0.5;
        choix = (
          y0: (y0 - manque).clamp(0.0, 0.60).toDouble(),
          y1: (y1 + manque).clamp(0.40, 1.0).toDouble(),
        );
      }
    }
    return (paireLisible: paireLisible, bande: choix);
  }
}
