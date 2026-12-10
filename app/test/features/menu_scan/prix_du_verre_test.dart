import 'package:chatmelier/features/menu_scan/domain/menu_flight_engine.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:flutter_test/flutter_test.dart';

/// 02/12, Vagabond : « regarde les prix par verres, c'est absurde » (42,50 £ et 60 £ le verre). Le premier prix
/// « au verre » de la carte était pris tel quel, fût-il celui d'une carafe ou d'une bouteille.
void main() {
  MenuWine vin({double? bouteille, List<MenuWineGlassPrice> verres = const []}) => MenuWine(
        id: 'v',
        name: 'Ungrafted Cinsault',
        producer: 'Ungrafted',
        wineType: 'Rouge',
        bottlePrice: bouteille,
        glassPrices: verres,
        metrics: const MenuWineRadarMetrics(),
      );

  test('la contenance d\'un service se lit dans son libellé', () {
    expect(MenuFlightEngine.mlDuService('125ml'), 125);
    expect(MenuFlightEngine.mlDuService('12,5 cl'), 125);
    expect(MenuFlightEngine.mlDuService('500ml carafe'), 500);
    expect(MenuFlightEngine.mlDuService('Carafe'), 500);
    expect(MenuFlightEngine.mlDuService('Bottle'), 750);
    expect(MenuFlightEngine.mlDuService('Verre'), isNull);
    expect(MenuFlightEngine.mlDuService('Glass'), isNull);
  });

  test('le vrai verre plutôt que la carafe listée en premier', () {
    final w = vin(verres: const [MenuWineGlassPrice(format: '500ml carafe', price: 42.5), MenuWineGlassPrice(format: '125ml', price: 11)]);
    expect(MenuFlightEngine.prixPourApprendre(w), 11);
  });

  test('seulement une carafe ou une bouteille : ramenée à 15 cl', () {
    expect(MenuFlightEngine.prixPourApprendre(vin(verres: const [MenuWineGlassPrice(format: '50cl', price: 40)])), 12);
    expect(MenuFlightEngine.prixPourApprendre(vin(verres: const [MenuWineGlassPrice(format: 'Bottle', price: 60)])), 12);
  });

  test('un « verre » au prix de la bouteille n\'en est pas un', () {
    final w = vin(bouteille: 42.5, verres: const [MenuWineGlassPrice(format: 'Verre', price: 42.5)]);
    expect(MenuFlightEngine.prixPourApprendre(w), 8.5, reason: 'le cinquième de la bouteille');
  });

  test('un verre ordinaire ne change pas', () {
    expect(MenuFlightEngine.prixPourApprendre(vin(bouteille: 75, verres: const [MenuWineGlassPrice(format: '12cl', price: 14)])), 14);
    expect(MenuFlightEngine.prixPourApprendre(vin(verres: const [MenuWineGlassPrice(format: 'Verre', price: 9)])), 9);
  });
}
