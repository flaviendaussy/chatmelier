import 'dart:math' as math;

import '../../../../shared/utils/langue.dart';
import '../../../journal/domain/tasting_entry.dart';
import 'familles_v3.dart';

/// Intention ponctuelle de dégustation (CARS léger · Palais V4 Vague 3).
///
/// Module temporairement le classement d'une carte ou d'une sélection sans jamais
/// modifier ni polluer le palais de fond de l'utilisateur.
enum ContexteDegustation {
  /// Aucun filtre d'intention : palais pur.
  neutre,

  /// Apéritif : privilégie fraîcheur, buvabilité, peu de bois/tanins lourds.
  aperitif,

  /// À table / Gastronomie : privilégie structure, profondeur, complexité, élevage.
  table,

  /// Envie de découverte : bonus UCB sur les styles/terroirs peu explorés sans aversion.
  decouverte;

  String get libelle => switch (this) {
        neutre => tr('Classique', 'Standard'),
        aperitif => tr('Apéro', 'Aperitif'),
        table => tr('À table', 'With food'),
        decouverte => tr('Découverte', 'Discovery'),
      };
}

/// Calcul pur du modulateur de contexte en log-odds.
class ModulateurContexte {
  ModulateurContexte._();

  static ({double deltaEta, String? phrase}) evaluer(
    ContexteDegustation contexte,
    VecteurVinV3 vec, {
    double? alcoholPct,
    required double incertitudeEpistemique,
    required double deltaVoisin,
  }) {
    switch (contexte) {
      case ContexteDegustation.neutre:
        return (deltaEta: 0.0, phrase: null);

      case ContexteDegustation.aperitif:
        var score = 0.0;
        // Fraîcheur et vivacité bienvenues à l'apéritif.
        score += ((vec.fraicheur - 5.5) / 4.5) * 0.35;
        // Légèreté / buvabilité : un corps > 7 ou des tanins > 6.5 alourdissent l'apéro.
        score -= math.max(0.0, (vec.corps - 6.2) / 3.8) * 0.45;
        if (vec.famille == FamilleV3.rouge) {
          score -= math.max(0.0, (vec.tanins - 5.5) / 4.5) * 0.45;
        }
        // Boisé marqué moins adapté en apéritif pur.
        score -= math.max(0.0, (vec.boise - 5.0) / 5.0) * 0.35;
        // Bulles, rosés secs et blancs vifs sans bois naturellement favorisés.
        if (vec.famille == FamilleV3.bulles) score += 0.30;
        if (vec.famille == FamilleV3.rose && vec.boise <= 3.0) score += 0.22;
        if (vec.famille == FamilleV3.blancSec && vec.boise <= 2.8 && vec.fraicheur >= 6.8) {
          score += 0.25;
        }
        if (alcoholPct != null && alcoholPct >= 14.5) score -= 0.22;
        final eta = score.clamp(-0.75, 0.65);
        if (eta.abs() < 0.08) return (deltaEta: 0.0, phrase: null);
        return (
          deltaEta: eta,
          phrase: eta > 0
              ? tr('Idéal à l\'apéritif (frais et digeste)', 'Ideal as an aperitif (crisp and lively)')
              : tr('Plutôt un vin de table que d\'apéritif', 'Better suited to a meal than an aperitif'),
        );

      case ContexteDegustation.table:
        var score = 0.0;
        // Structure, matière, élevage et évolution brillent à table.
        score += math.max(0.0, (vec.corps - 5.0) / 5.0) * 0.35;
        score += math.max(0.0, (vec.boise - 3.0) / 7.0) * 0.22;
        score += math.max(0.0, (vec.evolution - 3.5) / 6.5) * 0.22;
        if (vec.famille == FamilleV3.rouge && vec.tanins >= 5.0) {
          score += 0.15;
        }
        // Un vin très léger / simple peut paraître un peu court à table.
        if (vec.corps <= 3.5 && vec.boise <= 2.0 && vec.evolution <= 2.5) {
          score -= 0.30;
        }
        final eta = score.clamp(-0.45, 0.65);
        if (eta.abs() < 0.08) return (deltaEta: 0.0, phrase: null);
        return (
          deltaEta: eta,
          phrase: eta > 0
              ? tr('Profil taillé pour la table et la gastronomie', 'Built for food and gastronomy')
              : tr('Un peu léger pour un plat structuré', 'A touch light for a hearty dish'),
        );

      case ContexteDegustation.decouverte:
        // Bonus d'exploration UCB : favorise les zones peu explorées tant qu'il n'y a pas de rejet connu.
        if (incertitudeEpistemique < 0.40 || deltaVoisin < -0.35) {
          return (deltaEta: 0.0, phrase: null);
        }
        final eta = (0.60 * incertitudeEpistemique).clamp(0.0, 0.55);
        if (eta < 0.08) return (deltaEta: 0.0, phrase: null);
        return (
          deltaEta: eta,
          phrase: tr('Belle piste de découverte hors de vos habitudes', 'Great discovery pick outside your usual styles'),
        );
    }
  }
}

