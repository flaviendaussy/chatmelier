import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../../shared/utils/sans_accents.dart';
import 'rayon_scanne.dart';

/// Moteur 100 % Dart pur (`+0 ko` DEX) d'empreintes visuelles compactes d'étiquettes (« Shazam d'étiquettes »).
///
/// Extrait un vecteur normalisé de **48 flottants** (grille 4×4 de la zone centrale d'étiquette × 3 canaux
/// chromatiques centrés et normalisés L2, donc robuste aux variations de luminosité entre magasins).
/// Aucune photo brute ne quitte jamais le téléphone pour la mémoire collective : seul ce vecteur compact
/// (irréversible en image) est stocké dans `catalogue_rayons_communautaire`.
class EmpreinteEtiquette {
  EmpreinteEtiquette._();

  static const int dimension = 48;
  static const double seuilCorrespondanceForte = 0.93;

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

  /// Extrait l'empreinte 48 floats de la zone centrale d'étiquette dans [photo] pour [boite].
  static List<double>? extraireDepuisImage(img.Image photo, BoiteBouteille boite) {
    final w = photo.width;
    final h = photo.height;
    if (w < 16 || h < 16) return null;

    // On resserre légèrement vers le cœur de l'étiquette (évite le goulot et le fond d'étagère).
    final x0 = ((boite.xmin + boite.largeur * 0.12) * w).round().clamp(0, w - 4);
    final x1 = ((boite.xmax - boite.largeur * 0.12) * w).round().clamp(x0 + 4, w);
    final y0 = ((boite.ymin + boite.hauteur * 0.22) * h).round().clamp(0, h - 4);
    final y1 = ((boite.ymax - boite.hauteur * 0.14) * h).round().clamp(y0 + 4, h);
    final cw = x1 - x0;
    final ch = y1 - y0;
    if (cw < 4 || ch < 4) return null;

    final brut = List<double>.filled(dimension, 0.0);
    var idx = 0;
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
        brut[idx++] = sr * inv;
        brut[idx++] = sg * inv;
        brut[idx++] = sb * inv;
      }
    }

    // Centrage par moyenne (invariance à l'exposition / néon du magasin) puis normalisation L2.
    final moy = brut.reduce((a, b) => a + b) / dimension;
    var normSq = 0.0;
    for (var i = 0; i < dimension; i++) {
      brut[i] -= moy;
      normSq += brut[i] * brut[i];
    }
    if (normSq < 1e-8) return null;
    final invNorm = 1.0 / math.sqrt(normSq);
    return [for (final v in brut) double.parse((v * invNorm).toStringAsFixed(4))];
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

  /// Similarité cosinus (`-1..1`) entre deux empreintes normalisées de longueur 48.
  static double similariteCosinus(List<double> a, List<double> b) {
    if (a.length != dimension || b.length != dimension) return 0.0;
    var dot = 0.0;
    var na = 0.0;
    var nb = 0.0;
    for (var i = 0; i < dimension; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    final denom = math.sqrt(na * nb);
    return denom > 1e-9 ? (dot / denom).clamp(-1.0, 1.0) : 0.0;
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
}
