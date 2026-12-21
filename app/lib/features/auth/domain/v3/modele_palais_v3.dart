import 'dart:math' as math;

import '../../../../shared/utils/langue.dart';
import '../../../../shared/utils/sans_accents.dart';
import '../../../cellar/domain/bottle.dart';
import '../../../cellar/domain/vins_connus/vins_connus.dart';
import '../../../cellar/domain/wine.dart';
import '../../../journal/domain/tasting_entry.dart';
import '../../../menu_scan/domain/carte_de_la_cave.dart';
import '../../../menu_scan/domain/explication_du_score.dart';
import '../../../menu_scan/domain/menu_wine.dart';
import '../apprentissage_du_palais.dart';
import '../aversion.dart';
import '../palais.dart';
import '../taste_profile.dart';
import 'auto_calibration.dart';
import 'bradley_terry.dart';
import 'calibration_utilisateur.dart';
import 'cold_start_v3.dart';
import 'critique_jumeau.dart';
import 'familles_v3.dart';
import 'poles_de_plaisir.dart';
import 'signatures_stylistiques.dart';

/// État d'une aversion réversible et progressive dans le Palais V3/V4.
class AversionAttenuee {
  final Aversion aversion;

  /// `true` si déclarée manuellement (`beta0 = 6`), `false` si apprise automatiquement (`beta0 = 3`).
  final bool declaree;

  /// Cumul pondéré $C_a = \sum_{i : \text{part}_a(x_i) \ge 0.6 \land v_i \ge 0.8} w_i$.
  final double contradictions;

  /// Nombre réel de vins contradictoires (pour l'affichage UI « X vins »).
  final int nbVinsContradictoires;

  /// Facteur d'atténuation $\gamma_a = \frac{\beta_0}{\beta_0 + C_a} \in (0, 1]$.
  final double facteurAttenuation;

  const AversionAttenuee({
    required this.aversion,
    required this.declaree,
    required this.contradictions,
    this.nbVinsContradictoires = 0,
    required this.facteurAttenuation,
  });

  /// À partir de là, l'aversion est nettement contredite : elle ne compte plus dans le score, et le Profil propose
  /// de la retirer (une aversion apprise d'elle-même est retirée sans le demander).
  static const double seuilDeContradiction = 3.0;

  /// Seuil à partir duquel l'écran Profil propose d'assouplir cette aversion en 1 tap.
  bool get proposerAssouplissement => contradictions >= seuilDeContradiction;
}

/// Résultat complet d'une évaluation Palais V4 sur un vin candidat.
///
/// Respecte strictement l'invariant d'explicabilité probabiliste :
/// `baseDepart + sum(raisons.map((r) => r.points)) == brut` (à $10^{-9}$ près),
/// avec probabilité calibrée `score`, fourchette crédible `[scoreMin, scoreMax]` (Option B),
/// note attendue `notePredite` et certitude décomposée (épistémique + aléatoire).
class ResultatV3 {
  final double score;
  final double brut;
  final double baseDepart;
  final double scoreMin;
  final double scoreMax;
  final double notePredite;
  final double confiance;
  final double incertitudeEpistemique;
  final double incertitudeAleatoire;
  final int nbVinsProches;
  final PoleDePlaisir? poleMatch;
  final List<RaisonDuScore> raisons;

  const ResultatV3({
    required this.score,
    required this.brut,
    this.baseDepart = ExplicationDuScore.depart,
    double? scoreMin,
    double? scoreMax,
    required this.notePredite,
    required this.confiance,
    this.incertitudeEpistemique = 0.0,
    this.incertitudeAleatoire = 0.0,
    this.nbVinsProches = 0,
    this.poleMatch,
    required this.raisons,
  })  : scoreMin = scoreMin ?? score,
        scoreMax = scoreMax ?? score;

  /// Écart fort entre prédiction calibrée et ressenti (`>= 2,2 pts` sur 10) : déclenche la puce « surprise ? ».
  bool estSurprise(double noteReelle) => (noteReelle - notePredite).abs() >= 2.2;

  /// Conversion directe vers [ExplicationDuScore] en exposant la certitude, la fourchette Option B
  /// et la note attendue pour tous les écrans existants.
  ExplicationDuScore versExplicationDuScore() => ExplicationDuScore(
        score: score,
        brut: brut,
        baseDepart: baseDepart,
        confiance: confiance,
        scoreMin: scoreMin,
        scoreMax: scoreMax,
        notePredite: notePredite,
        incertitudeAleatoire: incertitudeAleatoire,
        nbVinsProches: nbVinsProches,
        libellePole: poleMatch?.libelle,
        raisons: raisons,
      );
}

class _SignalJar {
  final VecteurVinV3 vecteur;
  final int axeIndex;
  final Set<int> axesExclus;

  /// `-1` pour `'trop'`, `+1` pour `'pas_assez'`, `0` pour `'juste'`.
  final int direction;
  final double poids;
  final double valenceReelle;

  const _SignalJar({
    required this.vecteur,
    required this.axeIndex,
    required this.axesExclus,
    required this.direction,
    required this.poids,
    required this.valenceReelle,
  });
}

class _ObservationV3 {
  final VecteurVinV3 vecteur;

  /// Valence d'appréciation ancrée sur `calibration.seuilAime` (corrige le biais bon acheteur).
  final double valence;

  /// Z-score relatif conservé pour les comparaisons internes éventuelles.
  final double zRelatif;
  final double poids;
  final String? titre;
  final double? noteReelle;
  final bool estVirtuel;
  final Set<SignatureStylistique> signatures;
  final List<String> cepages;
  final String? region;
  final String? appellation;
  final String? producteur;
  final double? alcoholPct;

  const _ObservationV3({
    required this.vecteur,
    required this.valence,
    required this.zRelatif,
    required this.poids,
    this.titre,
    this.noteReelle,
    this.estVirtuel = false,
    this.signatures = const {},
    this.cepages = const [],
    this.region,
    this.appellation,
    this.producteur,
    this.alcoholPct,
  });
}

/// Accumulateur Empirical Bayes robuste sur résidus LOO (Stage 2, anti-double-comptage).
///
/// Applique un écrêtage lisse de Huber sur les résidus (pour qu'un seul mauvais vin après
/// 8 réussites n'écrase jamais un cépage ou un domaine) et garantit la cohérence de signe
/// avec l'historique réel de la personne.
class _StatsResidu {
  double sumWr = 0.0;
  double sumWv = 0.0;
  double sumW = 0.0;

  static double _huber(double r) {
    const c = 1.3;
    final x = (r / c).clamp(-8.0, 8.0);
    final e2x = math.exp(2.0 * x);
    return c * ((e2x - 1.0) / (e2x + 1.0));
  }

  void ajouter(double poids, double residu, double valenceDirecte) {
    if (poids <= 0) return;
    sumWr += poids * _huber(residu);
    sumWv += poids * valenceDirecte;
    sumW += poids;
  }

  /// Effet résiduel rétracté vers 0, cohérent en signe avec l'historique direct.
  double effet(double lambda) {
    if (sumW <= 0) return 0.0;
    final effRes = sumWr / (lambda + sumW);
    final moyDir = sumWv / sumW;
    final plancherDir = 0.28 * (sumWv / (lambda + sumW));
    if (moyDir > 0.25) {
      return math.max(effRes, plancherDir);
    }
    if (moyDir < -0.25) {
      return math.min(effRes, plancherDir);
    }
    return effRes;
  }
}

/// Moteur prédictif du Palais (V3 → V4) — 100 % Dart pur, rapide (< 5 ms), déterministe.
///
/// Architecture en 2 étages probabilistes et multimodaux :
/// 1. **5 familles œnologiques dédiées** (`rouge`, `blancSec`, `rose`, `bulles`, `doux`) +
///    calibration ancrée sans biais de sélection (`seuilAime` $\in [6{,}0 ; 7{,}5]$).
/// 2. **Étage 1 — Structure & Multimodalité** : noyau RBF conjoint local + **Pôles de Plaisir**
///    (clusters multimodaux agrégés par Log-Sum-Exp pour aimer à la fois très boisé ET sans bois) +
///    signaux JAR directionnels + 4 termes d'équilibre + priors multimodaux (cave, duels « les deux »).
/// 3. **Étage 2 — Effets résiduels hiérarchiques (anti-double-comptage)** : signatures stylistiques,
///    cépages, régions/appellations et producteurs appris uniquement sur les résidus LOO de l'étage 1.
/// 4. **Probabilité calibrée + Contraction bayésienne de MacKay + Incertitude Option B** :
///    sépare l'incertitude épistémique (distance aux vins goûtés) et aléatoire (désaccord local),
///    et expose une fourchette crédible `[scoreMin, scoreMax]` dès que la fiabilité est faible.
class ModelePalaisV3 {
  static const double depart = ExplicationDuScore.depart;
  static const double plancher = 10.0;
  static const double plafond = 98.0;

  /// Longueurs de corrélation $\ell_a$ du noyau RBF conjoint 6D, alignées sur [VecteurVinV3.ordreAxes] :
  /// `[acidity: 2.1, sweetness: 1.5, body: 2.2, tannin: 2.0, oak: 2.1, evolution: 2.6]`.
  static const List<double> longueursRbf = [2.1, 1.5, 2.2, 2.0, 2.1, 2.6];

