// La soirée réelle (31/12) : on sort ses bouteilles en route, la cave capte mal, le téléphone ferme l'app. L'hôte doit
// retrouver sa dégustation à chaque fois : lui seul peut révéler les notes.

import 'dart:async';

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/presentation/deguster_a_plusieurs.dart';
import 'package:chatmelier/features/checkout/presentation/checkout_screen.dart';
import 'package:chatmelier/features/menu_scan/data/degustation_en_cours.dart';
import 'package:chatmelier/features/menu_scan/data/table_session_service.dart';
import 'package:chatmelier/features/menu_scan/domain/fin_de_soiree.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/comptoir_screen.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/providers/supabase_provider.dart';
import 'package:chatmelier/shared/services/nettoyage_de_session.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/noter.dart';

Bottle _bouteille(String id, String nom, String domaine, int annee, {String type = 'red', int quantite = 1}) => Bottle(
      id: id,
      cellarId: 'cave',
      wineId: 'vin-$id',
      addedBy: 'moi',
      ownerId: 'moi',
      quantity: quantite,
      createdAt: DateTime(2026),
      wine: Wine(id: 'vin-$id', name: nom, producer: domaine, type: type, country: 'France', region: 'Provence', vintage: annee),
    );

final _bouteilles = [
  _bouteille('b1', 'Bandol', 'Terrebrune', 2018),
  _bouteille('b2', 'Chablis', 'Raveneau', 2020, type: 'white'),
];

/// Le serveur des tables : il garde la place de chacun, et peut être coupé.
class _Tables extends Fake implements TableSessionService {
  final places = <String, GuestProfile>{};
  ScannedMenu? carte;
  int ouvertures = 0;
  bool coupee = false;
  Duration vie = const Duration(hours: 4);

  @override
  Future<TableOuverte> ouvrir({required String restaurantName, required ScannedMenu menu}) async {
    if (coupee) throw const TableSessionException(EchecDeTable.reseau, 'coupé');
    ouvertures++;
    carte = menu;
    return TableOuverte(sessionId: 's$ouvertures', code: 'DEG12$ouvertures', expireLe: DateTime.now().add(vie));
  }

  @override
  Future<TableRejointe> rejoindre({required String code, required String nom, GuestProfile? profil}) async {
    if (coupee) throw const TableSessionException(EchecDeTable.reseau, 'coupé');
    places[nom] = GuestProfile.fromJson(nom, {...?profil?.toJson(), 'name': nom});
    return TableRejointe(sessionId: 's', menu: carte!, expireLe: DateTime.now().add(vie));
  }

  @override
  Future<List<GuestProfile>?> lireConvives(String code) async => coupee ? null : places.values.toList();

  @override
  Future<EtatDeTable?> lireEtat(String code) async => null;
}

