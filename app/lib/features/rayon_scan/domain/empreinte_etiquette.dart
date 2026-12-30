import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../../shared/utils/sans_accents.dart';
import 'encodeur_trame_camera.dart';
import 'rayon_scanne.dart';

/// Moteur 100 % Dart pur (`+0 ko` DEX) d'empreintes visuelles compactes d'étiquettes (« Shazam d'étiquettes »).
///
/// Extrait un vecteur L2-normalisé de **48 flottants** sur le cœur de l'étiquette :
/// - 16 floats : contraste luminance centré (4×4) — capture la mise en page graphique indépendamment de l'exposition ;
/// - 16 floats : chromaticité `R - G` (4×4) — robuste aux néons froids vs ampoules chaudes ;
/// - 16 floats : chromaticité `B - G` (4×4) — sépare finement étiquettes turquoise, saumon, crème, or, bordeaux.
///
/// Aucune photo brute ne quitte jamais le téléphone pour la mémoire collective : seul ce vecteur compact
/// (irréversible en image) est stocké dans `catalogue_rayons_communautaire`.
class EmpreinteEtiquette {
  EmpreinteEtiquette._();

  static const int dimension = 48;
  static const int dimensionTexture = 64;
  static const double seuilCorrespondanceForte = 0.93;
  static const double seuilMatchStrict = 0.945;
  static const double margeMinimaleStricte = 0.040;
  static const double seuilMatchTresDistinct = 0.925;
  static const double margeTresDistincte = 0.085;

  static const Set<String> _nomsGeneriques = {
    // Mots seuls génériques (termes viticoles, appellations seules, cépages seuls, couleurs)
    'chateau', 'domaine', 'clos', 'maison', 'cuvee', 'bandol', 'bordeaux',
    'bourgogne', 'champagne', 'chablis', 'sancerre', 'provence', 'alsace',
    'loire', 'rhone', 'cassis', 'rouge', 'blanc', 'rose', 'wine', 'vin',
    'red', 'white', 'aligote', 'chardonnay', 'sauvignon', 'pinot', 'merlot',
    'syrah', 'grenache', 'cabernet', 'riesling', 'chenin',
    // Expressions génériques
    'white wine', 'red wine', 'rose wine', 'vin rouge', 'vin blanc', 'vin rose',
    'sauvignon blanc', 'pinot noir', 'pinot gris', 'cotes du rhone',
    'bandol rouge', 'bandol blanc', 'bandol rose', 'chilean red', 'french red',
    'grand cru', 'premier cru', 'appellation controlee',
    'malbec', 'shiraz', 'rioja', 'chianti', 'chianti riserva', 'pinot grigio',
    'prosecco', 'cava', 'valpolicella', 'primitivo', 'tempranillo', 'zinfandel',
    'viognier', 'gewurztraminer', 'muscadet', 'sauternes', 'barolo', 'barbaresco',
    'amarone', 'cabernet sauvignon', 'vinho verde', 'albarino', 'gavi', 'soave',
    'chateauneuf du pape', 'cotes du rhone villages', 'cotes de provence',
    'margaux', 'asti', 'blanquette de limoux',
  };

  static final RegExp _horsAlphaNum = RegExp(r'[^a-z0-9]+');
  static final RegExp _purementNumerique = RegExp(r'^\d+$');

  static String _normaliserIdentite(String? s) => sansAccents(s ?? '')
      .toLowerCase()
      .replaceAll(_horsAlphaNum, ' ')
      .trim();

  /// Garde-fou d'hygiène pour le cache visuel collectif (local + Supabase) :
  /// rejette les noms tronqués/génériques (« Chateau », « White Wine », « Bandol » seul)
  /// qui polluent la base et génèrent de faux `cache_hit`.
  static bool estIdentiteFiable({required String nom, String? producteur}) {
    final n = _normaliserIdentite(nom);
    if (n.length < 3 || _purementNumerique.hasMatch(n)) return false;
    if (_nomsGeneriques.contains(n)) {
      final p = _normaliserIdentite(producteur);
      if (p.length < 4 || p == n || _nomsGeneriques.contains(p)) return false;
    }
    return true;
  }