  final TasteProfile? profil;
  final CalibrationUtilisateur calibration;
  final Map<FamilleV3, int> comptesParFamille;
  final Map<FamilleV3, double> _tauxBaseParFamille;
  final Map<FamilleV3, List<_ObservationV3>> _observationsParFamille;
  final Map<FamilleV3, List<PoleDePlaisir>> _polesParFamille;
  final Map<FamilleV3, List<_SignalJar>> _jarParFamille;
  final Map<FamilleV3, ModeleBradleyTerry> _bradleyTerryParFamille;
  final Map<FamilleV3, Map<String, double>> _moyennesGlobalesTransversales;
  final List<double> _betasEquilibre; // [sucre_mou, bois_lourd, tanin_vert, corps_mou]
  final List<bool> _betasActifs;
  final Map<SignatureStylistique, _StatsResidu> _statsSignatures;
  final Map<String, _StatsResidu> _statsCepages;
  final Map<String, _StatsResidu> _statsRegions;
  final Map<String, _StatsResidu> _statsProducteurs;
  final Map<Aversion, AversionAttenuee> aversions;
  final Map<(Aversion, FamilleV3), AversionAttenuee> _aversionsParFamille;
  final PriorDeCave priorCave;
  final ReperesBoissons? reperesBoissons;
  final int nbVraiesDegustations;
  final List<AffiniteCritique> critiquesJumeaux;
  final AutoCalibrationPalais autoCalibration;

  ModelePalaisV3._({
    required this.profil,
    required this.calibration,
    required this.comptesParFamille,
    required Map<FamilleV3, double> tauxBaseParFamille,
    required Map<FamilleV3, List<_ObservationV3>> observationsParFamille,
    required Map<FamilleV3, List<PoleDePlaisir>> polesParFamille,
    required Map<FamilleV3, List<_SignalJar>> jarParFamille,
    required Map<FamilleV3, ModeleBradleyTerry> bradleyTerryParFamille,
    required Map<FamilleV3, Map<String, double>> moyennesGlobalesTransversales,
    required List<double> betasEquilibre,
    required List<bool> betasActifs,
    required Map<SignatureStylistique, _StatsResidu> statsSignatures,
    required Map<String, _StatsResidu> statsCepages,
    required Map<String, _StatsResidu> statsRegions,
    required Map<String, _StatsResidu> statsProducteurs,
    required this.aversions,
    required Map<(Aversion, FamilleV3), AversionAttenuee> aversionsParFamille,
    required this.priorCave,
    required this.reperesBoissons,
    required this.nbVraiesDegustations,
    required this.critiquesJumeaux,
    required this.autoCalibration,
  })  : _tauxBaseParFamille = tauxBaseParFamille,
        _observationsParFamille = observationsParFamille,
        _polesParFamille = polesParFamille,
        _jarParFamille = jarParFamille,
        _bradleyTerryParFamille = bradleyTerryParFamille,
        _moyennesGlobalesTransversales = moyennesGlobalesTransversales,
        _betasEquilibre = betasEquilibre,
        _betasActifs = betasActifs,
        _statsSignatures = statsSignatures,
        _statsCepages = statsCepages,
        _statsRegions = statsRegions,
        _statsProducteurs = statsProducteurs,
        _aversionsParFamille = aversionsParFamille;

  /// Vrai dès que le modèle dispose d'au moins un signal propre à V3/V4
  /// (dégustation notée, duel, repères boissons ou prior cave ≥ 4).
  bool get aDesSignauxV3 =>
      nbVraiesDegustations > 0 ||
      _bradleyTerryParFamille.values.any((m) => m.nbDuels > 0) ||
      _observationsParFamille.values.any((l) => l.isNotEmpty) ||
      (reperesBoissons?.estRenseigne ?? false) ||
      priorCave.actif;

  /// Vrai si cette [famille] précise dispose d'au moins un signal exploitable.
  bool aDesSignauxPourFamille(FamilleV3 famille) {
    if ((comptesParFamille[famille] ?? 0) > 0) return true;
    if ((_observationsParFamille[famille]?.isNotEmpty ?? false)) return true;
    if ((_bradleyTerryParFamille[famille]?.nbDuels ?? 0) > 0) return true;
    if (reperesBoissons != null && reperesBoissons!.poidsEffectif(nbVraiesDegustations) > 0) {
      if (reperesBoissons!.priorAxes(famille).isNotEmpty) return true;
    }
    if (priorCave.actif && priorCave.moyennesParFamille.containsKey(famille)) return true;
    if (_moyennesGlobalesTransversales[famille]?.isNotEmpty ?? false) return true;
    if (aversions.isNotEmpty) return true;
    if (profil != null && (profil!.isWellProvided || profil!.favoriteTypes.isNotEmpty)) return true;
    return false;
  }

  /// Vrai dès que le modèle dispose d'un signal exploitable.
  bool get estRenseigne =>
      aDesSignauxV3 ||
      aversions.isNotEmpty ||
      (profil?.isWellProvided ?? false);

  /// Onglets à afficher dans le Radar du palais (`Rouges`, `Blancs`, + `Rosés` / `Bulles` / `Doux` si ≥ 2).
  List<FamilleV3> get ongletsRadarVisibles => ongletsVisibles(comptesParFamille);

  /// Pôles de plaisir multimodaux découverts pour une [famille] (ex. 2 pôles en blanc : sans bois + boisé).
  List<PoleDePlaisir> polesDeFamille(FamilleV3 famille) =>
      List.unmodifiable(_polesParFamille[famille] ?? const <PoleDePlaisir>[]);

  /// Taux de base d'appréciation estimé pour une [famille] (`0.18..0.90`).
  double tauxBasePourFamille(FamilleV3 famille) =>
      _tauxBaseParFamille[famille] ?? calibration.tauxAimeBase;

  /// Aversions dont les contradictions positives atteignent le seuil de proposition d'assouplissement ($C_a \ge 3$).
  List<AversionAttenuee> get aversionsAAssouplir => [
        for (final a in aversions.values)
          if (a.proposerAssouplissement) a,
      ]..sort((a, b) => b.contradictions.compareTo(a.contradictions));

  /// Sensibilités apprises sur les 4 termes d'équilibre (`sucre_mou`, `bois_lourd`, `tanin_vert`, `corps_mou`).
  List<double> get betasEquilibre => List.unmodifiable(_betasEquilibre);

  /// Prior d'un axe dans [famille], intégrant le partial pooling sur les axes transversaux si $n_f < 3$.
  double priorAxe(FamilleV3 famille, String axe) {
    final nF = comptesParFamille[famille] ?? 0;
    final moyenneAutres = _moyennesGlobalesTransversales[famille]?[axe];
    return PartialPoolingV3.priorPour(
      famille: famille,
      axe: axe,
      nFamille: nF,
      moyenneGlobaleAutresFamilles: moyenneAutres,
    );
  }

  /// Construit un [PalaisDeFamille] (0–10) pour afficher n'importe quelle [FamilleV3]
  /// (y compris `rose`, `bulles` et `doux`) sur le radar existant, avec zones multimodales.
  PalaisDeFamille palaisDeFamillePour(FamilleV3 famille) {
    final obs = _observationsParFamille[famille] ?? const <_ObservationV3>[];
    final reelles = [for (final o in obs) if (!o.estVirtuel) o];
    final nF = reelles.length;
    final valeurs = <String, double>{};
    final confiance = <String, double>{};
    final connus = <String>{};

    final v2 = profil?.palaisPour(famille.familleV2);
    final bt = _bradleyTerryParFamille[famille];
    final btDepart = bt != null && bt.nbDuels > 0 ? bt.versPalaisDeDepart(famille) : const <String, double>{};
    final poles = _polesParFamille[famille] ?? const <PoleDePlaisir>[];

    for (final axe in axesDeFamilleV3(famille)) {
      final idx = VecteurVinV3.indexDeLAxe(axe);
      // Moyenne pondérée des vins appréciés (valence > 0, donc inclut un 8,0/10 même si mu = 8,5 !).
      var num = 0.0;
      var den = 0.0;
      for (final o in reelles) {
        if (o.valence <= 0) continue;
        final w = o.poids * o.valence;
        num += w * o.vecteur[idx];
        den += w;
      }

      if (den > 0.15) {
        final prior = priorAxe(famille, axe);
        final alphaPrior = 0.8 / (0.8 + den);
        valeurs[axe] = ((1.0 - alphaPrior) * (num / den) + alphaPrior * prior).clamp(0.0, 10.0);
        confiance[axe] = (1.0 - math.exp(-nF / 4.0)).clamp(0.0, 1.0);
        connus.add(axe);
      } else if (nF > 0) {
        final prior = priorAxe(famille, axe);
        var numNeg = 0.0;
        var denNeg = 0.0;
        for (final o in reelles) {
          final w = o.poids * math.max(0.2, -o.valence);
          numNeg += w * o.vecteur[idx];
          denNeg += w;
        }
        final moyRejet = denNeg > 0 ? numNeg / denNeg : prior;
        valeurs[axe] = (prior + 0.35 * (prior - moyRejet)).clamp(1.0, 9.0);
        confiance[axe] = (0.35 * (1.0 - math.exp(-nF / 4.0))).clamp(0.15, 0.5);
        connus.add(axe);
      } else if (btDepart.containsKey(axe)) {
        valeurs[axe] = btDepart[axe]!;
        confiance[axe] = 0.35;
        connus.add(axe);
      } else if ((famille == FamilleV3.rouge || famille == FamilleV3.blancSec) &&
          profil != null &&
          profil!.palaisDeDepart.containsKey(axe)) {
        valeurs[axe] = profil!.palaisDeDepart[axe]!.clamp(0.0, 10.0);
        confiance[axe] = 0.25;
        connus.add(axe);
      } else {
        valeurs[axe] = priorAxe(famille, axe);
        confiance[axe] = 0.0;
      }
    }

    final zonesPoles = ExtracteurDePoles.zonesDepuisPoles(famille, poles);
    return PalaisDeFamille(
      famille: famille.familleV2,
      valeurs: valeurs,
      confiance: confiance,
      connus: connus,
      zones: zonesPoles.isNotEmpty
          ? zonesPoles
          : ((famille == FamilleV3.rouge || famille == FamilleV3.blancSec)
              ? (v2?.zones ?? const {})
              : const {}),
    );
  }

