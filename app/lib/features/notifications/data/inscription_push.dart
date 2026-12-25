import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/utils/app_logger.dart';

/// L'identifiant de notification de ce téléphone n'existe que si la personne a permis les notifications (25/12).
///
/// Avant, il partait dès la connexion, permises ou non : la Play Console le fait alors déclarer « obligatoire », et la page
/// de confidentialité promet qu'on retire son accord en coupant les notifications dans les réglages du téléphone. Ici :
/// - permises : Firebase donne son jeton, et le serveur l'inscrit ;
/// - refusées, coupées ou jamais demandées : aucun jeton n'est créé, et celui qui existait s'efface, chez nous puis chez
///   Firebase. Hors ligne, on réessaie au lancement suivant.
///
/// Firebase et le serveur sont donnés par [NotificationsPush] : la règle s'essaie sans eux.
class InscriptionPush {
  InscriptionPush({
    required this.connecte,
    required this.permises,
    required this.lireLeJeton,
    required this.inscrire,
    required this.oublier,
    required this.eteindre,
  });

  /// Un compte est connecté (un invité ne reçoit rien).
  final bool Function() connecte;

  /// Les notifications sont permises sur ce téléphone, en ce moment.
  final Future<bool> Function() permises;

  /// Allume Firebase et rend le jeton de ce téléphone.
  final Future<String?> Function() lireLeJeton;

  /// Le serveur apprend ce téléphone, ou l'oublie.
  final Future<void> Function(String jeton) inscrire;
  final Future<void> Function(String jeton) oublier;

  /// Firebase ne crée plus de jeton tout seul, et efface celui de ce téléphone.
  final Future<void> Function() eteindre;

  static const cle = 'push_telephone_inscrit';

  String? _jeton;

  /// Une opération à la fois : Firebase rappelle avec un jeton neuf pendant qu'on efface l'ancien.
  Future<void> _suite = Future.value();
  Future<void> _aSonTour(Future<void> Function() operation) => _suite = _suite.then((_) async {
        try {
          await operation();
        } catch (e) {
          AppLogger.info('PUSH', 'Inscription aux notifications : $e');
        }
      });

  /// À chaque lancement. La première fois avec cette règle, un compte déjà connecté a pu être inscrit par une version
  /// d'avant, sans regarder la permission : on le note, pour l'effacer si elle n'est pas donnée.
  Future<void> reprendre() => _aSonTour(() async {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool(cle) == null) await prefs.setBool(cle, connecte());
      });

  /// Met le serveur et Firebase d'accord avec la permission du moment : au lancement, à la connexion, au retour dans l'app,
  /// après la demande de permission, et quand Firebase renouvelle le jeton ([nouveau]).
  Future<void> accorder({String? nouveau}) => _aSonTour(() async {
        if (nouveau != null && nouveau.isNotEmpty) _jeton = nouveau;
        if (!connecte()) return;
        if (!await permises()) {
          await _effacer(aussiChezFirebase: true);
          _jeton = null;
          return;
        }
        final String? jeton;
        try {
          // Sur l'iPhone, le jeton Apple arrive un peu après la permission : Firebase rappelle alors avec [nouveau].
          jeton = _jeton ??= await lireLeJeton();
        } catch (e) {
          AppLogger.info('PUSH', 'Jeton pas encore disponible : $e');
          return;
        }
        if (jeton == null || jeton.isEmpty) return;
        // Noté avant l'appel : si la réponse se perd, le téléphone est peut-être inscrit.
        final prefs = await SharedPreferences.getInstance();
        final dejaDit = prefs.getBool(cle) ?? false;
        await prefs.setBool(cle, true);
        try {
          await inscrire(jeton);
          if (!dejaDit) AppLogger.info('PUSH', 'Téléphone inscrit aux notifications');
        } catch (e) {
          // Hors ligne : pas de push, rien de cassé.
          AppLogger.info('PUSH', 'Inscription du téléphone impossible : $e');
        }
      });

  /// Avant la déconnexion : ce téléphone ne reçoit plus rien pour ce compte.
  Future<void> effacer() => _aSonTour(_effacer);

  /// Jamais inscrit : rien à oublier, et surtout pas de jeton à créer pour ça. [aussiChezFirebase] : les notifications ne
  /// sont plus permises, le jeton disparaît aussi chez Firebase.
  Future<void> _effacer({bool aussiChezFirebase = false}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(cle) ?? false)) return;
    try {
      // Pas encore lu depuis ce lancement : sans lui, le téléphone restait inscrit, et le compte suivant recevait les
      // push du précédent.
      final jeton = _jeton ??= await lireLeJeton();
      if (jeton == null || jeton.isEmpty) return;
      await oublier(jeton);
      if (aussiChezFirebase) await eteindre();
      await prefs.setBool(cle, false);
      AppLogger.info('PUSH', 'Téléphone oublié');
    } catch (e) {
      AppLogger.info('PUSH', 'Appareil non oublié : $e');
    }
  }
}
