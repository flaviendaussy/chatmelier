import 'dart:math' as math;
import 'dart:typed_data';

import 'familles_v3.dart';

/// Issue d'un duel de démarrage ou de préférence (Palais V4 : autorise les goûts multimodaux).
enum IssueDuel {
  /// Le vin `winner` est préféré au vin `loser`.
  aGagne,

  /// Les deux styles plaisent (ancre multimodale : les deux deviennent des repères positifs).
  lesDeux,

  /// Aucun des deux styles n'attire (les deux deviennent des repoussoirs modérés).
  aucun;

  String get cle => switch (this) {
        aGagne => 'winner',
        lesDeux => 'both',
        aucun => 'neither',
      };

  static IssueDuel depuisCle(String? raw) => switch (raw?.trim().toLowerCase()) {
        'both' => lesDeux,
        'neither' => aucun,
        _ => aGagne,
      };
}

/// Une comparaison relative persistée (`public.tasting_comparisons`).
class ComparaisonV3 {
  final String? id;
  final FamilleV3 famille;
  final String? winnerWineId;
  final String? loserWineId;
  final VecteurVinV3 winnerVector;
  final VecteurVinV3 loserVector;

  /// `'onboarding_duel'`, `'soiree_prefere'`, `'consulter_choix'`, `'table_choix'`.
  final String context;
  final double weight;
  final DateTime createdAt;

  /// Issue du duel : `aGagne` (classique), `lesDeux` (multimodal) ou `aucun`.
  final IssueDuel issue;

  const ComparaisonV3({
    this.id,
    required this.famille,
    this.winnerWineId,
    this.loserWineId,
    required this.winnerVector,
    required this.loserVector,
    required this.context,
    this.weight = 1.0,
    required this.createdAt,
    this.issue = IssueDuel.aGagne,
  });

  /// JSON du `winner_vector` incluant l'issue multimodale (`_outcome`) si différente de `aGagne`.
  Map<String, dynamic> get winnerVectorJson => {
        ...winnerVector.toJson(),
        if (issue != IssueDuel.aGagne) '_outcome': issue.cle,
      };

  Map<String, dynamic> toJson({String? userId}) => {
        if (id != null) 'id': id,
        if (userId != null) 'user_id': userId,
        'famille': famille.cleSql,
        if (winnerWineId != null) 'winner_wine_id': winnerWineId,
        if (loserWineId != null) 'loser_wine_id': loserWineId,
        'winner_vector': winnerVectorJson,
        'loser_vector': loserVector.toJson(),
        'context': context,
        'weight': double.parse(weight.clamp(0.05, 3.0).toStringAsFixed(2)),
        'created_at': createdAt.toUtc().toIso8601String(),
      };

  static ComparaisonV3? fromJson(Map<String, dynamic> json) {
    final fam = FamilleV3.depuisCleSql(json['famille']?.toString());
    if (fam == null) return null;
    final winRaw = json['winner_vector'];
    final loseRaw = json['loser_vector'];
    if (winRaw is! Map || loseRaw is! Map) return null;
    final winMap = Map<String, dynamic>.from(winRaw);
    final issue = IssueDuel.depuisCle(winMap['_outcome']?.toString());
    return ComparaisonV3(
      id: json['id']?.toString(),
      famille: fam,
      winnerWineId: json['winner_wine_id']?.toString(),
      loserWineId: json['loser_wine_id']?.toString(),
      winnerVector: VecteurVinV3.fromJson(fam, winMap),
      loserVector: VecteurVinV3.fromJson(fam, Map<String, dynamic>.from(loseRaw)),
      context: (json['context'] ?? 'onboarding_duel').toString(),
      weight: ((json['weight'] as num?)?.toDouble() ?? 1.0).clamp(0.05, 3.0),
      createdAt: DateTime.tryParse('${json['created_at'] ?? ''}') ?? DateTime.now(),
      issue: issue,
    );
  }
}