  /// Construit un [PalaisDeFamille] ciblé sur un [PoleDePlaisir] particulier (affichage Facettes sur le radar).
  PalaisDeFamille palaisDuPole(PoleDePlaisir pole) {
    final axes = axesDeFamilleV3(pole.famille);
    final valeurs = <String, double>{
      for (final axe in axes) axe: pole.centre.surAxe(axe),
    };
    final conf = (1.0 - math.exp(-pole.masse / 2.2)).clamp(0.25, 1.0);
    return PalaisDeFamille(
      famille: pole.famille.familleV2,
      valeurs: valeurs,
      confiance: {for (final axe in axes) axe: conf},
      connus: axes.toSet(),
    );
  }

  /// Entraîne le modèle complet Palais V4 en une passe (< 5 ms).
  factory ModelePalaisV3.entrainer({
    TasteProfile? profil,
    List<TastingEntry> journal = const [],
    List<ComparaisonV3> comparaisons = const [],
    List<Bottle> bouteillesCave = const [],
    ReperesBoissons? reperesBoissons,
    List<AffiniteCritique> critiquesJumeaux = const [],
    String? ownerId,
    DateTime? maintenant,
  }) {
    final ref = maintenant ?? DateTime.now();
    final utilisables = [
      for (final e in journal)
        if (e.isUsableForTasteModel && e.displayRating != null) e,
    ];
    final calibration = CalibrationUtilisateur.calculer(utilisables, maintenant: ref);

    final obsParFamille = <FamilleV3, List<_ObservationV3>>{
      for (final f in FamilleV3.values) f: <_ObservationV3>[],
    };
    final jarParFamille = <FamilleV3, List<_SignalJar>>{
      for (final f in FamilleV3.values) f: <_SignalJar>[],
    };
    final comptes = <FamilleV3, int>{
      for (final f in FamilleV3.values) f: 0,
    };

    final toutesReelles = <_ObservationV3>[];

    for (final e in utilisables) {
      final vec = VecteurVinV3.depuisDegustation(e);
      if (vec == null) continue;
      final v = calibration.valencePour(e);
      final zRel = calibration.zScorePour(e);
      final w = CalibrationUtilisateur.poidsObservation(e, maintenant: ref);
      final sigs = SignatureStylistique.depuisDegustation(e, evolutionSur10: vec.evolution);

      final titre = _titreDegustation(e);
      final obs = _ObservationV3(
        vecteur: vec,
        valence: v,
        zRelatif: zRel,
        poids: w,
        titre: titre,
        noteReelle: e.displayRating,
        estVirtuel: false,
        signatures: sigs,
        cepages: e.cepages.isNotEmpty ? e.cepages : [for (final g in e.grapes) g.name],
        region: e.region,
        appellation: e.appellation,
        producteur: e.producer,
        alcoholPct: e.alcoholPct,
      );

      obsParFamille[vec.famille]!.add(obs);
      comptes[vec.famille] = (comptes[vec.famille] ?? 0) + 1;
      toutesReelles.add(obs);

      // Signaux directionnels JAR (`trop` / `juste` / `pas_assez`).
      final jugements = _extraireJugements(e.sensorySignals);
      final critiquesDeg = <(int, int)>[];
      for (final j in jugements.entries) {
        final axe = VecteurVinV3.normaliserCleAxe(j.key);
        if (axe == null) continue;
        if (axe == AxesDuPalais.tanins && vec.famille != FamilleV3.rouge) continue;
        final axeIdx = VecteurVinV3.indexDeLAxe(axe);
        final sens = j.value;
        final dir = sens == 'trop'
            ? -1
            : (sens == 'pas_assez' ? 1 : (sens == 'juste' ? 0 : null));
        if (dir == null) continue;
        critiquesDeg.add((axeIdx, dir));
      }
      final axesCritiques = {
        for (final (idx, dir) in critiquesDeg)
          if (dir != 0) idx,
      };
      for (final (axeIdx, dir) in critiquesDeg) {
        jarParFamille[vec.famille]!.add(_SignalJar(
          vecteur: vec,
          axeIndex: axeIdx,
          axesExclus: dir == 0 ? const <int>{} : axesCritiques,
          direction: dir,
          poids: w,
          valenceReelle: v,
        ));
      }
    }

    // Duels multimodaux (`lesDeux` / `aucun`) → ancres virtuelles légères qui s'effacent
    // naturellement à mesure que les vraies dégustations s'accumulent.
    final survieAncresDuel = math.exp(-toutesReelles.length / 8.0);
    if (survieAncresDuel >= 0.08) {
      for (final c in comparaisons) {
        if (c.issue == IssueDuel.lesDeux) {
          final w = 0.70 * c.weight * survieAncresDuel;
          obsParFamille[c.famille]!.add(_ObservationV3(
            vecteur: c.winnerVector,
            valence: 1.15,
            zRelatif: 1.0,
            poids: w,
            estVirtuel: true,
          ));
          obsParFamille[c.famille]!.add(_ObservationV3(
            vecteur: c.loserVector,
            valence: 1.15,
            zRelatif: 1.0,
            poids: w,
            estVirtuel: true,
          ));
        } else if (c.issue == IssueDuel.aucun) {
          final w = 0.60 * c.weight * survieAncresDuel;
          obsParFamille[c.famille]!.add(_ObservationV3(
            vecteur: c.winnerVector,
            valence: -1.0,
            zRelatif: -1.0,
            poids: w,
            estVirtuel: true,
          ));
          obsParFamille[c.famille]!.add(_ObservationV3(
            vecteur: c.loserVector,
            valence: -1.0,
            zRelatif: -1.0,
            poids: w,
            estVirtuel: true,
          ));
        }
      }
    }

    // Taux de base d'appréciation par famille (rétracté vers le taux de base utilisateur).
    final tauxBaseParFamille = <FamilleV3, double>{};
    for (final f in FamilleV3.values) {
      final reellesF = [
        for (final o in obsParFamille[f]!)
          if (!o.estVirtuel) (o.poids, o.valence),
      ];
      tauxBaseParFamille[f] = calibration.tauxAimePourFamille(reellesF);
    }

    // Extraction des Pôles de Plaisir multimodaux par famille (sur observations positives).
    final polesParFamille = <FamilleV3, List<PoleDePlaisir>>{};
    for (final f in FamilleV3.values) {
      final positives = [
        for (final o in obsParFamille[f]!)
          if (o.valence > 0.10)
            ObservationPole(
              vecteur: o.vecteur,
              poids: o.poids,
              valence: o.valence,
              titre: o.titre,
            ),
      ];
      polesParFamille[f] = ExtracteurDePoles.extraire(f, positives, maxPoles: 4);
    }

    // Moyennes globales transversales (uniquement fraîcheur & évolution — jamais boisé/tanins/douceur).
    final moyennesTransversales = <FamilleV3, Map<String, double>>{};
    for (final cible in FamilleV3.values) {
      final parAxe = <String, double>{};
      for (final axe in PartialPoolingV3.axesTransversaux) {
        final idx = VecteurVinV3.indexDeLAxe(axe);
        var num = 0.0;
        var den = 0.0;
        for (final o in toutesReelles) {
          if (o.vecteur.famille == cible) continue;
          if (o.valence <= 0) continue;
          final poids = o.poids * o.valence;
          num += poids * o.vecteur[idx];
          den += poids;
        }
        if (den > 0.2) {
          parAxe[axe] = (num / den).clamp(0.0, 10.0);
        }
      }
      moyennesTransversales[cible] = parAxe;
    }

    // Stage 2 : calcul des résidus LOO de l'étage 1 pour :
    // (a) 4 termes d'équilibre (régression ridge 1D),
    // (b) effets résiduels Signatures, Cépages, Régions/Appellations et Producteurs (anti-double-comptage).
    final betas = List<double>.filled(4, 0.0);
    final betasActifs = List<bool>.filled(4, false);
    final numK = List<double>.filled(4, 0.0);
    final denK = List<double>.filled(4, 0.0);

    final statsSignatures = <SignatureStylistique, _StatsResidu>{};
    final statsCepages = <String, _StatsResidu>{};
    final statsRegions = <String, _StatsResidu>{};
    final statsProducteurs = <String, _StatsResidu>{};

    for (final fam in FamilleV3.values) {
      final liste = obsParFamille[fam]!;
      for (var idxObs = 0; idxObs < liste.length; idxObs++) {
        final obs = liste[idxObs];
        if (obs.estVirtuel) continue;

        // Prédiction LOO de voisinage de l'étage 1.
        var numV = 0.0;
        var mV = 0.0;
        for (var j = 0; j < liste.length; j++) {
          if (j == idxObs) continue;
          final autre = liste[j];
          final k = noyauRbf(obs.vecteur, autre.vecteur);
          if (k < 1e-4) continue;
          mV += autre.poids * k;
          numV += autre.poids * k * autre.valence;
        }
        final predLoo = numV / (0.45 + mV);
        final residu = (obs.valence - predLoo).clamp(-2.5, 2.5);

        final t = termesEquilibre(obs.vecteur);
        for (var k = 0; k < 4; k++) {
          if (t[k] <= 0.0) continue;
          numK[k] += obs.poids * t[k] * residu;
          denK[k] += obs.poids * t[k] * t[k];
        }

        // Accumulateurs résiduels hiérarchiques (zéro double-comptage avec l'étage 1).
        for (final s in obs.signatures) {
          statsSignatures.putIfAbsent(s, _StatsResidu.new).ajouter(obs.poids, residu, obs.valence);
        }
        final vusCep = <String>{};
        for (final c in obs.cepages) {
          final cle = _normaliserCepage(c);
          if (cle.isNotEmpty && vusCep.add(cle)) {
            statsCepages.putIfAbsent(cle, _StatsResidu.new).ajouter(obs.poids, residu, obs.valence);
          }
        }
        final vusReg = <String>{};
        for (final r in [obs.region, obs.appellation]) {
          final cle = _cleTexte(r);
          if (cle.isNotEmpty && vusReg.add(cle)) {
            statsRegions.putIfAbsent(cle, _StatsResidu.new).ajouter(obs.poids, residu, obs.valence);
          }
        }
        final cleProd = _cleTexte(obs.producteur);
        if (cleProd.isNotEmpty) {
          statsProducteurs.putIfAbsent(cleProd, _StatsResidu.new).ajouter(obs.poids, residu, obs.valence);
        }
      }
    }
    const lambdaRidge = 2.0;
    for (var k = 0; k < 4; k++) {
      if (denK[k] >= 0.25) {
        betas[k] = (numK[k] / (denK[k] + lambdaRidge)).clamp(-2.5, 1.5);
        betasActifs[k] = true;
      }
    }

    // Aversions progressives réversibles (globales + par famille pour le boisé).
    final aversionsMap = <Aversion, AversionAttenuee>{};
    final aversionsParFamille = <(Aversion, FamilleV3), AversionAttenuee>{};
    final declarees = profil != null ? Aversion.lire(profil.dislikedCharacteristics) : const <Aversion>{};

    for (final av in declarees) {
      const beta0 = 6.0;
      var contradictionsGlobales = 0.0;
      var nbVinsGlob = 0;
      final contraParFam = <FamilleV3, double>{};
      final nbParFam = <FamilleV3, int>{};

      for (final obs in toutesReelles) {
        if (obs.valence < 0.75) continue;
        // Un liquoreux/muté aimé (Sauternes, Porto) ne doit jamais éroder une aversion au sucre sur les secs.
        if (av == Aversion.douceur && obs.vecteur.famille == FamilleV3.doux) continue;
        final part = _partAversionPourVecteur(av, obs.vecteur, alcoholPct: obs.alcoholPct);
        if (part >= 0.6) {
          contradictionsGlobales += obs.poids;
          nbVinsGlob++;
          contraParFam[obs.vecteur.famille] = (contraParFam[obs.vecteur.famille] ?? 0.0) + obs.poids;
          nbParFam[obs.vecteur.famille] = (nbParFam[obs.vecteur.famille] ?? 0) + 1;
        }
      }

      aversionsMap[av] = AversionAttenuee(
        aversion: av,
        declaree: true,
        contradictions: contradictionsGlobales,
        nbVinsContradictoires: nbVinsGlob,
        facteurAttenuation: contradictionsGlobales >= AversionAttenuee.seuilDeContradiction
            ? 0.0
            : beta0 / (beta0 + contradictionsGlobales),
      );

      // Pour le boisé, l'atténuation est suivie par famille (aimer les rouges boisés lève
      // le malus bois sur les rouges sans imposer le bois sur les blancs).
      if (av == Aversion.boise) {
        for (final f in FamilleV3.values) {
          final cf = contraParFam[f] ?? 0.0;
          final nf = nbParFam[f] ?? 0;
          aversionsParFamille[(av, f)] = AversionAttenuee(
            aversion: av,
            declaree: true,
            contradictions: cf,
            nbVinsContradictoires: nf,
            facteurAttenuation: cf >= AversionAttenuee.seuilDeContradiction ? 0.0 : beta0 / (beta0 + cf),
          );
        }
      }
    }

    // Bradley-Terry directionnel par famille (les issues `lesDeux` / `aucun` sont déjà en ancres multimodales).
    final btParFamille = <FamilleV3, ModeleBradleyTerry>{};
    for (final f in FamilleV3.values) {
      final comps = [for (final c in comparaisons) if (c.famille == f && c.issue == IssueDuel.aGagne) c];
      if (comps.isNotEmpty) {
        btParFamille[f] = ModeleBradleyTerry.entrainer(comps);
      }
    }

    final priorCave = PriorDeCave.depuisBouteilles(bouteillesCave, maintenant: ref, ownerId: ownerId);
    final autoCal = AutoCalibrationPalais.calculer(utilisables, seuilAime: calibration.seuilAime);
    final jumeauxActifs = [for (final c in critiquesJumeaux) if (c.estJumeau) c];

    return ModelePalaisV3._(
      profil: profil,
      calibration: calibration,
      comptesParFamille: comptes,
      tauxBaseParFamille: tauxBaseParFamille,
      observationsParFamille: obsParFamille,
      polesParFamille: polesParFamille,
      jarParFamille: jarParFamille,
      bradleyTerryParFamille: btParFamille,
      moyennesGlobalesTransversales: moyennesTransversales,
      betasEquilibre: betas,
      betasActifs: betasActifs,
      statsSignatures: statsSignatures,
      statsCepages: statsCepages,
      statsRegions: statsRegions,
      statsProducteurs: statsProducteurs,
      aversions: aversionsMap,
      aversionsParFamille: aversionsParFamille,
      priorCave: priorCave,
      reperesBoissons: reperesBoissons ?? profil?.reperesBoissons,
      nbVraiesDegustations: toutesReelles.length,
      critiquesJumeaux: jumeauxActifs,
      autoCalibration: autoCal,
    );
  }

