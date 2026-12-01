import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/utils/app_logger.dart';
import '../domain/user_profile.dart';

/// Un compte a un profil, et une cave : le filet de l'app (30/11, Axel).
///
/// Du 18/10 au 30/11, toute inscription par e-mail naissait sans profil : ni cave, ni
/// bouteille, ni journal, et rien ne le disait. La migration 082 répare le serveur ; ici, l'app
/// vérifie à la connexion, et après un refus de clé étrangère, au lieu de laisser quelqu'un
/// devant une erreur qu'il ne peut pas résoudre. Jamais pour une session anonyme.
class CompteComplet {
  CompteComplet._();

  /// Les comptes déjà vérifiés depuis l'ouverture de l'app.
  static final Set<String> _verifies = {};

  /// Le serveur n'a pas (encore) `assurer_mon_compte` : migration 082 non collée.
  static bool _filetAbsent = false;

  /// Pour les essais : repartir de zéro.
  static void oublier() {
    _verifies.clear();
    _filetAbsent = false;
  }

  /// Répare le compte si besoin. [forcer] : même s'il a déjà été vérifié (un refus vient de
  /// dire qu'il manque quelque chose). Rend vrai si une cave vient d'être créée.
  static Future<({bool enEtat, bool caveCreee})> assurer(SupabaseClient client, {bool forcer = false}) async {
    final moi = client.auth.currentUser;
    if (moi == null || moi.isAnonymous) return (enEtat: false, caveCreee: false);
    if (!forcer && _verifies.contains(moi.id)) return (enEtat: true, caveCreee: false);
    if (!_filetAbsent) {
      try {
        final r = await client.rpc('assurer_mon_compte').timeout(const Duration(seconds: 8));
        _verifies.add(moi.id);
        final profil = r is Map && r['profil'] == true;
        final cave = r is Map && r['cave'] != null;
        if (profil || cave) AppLogger.warning('COMPTE', 'Compte réparé (profil : $profil, cave : $cave)');
        return (enEtat: true, caveCreee: cave);
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST202' && !e.message.contains('Could not find the function')) {
          AppLogger.warning('COMPTE', 'Compte non vérifié : ${e.message}');
          return (enEtat: false, caveCreee: false);
        }
        _filetAbsent = true;
      } catch (e) {
        AppLogger.info('COMPTE', 'Compte non vérifié (réseau) : $e');
        return (enEtat: false, caveCreee: false);
      }
    }
    // Sans la 082 : le profil seul, que chacun a le droit d'écrire pour soi. La cave se crée au
    // premier geste, comme avant.
    try {
      final ligne = await client.from('profiles').select('id').eq('id', moi.id).maybeSingle().timeout(const Duration(seconds: 8));
      if (ligne == null) {
        await client.from('profiles').upsert({'id': moi.id, 'display_name': nomDeDepart(moi)});
        AppLogger.warning('COMPTE', 'Profil manquant créé par l\'app');
      }
      _verifies.add(moi.id);
      return (enEtat: true, caveCreee: false);
    } catch (e) {
      AppLogger.warning('COMPTE', 'Profil manquant non créé : $e');
      return (enEtat: false, caveCreee: false);
    }
  }

  /// Le nom de départ, comme `nom_de_depart` côté serveur : celui qu'on a choisi, sinon le
  /// prénom, sinon un nom neutre que l'écran du nom remplace. Jamais un morceau d'adresse.
  static String nomDeDepart(User moi) {
    final m = moi.userMetadata ?? const <String, dynamic>{};
    final choisi = '${m['display_name'] ?? ''}'.trim();
    if (choisi.isNotEmpty) return choisi;
    final complet = '${m['name'] ?? m['full_name'] ?? ''}'.trim();
    return complet.isNotEmpty ? complet.split(RegExp(r'\s+')).first : UserProfile.nomNeutre;
  }
}