/// Modèle bayésien Bradley-Terry (Laplace / EP 1-pas) sur les 6 axes sensoriels (Palais V3).
///
/// Permet à la fois :
/// 1. D'apprendre les directions de préférence à partir de comparaisons relatives $A \succ B$
///    (duels de démarrage, « préféré de la soirée », choix sur carte/Consulter).
/// 2. De sélectionner activement le prochain duel le plus informatif en maximisant
///    $H(\sigma(\kappa \mathbf{w}^\top \mathbf{d})) \cdot \sqrt{\sigma_d^2}$.
class ModeleBradleyTerry {
  /// Poids linéaires $\mathbf{w} \in \mathbb{R}^6$ sur `[fraicheur, douceur, corps, tanins, boise, evolution]`.
  final Float64List w;

  /// Variances diagonales $s_a^2 > 0$ de la covariance $\mathbf{\Sigma} = \operatorname{diag}(s_1^2,\dots,s_6^2)$.
  final Float64List variances;

  /// Nombre de comparaisons intégrées.
  final int nbDuels;

  ModeleBradleyTerry({
    required Float64List w,
    required Float64List variances,
    this.nbDuels = 0,
  })  : assert(w.length == 6 && variances.length == 6),
        w = Float64List.fromList(w),
        variances = Float64List.fromList(variances);

  factory ModeleBradleyTerry.initial() => ModeleBradleyTerry(
        w: Float64List(6),
        variances: Float64List.fromList(const [1.0, 1.0, 1.0, 1.0, 1.0, 1.0]),
        nbDuels: 0,
      );

  /// Entraîne un modèle à partir d'une suite ordonnée de comparaisons directionnelles d'une même famille.
  factory ModeleBradleyTerry.entrainer(Iterable<ComparaisonV3> comparaisons) {
    var m = ModeleBradleyTerry.initial();
    for (final c in comparaisons) {
      if (c.issue != IssueDuel.aGagne) continue;
      m = m.mettreAJour(
        c.winnerVector,
        c.loserVector,
        poids: c.weight,
        indicesActifs: indicesActifsDeFamilleV3(c.famille),
      );
    }
    return m;
  }

  static double _sigmoid(double x) {
    if (x >= 20) return 1.0;
    if (x <= -20) return 0.0;
    return 1.0 / (1.0 + math.exp(-x));
  }

  static double _entropieBinaire(double q) {
    final qc = q.clamp(1e-7, 1.0 - 1e-7);
    return -qc * math.log(qc) - (1.0 - qc) * math.log(1.0 - qc);
  }

  static double _tanh(double x) {
    if (x > 10) return 1.0;
    if (x < -10) return -1.0;
    final e2x = math.exp(2.0 * x);
    return (e2x - 1.0) / (e2x + 1.0);
  }

  /// Mise à jour bayésienne 1-pas (Laplace / EP) après un duel `gagnant > perdant`.
  ModeleBradleyTerry mettreAJour(
    VecteurVinV3 gagnant,
    VecteurVinV3 perdant, {
    double poids = 1.0,
    List<int>? indicesActifs,
  }) {
    if (poids <= 0 || gagnant.famille != perdant.famille) return this;
    final actifs = indicesActifs ?? indicesActifsDeFamilleV3(gagnant.famille);
    final d = Float64List(6);
    var dot = 0.0;
    var sigmaD2 = 0.0;
    for (final a in actifs) {
      final da = (gagnant[a] - perdant[a]) / 10.0;
      d[a] = da;
      dot += w[a] * da;
      sigmaD2 += variances[a] * da * da;
    }

    final p = _sigmoid(dot);
    final wNext = Float64List.fromList(w);
    final s2Next = Float64List.fromList(variances);
    final p1p = p * (1.0 - p);

    for (final a in actifs) {
      final da = d[a];
      if (da == 0.0) continue;
      final s2 = variances[a];
      wNext[a] = w[a] + (s2 * da / (sigmaD2 + 1.0)) * poids * (1.0 - p);
      final reduc = ((s2 * da * da * p1p * poids) / (1.0 + sigmaD2 * p1p * poids)).clamp(0.0, 0.95);
      s2Next[a] = (s2 * (1.0 - reduc)).clamp(0.05, 1.0);
    }

    return ModeleBradleyTerry(w: wNext, variances: s2Next, nbDuels: nbDuels + 1);
  }

