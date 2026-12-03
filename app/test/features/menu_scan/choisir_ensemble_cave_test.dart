import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:chatmelier/features/menu_scan/data/menu_table_session_manager.dart';
import 'package:chatmelier/features/menu_scan/data/table_session_service.dart';
import 'package:chatmelier/features/menu_scan/domain/carte_de_la_cave.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_table_matcher_engine.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/menu_table_consensus_guest_screen.dart';
import 'package:chatmelier/features/menu_scan/presentation/menu_table_consensus_sheet.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

final _annee = DateTime.now().year;

/// Une bouteille de la cave, à son apogée sauf mention contraire.
Bottle _bouteille(
  String id,
  String nom, {
  String type = 'red',
  String? producteur,
  int millesime = 2018,
  List<String> cepages = const ['Syrah'],
  int quantite = 2,
  String statut = 'in_cellar',
  bool jeune = false,
  double? prix,
}) {
  final vin = Wine(
    id: 'w_$id',
    name: nom,
    producer: producteur,
    type: type,
    country: 'France',
    region: 'Vallée du Rhône',
    vintage: millesime,
    grapes: [for (final c in cepages) Grape(name: c)],
    drinkStart: jeune ? _annee + 4 : _annee - 5,
    drinkEnd: jeune ? _annee + 20 : _annee + 10,
    peakStart: jeune ? _annee + 8 : _annee - 2,
    peakEnd: jeune ? _annee + 15 : _annee + 3,
  );
  return Bottle(
    id: id,
    cellarId: 'cave',
    wineId: vin.id,
    addedBy: 'moi',
    ownerId: 'moi',
    quantity: quantite,
    status: statut,
    purchasePrice: prix,
    createdAt: DateTime(2026, 1, 1),
    wine: vin,
  );
}

/// Sans serveur : la table reste en local, l'hôte seul à l'écran.
class _TableHorsLigne extends Fake implements TableSessionService {
  @override
  Future<TableOuverte> ouvrir({required String restaurantName, required ScannedMenu menu}) async =>
      throw Exception('hors ligne');
}