  /// Clé canonique partagée entre client et serveur (`producteur|nom|millesime|type`).
  static String cleVin({
    required String nom,
    String? producteur,
    int? millesime,
    String typeVin = 'red',
  }) {
    String clean(String? s) => sansAccents(s ?? '')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
    final p = clean(producteur);
    final n = clean(nom);
    final t = typeVin.toLowerCase().trim();
    final y = millesime != null ? '$millesime' : '';
    final brut = '$p|$n|$y|$t';
    return brut.length > 220 ? brut.substring(0, 220) : brut;
  }

  static List<double>? _finaliserVecteurChromaLuma(List<double> rs, List<double> gs, List<double> bs) {
    if (rs.length != 16 || gs.length != 16 || bs.length != 16) return null;
    var mr = 0.0, mg = 0.0, mb = 0.0;
    for (var i = 0; i < 16; i++) {
      mr += rs[i];
      mg += gs[i];
      mb += bs[i];
    }
    mr /= 16.0;
    mg /= 16.0;
    mb /= 16.0;
    final mlum = 0.30 * mr + 0.59 * mg + 0.11 * mb;

    final brut = List<double>.filled(dimension, 0.0);
    var normSq = 0.0;
    var idx = 0;
    for (var i = 0; i < 16; i++) {
      final lum = 0.30 * rs[i] + 0.59 * gs[i] + 0.11 * bs[i];
      final v0 = (lum - mlum) * 1.4;
      final v1 = (rs[i] - gs[i]) * 1.6;
      final v2 = (bs[i] - gs[i]) * 1.6;
      brut[idx++] = v0;
      brut[idx++] = v1;
      brut[idx++] = v2;
      normSq += v0 * v0 + v1 * v1 + v2 * v2;
    }
    if (normSq < 1e-8) return null;
    final invNorm = 1.0 / math.sqrt(normSq);
    return [for (final v in brut) double.parse((v * invNorm).toStringAsFixed(4))];
  }

  /// Extrait l'empreinte 48 floats de la zone cœur d'étiquette dans [photo] pour [boite].
  static List<double>? extraireDepuisImage(img.Image photo, BoiteBouteille boite) {
    final w = photo.width;
    final h = photo.height;
    if (w < 16 || h < 16) return null;

    // Cœur d'étiquette (évite le goulot et le haut du verre, maximisant la discrimination visuelle).
    final x0 = ((boite.xmin + boite.largeur * 0.10) * w).round().clamp(0, w - 4);
    final x1 = ((boite.xmax - boite.largeur * 0.10) * w).round().clamp(x0 + 4, w);
    final y0 = ((boite.ymin + boite.hauteur * 0.36) * h).round().clamp(0, h - 4);
    final y1 = ((boite.ymax - boite.hauteur * 0.12) * h).round().clamp(y0 + 4, h);
    final cw = x1 - x0;
    final ch = y1 - y0;
    if (cw < 4 || ch < 4) return null;

    final rs = List<double>.filled(16, 0.0);
    final gs = List<double>.filled(16, 0.0);
    final bs = List<double>.filled(16, 0.0);
    var cell = 0;
    for (var gy = 0; gy < 4; gy++) {
      final sy0 = y0 + (gy * ch) ~/ 4;
      final sy1 = math.max(sy0 + 1, y0 + ((gy + 1) * ch) ~/ 4);
      for (var gx = 0; gx < 4; gx++) {
        final sx0 = x0 + (gx * cw) ~/ 4;
        final sx1 = math.max(sx0 + 1, x0 + ((gx + 1) * cw) ~/ 4);
        var sr = 0.0;
        var sg = 0.0;
        var sb = 0.0;
        var n = 0;
        for (var y = sy0; y < sy1; y++) {
          for (var x = sx0; x < sx1; x++) {
            final p = photo.getPixel(x, y);
            sr += p.r.toDouble();
            sg += p.g.toDouble();
            sb += p.b.toDouble();
            n++;
          }
        }
        final inv = n > 0 ? 1.0 / (n * 255.0) : 0.0;
        rs[cell] = sr * inv;
        gs[cell] = sg * inv;
        bs[cell] = sb * inv;
        cell++;
      }
    }

    return _finaliserVecteurChromaLuma(rs, gs, bs);
  }

