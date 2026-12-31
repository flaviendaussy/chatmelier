import 'dart:math' as math;

import '../../../cellar/domain/wine.dart';
import '../../../journal/domain/tasting_entry.dart';
import '../carte_des_gouts.dart';
import 'bradley_terry.dart';
import 'familles_v3.dart';

/// « Entre ces deux vins, lequel avez-vous préféré ? » (31/12), après une dégustation.
///
/// Deux vins notés 7 ne disent pas lequel plaît le plus ; le choisir l'apprend au palais. La question ne se pose que là
/// où sa réponse sert : peu de vins notés dans cette couleur (au-delà, les notes suffisent et ce signal ne pèse plus
/// rien, `ModelePalaisV3` · prior), des notes voisines, et deux vins qui ne se ressemblent pas.
class QuestionDePreference {
  /// L'autre vin, déjà au journal.
  final TastingEntry autre;
  final FamilleV3 famille;
  final VecteurVinV3 vecteurDuVin;
  final VecteurVinV3 vecteurDeLAutre;

  /// La paire, pour ne la demander qu'une fois.
  final String cle;

  const QuestionDePreference._({
    required this.autre,
    required this.famille,
    required this.vecteurDuVin,
    required this.vecteurDeLAutre,
    required this.cle,
  });

  /// Au-delà, la question ne se pose plus dans cette couleur.
  static const maxVinsNotes = 12;

  /// Deux notes à plus d'un point d'écart ont déjà répondu.
  static const ecartDeNoteMax = 1.0;

  /// Plus vieux, on ne s'en souvient plus assez pour choisir.
  static const memoire = Duration(days: 60);
  static const _memeSoiree = Duration(hours: 18);

  /// En dessous (distance sur les axes du palais, de 0 à 10), les deux vins se ressemblent trop pour rien apprendre.
  static const distanceMin = 1.5;

  static String _cleDe(Wine v) => CarteDesGouts.cleDuVin(v.name, v.producer, v.vintage);

  static double _distance(VecteurVinV3 a, VecteurVinV3 b, FamilleV3 f) {
    var somme = 0.0;
    for (final i in indicesActifsDeFamilleV3(f)) {
      somme += (a[i] - b[i]) * (a[i] - b[i]);
    }
    return math.sqrt(somme);
  }

  /// La question à poser pour [vin], noté [note] sur 10, ou nulle s'il n'y a rien d'utile à demander.
  static QuestionDePreference? trouver({
    required Wine vin,
    required double note,
    required List<TastingEntry> journal,
    String? moi,
    String? idDegustation,
    Set<String> dejaDemandees = const {},
    DateTime? maintenant,
  }) {
    final ici = maintenant ?? DateTime.now();
    final vecteur = VecteurVinV3.depuisVin(vin, le: ici);
    if (vecteur == null) return null;
    final famille = vecteur.famille;
    final cleDuVin = _cleDe(vin);

    final memeCouleur = <(TastingEntry, VecteurVinV3)>[
      for (final e in journal)
        if (e.id != idDegustation && e.estDe(moi) && e.isUsableForTasteModel && e.displayRating != null)
          if (VecteurVinV3.depuisDegustation(e) case final v? when v.famille == famille) (e, v),
    ];
    if (memeCouleur.length > maxVinsNotes) return null;

    ({QuestionDePreference question, bool memeSoiree, double distance})? meilleure;
    for (final (e, v) in memeCouleur) {
      final age = ici.difference(e.consumedAt);
      if (age > memoire || (e.displayRating! - note).abs() > ecartDeNoteMax) continue;
      final cleAutre = _cleDe(e.enVin);
      if (cleAutre == cleDuVin) continue;
      final paire = ([cleDuVin, cleAutre]..sort()).join(' / ');
      if (dejaDemandees.contains(paire)) continue;
      final distance = _distance(vecteur, v, famille);
      if (distance < distanceMin) continue;
      final memeSoiree = age.abs() < _memeSoiree;
      // Le vin de la même soirée d'abord : on les a encore tous les deux en bouche. Puis le plus différent.
      final passeDevant = meilleure == null ||
          (memeSoiree && !meilleure.memeSoiree) ||
          (memeSoiree == meilleure.memeSoiree && distance > meilleure.distance);
      if (!passeDevant) continue;
      meilleure = (
        question: QuestionDePreference._(
          autre: e,
          famille: famille,
          vecteurDuVin: vecteur,
          vecteurDeLAutre: v,
          cle: paire,
        ),
        memeSoiree: memeSoiree,
        distance: distance,
      );
    }
    return meilleure?.question;
  }

  /// Ce que la réponse apprend. Sans identifiant de vin : le vecteur suffit au palais, et un vin créé hors ligne ou
  /// supprimé depuis ferait refuser l'envoi, avec tout ce qui attend derrière lui.
  ComparaisonV3 reponse({required bool prefereCeVin, DateTime? quand}) => ComparaisonV3(
        famille: famille,
        winnerVector: prefereCeVin ? vecteurDuVin : vecteurDeLAutre,
        loserVector: prefereCeVin ? vecteurDeLAutre : vecteurDuVin,
        context: 'soiree_prefere',
        createdAt: quand ?? DateTime.now(),
      );
}
