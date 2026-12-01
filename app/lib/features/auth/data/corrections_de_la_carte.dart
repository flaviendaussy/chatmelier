import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'palais_distant.dart';

/// Les places qu'une personne a données elle-même à un vin, axe par axe (28/10) : « ce
/// vin était plus boisé que ça », dit dans la carte des goûts, ou son bois dit au
/// questionnaire quand on ne connaissait pas son élevage. Elles priment sur l'estimation
/// (cépages, lieu, élevage, âge) dans la carte des goûts, donc dans les accords.
///
/// Locales, comme le palais : elles décrivent ce que cette personne a senti.
class CorrectionsDeLaCarte {
  static const _cle = 'chatmelier_corrections_carte_v1';
  final SharedPreferences _prefs;

  CorrectionsDeLaCarte(this._prefs);

  static Future<CorrectionsDeLaCarte> ouvrir() async => CorrectionsDeLaCarte(await SharedPreferences.getInstance());

  /// Vin → axe → place sur 10.
  Map<String, Map<String, double>> lire() {
    final brut = _prefs.getString(_cle);
    if (brut == null || brut.isEmpty) return const {};
    try {
      final json = jsonDecode(brut);
      if (json is! Map) return const {};
      return {
        for (final e in json.entries)
          if (e.value is Map)
            e.key.toString(): {
              for (final a in (e.value as Map).entries)
                if (a.value is num) a.key.toString(): (a.value as num).toDouble().clamp(0.0, 10.0).toDouble(),
            },
      };
    } catch (_) {
      return const {};
    }
  }

  /// Place [vin] (`CarteDesGouts.cleDuVin`) à [valeur] sur [axe] ; nulle : rend
  /// l'estimation.
  Future<void> enregistrer(String vin, String axe, double? valeur) async {
    final toutes = {for (final e in lire().entries) e.key: Map<String, double>.from(e.value)};
    if (valeur == null) {
      toutes[vin]?.remove(axe);
      if (toutes[vin]?.isEmpty ?? false) toutes.remove(vin);
    } else {
      (toutes[vin] ??= {})[axe] = valeur.clamp(0.0, 10.0).toDouble();
    }
    await _prefs.setString(_cle, jsonEncode(toutes));
    PalaisDistant.planifierEnvoi();
  }

  /// Repartir d'un palais vierge : les places données à la main partent avec lui.
  static Future<void> vider() async {
    await (await SharedPreferences.getInstance()).remove(_cle);
    PalaisDistant.planifierEnvoi();
  }
}

/// Les corrections de la carte, relues à chaque changement (invalider après `enregistrer`).
final correctionsDeLaCarteProvider = FutureProvider<Map<String, Map<String, double>>>((ref) async {
  return (await CorrectionsDeLaCarte.ouvrir()).lire();
});