void main() {
  late _Tables tables;
  late ProviderContainer conteneur;
  late GoRouter routeur;

  late SharedPreferences prefs;

  setUp(() async {
    Langue.code = 'fr';
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    tables = _Tables();
  });

  Future<void> tourner(WidgetTester tester, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// L'app, comme au lancement : les onglets dans leur coquille, la sortie de cave par-dessus.
  Future<void> lancer(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 5200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final client = SupabaseClient('https://test.supabase.co', 'cle-publique-de-test',
        httpClient: MockClient((_) async => throw http.ClientException('hors ligne')),
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    // Sans l'attendre : sous l'horloge des essais, la fermeture du client ne rend jamais la main.
    addTearDown(() => unawaited(client.dispose()));
    conteneur = ProviderContainer(overrides: [
      supabaseProvider.overrideWithValue(client),
      sharedPreferencesInstanceProvider.overrideWithValue(prefs),
      currentUserProvider.overrideWithValue(null),
      tableSessionServiceProvider.overrideWithValue(tables),
      bottlesProvider.overrideWith((ref, id) async => _bouteilles),
      tasteProfilesListProvider.overrideWith((_) async => [const TasteProfile(id: 'moi', name: 'Zoé', isPrimary: true)]),
    ]);
    addTearDown(conteneur.dispose);
    await conteneur.read(bottlesProvider(null).future);
    Widget page(String nom, {bool deguster = false}) => Consumer(
          builder: (context, ref, _) => Column(children: [
            Text(nom),
            if (deguster)
              TextButton(
                onPressed: () => DegusterAPlusieurs.ouvrir(context, ref, bouteilles: _bouteilles, nomDeLaCave: 'Ma cave'),
                child: const Text('Déguster à plusieurs'),
              ),
          ]),
        );
    routeur = GoRouter(initialLocation: '/ce-soir', routes: [
      ShellRoute(
        builder: (_, __, enfant) => Scaffold(body: enfant, bottomNavigationBar: const Text('ONGLETS')),
        routes: [
          GoRoute(path: '/', pageBuilder: (_, __) => NoTransitionPage(child: page('LA CAVE'))),
          GoRoute(path: '/ce-soir', pageBuilder: (_, __) => NoTransitionPage(child: page('CE SOIR', deguster: true))),
        ],
      ),
      GoRoute(
        path: '/checkout',
        // Comme `config/router.dart`.
        builder: (_, state) => CheckoutScreen(
          bottleId: state.uri.queryParameters['bottleId'],
          convives: [for (final c in state.extra as List? ?? const []) c.toString()],
          note: double.tryParse(state.uri.queryParameters['note'] ?? ''),
          retour: state.uri.queryParameters['retour'] == '1',
        ),
      ),
    ]);
    addTearDown(routeur.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: conteneur,
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: routeur,
      ),
    ));
    await tourner(tester);
  }

  Future<void> fermerLApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 40));
  }

  Future<void> ouvrirLaDegustation(WidgetTester tester) async {
    await tester.tap(find.text('Déguster à plusieurs'));
    await tourner(tester);
    await tester.tap(find.byKey(const ValueKey('vin-b1')));
    await tester.tap(find.byKey(const ValueKey('vin-b2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ouvrir-la-degustation')));
    await tourner(tester);
  }

  Future<void> noter(WidgetTester tester, int lequel) async {
    await tester.tap(find.text('Le noter d\'un geste').at(lequel));
    await tourner(tester, 3);
    await noterAuCurseur(tester, 8);
    await tester.pump();
    await tester.tap(find.text('Enregistrer'));
    await tourner(tester, 4);
  }

  testWidgets('sortir une bouteille en route ramène à la dégustation, avec sa note déjà mise', (tester) async {
    await lancer(tester);
    await ouvrirLaDegustation(tester);
    expect(find.textContaining('DEG121'), findsWidgets);
    expect(find.text('ONGLETS'), findsNothing, reason: 'toucher un onglet fermerait la dégustation');
    await noter(tester, 0);

    await tester.tap(find.byKey(const ValueKey('sortir-b1')));
    await tourner(tester);
    expect(find.byType(CheckoutScreen), findsOneWidget);
    final sortie = tester.widget<CheckoutScreen>(find.byType(CheckoutScreen));
    expect((sortie.bottleId, sortie.note, sortie.retour), ('b1', 8.0, true));
    await tester.tap(find.text('Sortie rapide sans questionnaire'));
    await tourner(tester, 30);

    expect(find.byType(CheckoutScreen), findsNothing);
    expect(find.byType(ComptoirScreen), findsOneWidget, reason: 'pas l\'accueil : la dégustation continue');
    expect(find.text('✓ Sortie de votre cave'), findsOneWidget);
    expect(find.byKey(const ValueKey('sortir-b1')), findsNothing);
    expect(tables.ouvertures, 1);
    final journal = conteneur.read(offlineStorageServiceProvider).getCachedTastings();
    expect(journal.single['rating'], 8.0, reason: 'une fois au journal, avec la note de la dégustation');

    // Tout ce qui est noté est sorti : quitter ne demande rien.
    await tester.binding.handlePopRoute();
    await tourner(tester);
    expect(find.byType(ComptoirScreen), findsNothing);
    expect(find.text('CE SOIR'), findsOneWidget);
    await fermerLApp(tester);
  });

  testWidgets('ailleurs, la sortie de cave finit toujours à l\'accueil', (tester) async {
    await lancer(tester);
    routeur.push('/checkout?bottleId=b2');
    await tourner(tester);
    await tester.tap(find.text('Sortir sans noter ⚡'));
    await tourner(tester, 30);
    expect(find.byType(CheckoutScreen), findsNothing);
    expect(find.text('LA CAVE'), findsOneWidget);
    await fermerLApp(tester);
  });

  testWidgets('l\'app s\'est fermée : l\'hôte reprend sa place, ses notes, et peut encore révéler', (tester) async {
    await lancer(tester);
    await ouvrirLaDegustation(tester);
    await noter(tester, 0);
    await fermerLApp(tester);
    tables.places['Paul'] = GuestProfile(id: 'Paul', name: 'Paul', verres: {tables.carte!.wines.first.cacheKey: 9.5});

    await lancer(tester);
    await tester.tap(find.text('Déguster à plusieurs'));
    await tourner(tester);
    expect(find.textContaining('code DEG121 : Bandol 2018, Chablis 2020'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reprendre-la-degustation')));
    await tourner(tester);
    expect(tables.ouvertures, 1, reason: 'la même table, pas une neuve');
    expect(find.text('2 notes sur 4'), findsOneWidget, reason: 'sa note et celle de Paul');
    expect(find.text('8 / 10 · changer'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reveler-les-notes')));
    await tourner(tester, 3);
    await tester.tap(find.text('Révéler'));
    await tourner(tester, 4);
    expect(find.text('Paul 9,5'), findsOneWidget);
    expect(tables.places['Zoé']!.revele, isTrue);
    expect(tables.places['Zoé']!.verres, hasLength(1));
    await fermerLApp(tester);
  });

  testWidgets('reprendre sans réseau n\'efface pas la place ; « Réessayer » la retrouve', (tester) async {
    await lancer(tester);
    await ouvrirLaDegustation(tester);
    await noter(tester, 0);
    await fermerLApp(tester);

    tables.coupee = true;
    await lancer(tester);
    await tester.tap(find.text('Déguster à plusieurs'));
    await tourner(tester);
    await tester.tap(find.byKey(const ValueKey('reprendre-la-degustation')));
    await tourner(tester);
    expect(find.textContaining('n\'a pas pu s\'ouvrir'), findsOneWidget);
    tables.coupee = false;
    await tester.tap(find.text('Réessayer'));
    await tourner(tester);
    expect(find.text('8 / 10 · changer'), findsOneWidget);
    expect(tables.places['Zoé']!.verres, hasLength(1));
    await fermerLApp(tester);
  });

  testWidgets('une note partie pendant une coupure repart quand la table répond', (tester) async {
    await lancer(tester);
    await ouvrirLaDegustation(tester);
    tables.coupee = true;
    await noter(tester, 0);
    expect(tables.places['Zoé']!.verres, isEmpty);
    tables.coupee = false;
    await tourner(tester, 120);
    expect(tables.places['Zoé']!.verres, hasLength(1));
    await fermerLApp(tester);
  });

  test('gardée le temps de la table, oubliée ensuite et au changement de compte', () async {
    final carte = DegusterAPlusieurs.carteDeLaDegustation(
        ScannedMenu(id: 'c', restaurantName: 'La cave de Zoé', scannedAt: DateTime(2026), pagePhotoPaths: const [], wines: const [], cave: true),
        const [MenuWine(id: 'b1', name: 'Bandol', producer: 'Terrebrune', vintage: 2018, wineType: 'red')]);
    final fin = DateTime(2027, 1, 1, 2);
    await DegustationEnCours(code: 'ABC234', nom: 'Zoé', carte: carte, expireLe: fin, sorties: const {'b1'}).garder();
    final lue = await DegustationEnCours.lire(maintenant: DateTime(2027, 1, 1, 1));
    expect((lue!.code, lue.nom, lue.sorties.single, lue.carte.notesCachees), ('ABC234', 'Zoé', 'b1', true));
    expect(lue.expireLe.isAtSameMomentAs(fin), isTrue);
    expect(await DegustationEnCours.lire(maintenant: DateTime(2027, 1, 1, 1, 57)), isNull);
    expect(await DegustationEnCours.lire(maintenant: DateTime(2027, 1, 1, 1)), isNull, reason: 'oubliée une fois passée');
    expect(NettoyageDeSession.clesDuCompte, contains(DegustationEnCours.cle));
  });
}
