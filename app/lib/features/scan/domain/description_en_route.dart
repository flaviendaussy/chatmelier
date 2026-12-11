import 'package:flutter/foundation.dart';

import '../../cellar/domain/apogee.dart';
import '../../cellar/domain/apogee_saisie.dart';
import '../../cellar/domain/wine.dart';
import 'scan_result.dart';

/// La description d'une étiquette qui arrive après l'enregistrement (11/12).
///
/// Le scan se fait en deux temps : l'étiquette lue en cinq secondes, la description (notes, cépages,
/// accords, garde) une vingtaine de secondes plus tard. « Ajouter à ma cave » l'attendait douze
/// secondes au plus, puis enregistrait sans elle : le 10/12, en rafale, une bouteille de Kate est
/// entrée en cave sans cépages ni notes, la description arrivée 1,4 s trop tard et perdue.
/// Désormais l'enregistrement n'attend plus : la description complète le vin quand elle arrive, et
/// la fiche dit, en attendant, ce qui est encore en route.
class DescriptionEnRoute {
  DescriptionEnRoute._();

  /// Les vins dont la description est encore en route.
  static final enRoute = ValueNotifier<Set<String>>(const {});

  static void commencer(String wineId) => enRoute.value = {...enRoute.value, wineId};

  static void finir(String wineId) => enRoute.value = {...enRoute.value}..remove(wineId);

  /// Ce que la description arrivée écrit sur le vin enregistré sans elle. Seulement ce qui manque
  /// encore : ce que la personne a écrit entre-temps (notes, cépages, apogée) reste sacré. La
  /// fenêtre de garde n'est reprise que si elle est encore l'estimation de l'app, et jamais si le
  /// millésime a été changé après le scan (le serveur la reprend alors avec lui).
  ///
  /// [actuelle] : la ligne `wines` telle qu'elle est maintenant ; [vin] : l'identité enregistrée.
  static ({Map<String, dynamic> champs, Map<String, dynamic>? apogee}) aEcrire({
    required ScanResult complet,
    required Map<String, dynamic> actuelle,
    required Wine vin,
  }) {
    final liens = actuelle['external_links'] is Map ? Map<String, dynamic>.from(actuelle['external_links'] as Map) : const <String, dynamic>{};
    final saisies = <String>{
      if (actuelle['user_overrides'] is List) ...(actuelle['user_overrides'] as List).map((e) => '$e'),
      if (liens['user_overrides'] is List) ...(liens['user_overrides'] as List).map((e) => '$e'),
    };
    bool vide(Object? v) => v == null || (v is String && v.trim().isEmpty) || (v is List && v.isEmpty);
    String? texte(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();

    final champs = <String, dynamic>{
      if (vide(actuelle['tasting_notes']) && !saisies.contains('tasting_notes') && texte(complet.tastingNotes) != null)
        'tasting_notes': texte(complet.tastingNotes),
      if (vide(actuelle['ai_summary']) && texte(complet.summary) != null) 'ai_summary': texte(complet.summary),
      if (vide(actuelle['ai_food_pairings']) && complet.foodPairings.isNotEmpty) 'ai_food_pairings': complet.foodPairings,
      if (vide(actuelle['grapes']) && !saisies.contains('grapes') && complet.grapes.isNotEmpty)
        'grapes': complet.grapes.map((g) => g.toJson()).toList(),
      if (actuelle['elevage_type'] == null && complet.elevageType != null) 'elevage_type': complet.elevageType,
      if (actuelle['elevage_months'] == null && complet.elevageMonths != null) 'elevage_months': complet.elevageMonths,
      if (actuelle['estimated_market_value'] == null && complet.estimatedMarketValue != null)
        'estimated_market_value': complet.estimatedMarketValue,
    };

    Map<String, dynamic>? apogee;
    final source = SourceApogee.depuis(liens[Apogee.cleSource]);
    final fenetreDeLApp = source == null || source == SourceApogee.estimationStyle;
    if (fenetreDeLApp && !Apogee.saisieParLaPersonne(saisies)) {
      final d = ApogeeDuScan.calculer(
        scan: complet,
        vin: vin.copyWith(
          grapes: vin.grapes.isEmpty ? complet.grapes : vin.grapes,
          elevageType: vin.elevageType ?? complet.elevageType,
        ),
      );
      final duScan = SourceApogee.depuis(d.apogee?[Apogee.cleSource]);
      if (!d.millesimeSaisi && d.fenetre != null && duScan != null && duScan != SourceApogee.estimationStyle) {
        champs.addAll(d.fenetre!);
        apogee = d.apogee;
      }
    }
    return (champs: champs, apogee: apogee);
  }
}
