import 'package:flutter_test/flutter_test.dart';
import 'package:chatmelier/features/sommelier/domain/wine_thermal_engine.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/domain/wine_service_advisor.dart';

void main() {
  group('🌡️ Wine Thermal Engine & Newton Heating/Cooling Tests', () {
    const chablis = Wine(
      id: 'w_chablis',
      name: 'Chablis Grand Cru Les Clos',
      type: 'Blanc sec',
      region: 'Bourgogne',
      country: 'France',
      grapes: [Grape(name: 'Chardonnay', pct: 100)],
      vintage: 2021,
    );

    const cornas = Wine(
      id: 'w_cornas',
      name: 'Cornas Granit 30',
      type: 'Rouge',
      region: 'Vallée du Rhône',
      country: 'France',
      grapes: [Grape(name: 'Syrah', pct: 100)],
      vintage: 2022,
    );

    const champagne = Wine(
      id: 'w_champ',
      name: 'Champagne Blanc de Blancs',
      type: 'Champagne',
      region: 'Champagne',
      country: 'France',
      grapes: [Grape(name: 'Chardonnay', pct: 100)],
    );

    test('Computes specialized sommelier target temperatures', () {
      expect(WineThermalEngine.getIdealServiceTemp(champagne), equals(9));
      expect(WineThermalEngine.getIdealServiceTemp(champagne.copyWith(vintage: 2018)), equals(11));
      // Un chablis grand cru se sert comme un grand blanc.
      expect(WineThermalEngine.getIdealServiceTemp(chablis), equals(12));
      expect(WineThermalEngine.getIdealServiceTemp(cornas), equals(16.5));
    });

    test('Computes aeration / decanting requirements accurately', () {
      // Champagne should not be decanted (preserve effervescence)
      expect(WineThermalEngine.getIdealDecantingMinutes(champagne), equals(0));

      // Young powerful Syrah requires ample decanting
      expect(WineThermalEngine.getIdealDecantingMinutes(cornas), greaterThanOrEqualTo(60));
    });

    test('Newton law: Warming from cellar (12°C) to ideal red (16.5°C) in a 20°C room', () {
      final plan = WineThermalEngine.calculatePlan(
        wine: cornas,
        initialTemp: 12.0,
        roomTemp: 20.0,
        fridgeTemp: 4.0,
      );

      expect(plan.action, equals(ThermalAction.leaveInRoom));
      expect(plan.targetTemp, equals(16.5));
      // Une bouteille sortie de cave met plus d'une heure à prendre quatre degrés et demi.
      expect(plan.durationMinutes, inInclusiveRange(70, 100));
      expect(plan.decantingMinutes, greaterThan(0));
      expect(plan.temperatureCurve.isNotEmpty, isTrue);
    });

    test('Newton law: Cooling white from room (21°C) to 12°C in a 4°C fridge', () {
      final plan = WineThermalEngine.calculatePlan(
        wine: chablis,
        initialTemp: 21.0,
        roomTemp: 21.0,
        fridgeTemp: 4.0,
      );

      expect(plan.action, equals(ThermalAction.putInFridge));
      expect(plan.targetTemp, equals(12));
      expect(plan.durationMinutes, inInclusiveRange(60, 90));
    });

    test('Ice bucket accelerates chilling drastically compared to fridge', () {
      final planFridge = WineThermalEngine.calculatePlan(
        wine: chablis,
        initialTemp: 20.0,
        roomTemp: 20.0,
        fridgeTemp: 4.0,
        useIceBucket: false,
      );

      final planIce = WineThermalEngine.calculatePlan(
        wine: chablis,
        initialTemp: 20.0,
        roomTemp: 20.0,
        fridgeTemp: 4.0,
        useIceBucket: true,
      );

      expect(planIce.action, equals(ThermalAction.iceBucket));
      expect(planIce.durationMinutes, lessThan(planFridge.durationMinutes / 2));
    });

    // 24/12 : les temps annoncés étaient deux à trois fois trop courts.
    test('les temps suivent les mesures publiées', () {
      double minutes(double de, double a, double milieu, {bool seau = false}) {
        var m = 0.0;
        while ((WineThermalEngine.temperatureApres(depart: de, milieu: milieu, minutes: m, seau: seau) - a) * (de - a) > 0) {
          m++;
        }
        return m;
      }

      // 21 → 10 °C au réfrigérateur : une heure et demie (G. Blonder, Boston University).
      expect(minutes(21.1, 10, 3.5), inInclusiveRange(80, 110));
      // 24 → 3 °C au congélateur : 67 minutes ; dans l'eau glacée : 105 (America's Test Kitchen).
      expect(minutes(23.9, 3.3, -18), inInclusiveRange(60, 75));
      expect(minutes(23.9, 3.3, 0.5, seau: true), inInclusiveRange(65, 110));
    });

    test('une seule voix : la température, l\'air et les mots de la fiche', () {
      const bandol = Wine(
          id: 'w_bandol', name: 'Bandol', producer: 'Domaine La Suffrène', type: 'red', region: 'Provence', country: 'France', appellation: 'Bandol', vintage: 2019);
      for (final vin in const [chablis, cornas, champagne, bandol]) {
        final fiche = WineServiceAdvisor.pour(vin);
        for (final depart in [4.0, 12.0, 24.0]) {
          final plan = WineThermalEngine.calculatePlan(wine: vin, initialTemp: depart, roomTemp: 20, fridgeTemp: 4);
          expect(plan.decantingMinutes, fiche.carafeMinutes, reason: vin.name);
          expect(plan.targetTemp, inInclusiveRange(fiche.minTemp, fiche.maxTemp), reason: vin.name);
          expect(plan.timelineSteps, contains(fiche.decantingAdvice), reason: vin.name);
        }
      }
      expect(WineServiceAdvisor.pour(bandol).carafeMinutes, greaterThanOrEqualTo(45));
    });

    test('une bouteille ne dépasse pas ce qui l\'entoure', () {
      final pieceFroide = WineThermalEngine.calculatePlan(wine: cornas, initialTemp: 10, roomTemp: 16, fridgeTemp: 4);
      expect(pieceFroide.targetTemp, 15.5);
      expect(pieceFroide.durationMinutes, greaterThan(60));
      final frigoTiede = WineThermalEngine.calculatePlan(wine: champagne, initialTemp: 20, roomTemp: 20, fridgeTemp: 10);
      expect(frigoTiede.targetTemp, 10.5);
      expect(frigoTiede.durationMinutes, lessThanOrEqualTo(240));
      // Déjà plus froide que ne le permet le réfrigérateur : rien à faire.
      expect(WineThermalEngine.calculatePlan(wine: champagne, initialTemp: 10, roomTemp: 20, fridgeTemp: 10).action, ThermalAction.alreadyIdeal);
    });

    test('Already ideal temperature returns immediate ready action', () {
      final plan = WineThermalEngine.calculatePlan(
        wine: cornas,
        initialTemp: 16.5,
        roomTemp: 20.0,
        fridgeTemp: 4.0,
      );

      expect(plan.action, equals(ThermalAction.alreadyIdeal));
      expect(plan.durationMinutes, equals(0));
    });

    test('Warm room (24°C) for red wine triggers alert and proposes fridge cooling', () {
      final planWarmRed = WineThermalEngine.calculatePlan(
        wine: cornas,
        initialTemp: 24.0,
        roomTemp: 24.0,
        fridgeTemp: 4.0,
      );

      expect(planWarmRed.action, equals(ThermalAction.putInFridge));
      expect(planWarmRed.actionTitle, contains('Coup de frais'));
      expect(planWarmRed.warmRoomWarning, isNotNull);
      expect(planWarmRed.warmRoomWarning, contains('24°C'));
    });
  });
}
