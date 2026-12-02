import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/utils/app_logger.dart';
import '../presentation/reprise_de_soiree_sheet.dart' show ResultatDeReprise;
import 'palais_distant.dart';

/// Un invité qui se crée un compte retrouve sa soirée (audit, 01/12).
///
/// Rejoindre une table ouvre un compte anonyme. Le lien par e-mail le convertissait ; Google, Apple
/// et le formulaire en ouvraient un autre à côté, et la table, les notes et le palais de l'invité
/// restaient dans l'ancien. Avant d'ouvrir l'autre compte, l'app demande un code de reprise (le même
/// que celui qu'on peut recopier sur un autre appareil, migration 050) ; une fois connecté, elle le
/// présente. Le serveur ne fusionne pas deux histoires : un compte qui a déjà la sienne la garde.
class RepriseAutomatique {
  RepriseAutomatique._();

  static const _cle = 'chatmelier_reprise_automatique';

  /// Un code vaut trente jours au serveur ; un invité qui ne s'est pas connecté dans la journée
  /// n'attend plus rien.
  static const _validite = Duration(days: 1);

  /// À appeler juste avant d'ouvrir un autre compte. Ne fait rien pour un compte nommé.
  static Future<void> preparer(SupabaseClient client) async {
    final moi = client.auth.currentUser;
    if (moi == null || !moi.isAnonymous) return;
    try {
      final code = await client.rpc('creer_code_de_reprise').timeout(const Duration(seconds: 6));
      if (code is! String || code.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cle, jsonEncode({'code': code, 'de': moi.id, 'le': DateTime.now().toIso8601String()}));
      AppLogger.info('REPRISE', 'Invité : sa soirée suivra le compte qu\'il ouvre');
    } catch (e) {
      AppLogger.info('REPRISE', 'Pas de code de reprise : $e');
    }
  }

  /// Une fois connecté. Rend vrai si la soirée a suivi.
  static Future<bool> finir(SupabaseClient client) async {
    final moi = client.auth.currentUser;
    if (moi == null || moi.isAnonymous) return false;
    final prefs = await SharedPreferences.getInstance();
    final brut = prefs.getString(_cle);
    if (brut == null) return false;
    // Une seule fois, quoi qu'il arrive : un code qui échoue ne doit pas user les cinq essais de la
    // personne à chaque lancement.
    await prefs.remove(_cle);
    try {
      final j = jsonDecode(brut) as Map;
      final le = DateTime.tryParse('${j['le']}');
      if (le == null || DateTime.now().difference(le) > _validite) return false;
      // Le compte invité a été converti sur place : tout y est déjà.
      if (j['de'] == moi.id) return false;
      final r = ResultatDeReprise.depuis(
          await client.rpc('reprendre_avec_code', params: {'p_code': '${j['code']}'}).timeout(const Duration(seconds: 12)));
      if (!r.reussi) {
        AppLogger.info('REPRISE', 'Soirée non reprise (${r.erreur ?? 'déjà là'})');
        return false;
      }
      AppLogger.info('REPRISE', 'Soirée de l\'invité reprise (${r.degustations} dégustations, ${r.tables} tables, palais : ${r.palais})');
      if (r.palais) await PalaisDistant.recuperer(forcer: true);
      return true;
    } catch (e) {
      AppLogger.warning('REPRISE', 'Reprise impossible : $e');
      return false;
    }
  }
}