  /// Noyau RBF conjoint 6D :
  /// $$k(x, x_i) = \exp\!\left(-\frac{1}{2} \sum_{a \in \mathcal{A}_f} \frac{(x_a - x_{i,a})^2}{\ell_a^2}\right)$$
  static double noyauRbf(VecteurVinV3 a, VecteurVinV3 b) {
    final actifs = indicesActifsDeFamilleV3(a.famille);
    var dist2 = 0.0;
    for (final idx in actifs) {
      final d = (a[idx] - b[idx]) / longueursRbf[idx];
      dist2 += d * d;
    }
    return math.exp(-0.5 * dist2);
  }

  /// Les 4 termes d'équilibre d'interaction dans l'ordre :
  /// `[sucre_mou, bois_lourd, tanin_vert, corps_mou]`.
  static List<double> termesEquilibre(VecteurVinV3 x) {
    final i1 = math.max(0.0, (x.douceur - 3.5) / 6.5) * math.max(0.0, (6.0 - x.fraicheur) / 6.0);
    final i2 = math.max(0.0, (x.boise - 5.0) / 5.0) * math.max(0.0, (5.5 - x.fraicheur) / 5.5);
    final i3 = x.famille == FamilleV3.rouge
        ? math.max(0.0, (x.tanins - 6.5) / 3.5) * math.max(0.0, (3.5 - x.evolution) / 3.5)
        : 0.0;
    final i4 = math.max(0.0, (x.corps - 7.0) / 3.0) * math.max(0.0, (5.0 - x.fraicheur) / 5.0);
    return [i1, i2, i3, i4];
  }

  static double _sigmoid(double x) {
    if (x >= 20) return 1.0;
    if (x <= -20) return 0.0;
    return 1.0 / (1.0 + math.exp(-x));
  }

  static double _logit(double p) {
    final pc = p.clamp(0.02, 0.98);
    return math.log(pc / (1.0 - pc));
  }

  /// Évalue un [MenuWine] (carte de restaurant ou cave présentée à table).
  ResultatV3? evaluerMenuWine(
    MenuWine wine, {
    DateTime? le,
    ContexteDegustation contexte = ContexteDegustation.neutre,
  }) {
    if (!estRenseigne) return null;
    final vec = VecteurVinV3.depuisVinDeCarte(wine, le: le);
    if (vec == null || !aDesSignauxPourFamille(vec.famille)) return null;
    final sigs = SignatureStylistique.depuisVinDeCarte(wine, evolutionSur10: vec.evolution);
    return evaluer(
      vecteur: vec,
      signatures: sigs,
      cepages: wine.grapes,
      region: wine.region,
      appellation: wine.appellation,
      producteur: wine.producer,
      alcoholPct: wine.alcoholPct,
      contexte: contexte,
    );
  }

