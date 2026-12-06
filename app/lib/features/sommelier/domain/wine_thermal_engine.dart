import 'dart:math' as math;
import '../../cellar/domain/cellar.dart';
import '../../cellar/domain/wine.dart';
import '../../../shared/utils/langue.dart';

enum ThermalAction {
  putInFridge, // Mettre au frais
  leaveInRoom, // Laisser tempérer dans la pièce
  iceBucket, // Seau à glace (rafraîchissement express)
  alreadyIdeal, // Déjà à température idéale
}

class ThermalPlanResult {
  final ThermalAction action;
  final int durationMinutes;
  final int decantingMinutes;
  final double initialTemp;
  final double targetTemp;
  final double envTemp;
  final String actionTitle;
  final String actionDescription;
  final List<String> timelineSteps;
  final Map<int, double> temperatureCurve; // minute -> projected temp
  final String? warmRoomWarning;

  const ThermalPlanResult({
    required this.action,
    required this.durationMinutes,
    required this.decantingMinutes,
    required this.initialTemp,
    required this.targetTemp,
    required this.envTemp,
    required this.actionTitle,
    required this.actionDescription,
    required this.timelineSteps,
    required this.temperatureCurve,
    this.warmRoomWarning,
  });
}

class WineThermalEngine {
  // Constantes de transfert thermique (loi de Newton pour bouteille 75cl)
  static const double kAirStill = 0.022; // min^-1 en air ambiant ou réfrigérateur
  static const double kIceWater = 0.090; // min^-1 en seau d'eau et glaçons

  // Températures par défaut (statiques mais modifiables par l'utilisateur)
  static const double defaultFridgeTemp = 4.0;
  static const double defaultRoomTemp = 20.0;
  static const double defaultCellarTemp = 12.0;

  /// Température initiale réaliste d'une bouteille issue de [cellar] selon sa condition
  /// de stockage (`cellar_cool` 12 °C, `wine_fridge` 13 °C, `apartment` 20 °C, ou mesure directe).
  static double temperatureInitialePourCave(Cellar? cellar) =>
      cellar?.temperatureStockageEffective ?? defaultCellarTemp;

  /// Détermine la température de service optimale selon le profil du vin.
  static double getIdealServiceTemp(Wine? wine) {
    if (wine == null) return 15.0;

    final nameLower = wine.name.toLowerCase();
    final appellationLower = (wine.appellation ?? '').toLowerCase();
    final typeLower = wine.type.toLowerCase();
    final regionLower = wine.region.toLowerCase();
    final grapesLower = wine.grapes.map((g) => g.name.toLowerCase()).join(' ');

    if (typeLower.contains('champagne') || typeLower.contains('effervescent') || typeLower.contains('sparkling')) {
      return 8.5;
    }

    // Avant les blancs : un « blanc liquoreux » (Sauternes) se sert à 8 °C, pas à 11,5.
    if (typeLower.contains('doux') || typeLower.contains('liquoreux') || typeLower.contains('sweet')) {
      return 8.0;
    }

    if (typeLower.contains('blanc') || typeLower.contains('white')) {
      if (nameLower.contains('chablis') || appellationLower.contains('chablis') || regionLower.contains('chablis') || grapesLower.contains('sauvignon') || regionLower.contains('alsace') || nameLower.contains('sancerre')) {
        return 9.5; // Blanc vif & minéral
      }
      return 11.5; // Grand blanc boisé ou riche
    }

    if (typeLower.contains('rosé') || typeLower.contains('rose')) {
      return 9.5;
    }

    if (typeLower.contains('rouge') || typeLower.contains('red')) {
      if (grapesLower.contains('pinot') || grapesLower.contains('gamay') || regionLower.contains('beaujolais')) {
        return 14.5; // Rouge léger & croquant
      }
      if (grapesLower.contains('syrah') || grapesLower.contains('cabernet') || regionLower.contains('bordeaux') || regionLower.contains('rhône')) {
        return 16.5; // Grand rouge charpenté
      }
      return 15.5; // Rouge équilibré standard
    }

    return 14.0;
  }

