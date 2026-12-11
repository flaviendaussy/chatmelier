import 'admin_console.dart';

/// Le budget mensuel de l'IA (retour du 05/12 : « combien d'argent il y a sur le compte Google »).
///
/// L'API Gemini ne dit pas le solde d'un compte prépayé : on compare donc ce que l'app mesure ce mois-ci
/// (chaque appel × son tarif, recalculé par le serveur) à un budget que le fondateur se fixe, et on
/// projette la fin du mois au rythme actuel.
class BudgetDuMois {
  /// La dépense mesurée depuis le 1er du mois.
  final double depenseEur;

  /// Le budget fixé ; nul tant qu'il ne l'est pas.
  final double? budgetEur;

  /// La dépense prévue à la fin du mois, au rythme des jours écoulés.
  final double projectionEur;

  const BudgetDuMois({required this.depenseEur, required this.budgetEur, required this.projectionEur});

  /// [jours] : la dépense jour par jour (elle peut déborder sur le mois précédent : seuls les jours du mois
  /// de [maintenant] comptent).
  static BudgetDuMois calculer({required List<JourEconomique> jours, required double? budgetEur, required DateTime maintenant}) {
    final depense = jours
        .where((j) => j.jour.year == maintenant.year && j.jour.month == maintenant.month)
        .fold<double>(0, (s, j) => s + j.coutEur);
    final joursDuMois = DateTime(maintenant.year, maintenant.month + 1, 0).day;
    // La part du mois écoulée, à l'heure près : le 1er au matin ne projette pas une journée entière sur trente.
    final ecoule = (maintenant.day - 1) + (maintenant.hour + maintenant.minute / 60) / 24;
    final projection = ecoule < 1 ? depense : depense * joursDuMois / ecoule;
    return BudgetDuMois(
      depenseEur: depense,
      budgetEur: budgetEur != null && budgetEur > 0 ? budgetEur : null,
      projectionEur: projection,
    );
  }

  /// La part du budget déjà dépensée (0 sans budget).
  double get part => budgetEur == null ? 0 : depenseEur / budgetEur!;

  /// Vert, orange (80 % dépensés, ou la fin du mois prévue au-delà), rouge (dépassé).
  NiveauDuBudget get niveau {
    if (budgetEur == null) return NiveauDuBudget.sansBudget;
    if (depenseEur >= budgetEur!) return NiveauDuBudget.depasse;
    if (part >= 0.8 || projectionEur > budgetEur!) return NiveauDuBudget.serre;
    return NiveauDuBudget.large;
  }
}

enum NiveauDuBudget { sansBudget, large, serre, depasse }