  /// Évalue un [Wine] de cave ou scanné (inclut les vins mutés / fortifiés comme Porto & Sherry).
  ResultatV3? evaluerWine(
    Wine wine, {
    DateTime? le,
    ContexteDegustation contexte = ContexteDegustation.neutre,
  }) {
    if (!estRenseigne) return null;
    final menuWine = CarteDeLaCave.depuisLeVin(wine, id: wine.id, annee: le?.year);
    final vec = VecteurVinV3.depuisVin(wine, le: le) ?? VecteurVinV3.depuisVinDeCarte(menuWine, le: le);
    if (vec == null || !aDesSignauxPourFamille(vec.famille)) return null;
    final sigs = SignatureStylistique.depuisVin(wine, evolutionSur10: vec.evolution);
    return evaluer(
      vecteur: vec,
      signatures: sigs,
      cepages: [for (final g in wine.grapes) g.name],
      region: wine.region,
      appellation: wine.appellation,
      producteur: wine.producer,
      alcoholPct: wine.alcoholPct,
      criticScores: wine.criticScores,
      contexte: contexte,
    );
  }

  /// Noyau RBF sur tous les axes actifs SAUF [axesExclus] (pour les signaux directionnels JAR).
  static double _noyauRbfAutresAxes(VecteurVinV3 a, VecteurVinV3 b, Set<int> axesExclus) {
    final actifs = indicesActifsDeFamilleV3(a.famille);
    var dist2 = 0.0;
    var comptes = 0;
    for (final idx in actifs) {
      if (axesExclus.contains(idx)) continue;
      final d = (a[idx] - b[idx]) / longueursRbf[idx];
      dist2 += d * d;
      comptes++;
    }
    if (comptes == 0) return 1.0;
    return math.exp(-0.5 * dist2);
  }

