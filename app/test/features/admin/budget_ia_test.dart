// Le budget IA du mois (retour du 05/12 : « combien d'argent il y a sur le compte Google ») : l'API ne
// donne pas le solde d'un compte prépayé ; la console compare la dépense mesurée depuis le 1er à un budget
// qu'on se fixe, et projette la fin du mois au rythme actuel.

import 'package:chatmelier/features/admin/data/admin_console_service.dart';
import 'package:chatmelier/features/admin/domain/admin_console.dart';
import 'package:chatmelier/features/admin/domain/budget_ia.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

JourEconomique _jour(DateTime d, double eur) =>
    JourEconomique(jour: d, coutEur: eur, appels: 1, revenuEur: 0, impressions: 0);

void main() {
  final le11aMidi = DateTime(2026, 12, 11, 12);
  final jours = [
    _jour(DateTime(2026, 11, 30), 5), // le mois d'avant ne compte pas
    _jour(DateTime(2026, 12, 1), 1),
    _jour(DateTime(2026, 12, 5), 2),
    _jour(DateTime(2026, 12, 10), 2),
  ];

  test('la dépense du mois seulement, et la fin du mois prévue à ce rythme', () {
    final b = BudgetDuMois.calculer(jours: jours, budgetEur: 20, maintenant: le11aMidi);
    expect(b.depenseEur, 5);
    // 10,5 jours écoulés sur 31 : 5 € → 14,76 €.
    expect(b.projectionEur, closeTo(5 * 31 / 10.5, 0.01));
    expect(b.part, 0.25);
    expect(b.niveau, NiveauDuBudget.large);
  });

  test('orange dès 80 %, ou quand la fin du mois prévue dépasse le budget ; rouge au-delà', () {
    expect(BudgetDuMois.calculer(jours: jours, budgetEur: 6, maintenant: le11aMidi).niveau, NiveauDuBudget.serre);
    expect(BudgetDuMois.calculer(jours: jours, budgetEur: 12, maintenant: le11aMidi).niveau, NiveauDuBudget.serre,
        reason: '25 % dépensés, mais 14,76 € prévus pour 12');
    expect(BudgetDuMois.calculer(jours: jours, budgetEur: 5, maintenant: le11aMidi).niveau, NiveauDuBudget.depasse);
  });

  test('sans budget : la dépense et la projection, sans jauge', () {
    final b = BudgetDuMois.calculer(jours: jours, budgetEur: null, maintenant: le11aMidi);
    expect(b.niveau, NiveauDuBudget.sansBudget);
    expect(b.part, 0);
    expect(BudgetDuMois.calculer(jours: jours, budgetEur: 0, maintenant: le11aMidi).budgetEur, isNull);
  });

  test('le 1er au matin ne projette pas une heure sur tout le mois', () {
    final b = BudgetDuMois.calculer(
        jours: [_jour(DateTime(2026, 12, 1), 0.5)], budgetEur: 20, maintenant: DateTime(2026, 12, 1, 3));
    expect(b.projectionEur, 0.5);
  });

  test('le budget se garde sur l\'appareil, et se retire', () async {
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(adminBudgetIaProvider), isNull);
    await c.read(adminBudgetIaProvider.notifier).fixer(25);
    expect(c.read(adminBudgetIaProvider), 25);
    expect((await SharedPreferences.getInstance()).getDouble(BudgetIaMensuel.cle), 25);

    final relu = ProviderContainer();
    addTearDown(relu.dispose);
    relu.read(adminBudgetIaProvider);
    await Future<void>.delayed(Duration.zero);
    expect(relu.read(adminBudgetIaProvider), 25, reason: 'relu au démarrage de la console');

    await c.read(adminBudgetIaProvider.notifier).fixer(null);
    expect(c.read(adminBudgetIaProvider), isNull);
    expect((await SharedPreferences.getInstance()).getDouble(BudgetIaMensuel.cle), isNull);
  });
}
