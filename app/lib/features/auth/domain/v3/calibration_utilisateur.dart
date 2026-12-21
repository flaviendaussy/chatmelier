import 'dart:math' as math;

import '../../../journal/domain/tasting_entry.dart';

/// Calibration bayésienne personnelle et pondération des observations (Palais V3 → V4).
///
/// Combine deux échelles complémentaires :
/// 1. **Z-score relatif** (`zScore`) autour de $(\hat{\mu}_u, \hat{\sigma}_u)$ pour comparer les vins
///    d'une même personne entre eux (noteur sévère vs noteur généreux).
/// 2. **Valence d'appréciation ancrée** (`valenceAime`, `valencePour`) autour d'un seuil personnel
///    borné $\tau_u \in [6{,}0,\; 7{,}5]$ : corrige le « paradoxe du bon acheteur » où un amateur
///    exigeant de moyenne 8,4/10 voyait ses bons vins notés 8,0/10 devenir négatifs.
class CalibrationUtilisateur {
  static const double mu0 = 7.0;
  static const double sigma0 = 1.25;
  static const double m0 = 4.0;
  static const double v0 = 4.0;
  static const double demiVieJours = 540.0;

  /// Prior universel de probabilité d'aimer une bouteille choisie (~65 %, force = 4).
  static const double priorTauxAime = 0.65;
  static const double forcePriorTauxAime = 4.0;
  static const double forcePriorTauxFamille = 2.5;

  /// Moyenne personnelle bayésienne (1..10).
  final double muU;

  /// Écart-type personnel bayésien (> 0).
  final double sigmaU;

  /// Seuil personnel ancré d'appréciation (borné dans `[6.0, 7.5]`).
  final double seuilAime;

  /// Écart-type stabilisé utilisé pour la valence d'appréciation (`[0.95, 2.2]`).
  final double sigmaAncree;

  /// Taux de base personnel bayésien $p_0(u) \in [0.22, 0.88]$ d'aimer un vin.
  final double tauxAimeBase;

  /// Nombre de notes utilisables ayant servi à calibrer.
  final int nombreNotes;

  const CalibrationUtilisateur({
    required this.muU,
    required this.sigmaU,
    required this.nombreNotes,
    double? seuilAime,
    double? sigmaAncree,
    this.tauxAimeBase = priorTauxAime,
  })  : seuilAime = seuilAime ?? 7.0,
        sigmaAncree = sigmaAncree ?? 1.25;

  /// Calibration neutre avant toute note.
  static const neutre = CalibrationUtilisateur(
    muU: mu0,
    sigmaU: sigma0,
    seuilAime: 7.0,
    sigmaAncree: sigma0,
    tauxAimeBase: priorTauxAime,
    nombreNotes: 0,
  );

  static double _calculerSeuilAime(double mu) => (0.65 * 7.0 + 0.35 * mu).clamp(6.0, 7.5).toDouble();

  static double _sigmoid(double x) {
    if (x >= 20) return 1.0;
    if (x <= -20) return 0.0;
    return 1.0 / (1.0 + math.exp(-x));
  }

  /// Calcule $(\hat{\mu}_u, \hat{\sigma}_u, \tau_u, p_0(u))$ sur les entrées notées utilisables.
  factory CalibrationUtilisateur.calculer(Iterable<TastingEntry> journal, {DateTime? maintenant}) {
    final utilisables = <TastingEntry>[
      for (final e in journal)
        if (e.isUsableForTasteModel && e.displayRating != null) e,
    ];
    final n = utilisables.length;
    if (n == 0) return neutre;

    var somme = 0.0;
    for (final e in utilisables) {
      somme += e.displayRating!;
    }
    final muU = (m0 * mu0 + somme) / (m0 + n);

    var sommeCarres = 0.0;
    for (final e in utilisables) {
      final d = e.displayRating! - muU;
      sommeCarres += d * d;
    }
    final variance = (v0 * sigma0 * sigma0 + sommeCarres) / (v0 + n);
    final sigmaU = math.sqrt(variance).clamp(0.45, 3.0);
    final seuilAime = _calculerSeuilAime(muU);
    final sigmaAncree = sigmaU.clamp(0.95, 2.2);

    // Taux de base personnel bayésien $p_0(u)$ (valence douce pondérée pour éviter un effet falaise à 7,0).
    var numAime = forcePriorTauxAime * priorTauxAime;
    var denAime = forcePriorTauxAime;
    for (final e in utilisables) {
      final w = poidsObservation(e, maintenant: maintenant);
      final v = ((e.displayRating! - seuilAime) / sigmaAncree).clamp(-2.5, 2.5);
      numAime += w * _sigmoid(1.6 * v);
      denAime += w;
    }
    final tauxBase = (numAime / denAime).clamp(0.22, 0.88);

    return CalibrationUtilisateur(
      muU: muU,
      sigmaU: sigmaU,
      seuilAime: seuilAime,
      sigmaAncree: sigmaAncree,
      tauxAimeBase: tauxBase,
      nombreNotes: n,
    );
  }