  /// Évaluation probabiliste calibrée & multimodale sur un vecteur candidat et ses métadonnées.
  ResultatV3 evaluer({
    required VecteurVinV3 vecteur,
    Set<SignatureStylistique> signatures = const {},
    List<String> cepages = const [],
    String? region,
    String? appellation,
    String? producteur,
    double? alcoholPct,
    List<CriticScore> criticScores = const [],
    ContexteDegustation contexte = ContexteDegustation.neutre,
  }) {
    // Chaque contribution est accumulée en log-odds `deltaEta` puis projetée exactement
    // sur les points de pourcentage (via le théorème des accroissements finis de la sigmoïde).
    final contribsEta = <(String phrase, double deltaEta)>[];
    void compterEta(double deltaEta, String phrase) {
      if (deltaEta.abs() < 0.03) return;
      contribsEta.add((phrase, deltaEta));
    }

    // ── 1. Étage 1 : Voisinage RBF local + variance aléatoire locale ─────────
    final obsFamille = _observationsParFamille[vecteur.famille] ?? const <_ObservationV3>[];
    var masse = 0.0;
    var masseReelle = 0.0;
    var numVoisin = 0.0;
    var nbProches = 0;
    final topVoisins = <(_ObservationV3, double, double)>[];
    final typeCand = _typePourFamille(vecteur.famille);
    final cepagesCand = _cepagesEffectifs(cepages, appellation: appellation, region: region, type: typeCand);
    final poidsLocaux = <(double wk, double val)>[];

    for (final o in obsFamille) {
      final k = noyauRbf(vecteur, o.vecteur);
      if (k < 1e-4) continue;
      final wk = o.poids * k;
      masse += wk;
      if (!o.estVirtuel) {
        masseReelle += wk;
        if (k >= 0.25) nbProches++;
        poidsLocaux.add((wk, o.valence));
      }
      numVoisin += wk * o.valence;
      if (o.titre != null && o.titre!.isNotEmpty) {
        final affinite = _affinitePourCitation(
          k: k,
          cepagesCand: cepagesCand,
          regionCand: region,
          appellationCand: appellation,
          obs: o,
          typeFamille: typeCand,
        );
        if (affinite > 0) {
          topVoisins.add((o, wk * o.valence, affinite * k * k * o.poids * o.valence.abs()));
        }
      }
    }

    final confEpistemique = 1.0 - math.exp(-masse / 1.8);
    final deltaVoisin = obsFamille.isEmpty ? 0.0 : numVoisin / (0.45 + masse);

    // Incertitude aléatoire : variance locale pondérée des valences dans le voisinage.
    var varAlea = 0.35; // bruit de base d'une dégustation
    if (masseReelle > 0.25 && poidsLocaux.length >= 2) {
      final moyLoc = poidsLocaux.fold<double>(0.0, (s, p) => s + p.$1 * p.$2) / masseReelle;
      var sumSq = 0.0;
      for (final (wk, val) in poidsLocaux) {
        final d = val - moyLoc;
        sumSq += wk * d * d;
      }
      // Rétraction bayésienne vers le bruit de base (force 1.0).
      varAlea = (1.0 * 0.35 + sumSq) / (1.0 + masseReelle);
    }
    final sigmaAlea = math.sqrt(varAlea);

    // ── 1a. Pôles de Plaisir multimodaux (Log-Sum-Exp) ───────────────────────
    final poles = _polesParFamille[vecteur.famille] ?? const <PoleDePlaisir>[];
    final evalPoles = ExtracteurDePoles.evaluerLogSumExp(vecteur, poles);
    final poleMatch = evalPoles.affiniteMax >= 0.48 ? evalPoles.meilleur : null;

    if (masse > 0.05) {
      // Conversion valence -> log-odds (pente calibrée 1.80, contraction épistémique assurée par MacKay).
      final etaVoisin = (1.80 * deltaVoisin).clamp(-3.2, 2.8);
      topVoisins.sort((a, b) => b.$3.compareTo(a.$3));
      final phraseVoisin = _phraseVoisinage(topVoisins, etaVoisin >= 0, poleMatch: poleMatch);
      compterEta(etaVoisin, phraseVoisin);
    }

    // Généralisation multimodale en zone clairsemée : si un pôle de plaisir correspond bien
    // et que le voisinage local n'est pas mitigé/négatif, comble le déficit de densité en 6D sans double-compter.
    if (poleMatch != null && evalPoles.valence > 0.25 && deltaVoisin >= 0.05 && confEpistemique < 0.78) {
      final etaPole = (0.65 * evalPoles.valence * (1.0 - confEpistemique)).clamp(0.0, 0.95);
      if (etaPole >= 0.08) {
        compterEta(
          etaPole,
          tr(
            'Dans votre style « {style} »',
            'Matches your "{style}" style',
            {'style': poleMatch.libelle},
          ),
        );
      }
    }

    // ── 1b. Ajustement directionnel JAR (`trop` / `juste` / `pas_assez`) ────
    final jars = _jarParFamille[vecteur.famille] ?? const <_SignalJar>[];
    if (jars.isNotEmpty) {
      var numJar = 0.0;
      var denJar = 0.0;
      for (final j in jars) {
        if (j.direction == 0) {
          if (j.valenceReelle < -0.3) continue;
          final k = noyauRbf(vecteur, j.vecteur);
          if (k < 0.05) continue;
          numJar += j.poids * k * 0.45;
          denJar += j.poids * k;
        } else {
          final kAutres = _noyauRbfAutresAxes(vecteur, j.vecteur, j.axesExclus);
          if (kAutres < 0.08) continue;
          final dx = vecteur[j.axeIndex] - j.vecteur[j.axeIndex];
          final aligne = dx * j.direction;
          double signal;
          if (aligne > 0.3) {
            signal = 1.45 * math.min(1.0, aligne / 2.0) * math.exp(-math.max(0.0, aligne - 3.0) / 3.5);
          } else if (aligne < -0.3) {
            signal = -1.45 * math.min(1.0, (-aligne) / 2.0);
          } else {
            signal = -0.25;
          }
          numJar += j.poids * kAutres * signal;
          denJar += j.poids * kAutres;
        }
      }
      if (denJar > 0.05) {
        final deltaJar = (numJar / (0.8 + denJar)).clamp(-0.9, 0.9);
        final etaJar = (0.95 * deltaJar).clamp(-0.95, 0.95);
        if (etaJar.abs() >= 0.05) {
          compterEta(
            etaJar,
            etaJar > 0
                ? tr('Mieux dosé selon vos retours de dégustation', 'Better balanced for your tasting feedback')
                : tr('Un peu trop marqué selon vos retours de dégustation', 'A bit too pronounced for your tasting feedback'),
          );
        }
      }
    }

    // ── 2. Prior (Bradley-Terry + palais déclaré/partial pooling + boissons + cave multimodale) ──
    final poidsPrior = (1.0 - confEpistemique).clamp(0.0, 1.0);
    var massePrior = 0.0;
    if (poidsPrior > 0.08) {
      var etaPriorBrut = 0.0;

      // 2a. Bradley-Terry directionnel.
      final bt = _bradleyTerryParFamille[vecteur.famille];
      final aBt = bt != null && bt.nbDuels > 0;
      if (aBt) {
        final uBt = bt.utiliteRelative(vecteur);
        etaPriorBrut += (1.35 * uBt).clamp(-1.3, 1.3);
        massePrior += math.min(1.2, bt.nbDuels * 0.25);
      }

      // 2b. Palais déclaré manuel (`palaisDeDepart`) ou partial pooling transversal (fraîcheur/évolution).
      final ptsAxes = _scorePriorAxes(vecteur, ignorerPalaisDeDepart: aBt);
      etaPriorBrut += (ptsAxes / 10.0).clamp(-1.0, 0.9);

      // 2c. 3 repères boissons débutant (borné m = 1.5, effacé dès 3 dégustations).
      if (reperesBoissons != null) {
        final wBoiss = reperesBoissons!.poidsEffectif(nbVraiesDegustations);
        if (wBoiss > 0) {
          final axesBoiss = reperesBoissons!.priorAxes(vecteur.famille);
          if (axesBoiss.isNotEmpty) {
            var acc = 0.0;
            for (final e in axesBoiss.entries) {
              final ecart = (vecteur.surAxe(e.key) - e.value).abs();
              acc += (2.5 - ecart) * 0.9;
            }
            etaPriorBrut += ((acc * (wBoiss / ReperesBoissons.poidsMax)).clamp(-6.0, 6.0)) / 10.0;
            massePrior += 0.3 * (wBoiss / ReperesBoissons.poidsMax);
          }
        }
      }

      // 2d. Prior cave multimodal (compare au cluster de cave le plus proche, jamais à une moyenne écrasée !).
      if (priorCave.actif) {
        final clustersCave = priorCave.clustersParFamille[vecteur.famille];
        if (clustersCave != null && clustersCave.isNotEmpty) {
          var kMaxCave = 0.0;
          for (final c in clustersCave) {
            final kc = noyauRbf(vecteur, c);
            if (kc > kMaxCave) kMaxCave = kc;
          }
          etaPriorBrut += ((kMaxCave - 0.40) * 0.85).clamp(-0.40, 0.50);
          massePrior += 0.35 * kMaxCave;
        }
      }

      final etaPriorPondere = (etaPriorBrut * poidsPrior).clamp(-1.35, 1.35);
      if (etaPriorPondere.abs() >= 0.05) {
        compterEta(
          etaPriorPondere,
          etaPriorPondere >= 0
              ? tr('Dans la lignée de votre profil de départ', 'Matches your taste profile')
              : tr('Éloigné de votre profil de départ', 'Further from your taste profile'),
        );
      }
    }

    // ── 2e. Couleurs préférées déclarées (`profil.favoriteTypes`) ────────────
    if (profil case final p? when p.favoriteTypes.isNotEmpty) {
      final famillesAimees = <FamilleV3>{};
      for (final ft in p.favoriteTypes) {
        final t = sansAccents(ft).trim();
        if (t.contains('rouge') || t.contains('red')) famillesAimees.add(FamilleV3.rouge);
        if (t.contains('blanc') || t.contains('white') || t.contains('orange')) {
          famillesAimees.add(FamilleV3.blancSec);
        }
        if (t.contains('rose') || t.contains('rosad') || t.contains('rosat')) {
          famillesAimees.add(FamilleV3.rose);
        }
        if (t.contains('champ') || t.contains('bull') || t.contains('sparkl') || t.contains('efferv')) {
          famillesAimees.add(FamilleV3.bulles);
        }
        if (t.contains('doux') || t.contains('moelleux') || t.contains('liquoreux') || t.contains('sweet') || t.contains('dessert')) {
          famillesAimees.add(FamilleV3.doux);
        }
      }
      if (famillesAimees.isNotEmpty && famillesAimees.length < FamilleV3.values.length) {
        if (famillesAimees.contains(vecteur.famille)) {
          compterEta(0.22 * (0.35 + 0.65 * poidsPrior), tr('Dans vos couleurs préférées', 'Among your favourite wine styles'));
        } else if ((comptesParFamille[vecteur.famille] ?? 0) == 0) {
          compterEta(-0.35, tr('Hors de vos couleurs habituelles', 'Outside your usual wine styles'));
        }
      }
    }

    // ── 3. 4 termes d'équilibre (appris sur résidus LOO) ─────────────────────
    final interactions = termesEquilibre(vecteur);
    String phraseEquilibre(int k, bool negatif) => switch ((k, negatif)) {
          (0, true) => tr('Douceur peu soutenue par la fraîcheur', 'Sweetness with little balancing acidity'),
          (0, false) => tr('Douceur ronde comme vous l\'appréciez', 'Soft sweetness you tend to enjoy'),
          (1, true) => tr('Boisé riche peu tendu par l\'acidité', 'Rich oak with soft acidity'),
          (1, false) => tr('Boisé ample qui vous convient', 'Generous oak style you enjoy'),
          (2, true) => tr('Tanins jeunes encore fermes', 'Young, firm tannins'),
          (2, false) => tr('Structure tannique jeune qui vous plaît', 'Youthful tannic grip you enjoy'),
          (3, true) => tr('Puissance manquant un peu de fraîcheur', 'Full body with low acidity'),
          _ => tr('Ampleur chaleureuse que vous appréciez', 'Generous, soft-edged fullness you enjoy'),
        };
    for (var k = 0; k < 4; k++) {
      if (!_betasActifs[k] || interactions[k] <= 0.05) continue;
      final etaK = (1.15 * _betasEquilibre[k] * interactions[k]).clamp(-1.05, 0.45);
      if (etaK.abs() >= 0.05) {
        compterEta(etaK, phraseEquilibre(k, etaK < 0));
      }
    }

    // ── 4. Étage 2 : Signatures stylistiques (résiduelles, anti-double-comptage) ──
    if (signatures.isNotEmpty) {
      var cumulSig = 0.0;
      SignatureStylistique? principale;
      var meilleurAbs = 0.0;
      for (final s in signatures) {
        final st = _statsSignatures[s];
        if (st == null || st.sumW <= 0) continue;
        final contrib = (0.65 * st.effet(3.0)).clamp(-0.55, 0.45);
        cumulSig += contrib;
        if (contrib.abs() > meilleurAbs) {
          meilleurAbs = contrib.abs();
          principale = s;
        }
      }
      final etaSig = cumulSig.clamp(-0.85, 0.65);
      if (principale != null && etaSig.abs() >= 0.05) {
        final lib = principale.libelle;
        compterEta(
          etaSig,
          etaSig > 0
              ? tr('Style « {style} » souvent apprécié', '"{style}" style you often enjoy', {'style': lib})
              : tr('Style « {style} » moins dans vos habitudes', '"{style}" style less to your taste', {'style': lib}),
        );
      }
    }

    // ── 5. Étage 2 : Cépage, Région / Appellation et Producteur (résiduels) ──
    // Cépage
    double? meilleurCepEta;
    String? meilleurCepNom;
    for (final c in cepages) {
      final st = _statsCepages[_normaliserCepage(c)];
      if (st == null || st.sumW <= 0) continue;
      final eta = (0.65 * st.effet(3.5)).clamp(-0.55, 0.55);
      if (meilleurCepEta == null || eta.abs() > meilleurCepEta.abs()) {
        meilleurCepEta = eta;
        meilleurCepNom = c.trim();
      }
    }
    if (meilleurCepEta != null && meilleurCepNom != null && meilleurCepEta.abs() >= 0.05) {
      compterEta(
        meilleurCepEta,
        meilleurCepEta > 0
            ? tr('{cepage}, un cépage qui vous réussit', '{cepage}, a grape you often enjoy', {'cepage': meilleurCepNom})
            : tr('{cepage}, moins souvent à votre goût', '{cepage}, less often to your taste', {'cepage': meilleurCepNom}),
      );
    } else if (profil case final p? when cepages.isNotEmpty) {
      for (final fav in p.favoriteGrapes) {
        final propre = fav.trim();
        if (propre.isEmpty) continue;
        if (cepages.any((c) => _cleTexte(c).contains(_cleTexte(propre)))) {
          compterEta(0.25 * (0.4 + 0.6 * poidsPrior),
              tr('{cepage}, l\'un de vos cépages préférés', '{cepage}, one of your favourite grapes', {'cepage': propre}));
          break;
        }
      }
    }

    // Région / Appellation
    double? meilleurRegEta;
    String? meilleurRegNom;
    for (final r in [appellation, region]) {
      if (r == null || r.trim().isEmpty) continue;
      final st = _statsRegions[_cleTexte(r)];
      if (st == null || st.sumW <= 0) continue;
      final eta = (0.60 * st.effet(3.5)).clamp(-0.50, 0.50);
      if (meilleurRegEta == null || eta.abs() > meilleurRegEta.abs()) {
        meilleurRegEta = eta;
        meilleurRegNom = r.trim();
      }
    }
    if (meilleurRegEta != null && meilleurRegNom != null && meilleurRegEta.abs() >= 0.05) {
      compterEta(
        meilleurRegEta,
        meilleurRegEta > 0
            ? tr('{region}, un terroir qui vous réussit', '{region}, a region you often enjoy', {'region': meilleurRegNom})
            : tr('{region}, moins souvent à votre goût', '{region}, less often to your taste', {'region': meilleurRegNom}),
      );
    } else if (profil case final p?) {
      final regTexte = _cleTexte('${region ?? ''} ${appellation ?? ''}');
      for (final fav in p.favoriteRegions) {
        final propre = fav.trim();
        if (propre.isEmpty) continue;
        if (regTexte.contains(_cleTexte(propre))) {
          compterEta(0.25 * (0.4 + 0.6 * poidsPrior),
              tr('{region}, l\'une de vos régions préférées', '{region}, one of your favourite regions', {'region': propre}));
          break;
        }
      }
    }

    // Producteur (actif dès sumW >= 1.5)
    if (producteur != null && producteur.trim().isNotEmpty) {
      final st = _statsProducteurs[_cleTexte(producteur)];
      if (st != null && st.sumW >= 1.5) {
        final eta = (0.80 * st.effet(2.5)).clamp(-0.65, 0.70);
        if (eta.abs() >= 0.05) {
          final nom = producteur.trim();
          compterEta(
            eta,
            eta > 0
                ? tr('{domaine}, un domaine que vous appréciez', '{domaine}, a producer you enjoy', {'domaine': nom})
                : tr('{domaine}, moins convaincant dans votre journal', '{domaine}, less convincing in your journal', {'domaine': nom}),
          );
        }
      }
    }

    // ── 6. Aversions progressives réversibles (par famille pour le boisé) ────
    for (final av in aversions.keys) {
      final att = av == Aversion.boise
          ? (_aversionsParFamille[(av, vecteur.famille)] ?? aversions[av]!)
          : aversions[av]!;
      final part = _partAversionPourVecteur(att.aversion, vecteur, alcoholPct: alcoholPct);
      if (part <= 0.0) continue;
      final plafondEta = switch (att.aversion) {
        Aversion.tanins || Aversion.boise => 2.2,
        Aversion.acidite || Aversion.douceur => 1.8,
        Aversion.alcool => 1.35,
      };
      final malusEta = -plafondEta * part * att.facteurAttenuation;
      if (malusEta <= -0.05) {
        compterEta(malusEta, _phraseAversion(att.aversion, part));
      }
    }

    // Soupçon léger non bloquant (débutant ayant rejeté café noir/chocolat 85 %, effacé dès 3 dégustations).
    if (!aversions.containsKey(Aversion.tanins) &&
        vecteur.famille == FamilleV3.rouge &&
        reperesBoissons != null &&
        reperesBoissons!.soupconAversionTanins > 0) {
      final survie = ReperesBoissons.facteurSurvie(nbVraiesDegustations);
      if (survie > 0) {
        final part = Aversion.tanins.partDansLeVin(vecteur.tanins, rouge: true);
        final malusDoux = -0.45 * part * reperesBoissons!.soupconAversionTanins * survie;
        if (malusDoux <= -0.05) {
          compterEta(malusDoux, tr('Tanins un peu fermes par rapport à vos repères de départ', 'Firm tannins relative to your starting preferences'));
        }
      }
    }

    // ── 6b. Qualité intrinsèque via Critique Jumeau (Palais V4 · Vague 3) ────
    if (critiquesJumeaux.isNotEmpty && criticScores.isNotEmpty) {
      AffiniteCritique? meilleurJumeau;
      CriticScore? meilleureNote;
      double? noteNorm;
      for (final cs in criticScores) {
        final nomCrit = CritiqueJumeau.normaliserNomCritique(cs.source);
        if (nomCrit.isEmpty) continue;
        final note = CritiqueJumeau.normaliserNoteCritique(cs.score);
        if (note == null) continue;
        for (final jum in critiquesJumeaux) {
          if (jum.critique == nomCrit) {
            if (meilleurJumeau == null || jum.spearmanRho > meilleurJumeau.spearmanRho) {
              meilleurJumeau = jum;
              meilleureNote = cs;
              noteNorm = note;
            }
          }
        }
      }
      if (meilleurJumeau != null && meilleureNote != null && noteNorm != null) {
        final deltaQualite = ((noteNorm - 88.0) / 6.0).clamp(-1.2, 1.5);
        final poidsJumeau = ((meilleurJumeau.spearmanRho - 0.35) / 0.65).clamp(0.15, 1.0) *
            math.min(1.0, meilleurJumeau.vinsCommuns / 10.0);
        final etaCrit = (0.55 * poidsJumeau * deltaQualite).clamp(-0.55, 0.70);
        if (etaCrit.abs() >= 0.08) {
          compterEta(
            etaCrit,
            etaCrit > 0
                ? tr(
                    'Votre critique jumeau ({critique}) le note {note}',
                    'Your twin critic ({critique}) rates it {note}',
                    {'critique': meilleurJumeau.critique, 'note': meilleureNote.score},
                  )
                : tr(
                    'Note modeste de votre critique jumeau ({critique} : {note})',
                    'Modest score from your twin critic ({critique}: {note})',
                    {'critique': meilleurJumeau.critique, 'note': meilleureNote.score},
                  ),
          );
        }
      }
    }

    // ── 6c. Modulateur de contexte d'intention (Apéro / Table / Découverte) ──
    final masseEff = masse + 0.55 * massePrior + (poleMatch != null ? 0.35 * evalPoles.affiniteMax : 0.0);
    final incertitudeEpi = (1.0 - (1.0 - math.exp(-masseEff / 1.8))).clamp(0.0, 1.0);
    if (contexte != ContexteDegustation.neutre) {
      final modCtx = ModulateurContexte.evaluer(
        contexte,
        vecteur,
        alcoholPct: alcoholPct,
        incertitudeEpistemique: incertitudeEpi,
        deltaVoisin: deltaVoisin,
      );
      if (modCtx.deltaEta.abs() >= 0.08 && modCtx.phrase != null) {
        compterEta(modCtx.deltaEta, modCtx.phrase!);
      }
    }

    // ── 7. Probabilité calibrée (MacKay) + Auto-calibration + Incertitude Option B ──
    final p0 = tauxBasePourFamille(vecteur.famille);
    final eta0 = (_logit(p0) + (autoCalibration.estActive ? autoCalibration.biaisLogOdds : 0.0)) /
        (autoCalibration.estActive ? autoCalibration.temperature : 1.0);

    // Fusionner les contributions de même phrase avant projection.
    final tempScale = autoCalibration.estActive ? autoCalibration.temperature : 1.0;
    final etaParPhrase = <String, double>{};
    for (final (phrase, dEta) in contribsEta) {
      etaParPhrase[phrase] = (etaParPhrase[phrase] ?? 0.0) + (dEta / tempScale);
    }
    final sommeDeltaEta = etaParPhrase.values.fold<double>(0.0, (s, v) => s + v);
    final etaTotal = eta0 + sommeDeltaEta;

    // Incertitude épistémique + aléatoire.
    final varEpi = 1.10 / (1.0 + masseEff);
    final varTotale = varEpi + 0.55 * math.max(0.0, varAlea - 0.25);

    // Contraction bayésienne probit-logistique (MacKay) : évite toute surconfiance en zone inconnue ou instable.
    final kappa = 1.0 / math.sqrt(1.0 + (math.pi / 8.0) * varTotale);
    final probBase = _sigmoid(kappa * eta0);
    final probFinale = _sigmoid(kappa * etaTotal);

    final baseDepartPct = double.parse((probBase * 100.0).toStringAsFixed(2));
    final brutExact = probFinale * 100.0;
    final scoreFinal = brutExact.clamp(plancher, plafond).roundToDouble();

    // Intervalle crédible Option B (~68 % de la distribution postérieure du log-odds).
    final sigmaBand = math.sqrt(varEpi + 0.55 * math.max(0.0, varAlea - 0.25));
    final deltaBand = 0.72 * sigmaBand;
    final scoreMin = (_sigmoid(kappa * etaTotal - deltaBand) * 100.0).clamp(5.0, scoreFinal).roundToDouble();
    final scoreMax = (_sigmoid(kappa * etaTotal + deltaBand) * 100.0).clamp(scoreFinal, 99.0).roundToDouble();

    // Fiabilité globale combinant densité de voisins ET cohérence locale des notes.
    final penaliteAlea = 1.0 / (1.0 + 0.85 * math.max(0.0, sigmaAlea - 0.55));
    final confianceGlobale = ((1.0 - math.exp(-masseEff / 1.8)) * penaliteAlea).clamp(0.0, 1.0);

    // Attribution exacte en points de pourcentage : `baseDepartPct + sum(raisons) == brutExact`.
    final echellePts = sommeDeltaEta.abs() > 1e-4
        ? (brutExact - baseDepartPct) / sommeDeltaEta
        : 100.0 * kappa * probBase * (1.0 - probBase);
    final fusionnees = <RaisonDuScore>[
      for (final e in etaParPhrase.entries)
        if ((e.value * echellePts).abs() >= 0.35) RaisonDuScore(e.key, e.value * echellePts),
    ]..sort((a, b) => b.points.abs().compareTo(a.points.abs()));

    // Ajuster le reliquat des micro-raisons filtrées (< 0.35 pt) pour préserver l'invariant exact.
    final brutAvecRaisons = baseDepartPct + fusionnees.fold<double>(0.0, (s, r) => s + r.points);
    final reliquat = brutExact - brutAvecRaisons;
    if (fusionnees.isNotEmpty && reliquat.abs() > 1e-9) {
      fusionnees[0] = RaisonDuScore(fusionnees[0].phrase, fusionnees[0].points + reliquat);
    }

    // Note attendue strictement cohérente avec la probabilité calibrée (`score >= 50% <=> note >= seuilAime`).
    final valenceEquivalente = ((kappa * etaTotal) / 2.35).clamp(-2.5, 2.5);
    final noteBrute = calibration.noteDepuisValence(valenceEquivalente);
    final notePredite = double.parse(noteBrute.clamp(1.0, 10.0).toStringAsFixed(1));

    return ResultatV3(
      score: scoreFinal,
      brut: brutExact,
      baseDepart: baseDepartPct,
      scoreMin: scoreMin,
      scoreMax: scoreMax,
      notePredite: notePredite,
      confiance: confianceGlobale,
      incertitudeEpistemique: incertitudeEpi,
      incertitudeAleatoire: sigmaAlea,
      nbVinsProches: nbProches,
      poleMatch: poleMatch,
      raisons: fusionnees,
    );
  }

