import 'dart:math' as math;
import 'dart:typed_data';

import '../../../../shared/utils/langue.dart';
import '../palais.dart';
import 'familles_v3.dart';

/// Un « Pôle de Plaisir » multimodal découvert dans une famille de vins (Palais V4).
///
/// Permet à un même utilisateur d'avoir plusieurs styles favoris distincts au sein d'une même
/// famille sans jamais les écraser en une moyenne artificielle — par exemple, en blanc sec :
/// - Pôle 1 : « Blancs vifs & sans bois » (Chablis, Pouilly-Fumé, Riesling)
/// - Pôle 2 : « Blancs amples & boisés » (Meursault, Puligny-Montrachet, Rioja Reserva)
class PoleDePlaisir {
  final FamilleV3 famille;

  /// Centroïde pondéré (0–10) sur les 6 axes.
  final VecteurVinV3 centre;

  /// Écarts-types adaptatifs par axe (rétractés vers les échelles de base).
  final Float64List ecartsTypes;

  /// Masse effective (somme des responsabilités pondérées).
  final double masse;

  /// Valence moyenne d'appréciation des vins du pôle (> 0).
  final double valenceMoyenne;

  /// Nombre de vins rattachés à ce pôle.
  final int nbVins;

  /// Exemples emblématiques (1 ou 2 meilleurs vins du pôle).
  final List<String> exemples;

  /// Libellé court localisé décrivant le style du pôle.
  final String libelle;

  PoleDePlaisir({
    required this.famille,
    required this.centre,
    required Float64List ecartsTypes,
    required this.masse,
    required this.valenceMoyenne,
    required this.nbVins,
    required this.exemples,
    required this.libelle,
  }) : ecartsTypes = Float64List.fromList(ecartsTypes);
}

/// Point pondéré utilisé pour l'extraction déterministe des pôles de plaisir ou des clusters de cave.
class ObservationPole {
  final VecteurVinV3 vecteur;
  final double poids;
  final double valence;
  final String? titre;

  const ObservationPole({
    required this.vecteur,
    required this.poids,
    required this.valence,
    this.titre,
  });
}

/// Extracteur déterministe de Pôles de Plaisir multimodaux (DP-Means + EM pondéré).
///
/// 100 % déterministe (aucun tirage aléatoire), < 1 ms en Dart pur, et normalisé par le nombre
/// d'axes actifs pour éviter le fléau de la dimension entre familles 5D et 6D.
class ExtracteurDePoles {
  ExtracteurDePoles._();

  /// Échelles de référence par axe `[acidity, sweetness, body, tannin, oak, evolution]`.
  static const List<double> echellesAxes = [2.0, 1.5, 2.2, 2.0, 2.1, 2.8];

  /// Distance RMS normalisée au-delà de laquelle une observation fonde un nouveau pôle.
  static const double seuilSeparationRms = 1.05;

  /// Écart absolu sur un axe clivant (boisé, tanins, fraîcheur, douceur) suffisant à séparer deux pôles.
  static const double seuilSeparationAxeClivant = 3.4;

  static const Set<int> _axesClivants = {
    VecteurVinV3.idxFraicheur,
    VecteurVinV3.idxDouceur,
    VecteurVinV3.idxTanins,
    VecteurVinV3.idxBoise,
  };

  /// Distance RMS normalisée entre deux vecteurs d'une même famille.
  static double distanceRms(VecteurVinV3 a, VecteurVinV3 b, {List<double>? echelles}) {
    final actifs = indicesActifsDeFamilleV3(a.famille);
    final sc = echelles ?? echellesAxes;
    var sum2 = 0.0;
    for (final idx in actifs) {
      final s = sc[idx] > 0.4 ? sc[idx] : 0.4;
      final d = (a[idx] - b[idx]) / s;
      sum2 += d * d;
    }
    return math.sqrt(sum2 / actifs.length);
  }

  /// Affinité gaussienne dans `(0, 1]` d'un vin [x] avec un [pole], tenant compte
  /// de la largeur adaptative de chaque axe du pôle.
  static double affinite(VecteurVinV3 x, PoleDePlaisir pole) {
    final actifs = indicesActifsDeFamilleV3(pole.famille);
    var sum2 = 0.0;
    for (final idx in actifs) {
      final s = pole.ecartsTypes[idx].clamp(1.2, 3.6);
      final d = (x[idx] - pole.centre[idx]) / s;
      sum2 += d * d;
    }
    // Normalisation par sqrt(dim) équivalente à ~2.2 axes effectifs pour une décroissance lisible.
    final dist2Norm = (sum2 / actifs.length) * 2.4;
    return math.exp(-0.5 * dist2Norm);
  }

