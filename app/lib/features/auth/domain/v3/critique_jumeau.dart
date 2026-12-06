import 'dart:math' as math;

import '../../../../shared/utils/sans_accents.dart';
import '../../../cellar/domain/wine.dart';
import '../../../journal/domain/tasting_entry.dart';

/// Affinité statistique (corrélation de rang de Spearman) entre les notes de l'utilisateur
/// et un critique / guide œnologique présent sur `Wine.criticScores`.
class AffiniteCritique {
  final String critique;

  /// Corrélation de rang de Spearman $\rho \in [-1, +1]$.
  final double spearmanRho;

  /// Nombre de vins distincts notés par l'utilisateur ET par ce critique.
  final int vinsCommuns;

  const AffiniteCritique({
    required this.critique,
    required this.spearmanRho,
    required this.vinsCommuns,
  });

  /// Un « critique jumeau » fiable demande au moins 5 vins communs et $\rho \ge 0{,}45$.
  bool get estJumeau => vinsCommuns >= 5 && spearmanRho >= 0.45;
}

/// Moteur de découverte de « Critique jumeau » (Palais V3 · Cycle 2).
class CritiqueJumeau {
  CritiqueJumeau._();

  static final _reFraction = RegExp(r'(\d+(?:[.,]\d+)?)\s*(?:[-–]\s*(\d+(?:[.,]\d+)?))?\s*/\s*(\d+(?:[.,]\d+)?)');
  static final _reNombre = RegExp(r'(\d+(?:[.,]\d+)?)\s*(?:[-–]\s*(\d+(?:[.,]\d+)?))?');

  /// Normalise une note critique textuelle (`"92/100"`, `"92-94"`, `"17.5/20"`, `"4.3/5"`,
  /// `"94 pts"`, `"3 étoiles"`) sur une échelle 0–100, ou `null` si illisible.
  static double? normaliserNoteCritique(String brut) {
    final propre = brut.trim().replaceAll(',', '.');
    if (propre.isEmpty) return null;

    final frac = _reFraction.firstMatch(propre);
    if (frac != null) {
      final a = double.tryParse(frac.group(1)!);
      final b = frac.group(2) != null ? double.tryParse(frac.group(2)!) : null;
      final denom = double.tryParse(frac.group(3)!);
      if (a == null || denom == null || denom <= 0) return null;
      final val = b != null ? (a + b) / 2.0 : a;
      if (val < 0 || val > denom) return null;
      return (val / denom) * 100.0;
    }

    final lower = sansAccents(propre);
    final numMatch = _reNombre.firstMatch(propre);
    if (numMatch == null) return null;
    final a = double.tryParse(numMatch.group(1)!);
    final b = numMatch.group(2) != null ? double.tryParse(numMatch.group(2)!) : null;
    if (a == null) return null;
    final val = b != null ? (a + b) / 2.0 : a;

    if (lower.contains('etoile') || lower.contains('star') || lower.contains('bicchier')) {
      if (val <= 3.0) return (val / 3.0) * 100.0;
      if (val <= 5.0) return (val / 5.0) * 100.0;
    }
    if (val > 50.0 && val <= 100.0) return val;
    if (val >= 10.0 && val <= 20.0) return (val / 20.0) * 100.0;
    if (val > 0.0 && val <= 5.0) return (val / 5.0) * 100.0;
    return null;
  }

  /// Regroupe les variantes d'un même critique (`RP`, `Parker`, `Wine Advocate`…).
  static String normaliserNomCritique(String brut) {
    final t = sansAccents(brut).trim();
    if (t.isEmpty) return '';
    if (t.contains('parker') || t.contains('wine advocate') || t == 'rp' || t == 'wa') {
      return 'Robert Parker · Wine Advocate';
    }
    if (t.contains('rvf') || t.contains('revue du vin')) {
      return 'La Revue du vin de France';
    }
    if (t.contains('bettane') || t.contains('desseauve') || t == 'b+d' || t == 'bd') {
      return 'Bettane+Desseauve';
    }
    if (t.contains('suckling') || t == 'js') return 'James Suckling';
    if (t.contains('jancis') || t.contains('robinson') || t == 'jr') return 'Jancis Robinson';
    if (t.contains('vinous') || t.contains('galloni') || t == 'ag') return 'Vinous';
    if (t.contains('spectator') || t == 'ws') return 'Wine Spectator';
    if (t.contains('decanter')) return 'Decanter';
    if (t.contains('jeb dunnuck') || t.contains('dunnuck') || t == 'jd') return 'Jeb Dunnuck';
    if (t.contains('hachette')) return 'Guide Hachette';
    if (t.contains('vivino')) return 'Vivino';
    return brut.trim();
  }

