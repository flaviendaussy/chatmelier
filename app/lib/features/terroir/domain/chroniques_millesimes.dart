import '../../../shared/utils/langue.dart';
import 'chroniques_millesimes_provence.dart';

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
/// Règle « zéro bullshit » : uniquement des millésimes dont le bilan climatique et le profil
/// viticole font consensus (interprofessions, archives domaines, guides de référence).
/// Un millésime non documenté retourne simplement `null`.
class ChroniqueMillesime {
  final int annee;
  final ProfilClimatMillesime climat;

  /// Étiquette synthétique de 2 à 4 mots (ex. « Pluies de septembre », « Canicule historique »).
  final Phrase badge;

  /// Explication courte et factuelle (1–2 phrases : météo du cycle + style dans le verre).
  final Phrase resume;

  /// Source vérifiée (interprofession, archives de domaines, RVF / guides).
  final String source;

  const ChroniqueMillesime({
    required this.annee,
    required this.climat,
    required this.badge,
    required this.resume,
    required this.source,
  });
}

/// Résolveur systémique des chroniques climatiques de millésimes, branché sur les mêmes zones
/// que `QualiteMillesime` (et extensible zone par zone sans jamais toucher à l'UI).
class ChroniquesMillesimesResolver {
  ChroniquesMillesimesResolver._();

  static final Map<String, Map<int, ChroniqueMillesime>> _parZone = {
    'provence': {for (final c in chroniquesMillesimesProvence) c.annee: c},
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