  static bool _doitSeparer(VecteurVinV3 x, VecteurVinV3 centre) {
    if (distanceRms(x, centre) > seuilSeparationRms) return true;
    final actifs = indicesActifsDeFamilleV3(centre.famille);
    for (final idx in actifs) {
      if (_axesClivants.contains(idx) && (x[idx] - centre[idx]).abs() >= seuilSeparationAxeClivant) {
        return true;
      }
    }
    return false;
  }

  /// Extrait de 1 à [maxPoles] pôles de plaisir à partir des observations appréciées d'une famille.
  static List<PoleDePlaisir> extraire(
    FamilleV3 famille,
    List<ObservationPole> observationsPositives, {
    int maxPoles = 4,
  }) {
    final valides = [
      for (final o in observationsPositives)
        if (o.poids > 0 && o.valence > 0.10) o,
    ];
    if (valides.isEmpty) return const [];

    // 1. Initialisation gloutonne déterministe (du signal positif le plus fort au plus faible).
    final tries = [...valides]
      ..sort((a, b) {
        final cmp = (b.poids * b.valence).compareTo(a.poids * a.valence);
        if (cmp != 0) return cmp;
        return (a.titre ?? '').compareTo(b.titre ?? '');
      });

    final centres = <Float64List>[];
    for (final obs in tries) {
      if (centres.isEmpty) {
        centres.add(Float64List.fromList(obs.vecteur.valeurs));
        continue;
      }
      var plusProcheIdx = 0;
      var plusProcheDist = double.infinity;
      for (var k = 0; k < centres.length; k++) {
        final d = distanceRms(obs.vecteur, VecteurVinV3(famille: famille, valeurs: centres[k]));
        if (d < plusProcheDist) {
          plusProcheDist = d;
          plusProcheIdx = k;
        }
      }
      final cVec = VecteurVinV3(famille: famille, valeurs: centres[plusProcheIdx]);
      if (centres.length < maxPoles && _doitSeparer(obs.vecteur, cVec)) {
        centres.add(Float64List.fromList(obs.vecteur.valeurs));
      }
    }

    final kCount = centres.length;
    final n = valides.length;
    final resp = List<List<double>>.generate(n, (_) => List<double>.filled(kCount, 0.0));

    // 2. Raffinement EM doux (3 itérations) pour stabiliser les centroïdes.
    for (var iter = 0; iter < 3; iter++) {
      for (var i = 0; i < n; i++) {
        final v = valides[i].vecteur;
        var sumExp = 0.0;
        var minD2 = double.infinity;
        final d2s = List<double>.filled(kCount, 0.0);
        for (var k = 0; k < kCount; k++) {
          final d = distanceRms(v, VecteurVinV3(famille: famille, valeurs: centres[k]));
          final d2 = d * d * 2.2;
          d2s[k] = d2;
          if (d2 < minD2) minD2 = d2;
        }
        for (var k = 0; k < kCount; k++) {
          final e = math.exp(-(d2s[k] - minD2));
          resp[i][k] = e;
          sumExp += e;
        }
        for (var k = 0; k < kCount; k++) {
          resp[i][k] /= sumExp;
        }
      }

      for (var k = 0; k < kCount; k++) {
        final acc = Float64List(6);
        var wTot = 0.0;
        for (var i = 0; i < n; i++) {
          final w = valides[i].poids * math.max(0.2, valides[i].valence) * resp[i][k];
          wTot += w;
          for (var a = 0; a < 6; a++) {
            acc[a] += w * valides[i].vecteur[a];
          }
        }
        if (wTot > 1e-6) {
          for (var a = 0; a < 6; a++) {
            centres[k][a] = (acc[a] / wTot).clamp(0.0, 10.0);
          }
        }
      }
    }

    // 3. Construire les pôles finaux avec écarts-types rétractés et libellés.
    const mVarPrior = 2.5;
    final poles = <PoleDePlaisir>[];
    for (var k = 0; k < kCount; k++) {
      var masse = 0.0;
      var valNum = 0.0;
      var nbVins = 0;
      final varAcc = Float64List(6);
      final candidatsEx = <(String, double)>[];

      for (var i = 0; i < n; i++) {
        final r = resp[i][k];
        if (r < 0.08) continue;
        final w = valides[i].poids * r;
        masse += w;
        valNum += w * valides[i].valence;
        // Compter un vin dans son pôle dominant.
        var estDominant = true;
        for (var other = 0; other < kCount; other++) {
          if (resp[i][other] > r + 1e-9) {
            estDominant = false;
            break;
          }
        }
        if (estDominant) {
          nbVins++;
          if (valides[i].titre != null && valides[i].titre!.trim().isNotEmpty) {
            candidatsEx.add((valides[i].titre!.trim(), valides[i].poids * valides[i].valence));
          }
        }
        for (var a = 0; a < 6; a++) {
          final diff = valides[i].vecteur[a] - centres[k][a];
          varAcc[a] += w * diff * diff;
        }
      }

      if (masse < 0.25 || nbVins == 0) continue;

      final sigmas = Float64List(6);
      for (var a = 0; a < 6; a++) {
        final priorVar = echellesAxes[a] * echellesAxes[a];
        final postVar = (mVarPrior * priorVar + varAcc[a]) / (mVarPrior + masse);
        sigmas[a] = math.sqrt(postVar).clamp(1.25, 3.4);
      }

      candidatsEx.sort((a, b) => b.$2.compareTo(a.$2));
      final exemples = <String>[];
      for (final (t, _) in candidatsEx) {
        if (!exemples.contains(t)) exemples.add(t);
        if (exemples.length >= 2) break;
      }

      final cVec = VecteurVinV3(famille: famille, valeurs: centres[k]);
      poles.add(PoleDePlaisir(
        famille: famille,
        centre: cVec,
        ecartsTypes: sigmas,
        masse: masse,
        valenceMoyenne: (valNum / masse).clamp(0.1, 2.5),
        nbVins: nbVins,
        exemples: exemples,
        libelle: libelleDuPole(cVec),
      ));
    }

    poles.sort((a, b) => b.masse.compareTo(a.masse));
    return _distinguerLibellesDoublons(poles);
  }