  /// Extrait la même empreinte 48 floats **directement depuis la trame caméra YUV420/BGRA en RAM**
  /// en `~0,2 ms` (zéro décodage JPEG !) pour le verrouillage instantané du cache collectif en AR Live.
  static List<double>? extraireDepuisTrameCamera(
    TrameCameraBrute t,
    BoiteBouteille boite,
  ) {
    if (t.largeur < 16 || t.hauteur < 16 || t.plan0.isEmpty) return null;
    final rot = ((t.rotationDegres % 360) + 360) % 360;

    final nx0 = (boite.xmin + boite.largeur * 0.10).clamp(0.0, 0.96);
    final nx1 = (boite.xmax - boite.largeur * 0.10).clamp(nx0 + 0.02, 1.0);
    final ny0 = (boite.ymin + boite.hauteur * 0.36).clamp(0.0, 0.96);
    final ny1 = (boite.ymax - boite.hauteur * 0.12).clamp(ny0 + 0.02, 1.0);

    final rs = List<double>.filled(16, 0.0);
    final gs = List<double>.filled(16, 0.0);
    final bs = List<double>.filled(16, 0.0);
    final yLen = t.plan0.length;
    final uPlan = t.plan1;
    final vPlan = t.plan2;
    final hasUv = !t.estBgra && uPlan != null && vPlan != null && uPlan.isNotEmpty && vPlan.isNotEmpty;
    final uLen = uPlan?.length ?? 0;
    final vLen = vPlan?.length ?? 0;

    // 3×3 sous-échantillons par cellule de la grille 4×4 = 144 pixels lus → ~0,15 ms !
    var cell = 0;
    for (var gy = 0; gy < 4; gy++) {
      for (var gx = 0; gx < 4; gx++) {
        var sr = 0.0, sg = 0.0, sb = 0.0;
        var n = 0;
        for (var sy = 0; sy < 3; sy++) {
          final pyNorm = ny0 + ((gy + (sy + 0.5) / 3.0) / 4.0) * (ny1 - ny0);
          for (var sx = 0; sx < 3; sx++) {
            final pxNorm = nx0 + ((gx + (sx + 0.5) / 3.0) / 4.0) * (nx1 - nx0);
            late final int ix;
            late final int iy;
            switch (rot) {
              case 90:
                ix = (pyNorm * t.largeur).floor().clamp(0, t.largeur - 1);
                iy = (t.hauteur - 1 - (pxNorm * t.hauteur).floor()).clamp(0, t.hauteur - 1);
              case 180:
                ix = (t.largeur - 1 - (pxNorm * t.largeur).floor()).clamp(0, t.largeur - 1);
                iy = (t.hauteur - 1 - (pyNorm * t.hauteur).floor()).clamp(0, t.hauteur - 1);
              case 270:
                ix = (t.largeur - 1 - (pyNorm * t.largeur).floor()).clamp(0, t.largeur - 1);
                iy = (pxNorm * t.hauteur).floor().clamp(0, t.hauteur - 1);
              default:
                ix = (pxNorm * t.largeur).floor().clamp(0, t.largeur - 1);
                iy = (pyNorm * t.hauteur).floor().clamp(0, t.hauteur - 1);
            }

            if (t.estBgra) {
              final idx = iy * t.bytesPerRow0 + ix * 4;
              if (idx + 2 < yLen) {
                sb += t.plan0[idx];
                sg += t.plan0[idx + 1];
                sr += t.plan0[idx + 2];
                n++;
              }
            } else {
              final yIdx = iy * t.bytesPerRow0 + ix;
              if (yIdx < yLen) {
                final yp = t.plan0[yIdx];
                if (!hasUv) {
                  sr += yp;
                  sg += yp;
                  sb += yp;
                  n++;
                } else {
                  final uIdx = (iy >> 1) * t.bytesPerRow1 + (ix >> 1) * t.pixelStride1;
                  final vIdx = (iy >> 1) * t.bytesPerRow2 + (ix >> 1) * t.pixelStride2;
                  if (uIdx < uLen && vIdx < vLen) {
                    final up = uPlan[uIdx] - 128;
                    final vp = vPlan[vIdx] - 128;
                    sr += (yp + ((1436 * vp) >> 10)).clamp(0, 255);
                    sg += (yp - ((352 * up + 731 * vp) >> 10)).clamp(0, 255);
                    sb += (yp + ((1814 * up) >> 10)).clamp(0, 255);
                    n++;
                  }
                }
              }
            }
          }
        }
        final inv = n > 0 ? 1.0 / (n * 255.0) : 0.0;
        rs[cell] = sr * inv;
        gs[cell] = sg * inv;
        bs[cell] = sb * inv;
        cell++;
      }
    }

    return _finaliserVecteurChromaLuma(rs, gs, bs);
  }

