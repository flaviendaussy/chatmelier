import 'dart:math' as math;
import '../../cellar/domain/cellar.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_service_advisor.dart';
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
  // Loi de Newton pour une bouteille de 75 cl, par minute, d'après des mesures publiées (24/12) : 1 h 30 de 21 à
  // 10 °C au réfrigérateur (G. Blonder, Boston University) et 67 min de 24 à 3 °C au congélateur (America's Test
  // Kitchen) donnent 0,010 dans un air immobile ; l'eau glacée va de 0,021 à 0,034. Les valeurs d'avant (0,022 et
  // 0,090) promettaient en 15 min ce qui en demande 35.
  static const double kAirStill = 0.010; // air de la pièce ou du réfrigérateur
  static const double kIceWater = 0.030; // seau d'eau et de glaçons

  // Températures par défaut (statiques mais modifiables par l'utilisateur)
  static const double defaultFridgeTemp = 4.0;
  static const double defaultRoomTemp = 20.0;
  static const double defaultCellarTemp = 12.0;
  static const double _temperatureDuSeau = 1.0;

  /// Température initiale réaliste d'une bouteille issue de [cellar] selon sa condition
  /// de stockage (`cellar_cool` 12 °C, `wine_fridge` 13 °C, `apartment` 20 °C, ou mesure directe).
  static double temperatureInitialePourCave(Cellar? cellar) =>
      cellar?.temperatureStockageEffective ?? defaultCellarTemp;

  /// La température de service : le milieu de ce que dit la fiche ([WineServiceAdvisor], seule source depuis le
  /// 24/12 — deux calculs donnaient 15,5 °C ici et « 16 à 18 °C » sur la page d'avant).
  static double getIdealServiceTemp(Wine? wine) {
    if (wine == null) return 15.0;
    final conseil = WineServiceAdvisor.pour(wine);
    return (conseil.minTemp + conseil.maxTemp) / 2;
  }

  /// Le temps de carafe, celui de la fiche.
  static int getIdealDecantingMinutes(Wine? wine) => wine == null ? 0 : WineServiceAdvisor.pour(wine).carafeMinutes;

  /// Où en est, après [minutes], une bouteille partie de [depart] dans un milieu à [milieu].
  static double temperatureApres({required double depart, required double milieu, required double minutes, bool seau = false}) =>
      milieu + (depart - milieu) * math.exp(-(seau ? kIceWater : kAirStill) * minutes);

  /// Le temps annoncé, sans fausse précision : à la minute sous dix, aux cinq minutes sous une heure, puis aux dix.
  static int _arrondir(double minutes) {
    final pas = minutes < 10 ? 1 : (minutes < 60 ? 5 : 10);
    return ((minutes / pas).round() * pas).clamp(1, 240);
  }

  /// Calcule le plan thermique précis basé sur la loi de Newton.
  static ThermalPlanResult calculatePlan({
    required Wine? wine,
    required double initialTemp,
    required double roomTemp,
    required double fridgeTemp,
    bool useIceBucket = false,
  }) {
    final ideale = getIdealServiceTemp(wine);
    final conseil = wine == null ? null : WineServiceAdvisor.pour(wine);
    final decantingMinutes = conseil?.carafeMinutes ?? 0;
    final refroidir = initialTemp > ideale;
    final envTemp = !refroidir ? roomTemp : (useIceBucket ? _temperatureDuSeau : fridgeTemp);
    // Une bouteille ne dépasse pas ce qui l'entoure : dans une pièce à 16 °C, elle n'ira pas à 17.
    final targetTemp = refroidir ? math.max(ideale, envTemp + 0.5) : math.min(ideale, envTemp - 0.5);
    final arrivee = refroidir ? initialTemp <= targetTemp : initialTemp >= targetTemp;

    // Si l'écart est négligeable (< 0.8°C)
    if (arrivee || (initialTemp - targetTemp).abs() <= 0.8) {
      final curve = <int, double>{0: initialTemp};
      return ThermalPlanResult(
        action: ThermalAction.alreadyIdeal,
        durationMinutes: 0,
        decantingMinutes: decantingMinutes,
        initialTemp: initialTemp,
        targetTemp: targetTemp,
        envTemp: initialTemp,
        actionTitle: tr('Température parfaite !', 'Perfect temperature!'),
        actionDescription: tr('La bouteille est déjà à sa température idéale de service ({v1}°C).', 'The bottle is already at its ideal serving temperature ({v1}°C).', {'v1': auPlusUneDecimale(targetTemp)}),
        timelineSteps: [
          tr('Température idéale atteinte ({v1}°C).', 'Ideal temperature reached ({v1}°C).', {'v1': auPlusUneDecimale(targetTemp)}),
          if (conseil != null) conseil.decantingAdvice,
          tr('Dégustez et savourez 🍷 !', 'Taste and enjoy 🍷!'),
        ],
        temperatureCurve: curve,
      );
    }

    final action = !refroidir ? ThermalAction.leaveInRoom : (useIceBucket ? ThermalAction.iceBucket : ThermalAction.putInFridge);
    final k = action == ThermalAction.iceBucket ? kIceWater : kAirStill;

    // Résolution analytique de t = -1/k * ln((T_target - T_env) / (T_init - T_env))
    final duration = _arrondir(-(1.0 / k) * math.log((targetTemp - envTemp).abs() / (initialTemp - envTemp).abs()));

    // Génération de la courbe de température minute par minute (échantillonnée)
    final curve = <int, double>{};
    final stepSize = math.max(1, (duration / 10).round());
    for (int m = 0; m < duration; m += stepSize) {
      final t = temperatureApres(depart: initialTemp, milieu: envTemp, minutes: m.toDouble(), seau: k == kIceWater);
      curve[m] = double.parse(t.toStringAsFixed(1));
    }
    curve[duration] = targetTemp;

    final valeurs = {
      'duree': dureeEnClair(duration),
      'depart': auPlusUneDecimale(initialTemp),
      'cible': auPlusUneDecimale(targetTemp),
      'milieu': auPlusUneDecimale(envTemp),
    };
    String actionTitle;
    String actionDesc;
    final timeline = <String>[];

    switch (action) {
      case ThermalAction.putInFridge:
        actionTitle = tr('Placer au réfrigérateur', 'Put it in the fridge');
        actionDesc = tr('Glissez la bouteille au frais pendant {duree} pour passer de {depart}°C à {cible}°C.', 'Put the bottle in the fridge for {duree} to bring it from {depart}°C to {cible}°C.', valeurs);
        timeline.add(tr('Mettre au réfrigérateur ({milieu}°C) pendant {duree}.', 'Fridge ({milieu}°C) for {duree}.', valeurs));
      case ThermalAction.iceBucket:
        actionTitle = tr('Seau à glace express', 'Quick ice bucket');
        actionDesc = tr('Plongez la bouteille dans un mélange d\'eau fraîche et de glaçons pendant {duree}.', 'Plunge the bottle into iced water for {duree}.', valeurs);
        timeline.add(tr('Placer dans le seau à glace pendant {duree}.', 'Ice bucket for {duree}.', valeurs));
      case ThermalAction.leaveInRoom:
        actionTitle = tr('Laisser tempérer dans la pièce', 'Let it warm up in the room');
        actionDesc = tr('Laissez le vin s\'adoucir à température ambiante ({milieu}°C) pendant {duree}.', 'Let the wine warm gently at room temperature ({milieu}°C) for {duree}.', valeurs);
        timeline.add(tr('Sortir de cave et laisser tempérer dans la pièce pendant {duree}.', 'Take it out of the cellar and let it stand in the room for {duree}.', valeurs));
      case ThermalAction.alreadyIdeal:
        actionTitle = '';
        actionDesc = '';
    }
    // L'air, dans les mots de la fiche : une seule voix (24/12).
    if (conseil != null) timeline.add(conseil.decantingAdvice);

    final isRed = (wine?.type ?? '').toLowerCase().contains('rouge') || (wine?.type ?? '').toLowerCase().contains('red');
    String? warmRoomWarning;
    if (isRed && roomTemp >= 21.0) {
      if (initialTemp >= 20.0 && action == ThermalAction.putInFridge) {
        actionTitle = tr('Coup de frais express pour votre rouge', 'A quick chill for your red');
        actionDesc = tr('Pièce chaude ({v1}°C) : l\'alcool ressort et écrase le fruit. Un passage de {duree} au réfrigérateur rééquilibre la matière.', 'Warm room ({v1}°C): the alcohol stands out and flattens the fruit. {duree} in the fridge brings it back into balance.', {'v1': roomTemp.toStringAsFixed(0), 'duree': dureeEnClair(duration)});
      }
      warmRoomWarning = tr('Dans une pièce à {v1}°C, ce vin rouge montera vite au-delà de 18°C. Servez-le légèrement plus frais ({v2}°C) : il s\'ouvrira parfaitement dans le verre sans sensation d\'alcool brûlant.', 'In a {v1}°C room, this red will quickly climb above 18°C. Serve it slightly cooler ({v2}°C): it will open up in the glass without any alcoholic burn.', {'v1': roomTemp.toStringAsFixed(0), 'v2': auPlusUneDecimale(targetTemp - 1.0)});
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
