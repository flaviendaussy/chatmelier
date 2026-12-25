// La sortie sur l'App Store (29/10) : ce que la revue d'Apple vérifie, tenu par des tests.
//
//   • « Continuer avec Apple », sur iPhone, au-dessus de Google (règle 4.8) ;
//   • les conditions acceptées en se connectant ou en s'inscrivant (règle 1.2) ;
//   • signaler et bloquer un membre (règle 1.2) ;
//   • l'iPhone : la connexion Apple autorisée (le suivi : `pub_ios_coherente_test.dart`).

import 'dart:io';

import 'package:chatmelier/features/auth/data/auth_repository.dart';
import 'package:chatmelier/features/auth/presentation/login_screen.dart';
import 'package:chatmelier/features/cellar/domain/extrait_de_liste.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/presentation/signaler_ou_bloquer.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/providers/supabase_provider.dart';
import 'package:chatmelier/shared/widgets/accord_des_conditions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FauxDepot extends AuthRepository {
  _FauxDepot(super.client, {this.refusDApple = false});

  /// La feuille d'Apple refuse, comme sur l'iPhone du 09/12 (erreur 1000).
  final bool refusDApple;
  var appels = 0;

  @override
  Future<bool> signInWithApple() async {
    appels++;
    if (refusDApple) {
      throw const SignInWithAppleAuthorizationException(
          code: AuthorizationErrorCode.unknown,
          message: 'The operation couldn’t be completed. (com.apple.AuthenticationServices.AuthorizationError error 1000.)');
    }
    return false; // fenêtre d'Apple refermée : on reste sur l'écran
  }
}

class _FauxAmis extends FriendsRepository {
  _FauxAmis(super.client);

  final signalements = <(String, String, String?)>[];
  final blocages = <String>[];

  @override
  Future<void> signaler({required String cible, required String motif, String? detail}) async =>
      signalements.add((cible, motif, detail));