  /// Normalise L2 un vecteur de gradients orientés 4×4 cellules × 4 bins (`|gx|`, `|gy|`, `|gx+gy|`, `|gx-gy|`).
  static List<double>? _finaliserTextureDepuisGrille(Float32List lum16) {
    if (lum16.length != 256) return null;
    final bins = List<double>.filled(dimensionTexture, 0.0);
    var energie = 0.0;
    for (var y = 0; y < 16; y++) {
      final ym = y > 0 ? y - 1 : 0;
      final yp = y < 15 ? y + 1 : 15;
      final cellY = y >> 2; // 0..3
      for (var x = 0; x < 16; x++) {
        final xm = x > 0 ? x - 1 : 0;
        final xp = x < 15 ? x + 1 : 15;
        final gx = lum16[y * 16 + xp] - lum16[y * 16 + xm];
        final gy = lum16[yp * 16 + x] - lum16[ym * 16 + x];
        final d1 = (gx + gy) * 0.70710678;
        final d2 = (gx - gy) * 0.70710678;
        final cellX = x >> 2; // 0..3
        final base = (cellY * 4 + cellX) * 4;
        final agx = gx.abs();
        final agy = gy.abs();
        final ad1 = d1.abs();
        final ad2 = d2.abs();
        bins[base] += agx;
        bins[base + 1] += agy;
        bins[base + 2] += ad1;
        bins[base + 3] += ad2;
        energie += agx + agy;
      }
    }
    if (energie < 1.5) return null;
    var normSq = 0.0;
    for (var i = 0; i < dimensionTexture; i++) {
      normSq += bins[i] * bins[i];
    }
    if (normSq < 1e-8) return null;
    final inv = 1.0 / math.sqrt(normSq);
    return [for (final v in bins) double.parse((v * inv).toStringAsFixed(4))];
  }

  /// Extrait le descripteur texture/contours 64 floats du cœur d'étiquette dans [photo].
  static List<double>? extraireTextureDepuisImage(img.Image photo, BoiteBouteille boite) {
    final w = photo.width;
    final h = photo.height;
    if (w < 16 || h < 16) return null;
    final x0 = (boite.xmin + boite.largeur * 0.10).clamp(0.0, 0.96);
    final x1 = (boite.xmax - boite.largeur * 0.10).clamp(x0 + 0.02, 1.0);
    final y0 = (boite.ymin + boite.hauteur * 0.36).clamp(0.0, 0.96);
    final y1 = (boite.ymax - boite.hauteur * 0.12).clamp(y0 + 0.02, 1.0);
    final lum = Float32List(256);
    for (var gy = 0; gy < 16; gy++) {
      final py = ((y0 + ((gy + 0.5) / 16.0) * (y1 - y0)) * h).floor().clamp(0, h - 1);
      for (var gx = 0; gx < 16; gx++) {
        final px = ((x0 + ((gx + 0.5) / 16.0) * (x1 - x0)) * w).floor().clamp(0, w - 1);
        final p = photo.getPixel(px, py);
        lum[gy * 16 + gx] = (0.30 * p.r + 0.59 * p.g + 0.11 * p.b) / 255.0;
      }
    }
    return _finaliserTextureDepuisGrille(lum);
  }

