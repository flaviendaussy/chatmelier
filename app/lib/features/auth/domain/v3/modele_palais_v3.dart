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
import 'bradley_terry.dart';
import 'calibration_utilisateur.dart';
import 'cold_start_v3.dart';
import 'familles_v3.dart';
import 'signatures_stylistiques.dart';

/// État d'une aversion réversible et progressive dans le Palais V3.
class AversionAttenuee {
  final Aversion aversion;

  /// `true` si déclarée manuellement (`beta0 = 6`), `false` si apprise automatiquement (`beta0 = 3`).
  final bool declaree;

  /// Cumul pondéré $C_a = \sum_{i : \text{part}_a(x_i) \ge 0.6 \land z_i \ge 0.8} w_i$.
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

/// Résultat complet d'une évaluation Palais V3 sur un vin candidat.
///
/// Respecte strictement l'invariant d'explicabilité :
/// `70.0 + sum(raisons.map((r) => r.points)) == brut` et `score == brut.clamp(35, 99).roundToDouble()`.
class ResultatV3 {
  final double score;
  final double brut;
  final double notePredite;
  final double confiance;
  final List<RaisonDuScore> raisons;

  const ResultatV3({
    required this.score,
    required this.brut,
    required this.notePredite,
    required this.confiance,
    required this.raisons,
  });

  /// Écart fort entre prédiction calibrée et ressenti (`>= 2,2 pts` sur 10) : déclenche la puce « surprise ? ».
  bool estSurprise(double noteReelle) => (noteReelle - notePredite).abs() >= 2.2;

  /// Conversion directe vers [ExplicationDuScore] pour tous les écrans existants.
  ExplicationDuScore versExplicationDuScore() => ExplicationDuScore(
        score: score,
        brut: brut,
        raisons: raisons,
      );
}

class _SignalJar {
  final VecteurVinV3 vecteur;
  final int axeIndex;

  /// Tous les axes critiqués sur cette même dégustation (exclus du noyau des autres axes
  /// pour récompenser un vin qui corrige simultanément plusieurs critiques JAR).
  final Set<int> axesExclus;

  /// `-1` pour `'trop'`, `+1` pour `'pas_assez'`, `0` pour `'juste'`.
  final int direction;
  final double poids;
  final double zReel;

  const _SignalJar({
    required this.vecteur,
    required this.axeIndex,
    required this.axesExclus,
    required this.direction,
    required this.poids,
    required this.zReel,
  });
}

class _ObservationV3 {
  final VecteurVinV3 vecteur;
  final double z;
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
    required this.z,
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

class _StatsBetaBinomial {
  double s = 0.0;
  double n = 0.0;

  void ajouter(double poids, double z) {
    final sig = 1.0 / (1.0 + math.exp(-(1.5 * z).clamp(-20.0, 20.0)));
    s += poids * sig;
    n += poids;
  }

  /// Espérance a posteriori $p_t = \frac{2 + S_t}{4 + N_t} \in (0, 1)$.
  double get probabilite => (2.0 + s) / (4.0 + n);
}

/// Moteur scientifique **Palais V3** (Cycle 2 · v1.23).
///
/// Remplace le modèle additif indépendant par :
/// 1. 4 familles œnologiques (`rouge`, `blancSec`, `bulles`, `doux`) + *partial pooling*
///    sur les 3 axes transversaux (`acidity`, `oak`, `evolution`) quand $n_f < 3$,
/// 2. Calibration bayésienne personnelle $(\hat{\mu}_u, \hat{\sigma}_u)$ + pondération
///    (temps 540 j, aveugle, favori/rachat, accord plat, surprise),
/// 3. Noyau RBF conjoint 6D + contre-exemples virtuels JAR (`trop` / `juste` / `pas_assez`),
/// 4. 4 termes d'équilibre d'interaction (`sucre_mou`, `bois_lourd`, `tanin_vert`, `corps_mou`),
/// 5. Lissage Beta-Binomial sur les 7 signatures stylistiques, cépages, régions et producteurs,
/// 6. Aversions progressives réversibles ($\gamma_a = \beta_0 / (\beta_0 + C_a)$),
/// 7. Fusion naturelle avec Bradley-Terry, 3 repères boissons débutant (effacés dès 3 dégustations)
///    et prior cave ($\ge 4$ bouteilles hors cadeaux).
class ModelePalaisV3 {
  static const double depart = ExplicationDuScore.depart;
  static const double plancher = ExplicationDuScore.plancher;
  static const double plafond = ExplicationDuScore.plafond;

