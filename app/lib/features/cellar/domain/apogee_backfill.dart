import 'dart:math' as math;

import 'wine.dart';
import 'wine_service_advisor.dart';

/// Une correction d'apogée à réécrire en base.
class CorrectionApogee {
  final String wineId;
  final int? ancienDebut;
  final int? ancienneFin;
  final int? ancienPicDebut;
  final int? ancienPicFin;
  final int nouveauDebut;
  final int nouvelleFin;
  final int nouveauPicDebut;
  final int nouveauPicFin;

  /// D'où vient la nouvelle fenêtre : l'estimation locale, le plus souvent.
  final SourceApogee source;

  const CorrectionApogee({
    required this.wineId,
    required this.ancienDebut,
    required this.ancienneFin,
    this.ancienPicDebut,
    this.ancienPicFin,
    required this.nouveauDebut,
    required this.nouvelleFin,
    required this.nouveauPicDebut,
    required this.nouveauPicFin,
    this.source = SourceApogee.estimationStyle,
  });

  /// Le plus grand déplacement d'une des quatre bornes, en années (04/12). L'ancienne mesure ne regardait
  /// que la durée : « 2020–2030 » devenu « 2025–2035 » passait pour un écart nul.
  int get ecartAnnees {
    int d(int? avant, int apres) => avant == null ? 0 : (apres - avant).abs();
    return [
      d(ancienDebut, nouveauDebut),
      d(ancienneFin, nouvelleFin),
      d(ancienPicDebut, nouveauPicDebut),
      d(ancienPicFin, nouveauPicFin),
    ].reduce(math.max);
  }

  Map<String, dynamic> get payload => {
        'ideal_drinking_start': nouveauDebut,
        'ideal_drinking_end': nouvelleFin,
        'peak_drinking_start': nouveauPicDebut,
        'peak_drinking_end': nouveauPicFin,
      };

  @override
  String toString() => '$wineId : $ancienDebut-$ancienneFin → '
      '$nouveauDebut-$nouvelleFin (pic $nouveauPicDebut-$nouveauPicFin)';
}

/// Corrige les apogées déjà écrites en base.
///
/// POURQUOI PAS UNE MIGRATION SQL
///
/// La logique vit en Dart — les régions, les domaines, les rangs, la qualité des millésimes, le garde-fou
/// physique. La porter en SQL créerait une seconde implémentation à maintenir, et les deux divergeraient dès
/// la première amélioration de la table. La migration du 04/12 ne fait que vider ce qui est absurde.
///
/// La correction est donc appliquée **par l'app, au chargement de la cave**, avec le vrai code. Elle profite
/// à tout le monde : `wines` est un catalogue partagé.
///
/// CE QU'ELLE NE TOUCHE JAMAIS (04/12)
///
/// Une fenêtre écrite par la personne (`userOverrides`), un vin sans millésime, un spiritueux ou un muté
/// oxydatif. Et depuis la hiérarchie de vérité, une fenêtre vérifiée en ligne ou estimée par le sommelier
/// qui tient physiquement est retenue telle quelle : il n'y a rien à « corriger ». Restent les fenêtres
/// absentes, absurdes (« 4–8 », avant la vendange) et les anciennes estimations locales que la table a
/// depuis affinées.
class ApogeeBackfill {
  /// En deçà, l'écart ne justifie pas une écriture : on ne réécrit pas la base pour
  /// gagner un an sur une estimation qui reste une estimation.
  static const int ecartMinimalAnnees = 3;

  /// Ce qu'il faudrait corriger dans ce lot de vins.
  static List<CorrectionApogee> aCorriger(List<Wine> vins, {int? annee}) {
    final corrections = <CorrectionApogee>[];
    for (final w in vins) {
      if (w.vintage == null || w.sansFenetreDeGarde) continue;
      // La personne a écrit son apogée : sacrée.
      if (w.apogeeSaisie) continue;

      final f = annee == null ? w.fenetreEffective : w.fenetreEn(annee);
      if (f.source == SourceApogee.utilisateur) continue;

      final c = CorrectionApogee(
        wineId: w.id,
        ancienDebut: w.drinkStart,
        ancienneFin: w.drinkEnd,
        ancienPicDebut: w.peakStart,
        ancienPicFin: w.peakEnd,
        nouveauDebut: f.drinkStart,
        nouvelleFin: f.drinkEnd,
        nouveauPicDebut: f.peakStart,
        nouveauPicFin: f.peakEnd,
        source: f.source,
      );

      // Rien à faire si la valeur stockée est celle qu'on affiche ; des pics absents, simplement déduits de
      // la fenêtre, ne valent pas une écriture.
      final memesPics = (w.peakStart == null || w.peakStart == f.peakStart) && (w.peakEnd == null || w.peakEnd == f.peakEnd);
      if (w.drinkStart == f.drinkStart && w.drinkEnd == f.drinkEnd && memesPics) continue;

      // Une fenêtre absente est toujours écrite : on passe de « rien » à « quelque chose ».
      final absente = w.drinkStart == null || w.drinkEnd == null;
      if (absente || c.ecartAnnees >= ecartMinimalAnnees) {
        corrections.add(c);
      }
    }
    return corrections;
  }
}
