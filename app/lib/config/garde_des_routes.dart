/// Qui va où, selon qu'il a un compte (V2.4 · R2).
///
/// L'app installée exige un vrai compte dès la première ouverture : le 07/10, des testeurs
/// l'utilisaient sans compte, par les parcours invités de l'accueil (scanner une carte,
/// rejoindre une table). La page web, elle, reste ouverte sans compte : c'est par elle
/// qu'arrivent les nouveaux. Une session anonyme n'est pas un compte.
class GardeDesRoutes {
  /// Les parcours qu'un invité sans compte peut suivre, sur le web seulement : la table qu'on lui
  /// ouvre, l'invitation qu'on lui envoie. Scanner une carte demande un compte (Flavien, 30/11 et
  /// 01/12 : « je ne veux pas qu'on puisse utiliser l'app en anonyme »).
  static const parcoursInvites = ['/invite/', '/table', '/menu-match', '/vin'];

  static bool estUneRouteDeConnexion(String chemin) => chemin == '/login' || chemin == '/register';

  static bool estUnParcoursInvite(String chemin) => parcoursInvites.any(chemin.startsWith);

  /// La table qu'on rejoint par son QR ou son lien : `/table` et `/table-consensus`.
  static bool estUneTable(String chemin) => chemin == '/table' || chemin.startsWith('/table?') || chemin.startsWith('/table-consensus');

  /// La redirection à faire, ou nul pour laisser passer.
  ///
  /// [chemin] : la route demandée ; [emplacement] : son adresse complète (avec ses
  /// paramètres), gardée dans `suite` pour y revenir une fois le compte créé — un invité qui
  /// ouvre le lien d'une table dans l'app retrouve sa table après s'être inscrit.
  ///
  /// [invitationEnAttente] : le code d'une invitation par lien ouverte avant de se connecter
  /// (V2.5 · Q3). Une fois connecté, on y revient, même quand la connexion s'est faite dans un
  /// autre onglet (lien de l'e-mail, Google) et que `suite` s'est perdue.
  static String? redirection({
    required bool web,
    required bool connecte,
    required String chemin,
    String? emplacement,
    String? suite,
    String? invitationEnAttente,
  }) {
    final connexion = estUneRouteDeConnexion(chemin);
    if (!connecte) {
      if (connexion) return null;
      if (web && estUnParcoursInvite(chemin)) return null;
      // Une table, aussi dans l'app installée (03/12) : un ami qui scanne le QR avec l'appareil photo du
      // téléphone arrive à la table, sans compte, comme par « Rejoindre une table ». Le reste demande un compte.
      if (!web && estUneTable(chemin)) return null;
      if (!web && estUnParcoursInvite(chemin) && emplacement != null) {
        return '/login?suite=${Uri.encodeComponent(emplacement)}';
      }
      return '/login';
    }
    if (invitationEnAttente != null && !chemin.startsWith('/invite/')) return '/invite/$invitationEnAttente';
    if (connexion) return suiteSure(suite) ?? '/';
    return null;
  }

  /// Le retour d'un lien de connexion ou de Google, dans le navigateur : l'adresse porte encore son
  /// code, la session arrive. On ne redirige pas tant qu'elle peut arriver — mais un lien expiré
  /// ([sansEffet]) n'en ouvrira jamais, et laissait la personne sur « page introuvable » ; et une
  /// fois une session vue, l'adresse ne dit plus rien (après une déconnexion, par exemple).
  static bool attendreLaSession(Uri adresse, {required bool connecte, required bool dejaVue, required bool sansEffet}) =>
      !connecte &&
      !dejaVue &&
      !sansEffet &&
      !adresse.queryParameters.containsKey('error') &&
      !adresse.fragment.contains(RegExp(r'(^|[&?/#])error=')) &&
      (adresse.queryParameters.containsKey('code') || adresse.fragment.contains('access_token'));

  /// L'adresse d'un écran de connexion, avec l'endroit où revenir ensuite.
  static String avecSuite(String chemin, String? suite) =>
      suiteSure(suite) == null ? chemin : '$chemin?suite=${Uri.encodeComponent(suite!)}';

  /// Ce qu'une notification peut ouvrir.
  ///
  /// La console d'administration (`/admin/console`) n'est ouverte depuis un push que si
  /// l'utilisateur connecté est vérifié administrateur (`estAdmin: true`).
  static bool destinationDUnPush(String ouvrir, {bool estAdmin = false}) {
    final chemin = Uri.tryParse(ouvrir)?.path ?? '';
    if (estAdmin && chemin == '/admin/console') return true;
    const ecrans = {
      '/', '/cellar', '/ce-soir', '/journal', '/stats', '/profile',
      '/friends', '/invites', '/chat', '/atlas',
    };
    return ecrans.contains(chemin) ||
        RegExp(r'^/(cellar|bottle|invite|sharing)/[A-Za-z0-9-]+$').hasMatch(chemin) ||
        chemin == '/table' ||
        chemin == '/vin';
  }

  /// Une suite n'est suivie que vers une route de l'app, jamais vers une autre adresse.
  static String? suiteSure(String? suite) =>
      suite != null && suite.startsWith('/') && !suite.startsWith('//') ? suite : null;
}