  /// Détermine le temps d'aération/carafage optimal en minutes.
  static int getIdealDecantingMinutes(Wine? wine) {
    if (wine == null) return 0;

    final typeLower = wine.type.toLowerCase();
    final grapesLower = wine.grapes.map((g) => g.name.toLowerCase()).join(' ');
    final vintage = wine.vintage ?? 2020;
    final currentYear = DateTime.now().year;
    final age = currentYear - vintage;

    // Pas de carafage pour les effervescents
    if (typeLower.contains('champagne') || typeLower.contains('effervescent')) {
      return 0;
    }

    // Vins blancs
    if (typeLower.contains('blanc') || typeLower.contains('white')) {
      if (grapesLower.contains('chardonnay') && age <= 5) {
        return 25; // Aération douce pour blanc jeune boisé
      }
      return 0;
    }

    // Vins rouges
    if (typeLower.contains('rouge') || typeLower.contains('red')) {
      // Vins anciens (> 15 ans) : oxygénation délicate, déboucher sans carafage violent
      if (age >= 15) {
        return 15;
      }
      // Vins jeunes puissants (Syrah, Cabernet, Nebbiolo)
      if (grapesLower.contains('syrah') || grapesLower.contains('cabernet') || grapesLower.contains('nebbiolo')) {
        if (age <= 4) return 90; // Vin très jeune et fougueux
        if (age <= 8) return 60; // Pleine force
        return 35;
      }
      // Vins rouges légers (Pinot Noir, Gamay)
      return 20;
    }

    return 0;
  }