  @override
  Future<void> bloquer(String cible) async => blocages.add(cible);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SupabaseClient client;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    client = SupabaseClient('https://test.supabase.co', 'cle-publique-de-test',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
  });

  group('La connexion', () {
    Future<_FauxDepot> monter(WidgetTester tester, {bool refusDApple = false}) async {
      await tester.binding.setSurfaceSize(const Size(480, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final depot = _FauxDepot(client, refusDApple: refusDApple);
      final routeur = GoRouter(initialLocation: '/login', routes: [
        GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
        GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Accueil'))),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          supabaseProvider.overrideWithValue(client),
          authRepositoryProvider.overrideWithValue(depot),
        ],
        child: MaterialApp.router(routerConfig: routeur),
      ));
      await tester.pumpAndSettle();
      return depot;
    }

    testWidgets('sur iPhone, Apple est proposé au-dessus de Google', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final depot = await monter(tester);
        final apple = find.text('Continuer avec Apple');
        final google = find.text('Continuer avec Google');
        expect(apple, findsOneWidget);
        expect(google, findsOneWidget);
        expect(tester.getTopLeft(apple).dy, lessThan(tester.getTopLeft(google).dy));

        await tester.tap(apple);
        await tester.pumpAndSettle();
        expect(depot.appels, 1);
        expect(find.text('Accueil'), findsNothing, reason: 'fenêtre refermée : on reste sur la connexion');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    // 09/12 : 25 essais en une minute, l'exception d'Apple affichée à chaque fois, puis l'abandon.
    testWidgets('Apple refuse : un avis clair qui reste, et le code par e-mail à un toucher', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final depot = await monter(tester, refusDApple: true);
        expect(find.byKey(const Key('avis_echec_apple')), findsNothing);

        await tester.tap(find.text('Continuer avec Apple'));
        await tester.pumpAndSettle();
        expect(depot.appels, 1);
        expect(find.byKey(const Key('avis_echec_apple')), findsOneWidget);
        expect(find.textContaining('Apple n\'a pas pu vous connecter'), findsOneWidget);
        expect(find.textContaining('AuthorizationError'), findsNothing, reason: 'jamais l\'exception d\'Apple à l\'écran');
        expect(find.byType(SnackBar), findsNothing);

        // Un second essai ne double pas l'avis.
        await tester.tap(find.text('Continuer avec Apple'));
        await tester.pumpAndSettle();
        expect(depot.appels, 2);
        expect(find.byKey(const Key('avis_echec_apple')), findsOneWidget);

        // L'autre chemin : le curseur dans l'adresse, sur l'onglet du lien et du code.
        await tester.tap(find.byKey(const Key('echec_apple_email')));
        await tester.pumpAndSettle();
        final champ = tester.widget<TextField>(find.byType(TextField).first);
        expect(champ.focusNode?.hasFocus, isTrue);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('sur Android, pas de bouton Apple', (tester) async {
      await monter(tester);
      expect(find.text('Continuer avec Apple'), findsNothing);
      expect(find.text('Continuer avec Google'), findsOneWidget);
    });

    testWidgets('se connecter, c\'est accepter les conditions, liens à l\'appui', (tester) async {
      await monter(tester);
      expect(find.byType(AccordDesConditions), findsOneWidget);
      expect(find.textContaining('En continuant, vous acceptez les conditions d\'utilisation et la politique de confidentialité'),
          findsOneWidget);
      expect(AccordDesConditions.conditions, 'https://chatmelier.github.io/terms.html');
      expect(AccordDesConditions.confidentialite, 'https://chatmelier.github.io/privacy.html');
    });
  });

  group('Signaler et bloquer', () {
    Future<_FauxAmis> monter(WidgetTester tester, Future<void> Function(BuildContext) action) async {
      final amis = _FauxAmis(client);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          supabaseProvider.overrideWithValue(client),
          friendsRepositoryProvider.overrideWithValue(amis),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(builder: (context) => TextButton(onPressed: () => action(context), child: const Text('ouvrir'))),
          ),
        ),
      ));
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      return amis;
    }

    testWidgets('un signalement part avec son motif et son détail, et bloque d\'office', (tester) async {
      final amis = await monter(tester, (c) => SignalerOuBloquer.signaler(c, cible: 'u-arthur', nom: 'Arthur'));
      expect(find.text('Signaler Arthur'), findsOneWidget);
      expect(find.textContaining('sous vingt-quatre heures'), findsOneWidget);

      await tester.tap(find.text('Harcèlement'));
      await tester.enterText(find.byType(TextField), '  Des messages insistants  ');
      await tester.tap(find.widgetWithText(FilledButton, 'Signaler'));
      await tester.pumpAndSettle();

      expect(amis.signalements, [('u-arthur', 'harcelement', '  Des messages insistants  ')]);
      expect(amis.blocages, ['u-arthur']);
      expect(find.text('Merci : signalé, et bloqué.'), findsOneWidget);
    });

    testWidgets('signaler sans bloquer, si on décoche', (tester) async {
      final amis = await monter(tester, (c) => SignalerOuBloquer.signaler(c, cible: 'u-arthur', nom: 'Arthur'));
      await tester.tap(find.text('Bloquer aussi Arthur'));
      await tester.tap(find.widgetWithText(FilledButton, 'Signaler'));
      await tester.pumpAndSettle();

      expect(amis.signalements.single.$2, 'offensant');
      expect(amis.blocages, isEmpty);
      expect(find.text('Merci : nous allons regarder.'), findsOneWidget);
    });

    testWidgets('annuler un signalement n\'envoie rien', (tester) async {
      final amis = await monter(tester, (c) => SignalerOuBloquer.signaler(c, cible: 'u-arthur', nom: 'Arthur'));
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(amis.signalements, isEmpty);
      expect(amis.blocages, isEmpty);
    });

    testWidgets('bloquer demande confirmation', (tester) async {
      final amis = await monter(tester, (c) => SignalerOuBloquer.bloquer(c, cible: 'u-arthur', nom: 'Arthur'));
      expect(find.text('Bloquer Arthur ?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Bloquer'));
      await tester.pumpAndSettle();
      expect(amis.blocages, ['u-arthur']);
      expect(find.text('Arthur est bloqué.'), findsOneWidget);
    });

    testWidgets('bloquer, puis se raviser', (tester) async {
      final amis = await monter(tester, (c) => SignalerOuBloquer.bloquer(c, cible: 'u-arthur', nom: 'Arthur'));
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(amis.blocages, isEmpty);
    });
  });

  group('L\'app iPhone', () {
    // Le suivi publicitaire : `pub_ios_coherente_test.dart` (coupé pour la sortie, 01/12).
    test('le chiffrement est déclaré, l\'identifiant AdMob aussi (le SDK est dans l\'app)', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, contains('<key>ITSAppUsesNonExemptEncryption</key>'));
      expect(plist, contains('<key>GADApplicationIdentifier</key>'));
    });

    test('la connexion avec Apple est autorisée', () {
      final droits = File('ios/Runner/Runner.entitlements').readAsStringSync();
      expect(droits, contains('<key>com.apple.developer.applesignin</key>'));
    });

    test('la page web et le guide parlent du même lien d\'App Store', () {
      final page = File('web/table/table.js').readAsStringSync();
      expect(page, contains('cle=eq.liens_stores'));
      expect(page, contains('https://apps.apple.com/'));
    });
  });

  group('Les pages légales', () {
    String page(String nom) => File('web/$nom').readAsStringSync();

    test('la confidentialité nomme qui reçoit quoi, dans les deux langues', () {
      final p = page('privacy.html');
      for (final mot in ['Firebase Cloud Messaging', 'APNs', 'Photon', '28 heures', '28 hours', '180 jours', '180 days']) {
        expect(p, contains(mot));
      }
      expect(p, isNot(contains('AdMob')), reason: 'aucune publicité à la sortie (tool/pub_ios.py activer la remettra, ici aussi)');
      expect(page('support.html'), isNot(contains('vidéos')));
      expect(p, isNot(contains('polices de caractères')));
    });

    test('l\'extrait d\'une liste importée : combien de lignes, combien de temps, et où le refuser', () {
      final p = page('privacy.html');
      expect(ExtraitDeListe.lignesAuPlus, 50);
      for (final morceau in ['cinquante lignes au plus', 'refuser sur l\'écran d\'import', 'fifty lines at most', 'refuse it on the import screen']) {
        expect(p, contains(morceau));
      }
      // Le résumé que montre l'app dit la même chose.
      final resume = File('lib/features/auth/presentation/profile_screen.dart').readAsStringSync();
      expect(resume, allOf(contains('un extrait, cinquante lignes au plus'), contains('an extract, fifty lines at most')));
    });

    test('l\'IA : ce qui part, à qui, avec quelle protection, et l\'accord qu\'on retire (règle 5.1.2(i))', () {
      final p = page('privacy.html');
      for (final morceau in [
        'l\'API Gemini de Google', 'les cartes des goûts de vos amis', 'une protection équivalente',
        'demande votre accord avant le premier envoi', 'l\'intelligence artificielle, sur iPhone, dans Profil → Compte',
        'Google\'s Gemini API', 'your friends\' taste maps', 'protection equivalent',
        'asks for your permission before anything is first sent', 'artificial intelligence, on iPhone, in Profile → Account',
      ]) {
        expect(p, contains(morceau));
      }
    });

    test('les durées des conditions sont celles de la confidentialité', () {
      expect(page('terms.html'), contains('180 jours'));
      expect(page('terms.html'), contains('180 days'));
    });

    test('chaque page a son logo, son mode sombre, et des liens qui existent', () {
      for (final nom in ['privacy.html', 'terms.html', 'support.html']) {
        final p = page(nom);
        expect(p, contains('prefers-color-scheme: dark'), reason: nom);
        expect(p, isNot(contains('color: #333')), reason: '$nom : un texte illisible en sombre');
        for (final m in RegExp(r'(?:src|href)="([^"#:]+)(?:#[^"]*)?"').allMatches(p)) {
          expect(File('web/${m.group(1)}').existsSync(), isTrue, reason: '$nom → ${m.group(1)}');
        }
      }
    });
  });

  group('L\'app Android', () {
    final manifeste = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    test('rien ne part dans la sauvegarde de Google', () {
      expect(manifeste, contains('android:allowBackup="false"'));
      expect(manifeste, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
      expect(File('android/app/src/main/res/xml/data_extraction_rules.xml').readAsStringSync(), contains('domain="sharedpref"'));
    });

    test('pas d\'alarme exacte : le Play Store la réserve aux réveils', () {
      expect(manifeste, isNot(matches(RegExp(r'SCHEDULE_EXACT_ALARM"\s*/>'))));
      expect(manifeste, contains('SCHEDULE_EXACT_ALARM" tools:node="remove"'));
      // L'app programme ses rappels « à peu près », nulle part à l'heure exacte.
      final exactes = [
        for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') && f.readAsStringSync().contains(RegExp(r'AndroidScheduleMode\.(exact|alarmClock)'))) f.path,
      ];
      expect(exactes, isEmpty);
    });

    test('une version publiable ne se construit pas avec la clé de développement', () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, isNot(contains('signingConfigs.getByName("debug")')));
      expect(gradle, contains('throw GradleException'));
    });

    test('aucune clé Gemini n\'est compilée dans l\'app', () {
      for (final script in ['../build_bundle.sh', '../build_apk.sh', '../build_and_sync_web.sh', '../.github/workflows/ios.yml', '../.github/workflows/android.yml']) {
        final f = File(script);
        if (f.existsSync()) expect(f.readAsStringSync(), isNot(contains('dart-define=GEMINI_API_KEY')), reason: script);
      }
    });
  });
}