  /// Corrélation de rang de Spearman $\rho$ avec gestion exacte des ex-aequo (rangs moyens).
  /// Retourne `null` si moins de 3 paires ou si l'une des séries est constante.
  static double? spearman(List<double> x, List<double> y) {
    if (x.length != y.length || x.length < 3) return null;
    final rx = _rangsMoyens(x);
    final ry = _rangsMoyens(y);
    final n = rx.length;

    var mx = 0.0;
    var my = 0.0;
    for (var i = 0; i < n; i++) {
      mx += rx[i];
      my += ry[i];
    }
    mx /= n;
    my /= n;

    var num = 0.0;
    var dx2 = 0.0;
    var dy2 = 0.0;
    for (var i = 0; i < n; i++) {
      final a = rx[i] - mx;
      final b = ry[i] - my;
      num += a * b;
      dx2 += a * a;
      dy2 += b * b;
    }
    if (dx2 <= 1e-12 || dy2 <= 1e-12) return null;
    return (num / math.sqrt(dx2 * dy2)).clamp(-1.0, 1.0);
  }

  static List<double> _rangsMoyens(List<double> v) {
    final n = v.length;
    final idx = List<int>.generate(n, (i) => i)..sort((a, b) => v[a].compareTo(v[b]));
    final rangs = List<double>.filled(n, 0.0);
    var i = 0;
    while (i < n) {
      var j = i;
      while (j + 1 < n && (v[idx[j + 1]] - v[idx[i]]).abs() <= 1e-9) {
        j++;
      }
      final rangMoyen = (i + j) / 2.0 + 1.0;
      for (var k = i; k <= j; k++) {
        rangs[idx[k]] = rangMoyen;
      }
      i = j + 1;
    }
    return rangs;
  }

  /// Calcule les affinités critiques triées par $\rho$ décroissant pour les critiques ayant
  /// au moins [minVinsCommuns] (par défaut 5) vins notés en commun avec l'utilisateur.
  static List<AffiniteCritique> analyser({
    required List<TastingEntry> journal,
    required Map<String, Wine> vinsParId,
    int minVinsCommuns = 5,
  }) {
    // Moyenne des notes utilisateur par wineId (entrées utilisables uniquement).
    final sommes = <String, double>{};
    final comptes = <String, int>{};
    for (final e in journal) {
      if (!e.isUsableForTasteModel || e.displayRating == null) continue;
      if (e.wineId.isEmpty) continue;
      sommes[e.wineId] = (sommes[e.wineId] ?? 0.0) + e.displayRating!;
      comptes[e.wineId] = (comptes[e.wineId] ?? 0) + 1;
    }
    if (sommes.length < minVinsCommuns) return const [];

    // Collecter (noteUtilisateur, noteCritique) par critique normalisé.
    final pairesParCritique = <String, (List<double>, List<double>)>{};
    for (final entry in sommes.entries) {
      final vin = vinsParId[entry.key];
      if (vin == null || vin.criticScores.isEmpty) continue;
      final noteUser = entry.value / comptes[entry.key]!;

      final vusPourCeVin = <String>{};
      for (final cs in vin.criticScores) {
        final nom = normaliserNomCritique(cs.source);
        if (nom.isEmpty || !vusPourCeVin.add(nom)) continue;
        final noteCrit = normaliserNoteCritique(cs.score);
        if (noteCrit == null) continue;
        final pair = pairesParCritique.putIfAbsent(nom, () => (<double>[], <double>[]));
        pair.$1.add(noteUser);
        pair.$2.add(noteCrit);
      }
    }

    final resultats = <AffiniteCritique>[];
    for (final e in pairesParCritique.entries) {
      final xs = e.value.$1;
      final ys = e.value.$2;
      if (xs.length < minVinsCommuns) continue;
      final rho = spearman(xs, ys);
      if (rho == null) continue;
      resultats.add(AffiniteCritique(
        critique: e.key,
        spearmanRho: double.parse(rho.toStringAsFixed(3)),
        vinsCommuns: xs.length,
      ));
    }

    resultats.sort((a, b) {
      final cmp = b.spearmanRho.compareTo(a.spearmanRho);
      return cmp != 0 ? cmp : b.vinsCommuns.compareTo(a.vinsCommuns);
    });
    return resultats;
  }
}
