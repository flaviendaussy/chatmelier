import 'package:shared_preferences/shared_preferences.dart';

import '../domain/astuces.dart';

/// Ce que le téléphone retient de la prise en main (R10) : rien ne part au serveur.
class PreferencesDePriseEnMain {
  static const _cleGuideVu = 'prise_en_main_guide_vu_v1';
  static const _cleAstucesActives = 'prise_en_main_astuces_actives_v1';
  static const _cleAstucesVues = 'prise_en_main_astuces_vues_v1';
  static const _cleDerniereAstuce = 'prise_en_main_derniere_astuce_v1';

  /// Une astuce par semaine au plus : à chaque ouverture, c'était une feuille à refermer avant de
  /// pouvoir scanner (audit, 01/12).
  static const entreDeuxAstuces = Duration(days: 7);

  static Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> guideVu() async => (await _prefs())?.getBool(_cleGuideVu) ?? false;

  static Future<void> marquerLeGuideVu() async => (await _prefs())?.setBool(_cleGuideVu, true);

  /// « Le saviez-vous ? » à l'ouverture : oui par défaut ; « Ne plus afficher » d'un geste,
  /// réactivable dans Profil → Réglages.
  static Future<bool> astucesActives() async => (await _prefs())?.getBool(_cleAstucesActives) ?? true;

  /// La dernière astuce remonte-t-elle à assez longtemps ? Une date dans le futur (horloge changée)
  /// ne les coupe pas pour toujours.
  static Future<bool> astuceDue({DateTime? maintenant}) async {
    final t = maintenant ?? DateTime.now();
    final derniere = DateTime.tryParse((await _prefs())?.getString(_cleDerniereAstuce) ?? '');
    return derniere == null || derniere.isAfter(t) || t.difference(derniere) >= entreDeuxAstuces;
  }

  static Future<void> activerLesAstuces(bool oui) async => (await _prefs())?.setBool(_cleAstucesActives, oui);

  /// L'astuce à montrer maintenant, et sa rotation retenue : jamais la même deux fois tant
  /// que le tour n'est pas fini.
  static Future<Astuce> prochaineAstuce() async {
    final prefs = await _prefs();
    final r = Astuces.suivante(prefs?.getStringList(_cleAstucesVues) ?? const []);
    await prefs?.setStringList(_cleAstucesVues, r.vues);
    await prefs?.setString(_cleDerniereAstuce, DateTime.now().toIso8601String());
    return r.astuce;
  }
}