  double _scorePriorAxes(VecteurVinV3 vecteur, {bool ignorerPalaisDeDepart = false}) {
    final departManuel = (!ignorerPalaisDeDepart &&
            (vecteur.famille == FamilleV3.rouge || vecteur.famille == FamilleV3.blancSec))
        ? (profil?.palaisDeDepart ?? const <String, double>{})
        : const <String, double>{};
    var total = 0.0;
    var nbAxes = 0;

    for (final axe in axesDeFamilleV3(vecteur.famille)) {
      final nF = comptesParFamille[vecteur.famille] ?? 0;
      double? cible;
      var poidsAxe = 1.0;

      if (departManuel.containsKey(axe)) {
        cible = departManuel[axe]!.clamp(0.0, 10.0);
        poidsAxe = 0.55;
      } else if (PartialPoolingV3.axesTransversaux.contains(axe) &&
          nF < 3 &&
          (_moyennesGlobalesTransversales[vecteur.famille]?.containsKey(axe) ?? false)) {
        cible = priorAxe(vecteur.famille, axe);
        poidsAxe = 0.45;
      }

      if (cible == null) continue;
      final ecart = (vecteur.surAxe(axe) - cible).abs();
      final mult = axe == AxesDuPalais.douceur ? 1.5 : 1.0;
      total += (2.2 - ecart * mult) * 1.4 * poidsAxe;
      nbAxes++;
    }

    if (nbAxes == 0) return 0.0;
    return total.clamp(-12.0, 10.0);
  }

