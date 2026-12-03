import 'package:chatmelier/config/garde_des_routes.dart';
import 'package:flutter_test/flutter_test.dart';

/// Le compte obligatoire dans l'app, le web libre (V2.4 · R2). Le 07/10, des testeurs
/// utilisaient l'app installée sans compte, par les parcours invités de l'accueil.
void main() {
  String? aller(String chemin, {required bool web, bool connecte = false, String? emplacement, String? suite}) =>
      GardeDesRoutes.redirection(web: web, connecte: connecte, chemin: chemin, emplacement: emplacement ?? chemin, suite: suite);

  group('l\'app installée', () {
    test('sans compte, tout mène au compte, sauf une table (03/12)', () {
      expect(aller('/', web: false), '/login');
      expect(aller('/cellar', web: false), '/login');
      expect(aller('/scan/menu', web: false), '/login');
      expect(aller('/table-consensus', web: false, emplacement: '/table-consensus?code=KYZ3YZ'), isNull,
          reason: 'un ami qui scanne le QR avec l\'appareil photo arrive à la table, sans compte');
    });

    test('l\'accueil et l\'inscription restent accessibles', () {
      expect(aller('/login', web: false), isNull);
      expect(aller('/register', web: false), isNull);
    });

    test('une fois connecté, on rejoint la suite, ou l\'accueil', () {
      expect(aller('/login', web: false, connecte: true, suite: '/table-consensus?code=KYZ3YZ'), '/table-consensus?code=KYZ3YZ');
      expect(aller('/login', web: false, connecte: true), '/');
      expect(aller('/cellar', web: false, connecte: true), isNull);
    });

    test('une suite ne mène jamais hors de l\'app', () {
      expect(aller('/login', web: false, connecte: true, suite: 'https://exemple.com'), '/');
      expect(aller('/login', web: false, connecte: true, suite: '//exemple.com'), '/');
    });
  });

  group('la page web', () {
    test('la table et l\'invitation restent ouvertes sans compte : c\'est par elles qu\'arrivent les nouveaux', () {
      expect(aller('/table-consensus', web: true), isNull);
      expect(aller('/menu-match', web: true), isNull);
      expect(aller('/invite/ABC', web: true), isNull);
    });

    // Flavien, 30/11 : « Axel a pu utiliser l'app en anonyme ». Sur le site, on pouvait scanner une
    // carte sans compte ; plus maintenant (01/12).
    test('scanner une carte demande un compte, sur le site aussi', () {
      expect(aller('/scan/menu', web: true), '/login');
      expect(aller('/scan/menu/result', web: true), '/login');
    });

    test('le reste demande un compte, comme avant', () {
      expect(aller('/cellar', web: true), '/login');
      expect(aller('/', web: true), '/login');
    });
  });

  test('le lien d\'une table ouvert dans l\'app sans compte mène à la table (03/12)', () {
    expect(GardeDesRoutes.redirection(web: false, connecte: false, chemin: '/table', emplacement: '/table?t=KYZ3YZ'), isNull);
    expect(GardeDesRoutes.redirection(web: false, connecte: false, chemin: '/table-consensus', emplacement: '/table-consensus?table=KYZ3YZ'), isNull);
    // Une invitation (cave, amis) demande toujours un compte dans l'app.
    expect(GardeDesRoutes.redirection(web: false, connecte: false, chemin: '/invite/ABC', emplacement: '/invite/ABC'),
        '/login?suite=${Uri.encodeComponent('/invite/ABC')}');
    expect(GardeDesRoutes.redirection(web: false, connecte: true, chemin: '/table', emplacement: '/table?t=KYZ3YZ'), isNull);
  });

  group('une invitation par lien ouverte avant de se connecter (V2.5 · Q3)', () {
    String? apres(String chemin, {bool connecte = true, String? suite}) => GardeDesRoutes.redirection(
        web: true, connecte: connecte, chemin: chemin, emplacement: chemin, suite: suite, invitationEnAttente: 'a1b2c3d4e5f6');

    test('une fois connecté, on y revient, même quand la suite s\'est perdue dans un autre onglet', () {
      expect(apres('/'), '/invite/a1b2c3d4e5f6');
      expect(apres('/login'), '/invite/a1b2c3d4e5f6');
      expect(apres('/login', suite: '/cellar'), '/invite/a1b2c3d4e5f6');
    });

    test('sur l\'écran de l\'invitation, on reste', () {
      expect(apres('/invite/a1b2c3d4e5f6'), isNull);
    });

    test('sans compte, rien ne change', () {
      expect(apres('/', connecte: false), '/login');
      expect(apres('/invite/a1b2c3d4e5f6', connecte: false), isNull);
    });
  });

  // Lot 1.1 (audit, 01/12).
  group('le retour d\'un lien de connexion, sur le site', () {
    bool attend(String adresse, {bool connecte = false, bool dejaVue = false, bool sansEffet = false}) =>
        GardeDesRoutes.attendreLaSession(Uri.parse(adresse), connecte: connecte, dejaVue: dejaVue, sansEffet: sansEffet);

    test('le code ou le jeton est dans l\'adresse : on attend la session', () {
      expect(attend('https://chatmelier.github.io/?code=abc'), isTrue);
      expect(attend('https://chatmelier.github.io/#access_token=abc&refresh_token=d'), isTrue);
      expect(attend('https://chatmelier.github.io/#/journal'), isFalse);
    });

    test('un lien expiré n\'en ouvrira jamais : on va à la connexion, qui le dit', () {
      expect(attend('https://chatmelier.github.io/#error=access_denied&error_code=otp_expired'), isFalse);
      expect(attend('https://chatmelier.github.io/?error=access_denied&error_code=otp_expired'), isFalse);
      expect(attend('https://chatmelier.github.io/?code=abc', sansEffet: true), isFalse);
      expect(GardeDesRoutes.redirection(web: true, connecte: false, chemin: 'error=access_denied'), '/login');
    });

    test('une session vue, l\'adresse ne dit plus rien : déconnecté, on sort', () {
      expect(attend('https://chatmelier.github.io/?code=abc', connecte: true), isFalse);
      expect(attend('https://chatmelier.github.io/?code=abc', dejaVue: true), isFalse);
    });
  });

  test('la suite passe de la connexion à l\'inscription, et seulement vers l\'app', () {
    expect(GardeDesRoutes.avecSuite('/register', '/table?t=KYZ3YZ'), '/register?suite=%2Ftable%3Ft%3DKYZ3YZ');
    expect(GardeDesRoutes.avecSuite('/register', null), '/register');
    expect(GardeDesRoutes.avecSuite('/register', 'https://ailleurs.example'), '/register');
    expect(GardeDesRoutes.avecSuite('/register', '//ailleurs.example'), '/register');
  });

  test('une notification n\'ouvre que des écrans que l\'app a', () {
    for (final bon in ['/', '/cellar', '/friends', '/journal', '/cellar/22222222-2222-4222-8222-222222222222', '/table?t=KYZ3YZ']) {
      expect(GardeDesRoutes.destinationDUnPush(bon), isTrue, reason: bon);
    }
    for (final mauvais in ['', 'boite', '/ecran-de-demain', '//ailleurs.example', 'https://ailleurs.example', '/cellar/../admin', '/admin/console']) {
      expect(GardeDesRoutes.destinationDUnPush(mauvais), isFalse, reason: mauvais);
    }
  });
}
