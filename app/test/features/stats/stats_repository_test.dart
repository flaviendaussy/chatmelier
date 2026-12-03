// P0 du 03/12 (production, +92 et +93) : l'écran des statistiques plantait sur « Infinity or NaN toInt ». Une
// ligne de cave à zéro bouteille, avec un prix ou une valeur, donnait 0 / 0 = NaN, qui contaminait la valeur de
// la cave jusqu'à `CurrencyHelper.formatPrice`.
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/stats/data/stats_repository.dart';
import 'package:chatmelier/shared/utils/currency_helper.dart';
import 'package:flutter_test/flutter_test.dart';

Bottle _bouteille(String id, {required int quantite, double? prix, double? valeur}) => Bottle(
      id: id,
      cellarId: 'c',
      wineId: 'w$id',
      addedBy: 'u',
      ownerId: 'u',
      createdAt: DateTime(2026, 12, 3),
      quantity: quantite,
      purchasePrice: prix,
      wine: Wine(
        id: 'w$id',
        name: 'Bandol $id',
        type: 'red',
        country: 'France',
        region: 'Provence',
        estimatedMarketValue: valeur,
        userOverrides: valeur == null ? const [] : const ['estimated_market_value'],
      ),
    );

void main() {
  test('une ligne à zéro bouteille, avec prix d\'achat, ne rend pas la valeur NaN', () {
    final s = StatsRepository().computeStats([_bouteille('a', quantite: 0, prix: 25), _bouteille('b', quantite: 2, prix: 10)]);
    expect(s.totalEstimatedMarketValue.isFinite, isTrue);
    expect(s.totalPaidValue, 20);
    expect(s.totalBottles, 2);
  });

  test('une ligne à zéro bouteille, avec une valeur saisie, ne rend pas la valeur NaN', () {
    final s = StatsRepository().computeStats([
      _bouteille('a', quantite: 0, prix: 25, valeur: 40),
      _bouteille('b', quantite: 3, prix: 10, valeur: 15),
    ]);
    expect(s.totalEstimatedMarketValue, 45);
    expect(s.totalEstimatedMarketValue.isFinite, isTrue);
  });

  test('formatPrice n\'affiche ni NaN ni l\'infini, et ne plante pas', () {
    expect(CurrencyHelper.formatPrice(double.nan), '');
    expect(CurrencyHelper.formatPrice(double.infinity), '');
    expect(CurrencyHelper.formatPrice(double.negativeInfinity, currency: 'EUR', decimals: 2), '');
    expect(CurrencyHelper.formatPrice(12), isNotEmpty);
  });
}