void main() {
  setUp(() => Langue.estFr = true);

  group('La cave présentée à la table', () {
    test('les vins en stock, une fois chacun, sans prix ni spiritueux', () {
      final carte = CarteDeLaCave.depuis([
        _bouteille('b1', 'Cornas', producteur: 'Clape', prix: 45),
        _bouteille('b1bis', 'Cornas', producteur: 'Clape'), // même vin, autre emplacement
        _bouteille('b2', 'Chablis', type: 'white', cepages: ['Chardonnay']),
        _bouteille('b3', 'Bue', quantite: 0),
        _bouteille('b4', 'Offerte', statut: 'gifted'),
        _bouteille('b5', 'Chartreuse Verte', type: 'spirit', cepages: []),
      ], nom: 'La cave de Flavien');

      expect(carte.cave, isTrue);
      expect(carte.restaurantName, 'La cave de Flavien');
      expect([for (final w in carte.wines) w.name], ['Cornas', 'Chablis']);
      // L'hôte retrouve la bouteille à ouvrir par son identifiant.
      expect(carte.wines.first.id, 'b1');
      // Ce qu'on l'a payée reste chez soi.
      expect(carte.wines.every((w) => w.bottlePrice == null && !w.aUnPrix), isTrue);
      expect(carte.wines[1].metrics.tannins, 0, reason: 'un blanc n\'a pas de tanins à table');
      expect(carte.wines.first.maturite, 'inPeak');
    });

    test('une bouteille trop jeune dit l\'année où elle se boira', () {
      final vin = CarteDeLaCave.versLaTable(_bouteille('b', 'Hermitage', jeune: true));
      expect(vin.maturite, 'tooYoung');
      expect(vin.aBoireDes, _annee + 4);
    });

    test('la cave et la maturité voyagent jusqu\'aux invités (serveur et QR)', () {
      final carte = CarteDeLaCave.depuis([_bouteille('b1', 'Cornas', jeune: true)], nom: 'La cave de Flavien');
      final relue = ScannedMenu.fromJson(carte.toJson());
      expect(relue.cave, isTrue);
      expect(relue.wines.single.maturite, 'tooYoung');
      expect(relue.wines.single.aBoireDes, _annee + 4);
      // Hors ligne, la carte voyage dans l'URL du QR : la cave aussi.
      final url = MenuTableSessionManager.buildQrUrl(sessionId: 'T1', menu: carte);
      final data = Uri.parse(url).queryParameters['data'];
      expect(MenuTableSessionManager.decodeMenuPayload(data)?.cave, isTrue);
    });
  });

  group('La maturité départage la table', () {
    // Deux fois le même vin : seul le moment de l'ouvrir les distingue.
    const jeune = MenuWine(
        id: 'j', name: 'Saint-Joseph', producer: 'Gonon', vintage: 2023, wineType: 'red',
        metrics: MenuWineRadarMetrics(tannins: 6, body: 6, acidity: 6), maturite: 'tooYoung', aBoireDes: 2030);
    const pret = MenuWine(
        id: 'p', name: 'Saint-Joseph', producer: 'Gonon', vintage: 2017, wineType: 'red',
        metrics: MenuWineRadarMetrics(tannins: 6, body: 6, acidity: 6), maturite: 'inPeak');
    const convives = [GuestProfile(id: 'a', name: 'Arthur', favoriteTypes: ['Rouge'])];

    test('à accord égal, la bouteille prête passe devant la trop jeune', () {
      final top = MenuTableMatcherEngine.rankTop3WinesForTable(menuWines: [jeune, pret], guests: convives);
      expect(top.first.menuWine.id, 'p');
      expect(top.first.consensusRationale, endsWith('À son apogée.'));
      expect(top.last.consensusRationale, endsWith('Encore jeune : il gagnerait à attendre 2030.'));
      // Le pourcentage, lui, ne parle que des goûts.
      expect(top.first.harmonyScore, top.last.harmonyScore);
    });

    test('un vin de carte n\'a pas de maturité : rien ne change pour lui', () {
      final carte = [jeune.copyWith(id: 'c1'), pret.copyWith(id: 'c2')]
          .map((w) => MenuWine.fromJson({...w.toJson()..remove('maturite')..remove('a_boire_des')}))
          .toList();
      final top = MenuTableMatcherEngine.rankTop3WinesForTable(menuWines: carte, guests: convives);
      expect(top.every((r) => !r.consensusRationale.contains('apogée') && !r.consensusRationale.contains('jeune')), isTrue);
    });
  });

  group('À l\'écran', () {
    final carte = CarteDeLaCave.depuis([
      _bouteille('b1', 'Cornas', producteur: 'Clape'),
      _bouteille('b2', 'Chablis', type: 'white', cepages: ['Chardonnay']),
    ], nom: 'La cave de Flavien');

    testWidgets('l\'hôte choisit dans sa cave, puis débouche la bouteille', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? ouverte;
      Object? convives;
      final routeur = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, __) => Scaffold(body: MenuTableConsensusSheet(menu: carte))),
        GoRoute(
          path: '/checkout',
          builder: (_, state) {
            ouverte = state.uri.queryParameters['bottleId'];
            convives = state.extra;
            return const Scaffold(body: Text('Passage en caisse'));
          },
        ),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          tableSessionServiceProvider.overrideWithValue(_TableHorsLigne()),
          tasteProfilesListProvider.overrideWith((ref) async => const [TasteProfile(id: 'moi', name: 'Moi', isPrimary: true)]),
          friendsListProvider.overrideWith((ref) async => const [
                Friend(
                  id: 'f1',
                  friendUserId: 'u_caro',
                  displayName: 'Caro',
                  username: 'caro',
                  tasteProfile: TasteProfile(id: 'p_caro', name: 'Moi', isPrimary: true, favoriteTypes: ['Blanc']),
                  status: 'accepted',
                ),
              ]),
        ],
        child: MaterialApp.router(
          locale: const Locale('fr'),
          supportedLocales: const [Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: routeur,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Choisir ensemble dans la cave'), findsOneWidget);
      // Les amis de l'hôte s'assoient d'un geste, sous leur prénom.
      await tester.tap(find.widgetWithText(ActionChip, 'Caro'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, 'Caro'), findsNothing);
      expect(find.ancestor(of: find.textContaining('Caro'), matching: find.byType(ListTile)), findsOneWidget);

      await tester.tap(find.text('On ouvre celle-ci').first);
      await tester.pumpAndSettle();
      expect(find.text('Ce soir, on ouvre'), findsOneWidget);
      await tester.tap(find.text('Déboucher et noter'));
      await tester.pumpAndSettle();
      expect(find.text('Passage en caisse'), findsOneWidget);
      expect(['b1', 'b2'], contains(ouverte));
      expect(convives, ['Caro'], reason: 'les convives de la table suivent au débouchage, hors de l\'adresse');
    });

    testWidgets('l\'invité lit « la cave », sans parcours de plusieurs verres', (tester) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          locale: const Locale('fr'),
          supportedLocales: const [Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: MenuTableConsensusGuestScreen(prechargedMenu: carte),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('La cave de Flavien'), findsOneWidget);
      expect(find.text('Choisir ensemble dans la cave'), findsOneWidget);
      expect(find.text('La cave'), findsOneWidget);
      expect(find.text('Parcours en 3 verres'), findsNothing);
      expect(find.text('Carte des Vins'), findsNothing);
    });
  });
}