  static double _partAversionPourVecteur(Aversion a, VecteurVinV3 v, {double? alcoholPct}) {
    if (a == Aversion.alcool) return Aversion.partPourAlcool(alcoholPct);
    final val = v.surAxe(a.axe);
    return a.partDansLeVin(val, rouge: v.famille == FamilleV3.rouge);
  }

  static String _phraseVoisinage(
    List<(_ObservationV3, double, double)> top,
    bool positif, {
    PoleDePlaisir? poleMatch,
  }) {
    final pertinents = [
      for (final t in top)
        if ((positif && t.$2 > 0) || (!positif && t.$2 < 0)) t.$1,
    ].take(2).toList();

    if (pertinents.isEmpty) {
      if (positif && poleMatch != null) {
        return tr(
          'Dans votre style « {style} »',
          'Matches your "{style}" style',
          {'style': poleMatch.libelle},
        );
      }
      return positif
          ? tr('Proche des vins que vous notez le mieux', 'Close to the wines you rate highest')
          : tr('Proche de profils moins bien notés dans votre journal', 'Close to styles you rated lower');
    }

    String formater(_ObservationV3 o) {
      final n = o.noteReelle;
      if (n == null) return o.titre!;
      final noteTxt = n % 1 == 0 ? n.toInt().toString() : n.toStringAsFixed(1);
      return '${o.titre} ($noteTxt/10)';
    }

    if (pertinents.length == 1) {
      final un = formater(pertinents.first);
      return positif
          ? tr('Proche de votre {vin}', 'Close to your {vin}', {'vin': un})
          : tr('Proche de {vin}, moins apprécié', 'Close to {vin}, which you liked less', {'vin': un});
    }
    final un = formater(pertinents[0]);
    final deux = formater(pertinents[1]);
    return positif
        ? tr('Proche de {vin1} et {vin2}', 'Close to {vin1} and {vin2}', {'vin1': un, 'vin2': deux})
        : tr('Proche de {vin1} et {vin2}, moins appréciés', 'Close to {vin1} and {vin2}, rated lower', {'vin1': un, 'vin2': deux});
  }

  static String _phraseAversion(Aversion a, double part) {
    final nuance = Aversion.nuance(part);
    return switch (a) {
      Aversion.tanins => nuance
          ? tr('Un peu de tanins, que vous n\'aimez pas', 'Some tannins, which you don\'t like')
          : tr('Des tanins marqués, que vous n\'aimez pas', 'Firm tannins, which you don\'t like'),
      Aversion.boise => nuance
          ? tr('Un peu de boisé, que vous n\'aimez pas', 'A touch of oak, which you don\'t like')
          : tr('Un boisé marqué, que vous n\'aimez pas', 'Pronounced oak, which you don\'t like'),
      Aversion.acidite => nuance
          ? tr('Une certaine fraîcheur, que vous n\'aimez pas trop', 'Some freshness, which you don\'t much like')
          : tr('Une acidité vive, que vous n\'aimez pas', 'Sharp acidity, which you don\'t like'),
      Aversion.douceur => nuance
          ? tr('Une pointe de sucre, que vous n\'aimez pas', 'A hint of sweetness, which you don\'t like')
          : tr('Du sucre, que vous n\'aimez pas', 'Sweetness, which you don\'t like'),
      Aversion.alcool => nuance
          ? tr('Un titre alcoolique un peu élevé, que vous n\'aimez pas trop',
              'A slightly high alcohol level, which you don\'t much like')
          : tr('Un vin généreux en alcool, que vous n\'aimez pas',
              'High alcohol, which you don\'t like'),
    };
  }

  static Map<String, String> _extraireJugements(Map<String, dynamic>? sig) {
    if (sig == null) return const {};
    final pourVous = <String, String>{};
    if (sig['jugements'] is Map) {
      for (final e in (sig['jugements'] as Map).entries) {
        final v = e.value?.toString();
        if (v != null && v.isNotEmpty) pourVous[e.key.toString()] = v;
      }
    }
    final defauts = sig['aime_pas'] is List
        ? [for (final x in sig['aime_pas'] as List) x.toString()]
        : const <String>[];
    return ApprentissageDuPalais.jugementsDe(pourVous, defauts);
  }

  static String? _titreDegustation(TastingEntry e) {
    final nom = (e.wineName ?? '').trim();
    if (nom.isEmpty) return null;
    return e.vintage != null ? '$nom ${e.vintage}' : nom;
  }

  static String _cleTexte(String? s) => s == null ? '' : sansAccents(s).trim();

  static const Map<String, String> _synonymesCepages = {
    'shiraz': 'syrah',
    'garnacha': 'grenache',
    'cannonau': 'grenache',
    'monastrell': 'mourvedre',
    'mataro': 'mourvedre',
    'cot': 'malbec',
    'spatburgunder': 'pinot noir',
    'tinta roriz': 'tempranillo',
    'aragonez': 'tempranillo',
    'carinena': 'carignan',
    'mazuelo': 'carignan',
    'rolle': 'vermentino',
    'alvarinho': 'albarino',
    'pinot grigio': 'pinot gris',
    'grauburgunder': 'pinot gris',
    'weissburgunder': 'pinot blanc',
    'primitivo': 'zinfandel',
  };

  static String _typePourFamille(FamilleV3 f) => switch (f) {
        FamilleV3.rouge => 'red',
        FamilleV3.blancSec => 'white',
        FamilleV3.rose => 'rose',
        FamilleV3.bulles => 'sparkling',
        FamilleV3.doux => 'dessert',
      };

  static String _normaliserCepage(String brut) {
    final c = _cleTexte(brut).replaceAll(RegExp(r'\s+'), ' ');
    return _synonymesCepages[c] ?? c;
  }

  static Set<String> _cepagesEffectifs(
    List<String> cepages, {
    String? nom,
    String? appellation,
    String? region,
    required String type,
  }) {
    final explicites = {
      for (final c in cepages)
        if (_normaliserCepage(c).isNotEmpty) _normaliserCepage(c),
    };
    if (explicites.isNotEmpty) return explicites;
    if ((appellation ?? '').trim().isEmpty && (region ?? '').trim().isEmpty && (nom ?? '').trim().isEmpty) {
      return const {};
    }
    final deduits = VinsConnus.cepagesPour(
      nom: nom ?? '',
      appellation: appellation,
      region: region,
      type: type,
    );
    return {
      for (final c in deduits)
        if (_normaliserCepage(c).isNotEmpty) _normaliserCepage(c),
    };
  }

  static bool _lieuxProches(String a, String b) {
    if (a.isEmpty || b.isEmpty) return false;
    return a == b || a.contains(b) || b.contains(a);
  }

  static double _affinitePourCitation({
    required double k,
    required Set<String> cepagesCand,
    required String? regionCand,
    required String? appellationCand,
    required _ObservationV3 obs,
    required String typeFamille,
  }) {
    if (k < 0.40) return 0.0;
    final appCand = _cleTexte(appellationCand);
    final appObs = _cleTexte(obs.appellation);
    final regCand = _cleTexte(regionCand);
    final regObs = _cleTexte(obs.region);
    final cepObs = _cepagesEffectifs(
      obs.cepages,
      nom: obs.titre,
      appellation: obs.appellation,
      region: obs.region,
      type: typeFamille,
    );

    final memeApp = _lieuxProches(appCand, appObs);
    final memeReg = _lieuxProches(regCand, regObs);
    final memeCep = cepagesCand.isNotEmpty && cepObs.isNotEmpty && cepagesCand.any(cepObs.contains);
    final cepagesDistincts = cepagesCand.isNotEmpty && cepObs.isNotEmpty && !memeCep;
    final regionsDifferentes = regCand.isNotEmpty && regObs.isNotEmpty && !memeReg && !memeApp;
    final appellationsDifferentes = appCand.isNotEmpty && appObs.isNotEmpty && !memeApp && regCand.isEmpty && regObs.isEmpty;

    if (memeApp) return 2.2;
    if (memeCep && memeReg) return 2.0;
    if (memeCep) return k >= 0.45 ? 1.5 : 0.0;
    if (regionsDifferentes || appellationsDifferentes) return 0.0;
    if (memeReg && !cepagesDistincts) return 1.4;
    if (memeReg && cepagesDistincts) return k >= 0.65 ? 1.0 : 0.0;
    return k >= 0.55 ? 1.0 : 0.0;
  }
}