  /// Extrait le même descripteur texture/contours 64 floats directement depuis la trame caméra
  /// YUV420/BGRA en RAM (`~0,15 ms`, zéro décodage JPEG).
  static List<double>? extraireTextureDepuisTrameCamera(
    TrameCameraBrute t,
    BoiteBouteille boite,
  ) {
    if (t.largeur < 16 || t.hauteur < 16 || t.plan0.isEmpty) return null;
    final rot = ((t.rotationDegres % 360) + 360) % 360;
    final x0 = (boite.xmin + boite.largeur * 0.10).clamp(0.0, 0.96);
    final x1 = (boite.xmax - boite.largeur * 0.10).clamp(x0 + 0.02, 1.0);
    final y0 = (boite.ymin + boite.hauteur * 0.36).clamp(0.0, 0.96);
    final y1 = (boite.ymax - boite.hauteur * 0.12).clamp(y0 + 0.02, 1.0);
    final yLen = t.plan0.length;
    final lum = Float32List(256);
    for (var gy = 0; gy < 16; gy++) {
      final pyNorm = y0 + ((gy + 0.5) / 16.0) * (y1 - y0);
      for (var gx = 0; gx < 16; gx++) {
        final pxNorm = x0 + ((gx + 0.5) / 16.0) * (x1 - x0);
        late final int ix;
        late final int iy;
        switch (rot) {
          case 90:
            ix = (pyNorm * t.largeur).floor().clamp(0, t.largeur - 1);
            iy = (t.hauteur - 1 - (pxNorm * t.hauteur).floor()).clamp(0, t.hauteur - 1);
          case 180:
            ix = (t.largeur - 1 - (pxNorm * t.largeur).floor()).clamp(0, t.largeur - 1);
            iy = (t.hauteur - 1 - (pyNorm * t.hauteur).floor()).clamp(0, t.hauteur - 1);
          case 270:
            ix = (t.largeur - 1 - (pyNorm * t.largeur).floor()).clamp(0, t.largeur - 1);
            iy = (pxNorm * t.hauteur).floor().clamp(0, t.hauteur - 1);
          default:
            ix = (pxNorm * t.largeur).floor().clamp(0, t.largeur - 1);
            iy = (pyNorm * t.hauteur).floor().clamp(0, t.hauteur - 1);
        }
        if (t.estBgra) {
          final idx = iy * t.bytesPerRow0 + ix * 4;
          if (idx + 2 < yLen) {
            final b = t.plan0[idx];
            final g = t.plan0[idx + 1];
            final r = t.plan0[idx + 2];
            lum[gy * 16 + gx] = (0.30 * r + 0.59 * g + 0.11 * b) / 255.0;
          }
        } else {
          final yIdx = iy * t.bytesPerRow0 + ix;
          if (yIdx < yLen) {
            lum[gy * 16 + gx] = t.plan0[yIdx] / 255.0;
          }
        }
      }
    }
    return _finaliserTextureDepuisGrille(lum);
  }

  /// Fusionne deux empreintes texture 64 floats (0,75 ancienne + 0,25 nouvelle) avec renormalisation L2.
  static List<double> fusionnerTextureL2(List<double> ancienne, List<double> nouvelle) =>
      _fusionnerL2Generique(ancienne, nouvelle, dimensionTexture);

  /// Fusionne deux empreintes normalisées (0,75 ancienne + 0,25 nouvelle) avec renormalisation L2.
  static List<double> fusionnerMoyenneL2(List<double> ancienne, List<double> nouvelle) =>
      _fusionnerL2Generique(ancienne, nouvelle, dimension);

  static List<double> _fusionnerL2Generique(List<double> ancienne, List<double> nouvelle, int dim) {
    if (ancienne.length != dim) return nouvelle;
    if (nouvelle.length != dim) return ancienne;
    final out = List<double>.filled(dim, 0.0);
    var normSq = 0.0;
    for (var i = 0; i < dim; i++) {
      final v = ancienne[i] * 0.75 + nouvelle[i] * 0.25;
      out[i] = v;
      normSq += v * v;
    }
    if (normSq < 1e-8) return ancienne;
    final inv = 1.0 / math.sqrt(normSq);
    return [for (final v in out) double.parse((v * inv).toStringAsFixed(4))];
  }