/// Auto-calibration fermée sur les prédictions enregistrées dans `tasting_log.predicted_match_score`
/// (Palais V4 · Vague 3).
///
/// 1. Calcule la précision empirique réelle de l'app pour cet utilisateur (taux de réussite
///    sur les vins annoncés ≥ 78 %, Brier score, biais moyen).
/// 2. Dès `nbPredictionsSuivies >= 10`, ajuste en douceur le biais log-odds (`biaisLogOdds`)
///    et, dès `>= 15`, la température (`temperature`) avec rétraction bayésienne forte.
class AutoCalibrationPalais {
  static const int seuilAffichage = 5;
  static const int seuilActivationBiais = 10;
  static const int seuilActivationTemperature = 15;
  static const double seuilRecommandationForte = 78.0;

  final int nbPredictionsSuivies;
  final int nbRecommandesForts;
  final int nbRecommandesAimes;
  final double? brierReel;
  final double? biaisMoyen;
  final double biaisLogOdds;
  final double temperature;

  const AutoCalibrationPalais({
    required this.nbPredictionsSuivies,
    required this.nbRecommandesForts,
    required this.nbRecommandesAimes,
    this.brierReel,
    this.biaisMoyen,
    this.biaisLogOdds = 0.0,
    this.temperature = 1.0,
  });

  static const neutre = AutoCalibrationPalais(
    nbPredictionsSuivies: 0,
    nbRecommandesForts: 0,
    nbRecommandesAimes: 0,
  );

  bool get estAffichee => nbPredictionsSuivies >= seuilAffichage;
  bool get estActive => nbPredictionsSuivies >= seuilActivationBiais;

  /// Taux réel de vins aimés parmi ceux annoncés à ≥ 78 %, ou `null` si aucun.
  double? get tauxReussiteRecommandes =>
      nbRecommandesForts == 0 ? null : nbRecommandesAimes / nbRecommandesForts;

  /// Calcule les statistiques de fiabilité réelles et les paramètres d'auto-calibration.
  factory AutoCalibrationPalais.calculer(
    Iterable<TastingEntry> journal, {
    required double seuilAime,
  }) {
    var n = 0;
    var forts = 0;
    var fortsAimes = 0;
    var sumBrier = 0.0;
    var sumDiff = 0.0;
    var sumPredCenter2 = 0.0;
    var sumCov = 0.0;

    for (final e in journal) {
      if (!e.isUsableForTasteModel) continue;
      final note = e.displayRating;
      final pred = e.predictedMatchScore;
      if (note == null || pred == null || !pred.isFinite) continue;

      final p = (pred / 100.0).clamp(0.05, 0.98);
      final aime = note >= seuilAime || e.isFavorite || e.sensorySignals?['racheter'] == 'yes';
      final y = aime ? 1.0 : 0.0;

      n++;
      sumBrier += (p - y) * (p - y);
      sumDiff += (y - p); // > 0 : modèle trop prudent ; < 0 : modèle trop optimiste
      final pc = p - 0.5;
      sumPredCenter2 += pc * pc;
      sumCov += pc * (y - 0.5);

      if (pred >= seuilRecommandationForte) {
        forts++;
        if (aime) fortsAimes++;
      }
    }

    if (n == 0) return neutre;

    final brier = sumBrier / n;
    final biais = sumDiff / n;

    // Rétraction bayésienne forte (m = 12) : évite toute dérive sur petit échantillon.
    var biaisEta = 0.0;
    if (n >= seuilActivationBiais) {
      final poids = n / (n + 12.0);
      // 1 point de biais de probabilité ~ 4 points de log-odds autour de p=0.5, mais amorti à 2.2.
      biaisEta = (2.2 * biais * poids).clamp(-0.45, 0.45);
    }

    // Température : compare la pente empirique `sumCov / sumPredCenter2` à 1.0 (rétractée).
    var temp = 1.0;
    if (n >= seuilActivationTemperature && sumPredCenter2 > 0.25) {
      final pente = (sumCov / sumPredCenter2).clamp(0.55, 1.50);
      final poidsT = (n - 10.0) / (n + 15.0);
      final tempCible = (1.0 / pente).clamp(0.82, 1.30);
      temp = (1.0 + poidsT * (tempCible - 1.0)).clamp(0.82, 1.30);
    }

    return AutoCalibrationPalais(
      nbPredictionsSuivies: n,
      nbRecommandesForts: forts,
      nbRecommandesAimes: fortsAimes,
      brierReel: double.parse(brier.toStringAsFixed(4)),
      biaisMoyen: double.parse(biais.toStringAsFixed(4)),
      biaisLogOdds: double.parse(biaisEta.toStringAsFixed(4)),
      temperature: double.parse(temp.toStringAsFixed(4)),
    );
  }
}