  /// Longueurs de corrélation $\ell_a$ du noyau RBF conjoint 6D, alignées sur [VecteurVinV3.ordreAxes] :
  /// `[acidity: 2.2, sweetness: 1.5, body: 2.2, tannin: 2.0, oak: 2.2, evolution: 2.5]`.
  static const List<double> longueursRbf = [2.2, 1.5, 2.2, 2.0, 2.2, 2.5];

  final TasteProfile? profil;
  final CalibrationUtilisateur calibration;
  final Map<FamilleV3, int> comptesParFamille;
  final Map<FamilleV3, List<_ObservationV3>> _observationsParFamille;
  final Map<FamilleV3, List<_SignalJar>> _jarParFamille;
  final Map<FamilleV3, ModeleBradleyTerry> _bradleyTerryParFamille;
  final Map<FamilleV3, Map<String, double>> _moyennesGlobalesTransversales;
  final List<double> _betasEquilibre; // [sucre_mou, bois_lourd, tanin_vert, corps_mou]
  final List<bool> _betasActifs;
  final Map<SignatureStylistique, _StatsBetaBinomial> _statsSignatures;
  final Map<String, _StatsBetaBinomial> _statsCepages;
  final Map<String, _StatsBetaBinomial> _statsRegions;
  final Map<String, _StatsBetaBinomial> _statsProducteurs;
  final Map<Aversion, AversionAttenuee> aversions;
  final PriorDeCave priorCave;
  final ReperesBoissons? reperesBoissons;
  final int nbVraiesDegustations;

  ModelePalaisV3._({
    required this.profil,
    required this.calibration,
    required this.comptesParFamille,
    required Map<FamilleV3, List<_ObservationV3>> observationsParFamille,
    required Map<FamilleV3, List<_SignalJar>> jarParFamille,
    required Map<FamilleV3, ModeleBradleyTerry> bradleyTerryParFamille,
    required Map<FamilleV3, Map<String, double>> moyennesGlobalesTransversales,
    required List<double> betasEquilibre,
    required List<bool> betasActifs,
    required Map<SignatureStylistique, _StatsBetaBinomial> statsSignatures,
    required Map<String, _StatsBetaBinomial> statsCepages,
    required Map<String, _StatsBetaBinomial> statsRegions,
    required Map<String, _StatsBetaBinomial> statsProducteurs,
    required this.aversions,
    required this.priorCave,
    required this.reperesBoissons,
    required this.nbVraiesDegustations,
  })  : _observationsParFamille = observationsParFamille,
        _jarParFamille = jarParFamille,
        _bradleyTerryParFamille = bradleyTerryParFamille,
        _moyennesGlobalesTransversales = moyennesGlobalesTransversales,
        _betasEquilibre = betasEquilibre,
        _betasActifs = betasActifs,
        _statsSignatures = statsSignatures,
        _statsCepages = statsCepages,
        _statsRegions = statsRegions,
        _statsProducteurs = statsProducteurs;

  /// Vrai dès que le modèle dispose d'au moins un signal propre à V3
  /// (dégustation notée, duel Bradley-Terry, repères boissons ou prior cave ≥ 4).
  bool get aDesSignauxV3 =>
      nbVraiesDegustations > 0 ||
      _bradleyTerryParFamille.values.any((m) => m.nbDuels > 0) ||
      (reperesBoissons?.estRenseigne ?? false) ||
      priorCave.actif;

