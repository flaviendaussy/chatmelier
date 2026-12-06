import '../../../shared/utils/currency_helper.dart';
import '../../../shared/utils/langue.dart';

/// Prix caviste communautaire anonymisé (retourné par la RPC `prix_communautaire_vin`,
/// uniquement lorsque ≥ 5 utilisateurs non anonymes distincts ont saisi un prix d'achat 75 cl ;
/// quartiles `p25`/`p75` exposés uniquement dès ≥ 10 utilisateurs).
class PrixCommunautaire {
  static const int seuilMinProprietaires = 5;

  final double mediane;
  final double? p25;
  final double? p75;
  final int n;
  final String devise;

  const PrixCommunautaire({
    required this.mediane,
    this.p25,
    this.p75,
    required this.n,
    this.devise = 'EUR',
  });

  bool get estFiable => n >= seuilMinProprietaires && mediane > 0;

  static PrixCommunautaire? fromJson(Object? brut) {
    if (brut is! Map) return null;
    final med = (brut['mediane'] as num?)?.toDouble();
    final n = (brut['n'] as num?)?.toInt();
    if (med == null || n == null || n < seuilMinProprietaires || med <= 0) return null;
    final rawDevise = (brut['devise'] ?? '').toString().trim().toUpperCase();
    return PrixCommunautaire(
      mediane: med,
      p25: (brut['p25'] as num?)?.toDouble(),
      p75: (brut['p75'] as num?)?.toDouble(),
      n: n,
      devise: rawDevise.isEmpty ? 'EUR' : rawDevise,
    );
  }
}

enum VerdictMarge { honnete, normal, eleve }

/// Évaluation du coefficient de marge d'un vin sur une carte de restaurant (0 € d'IA).
class EvaluationMarge {
  final double prixCarte;
  final PrixCommunautaire prixCaviste;
  final double coefficient;
  final VerdictMarge verdict;

  const EvaluationMarge({
    required this.prixCarte,
    required this.prixCaviste,
    required this.coefficient,
    required this.verdict,
  });

  bool get alerteForte => coefficient > 3.8;

  String get libelleVerdict => switch (verdict) {
        VerdictMarge.honnete => tr('honnête', 'fair'),
        VerdictMarge.normal => tr('classique', 'typical'),
        VerdictMarge.eleve => tr('élevé', 'steep'),
      };

  /// Ex. « Caviste ~24 € · Carte 54 € (×2,25 · honnête) »
  String get resume {
    final cav = CurrencyHelper.formatPrice(prixCaviste.mediane, currency: prixCaviste.devise, decimals: 0);
    final carte = CurrencyHelper.formatPrice(prixCarte, currency: prixCaviste.devise, decimals: 0);
    final coef = coefficient.toStringAsFixed(2).replaceAll('.', Langue.code == 'en' ? '.' : ',');
    return tr(
      'Caviste ~{cav} · Carte {carte} (×{coef} · {verdict})',
      'Retail ~{cav} · Menu {carte} (×{coef} · {verdict})',
      {'cav': cav, 'carte': carte, 'coef': coef, 'verdict': libelleVerdict},
    );
  }
}

class IndicePrixMarge {
  IndicePrixMarge._();

  /// Calcule le coefficient de marge si le format est standard (75 cl), si les devises coïncident
  /// explicitement, et si `prixCaviste.estFiable` (`n >= 5`).
  static EvaluationMarge? evaluer({
    required double? prixCarte,
    String? deviseCarte,
    int? contenanceMl,
    required PrixCommunautaire? prixCaviste,
  }) {
    if (prixCarte == null || prixCarte <= 0 || prixCaviste == null || !prixCaviste.estFiable) {
      return null;
    }
    // Ne jamais comparer un magnum (1500 ml) ou une demi-bouteille (375 ml) à une médiane 75 cl.
    if (contenanceMl != null && (contenanceMl < 650 || contenanceMl > 850)) {
      return null;
    }
    final dCarteBrute = (deviseCarte ?? '').trim().toUpperCase();
    final dCaviste = prixCaviste.devise.trim().toUpperCase();
    // Exiger une devise explicite et identique : ne jamais comparer une carte sans devise à EUR.
    if (dCarteBrute.isEmpty || dCarteBrute != dCaviste) return null;

    final coef = prixCarte / prixCaviste.mediane;
    final verdict = coef < 2.5
        ? VerdictMarge.honnete
        : (coef <= 3.5 ? VerdictMarge.normal : VerdictMarge.eleve);
    return EvaluationMarge(
      prixCarte: prixCarte,
      prixCaviste: prixCaviste,
      coefficient: double.parse(coef.toStringAsFixed(2)),
      verdict: verdict,
    );
  }
}