  /// Extrait les empreintes de plusieurs bouteilles d'une même photo en une seule passe de décodage.
  static Map<String, List<double>> extraireLot(Uint8List jpegBytes, List<BouteilleEnRayon> bouteilles) {
    if (bouteilles.isEmpty || jpegBytes.isEmpty) return const {};
    final decoded = img.decodeImage(jpegBytes);
    if (decoded == null) return const {};
    final out = <String, List<double>>{};
    for (final b in bouteilles) {
      if (b.boite == null) continue;
      final emp = extraireDepuisImage(decoded, b.boite!);
      if (emp != null) out[b.vin.id] = emp;
    }
    return out;
  }

  /// Extrait en une seule passe JPEG les deux empreintes (couleur 48 floats + texture 64 floats).
  static Map<String, ({List<double> couleur, List<double>? texture})> extraireLotComplet(
    Uint8List jpegBytes,
    List<BouteilleEnRayon> bouteilles,
  ) {
    if (bouteilles.isEmpty || jpegBytes.isEmpty) return const {};
    final decoded = img.decodeImage(jpegBytes);
    if (decoded == null) return const {};
    final out = <String, ({List<double> couleur, List<double>? texture})>{};
    for (final b in bouteilles) {
      if (b.boite == null) continue;
      final emp = extraireDepuisImage(decoded, b.boite!);
      if (emp == null) continue;
      final tex = extraireTextureDepuisImage(decoded, b.boite!);
      out[b.vin.id] = (couleur: emp, texture: tex);
    }
    return out;
  }

  /// Similarité cosinus générique (`-1..1`) pour deux vecteurs de même dimension non nulle.
  static double similariteCosinusGenerique(List<double> a, List<double> b) {
    if (a.isEmpty || a.length != b.length) return 0.0;
    var dot = 0.0;
    var na = 0.0;
    var nb = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    final denom = math.sqrt(na * nb);
    return denom > 1e-9 ? (dot / denom).clamp(-1.0, 1.0) : 0.0;
  }

  /// Similarité cosinus (`-1..1`) entre deux empreintes normalisées de longueur 48.
  static double similariteCosinus(List<double> a, List<double> b) {
    if (a.length != dimension || b.length != dimension) return 0.0;
    return similariteCosinusGenerique(a, b);
  }

  /// Trouve la meilleure correspondance visuelle au-dessus de [seuil] parmi des candidats connus.
  static ({String cle, double score})? meilleureCorrespondance(
    List<double> cible,
    Iterable<({String cle, List<double> empreinte})> candidats, {
    double seuil = seuilCorrespondanceForte,
  }) {
    if (cible.length != dimension) return null;
    String? meilleureCle;
    var meilleurScore = seuil;
    for (final c in candidats) {
      final s = similariteCosinus(cible, c.empreinte);
      if (s >= meilleurScore) {
        meilleurScore = s;
        meilleureCle = c.cle;
      }
    }
    if (meilleureCle == null) return null;
    return (cle: meilleureCle, score: meilleurScore);
  }

  /// Correspondance stricte anti-hallucination pour le verrouillage instantané sans appel IA :
  /// exige soit un score très haut (`>= 0,945`) avec marge nette (`>= 0,040`) sur le 2e candidat,
  /// soit un score fort (`>= 0,925`) avec marge très large (`>= 0,085`) — évite de confondre
  /// deux étiquettes beiges voisines !
  static ({String cle, double score, double marge})? meilleureCorrespondanceStricte(
    List<double> cible,
    Iterable<({String cle, List<double> empreinte})> candidats,
  ) {
    if (cible.length != dimension) return null;
    String? bestCle;
    var best = -1.0;
    var second = -1.0;
    for (final c in candidats) {
      final s = similariteCosinus(cible, c.empreinte);
      if (s > best) {
        second = best;
        best = s;
        bestCle = c.cle;
      } else if (s > second) {
        second = s;
      }
    }
    if (bestCle == null) return null;
    final marge = second > -0.5 ? (best - second) : 1.0;
    final valide = (best >= seuilMatchStrict && marge >= margeMinimaleStricte) ||
        (best >= seuilMatchTresDistinct && marge >= margeTresDistincte);
    if (!valide) return null;
    return (cle: bestCle, score: best, marge: marge);
  }
}