  /// Probabilité prédictive marginale $P(A \succ B) = \sigma(\kappa \mathbf{w}^\top \mathbf{d})$.
  double probabiliteVictoire(VecteurVinV3 a, VecteurVinV3 b, {List<int>? indicesActifs}) {
    final actifs = indicesActifs ?? indicesActifsDeFamilleV3(a.famille);
    var dot = 0.0;
    var sigmaD2 = 0.0;
    for (final idx in actifs) {
      final d = (a[idx] - b[idx]) / 10.0;
      dot += w[idx] * d;
      sigmaD2 += variances[idx] * d * d;
    }
    final kappa = 1.0 / math.sqrt(1.0 + (math.pi / 8.0) * sigmaD2);
    return _sigmoid(kappa * dot);
  }

  /// Score d'acquisition active $H(\sigma(\kappa \mathbf{w}^\top \mathbf{d})) \cdot \sqrt{\sigma_d^2}$.
  double scoreAcquisition(VecteurVinV3 a, VecteurVinV3 b, {List<int>? indicesActifs}) {
    final actifs = indicesActifs ?? indicesActifsDeFamilleV3(a.famille);
    var dot = 0.0;
    var sigmaD2 = 0.0;
    for (final idx in actifs) {
      final d = (a[idx] - b[idx]) / 10.0;
      dot += w[idx] * d;
      sigmaD2 += variances[idx] * d * d;
    }
    if (sigmaD2 <= 1e-9) return 0.0;
    final kappa = 1.0 / math.sqrt(1.0 + (math.pi / 8.0) * sigmaD2);
    final q = _sigmoid(kappa * dot);
    return _entropieBinaire(q) * math.sqrt(sigmaD2);
  }

  /// Clé canonique non ordonnée d'une paire d'identifiants.
  static String cleDePaire(String idA, String idB) =>
      idA.compareTo(idB) <= 0 ? '$idA::$idB' : '$idB::$idA';

  /// Choisit parmi [candidats] la paire non encore posée maximisant l'information attendue.
  (T, T)? choisirProchainDuel<T>(
    List<T> candidats,
    VecteurVinV3 Function(T) vecteurDe, {
    Set<String> pairesDejaPosees = const {},
    required String Function(T) idDe,
    bool memeFamilleSeulement = true,
  }) {
    if (candidats.length < 2) return null;
    (T, T)? meilleure;
    var meilleurScore = -1.0;

    for (var i = 0; i < candidats.length; i++) {
      final va = vecteurDe(candidats[i]);
      final idA = idDe(candidats[i]);
      for (var j = i + 1; j < candidats.length; j++) {
        final vb = vecteurDe(candidats[j]);
        if (memeFamilleSeulement && va.famille != vb.famille) continue;
        final idB = idDe(candidats[j]);
        if (pairesDejaPosees.contains(cleDePaire(idA, idB))) continue;

        final s = scoreAcquisition(va, vb, indicesActifs: indicesActifsDeFamilleV3(va.famille));
        if (s > meilleurScore) {
          meilleurScore = s;
          meilleure = (candidats[i], candidats[j]);
        }
      }
    }
    return meilleure;
  }

  /// Utilité relative d'un vin candidat par rapport au neutre de sa famille (échelle centrée sur 0).
  double utiliteRelative(VecteurVinV3 vin) {
    if (nbDuels == 0) return 0.0;
    final actifs = indicesActifsDeFamilleV3(vin.famille);
    var total = 0.0;
    for (final idx in actifs) {
      final neutre = neutreDeFamilleV3(vin.famille, VecteurVinV3.ordreAxes[idx]);
      total += w[idx] * ((vin[idx] - neutre) / 10.0);
    }
    return total;
  }

  /// Traduit les poids Bradley-Terry appris en un `palaisDeDepart` 0–10 exploitable par toute l'app.
  Map<String, double> versPalaisDeDepart(FamilleV3 famille) {
    final out = <String, double>{};
    for (final idx in indicesActifsDeFamilleV3(famille)) {
      final axe = VecteurVinV3.ordreAxes[idx];
      if (variances[idx] >= 0.999 && w[idx].abs() < 0.02) continue;
      final neutre = neutreDeFamilleV3(famille, axe);
      final decale = (neutre + 3.2 * _tanh(w[idx] / 1.0)).clamp(0.5, 9.5);
      out[axe] = double.parse(decale.toStringAsFixed(1));
    }
    return out;
  }
}
