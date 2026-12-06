import 'dart:math' as math;

import '../../../menu_scan/domain/menu_table_matcher_engine.dart';
import '../../../menu_scan/domain/menu_wine.dart';

/// Consensus de table Nash / moyenne généralisée ($p = -0{,}5$) & sélection Pareto 2 bouteilles
/// (Palais V3 · Cycle 2).
///
/// Résout deux biais documentés de la V2 :
/// 1. Un convive au profil « sévère » (moyenne 60) vs « généreux » (moyenne 85) dominait
///    inégalement la moyenne : la normalisation intra-convive par rang centile sur une carte
///    ($|\mathcal{C}| \ge 4$) rend les voix comparables tout en préservant un plafond dur
///    quand une forte aversion est réveillée.
/// 2. `meilleurePaire` ne cherchait que dans les 12 premiers vins mono-bouteille : sur une
///    table polarisée (ex. 2 amateurs de Pauillac + 2 amateurs de Chablis), les deux meilleurs
///    vins de chaque camp étaient exclus du top 12 de compromis. Le pool Pareto réunit
///    le top 5 individuel de chaque convive + le top 3 par couleur (plafonné à 25 vins).
class ConsensusNash {
  ConsensusNash._();

  static const int seuilNormalisationCarte = 4;
  static const int topParConvive = 5;
  static const int topParCouleur = 3;
  static const int plafondPoolPareto = 25;

  /// Moyenne généralisée d'ordre $p = -0{,}5$ :
  /// $$U_{\text{table}}(w) = \left(\frac{1}{G}\sum_{g=1}^G \max(u_g^*(w),\, 10)^{-0{,}5}\right)^{-2} - P_{\text{aversion}}$$
  /// Pénalise fortement qu'un convive soit sacrifié sans s'effondrer sur un seul point.
  static double moyenneGeneralisee(Iterable<double> scores, {double malusAversionCollective = 0.0}) {
    var somme = 0.0;
    var n = 0;
    for (final s in scores) {
      final borne = math.max(s, 10.0);
      somme += 1.0 / math.sqrt(borne);
      n++;
    }
    if (n == 0) return 10.0;
    final inv = somme / n;
    final u = 1.0 / (inv * inv);
    return (u - malusAversionCollective).clamp(10.0, 100.0);
  }

  /// Normalise les scores bruts par convive sur une carte de vins ($|\mathcal{C}| \ge 4$) :
  /// $$u_g^*(w) = 0{,}5 \cdot u_g(w) + 0{,}5 \cdot \operatorname{percentile}_g(w) \cdot 100$$
  ///
  /// [aversionsFortes] : ensemble optionnel de paires `(wineId, guestId)` ayant déclenché une
  /// aversion forte — dans ce cas $u_g^*(w)$ reste plafonné au score brut (ou 35 max) afin
  /// qu'une normalisation par rang ne masque jamais un rejet franc.
  static Map<String, Map<String, double>> normaliserParConvive({
    required List<String> wineIds,
    required Map<String, Map<String, double>> brutsParVin,
    Set<(String, String)> aversionsFortes = const {},
  }) {
    if (wineIds.length < seuilNormalisationCarte) {
      return {
        for (final wId in wineIds) wId: Map<String, double>.from(brutsParVin[wId] ?? const {}),
      };
    }

    final guestIds = <String>{
      for (final m in brutsParVin.values) ...m.keys,
    };

    // Pour chaque convive, calcul des percentiles (rangs moyens dans [0, 1]).
    final percentilesParConvive = <String, Map<String, double>>{};
    for (final gId in guestIds) {
      final paires = <(String, double)>[
        for (final wId in wineIds)
          if (brutsParVin[wId]?[gId] case final s?) (wId, s),
      ]..sort((a, b) => a.$2.compareTo(b.$2));

      final n = paires.length;
      if (n <= 1) continue;
      final pcts = <String, double>{};
      var i = 0;
      while (i < n) {
        var j = i;
        while (j + 1 < n && (paires[j + 1].$2 - paires[i].$2).abs() <= 1e-9) {
          j++;
        }
        final rangMoyen = (i + j) / 2.0;
        final pct = rangMoyen / (n - 1);
        for (var k = i; k <= j; k++) {
          pcts[paires[k].$1] = pct;
        }
        i = j + 1;
      }
      percentilesParConvive[gId] = pcts;
    }

    final resultat = <String, Map<String, double>>{};
    for (final wId in wineIds) {
      final bruts = brutsParVin[wId] ?? const <String, double>{};
      final norm = <String, double>{};
      for (final entry in bruts.entries) {
        final gId = entry.key;
        final uBrut = entry.value;
        final pct = percentilesParConvive[gId]?[wId];
        var uNorm = pct == null ? uBrut : (0.5 * uBrut + 0.5 * pct * 100.0);
        // Plafond dur : une aversion forte reste <= 35, et un rejet (< 40) ne peut jamais être remonté au-dessus de son brut.
        if (aversionsFortes.contains((wId, gId))) {
          uNorm = math.min(uNorm, math.min(uBrut, 35.0));
        } else if (uBrut < 40.0) {
          uNorm = math.min(uNorm, uBrut);
        }
        norm[gId] = uNorm.clamp(10.0, 100.0);
      }
      resultat[wId] = norm;
    }
    return resultat;
  }

