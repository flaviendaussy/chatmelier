import 'dart:math' as math;

import '../../../journal/domain/tasting_entry.dart';

/// Calibration bayésienne personnelle et pondération des observations (Palais V3).
///
/// Un noteur sévère (moyenne 6,2/10) et un noteur généreux (moyenne 8,6/10) ne donnent pas
/// le même sens à « 7,5/10 ». Les z-scores bayésiens rétractés vers le prior universel
/// ($\mu_0 = 7{,}0, \sigma_0 = 1{,}25, m_0 = v_0 = 4$) alignent toutes les personnes sur une
/// échelle comparable, même dès les toutes premières notes.
class CalibrationUtilisateur {
  static const double mu0 = 7.0;
  static const double sigma0 = 1.25;
  static const double m0 = 4.0;
  static const double v0 = 4.0;
  static const double demiVieJours = 540.0;

  /// Moyenne personnelle bayésienne (1..10).
  final double muU;

  /// Écart-type personnel bayésien (> 0).
  final double sigmaU;

  /// Nombre de notes utilisables ayant servi à calibrer.
  final int nombreNotes;

  const CalibrationUtilisateur({
    required this.muU,
    required this.sigmaU,
    required this.nombreNotes,
  });

  /// Calibration neutre avant toute note.
  static const neutre = CalibrationUtilisateur(muU: mu0, sigmaU: sigma0, nombreNotes: 0);

  /// Calcule $(\hat{\mu}_u, \hat{\sigma}_u)$ sur les entrées notées utilisables du journal.
  factory CalibrationUtilisateur.calculer(Iterable<TastingEntry> journal) {
    final notes = <double>[
      for (final e in journal)
        if (e.isUsableForTasteModel && e.displayRating != null) e.displayRating!,
    ];
    final n = notes.length;
    if (n == 0) return neutre;

    var somme = 0.0;
    for (final r in notes) {
      somme += r;
    }
    final muU = (m0 * mu0 + somme) / (m0 + n);

    var sommeCarres = 0.0;
    for (final r in notes) {
      final d = r - muU;
      sommeCarres += d * d;
    }
    final variance = (v0 * sigma0 * sigma0 + sommeCarres) / (v0 + n);
    final sigmaU = math.sqrt(variance).clamp(0.45, 3.0);

    return CalibrationUtilisateur(muU: muU, sigmaU: sigmaU, nombreNotes: n);
  }

  /// Z-score borné dans `[-2.5, +2.5]` pour une note sur 10.
  double zScore(double noteSur10) => ((noteSur10 - muU) / sigmaU).clamp(-2.5, 2.5);

  /// Z-score effectif d'une [TastingEntry] : si `racheter == 'yes'`, plancher à `+0.8`.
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

  /// Convertit un z-score prédit en note attendue sur 10 (`[1.0, 10.0]`).
  double noteDepuisZ(double z) => (muU + sigmaU * z).clamp(1.0, 10.0);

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