  /// Vrai si cette [famille] précise dispose d'au moins un signal exploitable (évite de renvoyer
  /// un 70 % neutre vide pour une famille totalement vierge).
  bool aDesSignauxPourFamille(FamilleV3 famille) {
    if ((comptesParFamille[famille] ?? 0) > 0) return true;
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

  /// Vrai dès que le modèle dispose d'un signal exploitable (journal, duels, aversions, profil ou cave).
  bool get estRenseigne =>
      aDesSignauxV3 ||
      aversions.isNotEmpty ||
      (profil?.isWellProvided ?? false);

  /// Onglets à afficher dans le Radar du palais (`Rouges`, `Blancs & Rosés`, + `Bulles` / `Doux` si ≥ 2).
  List<FamilleV3> get ongletsRadarVisibles => ongletsVisibles(comptesParFamille);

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
  /// (y compris `bulles` et `doux`) sur le radar existant.
  PalaisDeFamille palaisDeFamillePour(FamilleV3 famille) {
    final obs = _observationsParFamille[famille] ?? const <_ObservationV3>[];
    final reelles = [for (final o in obs) if (!o.estVirtuel) o];
    final nF = reelles.length;
    final valeurs = <String, double>{};
    final confiance = <String, double>{};
    final connus = <String>{};

    // Si profil V2 possède déjà une valeur pour rouge/blanc, l'utiliser comme repli de départ.
    final v2 = profil?.palaisPour(famille.familleV2);
    final bt = _bradleyTerryParFamille[famille];
    final btDepart = bt != null && bt.nbDuels > 0 ? bt.versPalaisDeDepart(famille) : const <String, double>{};

    for (final axe in axesDeFamilleV3(famille)) {
      final idx = VecteurVinV3.indexDeLAxe(axe);
      // Moyenne pondérée des vins aimés (z > 0) dans cette famille.
      var num = 0.0;
      var den = 0.0;
      for (final o in reelles) {
        if (o.z <= 0) continue;
        final w = o.poids * o.z;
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
        // Cas où toutes les dégustations de cette famille ont z <= 0 : éviter « inconnu » sur un onglet débloqué.
        // On s'écarte doucement de la moyenne des vins peu aimés depuis le prior de famille.
        final prior = priorAxe(famille, axe);
        var numNeg = 0.0;
        var denNeg = 0.0;
        for (final o in reelles) {
          final w = o.poids * math.max(0.2, -o.z);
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

    return PalaisDeFamille(
      famille: famille.familleV2,
      valeurs: valeurs,
      confiance: confiance,
      connus: connus,
      zones: (famille == FamilleV3.rouge || famille == FamilleV3.blancSec)
          ? (v2?.zones ?? const {})
          : const {},
    );
  }

  /// Entraîne l'ensemble du modèle Palais V3 de façon pure et déterministe (< 1 ms pour 500 dégustations).
  factory ModelePalaisV3.entrainer({
    TasteProfile? profil,
    List<TastingEntry> journal = const [],
    List<ComparaisonV3> comparaisons = const [],
    List<Bottle> bouteillesCave = const [],
    ReperesBoissons? reperesBoissons,
    String? ownerId,
    DateTime? maintenant,
  }) {
    final ref = maintenant ?? DateTime.now();
    final utilisables = [
      for (final e in journal)
        if (e.isUsableForTasteModel && e.displayRating != null) e,
    ];
    final calibration = CalibrationUtilisateur.calculer(utilisables);

    final obsParFamille = <FamilleV3, List<_ObservationV3>>{
      for (final f in FamilleV3.values) f: <_ObservationV3>[],
    };
    final jarParFamille = <FamilleV3, List<_SignalJar>>{
      for (final f in FamilleV3.values) f: <_SignalJar>[],
    };
    final comptes = <FamilleV3, int>{
      for (final f in FamilleV3.values) f: 0,
    };

    final statsSignatures = <SignatureStylistique, _StatsBetaBinomial>{};
    final statsCepages = <String, _StatsBetaBinomial>{};
    final statsRegions = <String, _StatsBetaBinomial>{};
    final statsProducteurs = <String, _StatsBetaBinomial>{};

    final toutesReelles = <_ObservationV3>[];

    for (final e in utilisables) {
      final vec = VecteurVinV3.depuisDegustation(e);
      if (vec == null) continue;
      final z = calibration.zScorePour(e);
      final w = CalibrationUtilisateur.poidsObservation(e, maintenant: ref);
      final sigs = SignatureStylistique.depuisDegustation(e, evolutionSur10: vec.evolution);

      final titre = _titreDegustation(e);
      final obs = _ObservationV3(
        vecteur: vec,
        z: z,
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

      // Accumulateurs Beta-Binomial.
      for (final s in sigs) {
        statsSignatures.putIfAbsent(s, _StatsBetaBinomial.new).ajouter(w, z);
      }
      final vusCep = <String>{};
      for (final c in obs.cepages) {
        final cle = _cleTexte(c);
        if (cle.isNotEmpty && vusCep.add(cle)) {
          statsCepages.putIfAbsent(cle, _StatsBetaBinomial.new).ajouter(w, z);
        }
      }
      final vusReg = <String>{};
      for (final r in [obs.region, obs.appellation]) {
        final cle = _cleTexte(r);
        if (cle.isNotEmpty && vusReg.add(cle)) {
          statsRegions.putIfAbsent(cle, _StatsBetaBinomial.new).ajouter(w, z);
        }
      }
      final cleProd = _cleTexte(obs.producteur);
      if (cleProd.isNotEmpty) {
        statsProducteurs.putIfAbsent(cleProd, _StatsBetaBinomial.new).ajouter(w, z);
      }

      // Signaux directionnels JAR (`trop` / `juste` / `pas_assez`) stockés séparément des observations
      // réelles : n'inversent jamais la note du vin goûté, ne gonflent pas la confiance, ne fuient pas
      // dans la LOO, et décroissent proportionnellement au poids temporel `w` (sans plancher 0.4).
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
          zReel: z,
        ));
      }
    }

    // Moyennes globales transversales apprises sur les autres familles (pour partial pooling).
    final moyennesTransversales = <FamilleV3, Map<String, double>>{};
    for (final cible in FamilleV3.values) {
      final parAxe = <String, double>{};
      for (final axe in PartialPoolingV3.axesTransversaux) {
        final idx = VecteurVinV3.indexDeLAxe(axe);
        var num = 0.0;
        var den = 0.0;
        for (final o in toutesReelles) {
          if (o.vecteur.famille == cible) continue;
          if (o.z <= 0) continue;
          final poids = o.poids * o.z;
          num += poids * o.vecteur[idx];
          den += poids;
        }
        if (den > 0.2) {
          parAxe[axe] = (num / den).clamp(0.0, 10.0);
        }
      }
      moyennesTransversales[cible] = parAxe;
    }

    // 4 termes d'équilibre (régression ridge 1D sur résidus leave-one-out).
    final betas = List<double>.filled(4, 0.0);
    final betasActifs = List<bool>.filled(4, false);
    final numK = List<double>.filled(4, 0.0);
    final denK = List<double>.filled(4, 0.0);

    for (final fam in FamilleV3.values) {
      final liste = obsParFamille[fam]!;
      for (var idxObs = 0; idxObs < liste.length; idxObs++) {
        final obs = liste[idxObs];
        if (obs.estVirtuel) continue;
        // Prédiction de voisinage leave-one-out pour obtenir un résidu non biaisé.
        var numV = 0.0;
        var mV = 0.0;
        for (var j = 0; j < liste.length; j++) {
          if (j == idxObs) continue;
          final autre = liste[j];
          final k = noyauRbf(obs.vecteur, autre.vecteur);
          if (k < 1e-4) continue;
          mV += autre.poids * k;
          numV += autre.poids * k * autre.z;
        }
        final deltaLoo = numV / (0.8 + mV);
        final residu = obs.z - deltaLoo;
        final interactions = termesEquilibre(obs.vecteur);
        for (var k = 0; k < 4; k++) {
          final ik = interactions[k];
          if (ik <= 0.0) continue;
          numK[k] += obs.poids * ik * residu;
          denK[k] += obs.poids * ik * ik;
        }
      }
    }
    const double lambdaRidge = 0.5;
    for (var k = 0; k < 4; k++) {
      if (denK[k] >= 0.5) {
        betas[k] = (numK[k] / (lambdaRidge + denK[k])).clamp(-1.2, 0.4);
        betasActifs[k] = true;
      }
    }

    // Aversions progressives réversibles.
    final declarees = profil != null ? Aversion.lire(profil.dislikedCharacteristics) : const <Aversion>{};
    final aversionsMap = <Aversion, AversionAttenuee>{};
    for (final a in declarees) {
      var contradictions = 0.0;
      var nbVins = 0;
      for (final o in toutesReelles) {
        if (o.z < 0.8) continue;
        // Un liquoreux/muté aimé (Sauternes, Porto) ne doit jamais éroder une aversion au sucre sur les secs.
        if (a == Aversion.douceur && o.vecteur.famille == FamilleV3.doux) continue;
        final part = _partAversionPourVecteur(a, o.vecteur, alcoholPct: o.alcoholPct);
        if (part >= 0.6) {
          contradictions += o.poids;
          nbVins++;
        }
      }
      const beta0 = 6.0;
      aversionsMap[a] = AversionAttenuee(
        aversion: a,
        declaree: true,
        contradictions: contradictions,
        nbVinsContradictoires: nbVins,
        // Nettement contredite (le seuil où le Profil propose de l'assouplir) : elle ne compte plus. Trois Bandol
        // et Syrah notés 9,5 laissaient encore les deux tiers du malus « tanins » (Flavien, 12/12).
        facteurAttenuation: contradictions >= AversionAttenuee.seuilDeContradiction ? 0.0 : beta0 / (beta0 + contradictions),
      );
    }

    // Bradley-Terry par famille.
    final btParFamille = <FamilleV3, ModeleBradleyTerry>{};
    for (final f in FamilleV3.values) {
      final comps = [for (final c in comparaisons) if (c.famille == f) c];
      if (comps.isNotEmpty) {
        btParFamille[f] = ModeleBradleyTerry.entrainer(comps);
      }
    }

    final priorCave = PriorDeCave.depuisBouteilles(bouteillesCave, maintenant: ref, ownerId: ownerId);

    return ModelePalaisV3._(
      profil: profil,
      calibration: calibration,
      comptesParFamille: comptes,
      observationsParFamille: obsParFamille,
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
      priorCave: priorCave,
      reperesBoissons: reperesBoissons ?? profil?.reperesBoissons,
      nbVraiesDegustations: toutesReelles.length,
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

  /// Évalue un [MenuWine] (carte de restaurant ou cave présentée à table).
  ResultatV3? evaluerMenuWine(MenuWine wine, {DateTime? le}) {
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
    );
  }

  /// Évalue un [Wine] de cave ou scanné (inclut les vins mutés / fortifiés comme Porto & Sherry).
  ResultatV3? evaluerWine(Wine wine, {DateTime? le}) {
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
    );
  }

  /// Noyau RBF sur tous les axes actifs SAUF [axeExclu] (pour les signaux directionnels JAR).
  static double _noyauRbfAutresAxes(VecteurVinV3 a, VecteurVinV3 b, Set<int> axesExclus) {
    final actifs = indicesActifsDeFamilleV3(a.famille);
    var dist2 = 0.0;
    for (final idx in actifs) {
      if (axesExclus.contains(idx)) continue;
      final d = (a[idx] - b[idx]) / longueursRbf[idx];
      dist2 += d * d;
    }
    return math.exp(-0.5 * dist2);
  }

  /// Évaluation cœur sur un [VecteurVinV3] et ses métadonnées.
  ResultatV3 evaluer({
    required VecteurVinV3 vecteur,
    Set<SignatureStylistique> signatures = const {},
    List<String> cepages = const [],
    String? region,
    String? appellation,
    String? producteur,
    double? alcoholPct,
  }) {
    final raisons = <RaisonDuScore>[];

    double arrondirDemi(double x) => (x * 2.0).round() / 2.0;

    void compter(double rawPoints, String phrase) {
      final pts = arrondirDemi(rawPoints);
      if (pts == 0.0) return;
      raisons.add(RaisonDuScore(phrase, pts));
    }

    // ── 1. Noyau RBF conjoint 6D (observations réelles uniquement → confiance & LOO propres) ──
    final obsFamille = _observationsParFamille[vecteur.famille] ?? const <_ObservationV3>[];
    var masse = 0.0;
    var numVoisin = 0.0;
    // (observation, signe +1/-1 de o.z, score de pertinence pour citation « Proche de {vin} »)
    final topVoisins = <(_ObservationV3, double, double)>[];
    final typeCand = _typePourFamille(vecteur.famille);
    final cepagesCand = _cepagesEffectifs(cepages, appellation: appellation, region: region, type: typeCand);

    for (final o in obsFamille) {
      final k = noyauRbf(vecteur, o.vecteur);
      if (k < 1e-4) continue;
      final wk = o.poids * k;
      masse += wk;
      numVoisin += wk * o.z;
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
          topVoisins.add((o, wk * o.z, affinite * k * k * o.poids * o.z.abs()));
        }
      }
    }

    final confiance = 1.0 - math.exp(-masse / 1.8);
    final deltaVoisin = obsFamille.isEmpty ? 0.0 : numVoisin / (0.8 + masse);

    if (masse > 0.05) {
      final ptsVoisin = (22.0 * deltaVoisin).clamp(-30.0, 26.0);
      topVoisins.sort((a, b) => b.$3.compareTo(a.$3));
      final phraseVoisin = _phraseVoisinage(topVoisins, ptsVoisin >= 0);
      compter(ptsVoisin, phraseVoisin);
    }

    // ── 1b. Ajustement directionnel JAR (`trop` / `juste` / `pas_assez`) ────
    // Déplace la préférence dans la direction indiquée sans jamais inverser la note du vin goûté.
    final jars = _jarParFamille[vecteur.famille] ?? const <_SignalJar>[];
    if (jars.isNotEmpty) {
      var numJar = 0.0;
      var denJar = 0.0;
      for (final j in jars) {
        if (j.direction == 0) {
          // `'juste'` ne renforce un profil que si le vin n'a pas été globalement rejeté.
          if (j.zReel < -0.3) continue;
          final k = noyauRbf(vecteur, j.vecteur);
          if (k < 0.05) continue;
          numJar += j.poids * k * 0.45;
          denJar += j.poids * k;
        } else {
          final kAutres = _noyauRbfAutresAxes(vecteur, j.vecteur, j.axesExclus);
          if (kAutres < 0.08) continue;
          // `dir == -1` ('trop') : on veut MOINS sur cet axe ; `dir == +1` ('pas_assez') : PLUS.
          final dx = vecteur[j.axeIndex] - j.vecteur[j.axeIndex];
          final aligne = dx * j.direction; // > 0 si candidat va dans le sens souhaité
          double signal;
          if (aligne > 0.3) {
            // Candidat corrigé dans le sens souhaité → bonus net (pic autour de 1.5–2.5 pts d'axe).
            signal = 1.45 * math.min(1.0, aligne / 2.0) * math.exp(-math.max(0.0, aligne - 3.0) / 3.5);
          } else if (aligne < -0.3) {
            // Candidat encore plus excessif dans le mauvais sens → malus clair.
            signal = -1.45 * math.min(1.0, (-aligne) / 2.0);
          } else {
            // Même niveau exact que la bouteille critiquée : légère retenue (-0.25), jamais inversion de note.
            signal = -0.25;
          }
          numJar += j.poids * kAutres * signal;
          denJar += j.poids * kAutres;
        }
      }
      if (denJar > 0.05) {
        final ptsJar = (11.0 * (numJar / (0.8 + denJar))).clamp(-9.0, 9.0);
        if (ptsJar.abs() >= 0.5) {
          compter(
            ptsJar,
            ptsJar > 0
                ? tr('Mieux dosé selon vos retours de dégustation', 'Better balanced for your tasting feedback')
                : tr('Un peu trop marqué selon vos retours de dégustation', 'A bit too pronounced for your tasting feedback'),
          );
        }
      }
    }

    // ── 2. Prior (Bradley-Terry + palais déclaré/partial pooling + boissons + cave) ──
    final poidsPrior = (1.0 - confiance).clamp(0.0, 1.0);
    if (poidsPrior > 0.08) {
      var ptsPriorTotal = 0.0;

      // 2a. Bradley-Terry (duels de démarrage & comparaisons).
      final bt = _bradleyTerryParFamille[vecteur.famille];
      final aBt = bt != null && bt.nbDuels > 0;
      if (aBt) {
        final uBt = bt.utiliteRelative(vecteur);
        ptsPriorTotal += (16.0 * uBt).clamp(-14.0, 14.0);
      }

      // 2b. Palais déclaré pur (`palaisDeDepart` manuel uniquement, jamais le journal V2)
      //     ou partial pooling transversal.
      ptsPriorTotal += _scorePriorAxes(vecteur, ignorerPalaisDeDepart: aBt);

      // 2c. 3 repères boissons débutant (borné m = 1.5, s'efface à 3 dégustations).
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
            ptsPriorTotal += (acc * (wBoiss / ReperesBoissons.poidsMax)).clamp(-6.0, 6.0);
          }
        }
      }