  /// Z-score relatif borné dans `[-2.5, +2.5]` autour de `muU` (comparaison intra-personne).
  double zScore(double noteSur10) => ((noteSur10 - muU) / sigmaU).clamp(-2.5, 2.5);

  /// Z-score relatif effectif d'une [TastingEntry] : si `racheter == 'yes'`, plancher à `+0.8`.
  double zScorePour(TastingEntry entry) {
    final note = entry.displayRating;
    if (note == null) return 0.0;
    var z = zScore(note);
    final racheter = entry.sensorySignals?['racheter']?.toString();
    if (racheter == 'yes' && z < 0.8) {
      z = 0.8;
    }
    return z;
  }

  /// Valence d'appréciation ancrée dans `[-2.5, +2.5]` autour de [seuilAime] ($\tau_u \in [6,0 ; 7,5]$).
  ///
  /// Un 8,0/10 reste franchement positif même si la moyenne de la personne est 8,5/10.
  double valenceAime(double noteSur10) => ((noteSur10 - seuilAime) / sigmaAncree).clamp(-2.5, 2.5);

  /// Valence d'appréciation effective d'une [TastingEntry] (avec planchers favori et rachat).
  double valencePour(TastingEntry entry) {
    final note = entry.displayRating;
    if (note == null) return 0.0;
    var v = valenceAime(note);
    final racheter = entry.sensorySignals?['racheter']?.toString();
    if (racheter == 'yes' && v < 0.85) {
      v = 0.85;
    }
    if (entry.isFavorite && v < 1.1) {
      v = 1.1;
    }
    return v;
  }

  /// Taux de base d'appréciation pour une famille donnée, rétracté vers [tauxAimeBase].
  double tauxAimePourFamille(Iterable<(double poids, double valence)> observations) {
    var num = forcePriorTauxFamille * tauxAimeBase;
    var den = forcePriorTauxFamille;
    for (final (w, v) in observations) {
      if (w <= 0) continue;
      num += w * _sigmoid(1.6 * v);
      den += w;
    }
    return (num / den).clamp(0.18, 0.90);
  }

  /// Convertit un z-score relatif en note attendue sur 10 (`[1.0, 10.0]`).
  double noteDepuisZ(double z) => (muU + sigmaU * z).clamp(1.0, 10.0);

  /// Convertit une valence ancrée en note attendue sur 10 (`[1.0, 10.0]`).
  double noteDepuisValence(double v) => (seuilAime + sigmaAncree * v).clamp(1.0, 10.0);

  /// Poids $w_i$ d'une observation : fraîcheur temporelle (demi-vie exponentielle 540 j),
  /// dégustation à l'aveugle ($\times 1{,}30$), favori / racheter ($\times 1{,}25$),
  /// accord plat conflictuel ($\times 0{,}45$), surprise liée au plat ou au prix ($\times 0{,}35$).
  static double poidsObservation(TastingEntry entry, {DateTime? maintenant}) {
    final ref = maintenant ?? DateTime.now();
    final deltaJours = math.max(0, ref.difference(entry.consumedAt).inDays);
    var w = math.exp(-deltaJours * math.ln2 / demiVieJours);

    if (entry.isBlind) w *= 1.30;

    final racheter = entry.sensorySignals?['racheter']?.toString();
    if (entry.isFavorite || racheter == 'yes') w *= 1.25;

    final accordPlat = entry.sensorySignals?['accord_plat']?.toString();
    if (accordPlat == 'clashing') w *= 0.45;

    if (entry.surpriseReason == 'accord_plat' || entry.surpriseReason == 'contexte_prix') {
      w *= 0.35;
    }

    return w;
  }
}