  /// Calcule le plan thermique précis basé sur la loi de Newton.
  static ThermalPlanResult calculatePlan({
    required Wine? wine,
    required double initialTemp,
    required double roomTemp,
    required double fridgeTemp,
    bool useIceBucket = false,
  }) {
    final targetTemp = getIdealServiceTemp(wine);
    final decantingMinutes = getIdealDecantingMinutes(wine);

    // Si l'écart est négligeable (< 0.8°C)
    if ((initialTemp - targetTemp).abs() <= 0.8) {
      final curve = <int, double>{0: initialTemp};
      return ThermalPlanResult(
        action: ThermalAction.alreadyIdeal,
        durationMinutes: 0,
        decantingMinutes: decantingMinutes,
        initialTemp: initialTemp,
        targetTemp: targetTemp,
        envTemp: initialTemp,
        actionTitle: tr('Température parfaite !', 'Perfect temperature!'),
        actionDescription: tr('La bouteille est déjà à sa température idéale de service ({v1}°C).', 'The bottle is already at its ideal serving temperature ({v1}°C).', {'v1': targetTemp.toStringAsFixed(1)}),
        timelineSteps: [
          tr('Température idéale atteinte ({v1}°C).', 'Ideal temperature reached ({v1}°C).', {'v1': targetTemp.toStringAsFixed(1)}),
          if (decantingMinutes > 0)
            tr('Déboucher ou carafer {decantingMinutes} min avant service.', 'Open or decant it {decantingMinutes} min before serving.', {'decantingMinutes': decantingMinutes}),
          tr('Dégustez et savourez 🍷 !', 'Taste and enjoy 🍷!'),
        ],
        temperatureCurve: curve,
      );
    }

    ThermalAction action;
    double envTemp;
    double k = kAirStill;

    if (initialTemp > targetTemp) {
      // Besoin de refroidir
      if (useIceBucket) {
        action = ThermalAction.iceBucket;
        envTemp = 1.0;
        k = kIceWater;
      } else {
        action = ThermalAction.putInFridge;
        envTemp = fridgeTemp;
        k = kAirStill;
      }
    } else {
      // Besoin de réchauffer / chambrer doucement
      action = ThermalAction.leaveInRoom;
      envTemp = roomTemp;
      k = kAirStill;
    }

    // Résolution analytique de t = -1/k * ln((T_target - T_env) / (T_init - T_env))
    final num = (targetTemp - envTemp).abs();
    final den = (initialTemp - envTemp).abs();
    int duration = 0;

    if (den > 0.001 && num > 0.001 && (num / den) < 1.0) {
      final t = - (1.0 / k) * math.log(num / den);
      duration = t.round().clamp(1, 240);
    }

    // Génération de la courbe de température minute par minute (échantillonnée)
    final curve = <int, double>{};
    final stepSize = math.max(1, (duration / 10).round());
    for (int m = 0; m <= duration; m += stepSize) {
      final tempAtM = envTemp + (initialTemp - envTemp) * math.exp(-k * m);
      curve[m] = double.parse(tempAtM.toStringAsFixed(1));
    }
    curve[duration] = targetTemp;

    String actionTitle;
    String actionDesc;
    final timeline = <String>[];

    switch (action) {
      case ThermalAction.putInFridge:
        actionTitle = tr('Placer au réfrigérateur', 'Put it in the fridge');
        actionDesc = tr('Glissez la bouteille au frais pendant {duration} min pour passer de {v1}°C à {v2}°C.', 'Put the bottle in the fridge for {duration} min to bring it from {v1}°C to {v2}°C.', {'duration': duration, 'v1': initialTemp.toStringAsFixed(1), 'v2': targetTemp.toStringAsFixed(1)});
        timeline.add(tr('Mettre au réfrigérateur ({fridgeTemp}°C) pendant {duration} minutes.', 'Fridge ({fridgeTemp}°C) for {duration} minutes.', {'fridgeTemp': fridgeTemp, 'duration': duration}));
        if (decantingMinutes > 0) {
          timeline.add(tr('Sortir et déboucher/carafer {decantingMinutes} min avant de servir.', 'Take it out and open or decant it {decantingMinutes} min before serving.', {'decantingMinutes': decantingMinutes}));
        } else {
          timeline.add(tr('Sortir et servir immédiatement à {v1}°C.', 'Take it out and serve straight away at {v1}°C.', {'v1': targetTemp.toStringAsFixed(1)}));
        }
        break;
      case ThermalAction.iceBucket:
        actionTitle = tr('Seau à glace express', 'Quick ice bucket');
        actionDesc = tr('Plongez la bouteille dans un mélange d\'eau fraîche et de glaçons pendant {duration} min.', 'Plunge the bottle into iced water for {duration} min.', {'duration': duration});
        timeline.add(tr('Placer dans le seau à glace pendant {duration} minutes.', 'Ice bucket for {duration} minutes.', {'duration': duration}));
        timeline.add(tr('Servir frais à {v1}°C.', 'Serve chilled at {v1}°C.', {'v1': targetTemp.toStringAsFixed(1)}));
        break;
      case ThermalAction.leaveInRoom:
        actionTitle = tr('Laisser tempérer dans la pièce', 'Let it warm up in the room');
        actionDesc = tr('Laissez le vin s\'adoucir à température ambiante ({roomTemp}°C) pendant {duration} min.', 'Let the wine warm gently at room temperature ({roomTemp}°C) for {duration} min.', {'roomTemp': roomTemp, 'duration': duration});
        timeline.add(tr('Sortir de cave et laisser tempérer dans la pièce pendant {duration} minutes.', 'Take it out of the cellar and let it stand in the room for {duration} minutes.', {'duration': duration}));
        if (decantingMinutes > 0) {
          // Un blanc n'a pas de tanins à assouplir : l'air l'ouvre, simplement.
          final rouge = (wine?.type ?? '').toLowerCase().contains('rouge') || (wine?.type ?? '').toLowerCase().contains('red');
          timeline.add(rouge
              ? tr('Carafer pendant les {decantingMinutes} dernières minutes pour oxygéner les tanins.', 'Decant it for the last {decantingMinutes} minutes to soften the tannins.', {'decantingMinutes': decantingMinutes})
              : tr('Carafer pendant les {decantingMinutes} dernières minutes pour l\'ouvrir.', 'Decant it for the last {decantingMinutes} minutes to let it open up.', {'decantingMinutes': decantingMinutes}));
        }
        break;
      case ThermalAction.alreadyIdeal:
        actionTitle = tr('Prêt pour le service', 'Ready to serve');
        actionDesc = tr('Température idéale.', 'Ideal temperature.');
        break;
    }

    final isRed = (wine?.type ?? '').toLowerCase().contains('rouge') || (wine?.type ?? '').toLowerCase().contains('red');
    String? warmRoomWarning;
    if (isRed && roomTemp >= 21.0) {
      if (initialTemp >= 20.0 && action == ThermalAction.putInFridge) {
        actionTitle = tr('Coup de frais express pour votre rouge', 'A quick chill for your red');
        actionDesc = tr('Pièce chaude ({v1}°C) : l\'alcool ressort et écrase le fruit. Un passage de {duration} min au réfrigérateur rééquilibre la matière.', 'Warm room ({v1}°C): the alcohol stands out and flattens the fruit. {duration} min in the fridge brings it back into balance.', {'v1': roomTemp.toStringAsFixed(0), 'duration': duration});
      }
      warmRoomWarning = tr('Dans une pièce à {v1}°C, ce vin rouge montera vite au-delà de 18°C. Servez-le légèrement plus frais ({v2}°C) : il s\'ouvrira parfaitement dans le verre sans sensation d\'alcool brûlant.', 'In a {v1}°C room, this red will quickly climb above 18°C. Serve it slightly cooler ({v2}°C): it will open up in the glass without any alcoholic burn.', {'v1': roomTemp.toStringAsFixed(0), 'v2': (targetTemp - 1.0).toStringAsFixed(1)});
    }

    return ThermalPlanResult(
      action: action,
      durationMinutes: duration,
      decantingMinutes: decantingMinutes,
      initialTemp: initialTemp,
      targetTemp: targetTemp,
      envTemp: envTemp,
      actionTitle: actionTitle,
      actionDescription: actionDesc,
      timelineSteps: timeline,
      temperatureCurve: curve,
      warmRoomWarning: warmRoomWarning,
    );
  }
}