      // 2d. Prior cave (≥ 4 bouteilles non-cadeaux appartenant à l'utilisateur).
      if (priorCave.actif) {
        final moyCave = priorCave.moyennesParFamille[vecteur.famille];
        if (moyCave != null) {
          final kCave = noyauRbf(vecteur, moyCave);
          ptsPriorTotal += ((kCave - 0.45) * 8.0).clamp(-4.0, 4.5);
        }
      }

      final ptsPriorPondere = (ptsPriorTotal * poidsPrior).clamp(-14.0, 14.0);
      if (ptsPriorPondere.abs() >= 0.5) {
        compter(
          ptsPriorPondere,
          ptsPriorPondere >= 0
              ? tr('Dans la lignée de votre profil de départ', 'Matches your taste profile')
              : tr('Éloigné de votre profil de départ', 'Further from your taste profile'),
        );
      }
    }

    // ── 2e. Couleurs préférées déclarées (`profil.favoriteTypes`, cohérent avec V2) ──
    if (profil case final p? when p.favoriteTypes.isNotEmpty) {
      final famillesAimees = <FamilleV3>{};
      for (final ft in p.favoriteTypes) {
        final t = sansAccents(ft).trim();
        if (t.contains('rouge') || t.contains('red')) famillesAimees.add(FamilleV3.rouge);
        if (t.contains('blanc') || t.contains('white') || t.contains('rose') || t.contains('orange')) {
          famillesAimees.add(FamilleV3.blancSec);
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
          compter(2.5, tr('Dans vos couleurs préférées', 'Among your favourite wine styles'));
        } else if ((comptesParFamille[vecteur.famille] ?? 0) == 0) {
          compter(-3.5, tr('Hors de vos couleurs habituelles', 'Outside your usual wine styles'));
        }
      }
    }