  /// Si deux pôles d'une même famille reçoivent le même libellé générique (ex. deux
  /// « Rouges équilibrés » dont l'un est en foudre/cuve à 3.2 et l'autre en barrique à 4.8),
  /// les spécialise selon l'axe où ils divergent le plus.
  static List<PoleDePlaisir> _distinguerLibellesDoublons(List<PoleDePlaisir> poles) {
    if (poles.length < 2) return poles;
    final comptes = <String, int>{};
    for (final p in poles) {
      comptes[p.libelle] = (comptes[p.libelle] ?? 0) + 1;
    }
    if (!comptes.values.any((c) => c > 1)) return poles;

    final out = List<PoleDePlaisir>.from(poles);
    for (final lib in comptes.keys.where((k) => comptes[k]! > 1)) {
      final indices = [for (var i = 0; i < out.length; i++) if (out[i].libelle == lib) i];
      final famille = out[indices.first].famille;
      final actifs = indicesActifsDeFamilleV3(famille);
      // Trouver l'axe de plus forte amplitude entre ces pôles homonymes.
      var bestAxe = VecteurVinV3.idxBoise;
      var bestSpread = -1.0;
      for (final a in actifs) {
        final vals = [for (final i in indices) out[i].centre[a]];
        final spread = vals.reduce(math.max) - vals.reduce(math.min);
        if (spread > bestSpread) {
          bestSpread = spread;
          bestAxe = a;
        }
      }
      indices.sort((a, b) => out[a].centre[bestAxe].compareTo(out[b].centre[bestAxe]));
      for (var rang = 0; rang < indices.length; rang++) {
        final idx = indices[rang];
        final p = out[idx];
        final haut = rang == indices.length - 1;
        final bas = rang == 0;
        final suffixe = switch ((bestAxe, bas, haut)) {
          (VecteurVinV3.idxBoise, true, _) => tr('peu boisés', 'lightly oaked'),
          (VecteurVinV3.idxBoise, _, true) => tr('élevés sous bois', 'oak-aged'),
          (VecteurVinV3.idxCorps, true, _) => tr('plus légers', 'lighter'),
          (VecteurVinV3.idxCorps, _, true) => tr('plus amples', 'fuller'),
          (VecteurVinV3.idxTanins, true, _) => tr('plus souples', 'more supple'),
          (VecteurVinV3.idxTanins, _, true) => tr('plus structurés', 'more structured'),
          (VecteurVinV3.idxFraicheur, true, _) => tr('plus ronds', 'softer'),
          (VecteurVinV3.idxFraicheur, _, true) => tr('plus vifs', 'crisper'),
          (VecteurVinV3.idxEvolution, true, _) => tr('plus jeunes', 'younger'),
          (VecteurVinV3.idxEvolution, _, true) => tr('plus évolués', 'more mature'),
          _ => null,
        };
        if (suffixe != null) {
          out[idx] = PoleDePlaisir(
            famille: p.famille,
            centre: p.centre,
            ecartsTypes: p.ecartsTypes,
            masse: p.masse,
            valenceMoyenne: p.valenceMoyenne,
            nbVins: p.nbVins,
            exemples: p.exemples,
            libelle: '${p.libelle} · $suffixe',
          );
        }
      }
    }
    return out;
  }