  /// Construit le pool candidat Pareto (dédupliqué, plafonné à [maxPool] = 25 vins) :
  /// union du top 5 individuel de chaque convive + top 3 par couleur + top mono-bouteille.
  static List<MenuTableMatchResult> construirePoolPareto(
    List<MenuTableMatchResult> classement, {
    int candidatsMono = 12,
    int maxPool = plafondPoolPareto,
  }) {
    if (classement.isEmpty) return const [];
    final pool = <MenuTableMatchResult>[];
    final vus = <String>{};

    void ajouter(MenuTableMatchResult r) {
      if (pool.length >= maxPool) return;
      if (vus.add(r.menuWine.id)) pool.add(r);
    }

    // 1. Top 5 individuel de chaque convive (en round-robin pour équité si beaucoup de convives).
    final buveurs = classement.first.guestScores.keys.toList();
    final topsParConvive = <String, List<MenuTableMatchResult>>{};
    for (final id in buveurs) {
      final tries = List<MenuTableMatchResult>.from(classement)
        ..sort((a, b) => (b.guestScores[id] ?? 0).compareTo(a.guestScores[id] ?? 0));
      topsParConvive[id] = tries.take(topParConvive).toList();
    }
    for (var rang = 0; rang < topParConvive; rang++) {
      for (final id in buveurs) {
        final liste = topsParConvive[id]!;
        if (rang < liste.length) ajouter(liste[rang]);
      }
    }

    // 2. Top 3 par couleur (rouge, blanc, rosé, bulles, autre).
    final parCouleur = <String, List<MenuTableMatchResult>>{};
    for (final r in classement) {
      final w = r.menuWine;
      final c = w.isSparkling
          ? 'sparkling'
          : w.isRose
              ? 'rose'
              : w.isRed
                  ? 'red'
                  : w.isWhite
                      ? 'white'
                      : 'other';
      (parCouleur[c] ??= []).add(r);
    }
    for (final liste in parCouleur.values) {
      for (final r in liste.take(topParCouleur)) {
        ajouter(r);
      }
    }

    // 3. Complément avec le top mono-bouteille.
    for (final r in classement.take(candidatsMono)) {
      ajouter(r);
    }

    return pool;
  }

  /// Trouve la meilleure paire de bouteilles sur le pool Pareto en maximisant
  /// `(couverts, U_table_paire)` avec $U_{\text{table\_paire}}$ = moyenne généralisée ($p = -0{,}5$)
  /// des meilleurs scores de chaque convive $\max(u_g(i), u_g(j))$.
  static PaireDeBouteilles? meilleurePairePareto(
    List<MenuTableMatchResult> classement, {
    int candidats = 12,
    double seuilCouverture = MenuTableMatcherEngine.seuilDeCouverture,
  }) {
    if (classement.length < 2) return null;
    final premier = classement.first;
    final buveurs = premier.guestScores.keys.toList();
    final seul = premier.guestScores.values.where((s) => s >= seuilCouverture).length;
    if (buveurs.length < 3 || seul >= 0.7 * buveurs.length) return null;

    final lot = construirePoolPareto(classement, candidatsMono: candidats);
    PaireDeBouteilles? meilleure;
    var meilleurUTable = -1.0;
    var meilleureSomme = -1.0;

    for (var i = 0; i < lot.length; i++) {
      for (var j = i + 1; j < lot.length; j++) {
        var couverts = 0;
        var somme = 0.0;
        final meilleursParConvive = <double>[];
        for (final id in buveurs) {
          final s = math.max(lot[i].guestScores[id] ?? 0.0, lot[j].guestScores[id] ?? 0.0);
          meilleursParConvive.add(s);
          somme += s;
          if (s >= seuilCouverture) couverts++;
        }
        final uTable = moyenneGeneralisee(meilleursParConvive);
        final meilleur = meilleure == null ||
            couverts > meilleure.couverts ||
            (couverts == meilleure.couverts && uTable > meilleurUTable + 1e-6) ||
            (couverts == meilleure.couverts &&
                (uTable - meilleurUTable).abs() <= 1e-6 &&
                somme > meilleureSomme);
        if (meilleur) {
          meilleure = PaireDeBouteilles(
            lot[i],
            lot[j],
            couverts: couverts,
            couvertsParLePremier: seul,
            buveurs: buveurs.length,
          );
          meilleurUTable = uTable;
          meilleureSomme = somme;
        }
      }
    }
    if (meilleure == null || meilleure.couverts < seul + 2) return null;
    return meilleure;
  }

  /// Classement complet d'une carte sous l'utilité Nash / moyenne généralisée ($p = -0{,}5$)
  /// à partir de scores individuels bruts par vin et malus collectifs d'aversion.
  static List<MenuTableMatchResult> classerAvecNash({
    required List<MenuWine> vins,
    required Map<String, Map<String, double>> scoresBrutsParVin,
    required Map<String, double> malusAversionParVin,
    required Map<String, List<String>> alertesParVin,
    Set<(String, String)> aversionsFortes = const {},
  }) {
    final ids = [for (final v in vins) v.id];
    final normalises = normaliserParConvive(
      wineIds: ids,
      brutsParVin: scoresBrutsParVin,
      aversionsFortes: aversionsFortes,
    );

    final out = <MenuTableMatchResult>[];
    for (final v in vins) {
      final norm = normalises[v.id] ?? const <String, double>{};
      final bruts = scoresBrutsParVin[v.id] ?? const <String, double>{};
      final uTable = moyenneGeneralisee(
        norm.values,
        malusAversionCollective: malusAversionParVin[v.id] ?? 0.0,
      );
      out.add(MenuTableMatchResult(
        menuWine: v,
        harmonyScore: double.parse(uTable.toStringAsFixed(1)),
        consensusRationale: '',
        guestScores: bruts,
        aversionAlerts: alertesParVin[v.id] ?? const [],
      ));
    }

    out.sort((a, b) => (b.harmonyScore + MenuTableMatcherEngine.bonusDeMaturite(b.menuWine))
        .compareTo(a.harmonyScore + MenuTableMatcherEngine.bonusDeMaturite(a.menuWine)));
    return out;
  }
}
