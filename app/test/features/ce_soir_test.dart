import 'dart:convert';

import 'package:chatmelier/features/ce_soir/presentation/ce_soir_screen.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/user_notification.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/notifications/data/invitations_notees.dart';
import 'package:chatmelier/features/notifications/presentation/noter_une_invitation.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/widgets/notification_bell_button.dart';
import 'package:chatmelier/shared/widgets/onglets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// L'onglet « Ce soir » (V2.3 · E1).
void main() {
  group('Les onglets', () {
    test('Ce soir · Cave · Journal · Profil sur le téléphone, les statistiques en plus ailleurs', () {
      expect(ongletsDeLApp(grandEcran: false).map((o) => o.chemin), ['/ce-soir', '/', '/history', '/profile']);
      expect(ongletsDeLApp(grandEcran: true).map((o) => o.chemin),
          ['/ce-soir', '/', '/history', '/stats', '/profile']);
    });

    test('chaque emplacement sélectionne son onglet, la cave par défaut', () {
      final o = ongletsDeLApp(grandEcran: false);
      expect(indexDeLOnglet('/ce-soir', o), 0);
      expect(indexDeLOnglet('/', o), 1);
      expect(indexDeLOnglet('/journal', o), 2);
      expect(indexDeLOnglet('/historique', o), 2);
      expect(indexDeLOnglet('/profile', o), 3);
      expect(indexDeLOnglet('/stats', o), 1, reason: 'pas d\'onglet statistiques sur le téléphone');
    });
  });

  /// L'écran seul, et ce que ses boutons ouvrent.
  Future<List<String>> ouvrir(WidgetTester tester, {List<Bottle>? cave, List<Override> surcharges = const []}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final ouvertes = <String>[];
    final routeur = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const CeSoirScreen()),
      for (final chemin in ['/recherche', '/scan', '/scan/menu', '/scan/menu/result', '/scan/rayon', '/scan/rayon/result', '/checkout', '/friends'])
        GoRoute(path: chemin, builder: (_, etat) {
          ouvertes.add([etat.uri, if (etat.extra case final ScannedMenu c) c.restaurantName].join(' '));
          return const Scaffold(body: Text('Ailleurs'));
        }),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        if (cave != null) ...[
          currentCellarIdProvider.overrideWith((ref) => _Cave('cave')),
          bottlesProvider.overrideWith((ref, id) async => cave),
        ],
        ...surcharges,
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: routeur,
      ),
    ));
    await tester.pumpAndSettle();
    return ouvertes;
  }

  Future<void> toucherPuisRevenir(WidgetTester tester, Finder quoi) async {
    await tester.tap(quoi);
    await tester.pumpAndSettle();
    if (find.text('Ailleurs').evaluate().isNotEmpty) {
      GoRouter.of(tester.element(find.text('Ailleurs'))).pop();
      await tester.pumpAndSettle();
    }
  }

  final uneBouteille = Bottle(
    id: 'b1',
    cellarId: 'cave',
    wineId: 'w1',
    addedBy: 'u1',
    ownerId: 'u1',
    quantity: 2,
    createdAt: DateTime(2026, 1, 1),
  );

  testWidgets('trois portes : un nom, une bouteille, une carte ; puis la maison et les autres (24/12)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final ouvertes = await ouvrir(tester, cave: [uneBouteille]);
    expect(tester.takeException(), isNull);
    expect(find.byType(BoutonSommelier), findsOneWidget);

    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    final ordre = ['Un vin, un domaine, un cépage…', 'Une bouteille', 'À LA MAISON', 'Ouvrir', 'À PLUSIEURS', 'Choisir ensemble'];
    for (var i = 1; i < ordre.length; i++) {
      expect(y(ordre[i - 1]), lessThan(y(ordre[i])), reason: '${ordre[i - 1]} avant ${ordre[i]}');
    }
    // Les paires tiennent sur une même ligne, et tout l'écran sans défiler.
    double milieu(String t) => tester.getCenter(find.ancestor(of: find.text(t), matching: find.byType(InkWell)).first).dy;
    expect(milieu('Une carte des vins'), milieu('Une bouteille'));
    expect(milieu('Mon plat'), milieu('Ouvrir'));
    expect(milieu('Rejoindre'), moreOrLessEquals(milieu('Choisir ensemble'), epsilon: 1));
    expect(y('Rejoindre'), lessThan(2400 / 2.625));

    for (final (texte, route) in [
      ('Un vin, un domaine, un cépage…', '/recherche'),
      ('Une bouteille', '/scan?mode=consulter'),
      ('Une carte des vins', '/scan/menu'),
      ('Ouvrir', '/checkout'),
      ('Amis & proches', '/friends'),
    ]) {
      await toucherPuisRevenir(tester, find.text(texte));
      expect(ouvertes.last, route, reason: texte);
    }
    // Le mode supermarché reste invisible aux testeurs non-admin.
    expect(find.byKey(const ValueKey('scanner-un-rayon')), findsNothing);
  });

  testWidgets('un administrateur voit la porte « Un rayon » sur Ce soir sans déborder', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final ouvertes = await ouvrir(tester, cave: [uneBouteille], surcharges: [
      isAdminProvider.overrideWith((ref) async => true),
    ]);
    expect(find.byKey(const ValueKey('scanner-un-rayon')), findsOneWidget);
    expect(tester.getTopLeft(find.text('Rejoindre')).dy, lessThan(2400 / 2.625));
    await toucherPuisRevenir(tester, find.text('Un rayon'));
    expect(ouvertes.last, '/scan/rayon');
  });

  testWidgets('la carte de ce soir se rouvre d\'un geste ; celle de la veille attend sous « Une carte des vins »', (tester) async {
    ScannedMenu carte(String nom, Duration age) => ScannedMenu(
          id: nom,
          restaurantName: nom,
          scannedAt: DateTime.now().subtract(age),
          pagePhotoPaths: const [],
          wines: const [MenuWine(id: '1', name: 'Barolo', producer: 'Vietti', wineType: 'red')],
        );
    SharedPreferences.setMockInitialValues({
      'chatmelier_recent_menus_v1': jsonEncode([
        carte('The Kitchin', const Duration(hours: 1)).toJson(),
        carte('Le Petit Zinc', const Duration(days: 3)).toJson(),
      ]),
    });
    final ouvertes = await ouvrir(tester);
    expect(find.textContaining('Le Petit Zinc'), findsNothing);
    await toucherPuisRevenir(tester, find.text('Rouvrir « The Kitchin »'));
    expect(ouvertes.single, '/scan/menu/result The Kitchin');
  });

  testWidgets('une carte ancienne ne prend pas de place sur l\'écran', (tester) async {
    SharedPreferences.setMockInitialValues({
      'chatmelier_recent_menus_v1': jsonEncode([
        ScannedMenu(
          id: 'c',
          restaurantName: 'The Kitchin',
          scannedAt: DateTime(2026, 10, 1),
          pagePhotoPaths: const [],
          wines: const [MenuWine(id: '1', name: 'Barolo', producer: 'Vietti', wineType: 'red')],
        ).toJson(),
      ]),
    });
    await ouvrir(tester);
    expect(find.byKey(const ValueKey('rouvrir-la-carte')), findsNothing);
  });

  testWidgets('cave vide : « À la maison » se replie, et choisir ensemble attend des bouteilles (03/12)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await ouvrir(tester, cave: const []);
    expect(find.text('Votre cave est encore vide'), findsOneWidget);
    for (final absent in ['Ouvrir', 'Mon plat', 'Choisir ensemble']) {
      expect(find.text(absent), findsNothing, reason: '$absent demande des bouteilles');
    }
    // Ce qui ne demande pas de cave reste là, dont la bouteille à vérifier chez le caviste.
    for (final present in ['Une bouteille', 'Une carte des vins', 'Rejoindre une table']) {
      expect(find.text(present), findsOneWidget, reason: present);
    }
  });

  testWidgets('en très grand texte, sur un petit téléphone, rien ne déborde', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await ouvrir(tester, cave: [uneBouteille]);
    tester.view.physicalSize = const Size(320 * 2, 568 * 2);
    tester.view.devicePixelRatio = 2;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('22/10 : la cloche, et l\'invitation à noter en tête de l\'écran', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await ouvrir(tester, surcharges: [
      userNotificationsProvider.overrideWith((ref) async => [
            UserNotification(
              id: 'n1',
              userId: 'moi',
              actorName: 'Anna',
              type: 'invitation_a_noter',
              title: 'Un vin à noter',
              body: '',
              data: const {
                'vin': {'nom': 'Ungrafted - Muscat', 'millesime': 2024, 'couleur': 'white'},
                'lieu': 'Vagabond',
              },
              createdAt: DateTime.now().subtract(const Duration(minutes: 3)),
            ),
          ]),
      invitationsNoteesProvider.overrideWith((ref) async => const {}),
    ]);
    // Caro : « ajouter la cloche de notification ».
    expect(find.byType(NotificationBellButton), findsOneWidget);
    // Flavien : « la notif doit être inratable ».
    expect(find.text('Ungrafted - Muscat 2024'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Anna vous invite à noter')).dy,
        lessThan(tester.getTopLeft(find.text('Un vin, un domaine, un cépage…')).dy));
  });

  testWidgets('une invitation déjà notée ne s\'affiche plus en tête', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final routeur = GoRouter(routes: [GoRoute(path: '/', builder: (_, __) => const CeSoirScreen())]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userNotificationsProvider.overrideWith((ref) async => [
              UserNotification(
                id: 'n1',
                userId: 'moi',
                actorName: 'Anna',
                type: 'invitation_a_noter',
                title: '',
                body: '',
                data: const {'vin': {'nom': 'Rosy'}},
                createdAt: DateTime.now(),
              ),
            ]),
        invitationsNoteesProvider
            .overrideWith((ref) async => {'n1': const InvitationNotee(tastingId: 't', note: 4.5, terminee: true)}),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: routeur,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Anna vous invite à noter'), findsNothing);
  });

  test('une ardoise reste une ardoise une fois rangée parmi les cartes récentes', () {
    final ardoise = ScannedMenu(
      id: 'a',
      restaurantName: 'Le Bar à Vins',
      scannedAt: DateTime(2026, 10, 2),
      pagePhotoPaths: const [],
      wines: const [MenuWine(id: '1', name: 'Morgon', producer: 'Foillard', wineType: 'red')],
      ardoise: true,
    );
    expect(ScannedMenu.fromJson(ardoise.toJson()).ardoise, isTrue);
    expect(ardoise.copie(restaurantName: 'Chez Paul').ardoise, isTrue);
    expect(ScannedMenu.fromJson(ardoise.copie().toJson()..remove('ardoise')).ardoise, isFalse);
  });
}

class _Cave extends StateNotifier<String?> implements CurrentCellarNotifier {
  _Cave(super.state);

  @override
  void selectCellar(String? cellarId) => state = cellarId;
}