  /// Agrégation Log-Sum-Exp (soft-max doux) sur les pôles de plaisir d'une famille.
  ///
  /// Permet de matcher fort l'un quelconque des pôles favoris sans jamais être pénalisé
  /// par l'éloignement d'un autre pôle (ex. Chablis sans bois vs Meursault boisé).
  static ({double valence, double affiniteMax, PoleDePlaisir? meilleur}) evaluerLogSumExp(
    VecteurVinV3 x,
    List<PoleDePlaisir> poles,
  ) {
    if (poles.isEmpty) return (valence: 0.0, affiniteMax: 0.0, meilleur: null);

    const beta = 4.0;
    final scores = <double>[];
    var maxScore = -1e9;
    var bestAff = 0.0;
    PoleDePlaisir? bestPole;

    for (final p in poles) {
      final aff = affinite(x, p);
      // Maturité du pôle : un pôle soutenu par 1 vin pèse déjà ~0,55, 3 vins ~0,88.
      final force = 1.0 - math.exp(-p.masse / 1.4);
      final s = aff * force * p.valenceMoyenne;
      scores.add(s);
      if (s > maxScore) maxScore = s;
      if (aff > bestAff) {
        bestAff = aff;
        bestPole = p;
      }
    }

    // Soft-max doux qui tend vers max(scores) tout en récompensant légèrement la cohérence.
    var sumExp = 0.0;
    for (final s in scores) {
      sumExp += math.exp(beta * (s - maxScore));
    }
    final lse = maxScore + math.log(sumExp / scores.length) / beta;
    // Toujours au moins aussi bon que le meilleur pôle pondéré (jamais tiré vers le bas par un 2e pôle loin !).
    final valence = math.max(maxScore, lse);
    return (valence: valence, affiniteMax: bestAff, meilleur: bestPole);
  }

  /// Extrait de 1 à [maxClusters] centroïdes de cave pour une famille (évite la moyenne centrale
  /// sur une cave bimodale sans-bois + très-boisé).
  static List<VecteurVinV3> clustersDeCave(
    FamilleV3 famille,
    List<(VecteurVinV3 vec, double poids)> bouteilles, {
    int maxClusters = 3,
  }) {
    final poles = extraire(
      famille,
      [for (final (v, p) in bouteilles) ObservationPole(vecteur: v, poids: p, valence: 1.0)],
      maxPoles: maxClusters,
    );
    return [for (final p in poles) p.centre];
  }