    // ── 3. 4 termes d'équilibre (interactions) ───────────────────────────────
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
      final ptsK = (12.0 * _betasEquilibre[k] * interactions[k]).clamp(-10.0, 4.0);
      if (ptsK.abs() >= 0.5) {
        compter(ptsK, phraseEquilibre(k, ptsK < 0));
      }
    }

    // ── 4. 7 Signatures stylistiques (Beta-Binomial, plafond cumulé [-10, +8]) ──
    if (signatures.isNotEmpty) {
      var cumulSig = 0.0;
      SignatureStylistique? principale;
      var meilleurAbs = 0.0;
      for (final s in signatures) {
        final st = _statsSignatures[s];
        if (st == null || st.n <= 0) continue;
        final contrib = 10.0 * (st.probabilite - 0.5);
        cumulSig += contrib;
        if (contrib.abs() > meilleurAbs) {
          meilleurAbs = contrib.abs();
          principale = s;
        }
      }
      final ptsSig = cumulSig.clamp(-10.0, 8.0);
      if (principale != null && ptsSig.abs() >= 0.5) {
        final lib = principale.libelle;
        compter(
          ptsSig,
          ptsSig > 0
              ? tr('Style « {style} » souvent apprécié', '"{style}" style you often enjoy', {'style': lib})
              : tr('Style « {style} » moins dans vos habitudes', '"{style}" style less to your taste', {'style': lib}),
        );
      }
    }

    // ── 5. Cépage, Région / Appellation et Producteur (Beta-Binomial) ────────
    // Cépage (max [-6, +6])
    double? meilleurCepPts;
    String? meilleurCepNom;
    for (final c in cepages) {
      final st = _statsCepages[_cleTexte(c)];
      if (st == null || st.n <= 0) continue;
      final pts = (10.0 * (st.probabilite - 0.5)).clamp(-6.0, 6.0);
      if (meilleurCepPts == null || pts.abs() > meilleurCepPts.abs()) {
        meilleurCepPts = pts;
        meilleurCepNom = c.trim();
      }
    }
    if (meilleurCepPts != null && meilleurCepNom != null && meilleurCepPts.abs() >= 0.5) {
      compter(
        meilleurCepPts,
        meilleurCepPts > 0
            ? tr('{cepage}, un cépage qui vous réussit', '{cepage}, a grape you often enjoy', {'cepage': meilleurCepNom})
            : tr('{cepage}, moins souvent à votre goût', '{cepage}, less often to your taste', {'cepage': meilleurCepNom}),
      );
    } else if (profil case final p? when cepages.isNotEmpty) {
      for (final fav in p.favoriteGrapes) {
        final propre = fav.trim();
        if (propre.isEmpty) continue;
        if (cepages.any((c) => _cleTexte(c).contains(_cleTexte(propre)))) {
          compter(3.0, tr('{cepage}, l\'un de vos cépages préférés', '{cepage}, one of your favourite grapes', {'cepage': propre}));
          break;
        }
      }
    }

    // Région / Appellation (max [-5, +5])
    double? meilleurRegPts;
    String? meilleurRegNom;
    for (final r in [appellation, region]) {
      if (r == null || r.trim().isEmpty) continue;
      final st = _statsRegions[_cleTexte(r)];
      if (st == null || st.n <= 0) continue;
      final pts = (10.0 * (st.probabilite - 0.5)).clamp(-5.0, 5.0);
      if (meilleurRegPts == null || pts.abs() > meilleurRegPts.abs()) {
        meilleurRegPts = pts;
        meilleurRegNom = r.trim();
      }
    }
    if (meilleurRegPts != null && meilleurRegNom != null && meilleurRegPts.abs() >= 0.5) {
      compter(
        meilleurRegPts,
        meilleurRegPts > 0
            ? tr('{region}, un terroir qui vous réussit', '{region}, a region you often enjoy', {'region': meilleurRegNom})
            : tr('{region}, moins souvent à votre goût', '{region}, less often to your taste', {'region': meilleurRegNom}),
      );
    } else if (profil case final p?) {
      final regTexte = _cleTexte('${region ?? ''} ${appellation ?? ''}');
      for (final fav in p.favoriteRegions) {
        final propre = fav.trim();
        if (propre.isEmpty) continue;
        if (regTexte.contains(_cleTexte(propre))) {
          compter(3.0, tr('{region}, l\'une de vos régions préférées', '{region}, one of your favourite regions', {'region': propre}));
          break;
        }
      }
    }

    // Producteur (actif dès N_p >= 1.5, max [-6, +7])
    if (producteur != null && producteur.trim().isNotEmpty) {
      final st = _statsProducteurs[_cleTexte(producteur)];
      if (st != null && st.n >= 1.5) {
        final pts = (12.0 * (st.probabilite - 0.5)).clamp(-6.0, 7.0);
        if (pts.abs() >= 0.5) {
          final nom = producteur.trim();
          compter(
            pts,
            pts > 0
                ? tr('{domaine}, un domaine que vous appréciez', '{domaine}, a producer you enjoy', {'domaine': nom})
                : tr('{domaine}, moins convaincant dans votre journal', '{domaine}, less convincing in your journal', {'domaine': nom}),
          );
        }
      }
    }

    // ── 6. Aversions progressives réversibles ────────────────────────────────
    for (final att in aversions.values) {
      final part = _partAversionPourVecteur(att.aversion, vecteur, alcoholPct: alcoholPct);
      if (part <= 0.0) continue;
      final plafondAversion = switch (att.aversion) {
        Aversion.tanins || Aversion.boise => 25.0,
        Aversion.acidite || Aversion.douceur => 20.0,
        Aversion.alcool => 15.0,
      };
      final malus = -plafondAversion * part * att.facteurAttenuation;
      if (malus <= -0.5) {
        compter(malus, _phraseAversion(att.aversion, part));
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
        final malusDoux = -5.0 * part * reperesBoissons!.soupconAversionTanins * survie;
        if (malusDoux <= -0.5) {
          compter(malusDoux, tr('Tanins un peu fermes par rapport à vos repères de départ', 'Firm tannins relative to your starting preferences'));
        }
      }
    }

    // Fusionner les raisons identiques tout en préservant l'invariant exact `70 + sum == brut`.
    final parPhrase = <String, double>{};
    for (final r in raisons) {
      parPhrase[r.phrase] = (parPhrase[r.phrase] ?? 0.0) + r.points;
    }
    final fusionnees = [
      for (final e in parPhrase.entries)
        if (e.value != 0.0) RaisonDuScore(e.key, e.value),
    ]..sort((a, b) => b.points.abs().compareTo(a.points.abs()));

    // Recalculer brut directement sur `fusionnees` pour garantie absolue de somme exacte.
    final brutExact = fusionnees.fold<double>(depart, (s, r) => s + r.points);
    final scoreFinal = brutExact.clamp(plancher, plafond).roundToDouble();
    final zHat = ((brutExact - depart) / 16.0).clamp(-2.5, 2.5);
    final notePredite = double.parse(calibration.noteDepuisZ(zHat).toStringAsFixed(1));

    return ResultatV3(
      score: scoreFinal,
      brut: brutExact,
      notePredite: notePredite,
      confiance: confiance,
      raisons: fusionnees,
    );
  }

  double _scorePriorAxes(VecteurVinV3 vecteur, {bool ignorerPalaisDeDepart = false}) {
    // Ne jamais lire V2 `profil.palaisPour(...)` ici : V2 mélange blancs secs + bulles + liquoreux
    // dans `'blanc'` et double-compterait le journal déjà modélisé par le noyau RBF (Section 1).
    // On lit uniquement les déclarations manuelles pures (`palaisDeDepart`) ou le partial pooling transversal.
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

  static String _phraseVoisinage(List<(_ObservationV3, double, double)> top, bool positif) {
    final pertinents = [
      for (final t in top)
        if ((positif && t.$2 > 0) || (!positif && t.$2 < 0)) t.$1,
    ].take(2).toList();

    if (pertinents.isEmpty) {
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

  /// Filtre œnologique pour citer un vin nommément dans « Proche de {vin} » (Flavien, 13/12).
  ///
  /// Le noyau RBF reste libre d'estimer le score à partir de tout le journal (deux rouges structurés
  /// partagent un équilibre), mais dire qu'une Côte-Rôtie (100 % Syrah, Rhône) est « Proche de Bandol »
  /// (Mourvèdre, Provence) sonne faux pour un amateur. Retourne `0.0` si le voisin ne doit pas être cité
  /// par son nom, sinon un poids d'affinité (`> 0`) pour classer les exemples les plus justes en tête.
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
    // Régions (ou appellations sans région) différentes sans cépage commun : jamais « Proche de {vin} ».
    if (regionsDifferentes || appellationsDifferentes) return 0.0;
    if (memeReg && !cepagesDistincts) return 1.4;
    if (memeReg && cepagesDistincts) return k >= 0.65 ? 1.0 : 0.0;
    // Aucune métadonnée d'origine/cépage connue d'un côté au moins : on exige une vraie proximité structurale.
    return k >= 0.55 ? 1.0 : 0.0;
  }
}
