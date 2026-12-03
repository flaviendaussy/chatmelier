import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../offline/presentation/sync_provider.dart';

/// Ce que la personne vient chercher (03/12), demandé une fois à l'arrivée d'un compte neuf : il
/// choisit l'écran d'arrivée et allège ce qui ne la concerne pas. Tout reste accessible.
enum UsageDeLApp {
  /// « J'ai une cave » : suivre ses bouteilles, les ouvrir au bon moment.
  cave('cave'),

  /// « Surtout resto & achats » : choisir sur une carte, vérifier une bouteille en magasin.
  dehors('dehors'),

  /// « Les deux ».
  lesDeux('les_deux');

  final String code;
  const UsageDeLApp(this.code);

  /// La clé du téléphone ; elle suit le compte (voir `NettoyageDeSession.clesDuCompte`).
  static const cle = 'chatmelier_usage_de_l_app_v1';

  static UsageDeLApp? depuis(String? code) {
    for (final u in values) {
      if (u.code == code) return u;
    }
    return null;
  }

  static UsageDeLApp? lire(SharedPreferences prefs) => depuis(prefs.getString(cle));

  static Future<void> retenir(SharedPreferences prefs, UsageDeLApp u) => prefs.setString(cle, u.code);
}

/// L'usage déclaré, nul tant qu'on ne l'a pas demandé (et pour qui avait déjà l'app).
final usageDeLAppProvider = Provider<UsageDeLApp?>((ref) {
  try {
    return UsageDeLApp.lire(ref.watch(sharedPreferencesInstanceProvider));
  } catch (_) {
    return null;
  }
});