  /// Plages multimodales par axe déduites des pôles de plaisir (utilisées par le radar et
  /// l'explication pour toutes les familles, y compris Rosés, Bulles et Doux).
  static Map<String, List<Plage>> zonesDepuisPoles(FamilleV3 famille, List<PoleDePlaisir> poles) {
    if (poles.isEmpty) return const {};
    final out = <String, List<Plage>>{};
    for (final axe in axesDeFamilleV3(famille)) {
      final idx = VecteurVinV3.indexDeLAxe(axe);
      final brutes = <Plage>[
        for (final p in poles)
          (
            (p.centre[idx] - p.ecartsTypes[idx] * 0.75).clamp(0.0, 10.0),
            (p.centre[idx] + p.ecartsTypes[idx] * 0.75).clamp(0.0, 10.0),
          ),
      ]..sort((a, b) => a.$1.compareTo(b.$1));

      final fusion = <Plage>[];
      for (final z in brutes) {
        if (fusion.isNotEmpty && z.$1 <= fusion.last.$2 + 0.6) {
          fusion[fusion.length - 1] = (fusion.last.$1, math.max(fusion.last.$2, z.$2));
        } else {
          fusion.add(z);
        }
      }
      if (fusion.isNotEmpty) out[axe] = fusion;
    }
    return out;
  }

  /// Étiquette courte et naturelle d'un pôle de plaisir selon ses axes les plus marquants.
  static String libelleDuPole(VecteurVinV3 c) {
    switch (c.famille) {
      case FamilleV3.blancSec:
        if (c.boise >= 5.5 && c.fraicheur >= 6.0) {
          return tr('Blancs tendus & boisés', 'Taut, oaked whites');
        }
        if (c.boise >= 5.5) {
          return tr('Blancs amples & boisés', 'Rich, oaked whites');
        }
        if (c.boise <= 2.5 && c.fraicheur >= 7.0) {
          return tr('Blancs vifs & sans bois', 'Crisp, unoaked whites');
        }
        if (c.corps >= 6.5) {
          return tr('Blancs amples & généreux', 'Full-bodied whites');
        }
        if (c.boise <= 2.5) {
          return tr('Blancs purs sans bois', 'Pure, unoaked whites');
        }
        return tr('Blancs équilibrés', 'Balanced dry whites');

      case FamilleV3.rose:
        if (c.boise >= 4.5) {
          return tr('Rosés de gastronomie boisés', 'Oaked gastronomic rosés');
        }
        if (c.corps >= 5.5) {
          return tr('Rosés vineux & structurés', 'Structured rosés');
        }
        return tr('Rosés frais & vifs', 'Crisp, fresh rosés');

      case FamilleV3.bulles:
        if (c.douceur >= 3.0) {
          return tr('Bulles tendres & fruitées', 'Off-dry, fruity sparkling');
        }
        if (c.boise >= 4.5 || c.evolution >= 6.0) {
          return tr('Bulles vineuses & complexes', 'Vinous, complex sparkling');
        }
        return tr('Bulles droites & minérales', 'Crisp, mineral sparkling');

      case FamilleV3.doux:
        if (c.fraicheur >= 6.5) {
          return tr('Doux frais & équilibrés', 'Fresh, balanced sweet wines');
        }
        return tr('Doux riches & liquoreux', 'Rich, luscious sweet wines');

      case FamilleV3.rouge:
        if (c.boise >= 6.0 && c.corps >= 6.5) {
          return tr('Rouges puissants & boisés', 'Full-bodied, oaked reds');
        }
        if (c.tanins >= 6.2 && c.corps >= 6.8 && c.boise <= 3.8) {
          return tr('Rouges structurés peu boisés', 'Structured, lightly oaked reds');
        }
        if (c.tanins >= 6.2 && c.corps >= 6.8 && c.boise >= 4.2) {
          return tr('Rouges structurés & boisés', 'Structured, oaked reds');
        }
        if (c.tanins >= 6.8 && c.fraicheur >= 6.5) {
          return tr('Rouges tendus & charpentés', 'Vibrant, structured reds');
        }
        if (c.corps >= 7.2 && c.fraicheur <= 5.0) {
          return tr('Rouges amples & solaires', 'Generous, sun-drenched reds');
        }
        if (c.boise <= 2.5 && c.tanins <= 4.8) {
          return tr('Rouges souples sans bois', 'Supple, unoaked reds');
        }
        if (c.fraicheur >= 6.5 && c.tanins <= 5.5) {
          return tr('Rouges fins & frais', 'Fine, vibrant reds');
        }
        if (c.boise <= 2.8) {
          return tr('Rouges purs sans bois', 'Pure, unoaked reds');
        }
        if (c.boise >= 5.8) {
          return tr('Rouges élevés en barrique', 'Barrel-aged reds');
        }
        return tr('Rouges équilibrés', 'Balanced reds');
    }
  }
}
