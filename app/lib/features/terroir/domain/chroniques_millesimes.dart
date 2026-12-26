import '../../../shared/utils/langue.dart';
import 'chroniques_millesimes_bordeaux.dart';
import 'chroniques_millesimes_bourgogne_champagne.dart';
import 'chroniques_millesimes_europe_monde.dart';
import 'chroniques_millesimes_italie.dart';
import 'chroniques_millesimes_provence.dart';
import 'chroniques_millesimes_rhone_loire_alsace_jura.dart';

/// Typologie climatique dominante d'un millésime dans une région donnée.
enum ProfilClimatMillesime {
  /// Été chaud, sec ou caniculaire : vins riches, mûrs, parfois solaires.
  solaire,

  /// Saison harmonieuse (alternance soleil/nuits fraîches) : équilibre idéal et grande garde.
  equilibre,

  /// Saison fraîche ou tardive : acidité vive, élégance tendue, alcool modéré.
  frais,

  /// Pluies marquantes, orages de vendanges ou pression sanitaire : tri exigeant, profil plus précoce.
  pluvieux,

  /// Gel printanier ou grêle réduisant les volumes avec qualité hétérogène ou concentrée.
  gelGrele,
}

/// Chronique factuelle (météo + impact concret dans le verre) d'un millésime dans une zone
/// `QualiteMillesime` donnée (ex. `'provence'`, `'bordeaux'`, `'bourgogne'`, `'rhone_nord'`…).
///
/// Règle « une adresse par fait » : chaque chronique porte une source nommée et son adresse
/// officielle vérifiée ([sourceUrl]) afin que chaque fait reste contrôlable en un geste.
class ChroniqueMillesime {
  final int annee;
  final ProfilClimatMillesime climat;

  /// Étiquette synthétique de 2 à 4 mots (ex. « Pluies de septembre », « Canicule historique »).
  final Phrase badge;

  /// Explication courte et factuelle (1–2 phrases : météo du cycle + style dans le verre).
  final Phrase resume;

  /// Source vérifiée (interprofession, consortium, archives de domaines).
  final String source;

  /// Adresse web officielle vérifiée permettant de recouper la chronique (https://…).
  final String? sourceUrl;

  const ChroniqueMillesime({
    required this.annee,
    required this.climat,
    required this.badge,
    required this.resume,
    required this.source,
    this.sourceUrl,
  });
}

/// Résolveur systémique des chroniques climatiques de millésimes, branché sur les mêmes zones
/// que `QualiteMillesime` (20 grandes zones mondiales de 1945 à 2024).
class ChroniquesMillesimesResolver {
  ChroniquesMillesimesResolver._();

  static Map<int, ChroniqueMillesime> _indexer(List<ChroniqueMillesime> liste) =>
      {for (final c in liste) c.annee: c};

  static final Map<String, Map<int, ChroniqueMillesime>> _parZone = {
    'provence': _indexer(chroniquesMillesimesProvence),
    'bordeaux': _indexer(chroniquesMillesimesBordeaux),
    'bordeaux_rive_droite': _indexer(chroniquesMillesimesBordeauxRiveDroite),
    'bordeaux_blanc': _indexer(chroniquesMillesimesBordeauxBlanc),
    'sauternes': _indexer(chroniquesMillesimesSauternes),
    'bourgogne': _indexer(chroniquesMillesimesBourgogne),
    'bourgogne_blanc': _indexer(chroniquesMillesimesBourgogneBlanc),
    'champagne': _indexer(chroniquesMillesimesChampagne),
    'rhone_nord': _indexer(chroniquesMillesimesRhoneNord),
    'rhone_sud': _indexer(chroniquesMillesimesRhoneSud),
    'loire': _indexer(chroniquesMillesimesLoire),
    'loire_doux': _indexer(chroniquesMillesimesLoire),
    'alsace': _indexer(chroniquesMillesimesAlsace),
    'jura': _indexer(chroniquesMillesimesJura),
    'piemont': _indexer(chroniquesMillesimesPiemont),
    'toscane': _indexer(chroniquesMillesimesToscane),
    'venetie': _indexer(chroniquesMillesimesVenetie),
    'rioja': _indexer(chroniquesMillesimesRioja),
    'ribera': _indexer(chroniquesMillesimesRibera),
    'porto': _indexer(chroniquesMillesimesPorto),
    'moselle': _indexer(chroniquesMillesimesMoselle),
    'napa': _indexer(chroniquesMillesimesNapa),
    'barossa': _indexer(chroniquesMillesimesBarossa),
  };

  /// Retourne la chronique climatique vérifiée pour `(zone, annee)`, ou `null` si absente.
  static ChroniqueMillesime? trouver(String? zone, int? annee) {
    if (zone == null || annee == null) return null;
    return _parZone[zone]?[annee];
  }

  /// Toutes les chroniques documentées pour cette zone (clé = année).
  static Map<int, ChroniqueMillesime> toutesPourZone(String? zone) {
    if (zone == null) return const {};
    return _parZone[zone] ?? const {};
  }

  /// Nombre total de chroniques `(zone, annee)` embarquées (pour les invariants de test).
  static int get nombreTotal =>
      _parZone.values.fold<int>(0, (acc, m) => acc + m.length);

  /// Toutes les chroniques pour les tests d'invariants.
  static Iterable<(String zone, ChroniqueMillesime chronique)> get toutes sync* {
    for (final e in _parZone.entries) {
      for (final c in e.value.values) {
        yield (e.key, c);
      }
    }
  }
}
