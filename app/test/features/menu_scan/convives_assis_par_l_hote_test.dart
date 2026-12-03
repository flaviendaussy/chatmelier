import 'dart:async';

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/checkout/domain/convives_de_la_table.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:chatmelier/features/menu_scan/data/table_session_service.dart';
import 'package:chatmelier/features/menu_scan/domain/fin_de_soiree.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/menu_table_consensus_sheet.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Audit 1.3 : au restaurant, l'hôte assoit ses amis d'un geste ; ceux qu'il assoit sur son
/// téléphone rejoignent la table du serveur (l'invité qui suit dans l'app les compte) ; un
/// invité qu'il retire ne revient pas au sondage suivant ; et au débouchage, les convives
/// suivent.

final _carte = ScannedMenu(
  id: 'carte',
  restaurantName: 'Chez Paul',
  scannedAt: DateTime(2026, 10, 8),
  pagePhotoPaths: const [],
  wines: const [
    MenuWine(id: 'r', name: 'Saint-Joseph', producer: 'Gonon', wineType: 'red',
        metrics: MenuWineRadarMetrics(tannins: 7, body: 7, acidity: 5)),
    MenuWine(id: 'b', name: 'Chablis', producer: 'Fèvre', wineType: 'white',
        metrics: MenuWineRadarMetrics(tannins: 0, body: 5, acidity: 8, minerality: 8)),
  ],
);

const _caro = Friend(
  id: 'f1',
  friendUserId: 'u_caro',
  displayName: 'Caro',
  username: 'caro',
  tasteProfile: TasteProfile(id: 'p_caro', name: 'Moi', isPrimary: true, favoriteTypes: ['Blanc']),
  status: 'accepted',
);

class _TableDuServeur extends Fake implements TableSessionService {
  final ouverture = Completer<TableOuverte>();
  int ouvertures = 0;
  final inscrits = <String>[];
  final retires = <String>[];
  List<GuestProfile> distants = [];

  @override
  Future<TableOuverte> ouvrir({required String restaurantName, required ScannedMenu menu}) {
    ouvertures++;
    return ouverture.future;
  }

  @override
  Future<TableRejointe> rejoindre({required String code, required String nom, GuestProfile? profil}) async {
    inscrits.add(nom);
    places[nom] = profil;
    return TableRejointe(sessionId: 's1', menu: _carte, expireLe: DateTime(2100));
  }

  @override
  Future<List<GuestProfile>?> lireConvives(String code) async => List.of(distants);

  @override
  Future<bool> retirerConvive(String code, String nom) async {
    retires.add(nom);
    distants.removeWhere((g) => g.name == nom);
    return true;
  }

  int publications = 0;
  List<VinChoisi> choix = const [];
  final places = <String, GuestProfile?>{};

  @override
  Future<bool> publierResultat(String code, Map<String, dynamic> resultat) async {
    publications++;
    return true;
  }

  @override
  Future<bool> choisirVins(String code, List<VinChoisi> vins) async {
    choix = List.of(vins);
    return true;
  }

  @override
  Future<EtatDeTable?> lireEtat(String code) async => EtatDeTable(choix: choix);
}

Future<void> _ouvrirLaTable(WidgetTester tester, _TableDuServeur serveur) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      tableSessionServiceProvider.overrideWithValue(serveur),
      tasteProfilesListProvider.overrideWith((ref) async => const [TasteProfile(id: 'moi', name: 'Moi', isPrimary: true)]),
      friendsListProvider.overrideWith((ref) async => const [_caro]),
      // Sans session lisible, l'hôte ne s'inscrivait pas à sa propre table dans ces essais.
      currentUserProvider.overrideWithValue(null),
    ],
    child: MaterialApp(
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: MenuTableConsensusSheet(menu: _carte)),
    ),
  ));
  await tester.pumpAndSettle();
}

// Une place à table : une ligne du bloc « À table (n) » (les pastilles du choix portent aussi les prénoms).
Finder _place(String nom) => find.ancestor(of: find.textContaining(nom), matching: find.byType(ListTile));

void main() {
  setUp(() {
    Langue.estFr = true;
    // Une table ouverte reste ouverte d'une feuille à l'autre : chaque essai repart de zéro.
    MenuTableConsensusSheet.oublierLesTablesOuvertes();
  });

  testWidgets('au restaurant aussi, un ami s\'assoit d\'un geste, et rejoint la table du serveur', (tester) async {
    final serveur = _TableDuServeur();
    await _ouvrirLaTable(tester, serveur);
    serveur.ouverture.complete(TableOuverte(sessionId: 's1', code: 'ABC123', expireLe: DateTime(2100)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ActionChip, 'Caro'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'Caro'), findsNothing);
    expect(_place('Caro'), findsOneWidget);
    expect(serveur.inscrits, contains('Caro'));
  });

  testWidgets('assis avant que la table ne s\'ouvre, un convive la rejoint à l\'ouverture', (tester) async {
    final serveur = _TableDuServeur();
    await _ouvrirLaTable(tester, serveur);
    await tester.tap(find.widgetWithText(ActionChip, 'Caro'));
    await tester.pumpAndSettle();
    expect(serveur.inscrits, isNot(contains('Caro')), reason: 'pas encore de table au serveur');

    serveur.ouverture.complete(TableOuverte(sessionId: 's1', code: 'ABC123', expireLe: DateTime(2100)));
    await tester.pumpAndSettle();
    expect(serveur.inscrits, contains('Caro'));
  });

  testWidgets('un invité retiré par l\'hôte ne revient pas au sondage suivant ; un convive d\'ici n\'est pas remplacé par son écho', (tester) async {
    final serveur = _TableDuServeur()
      ..distants = [
        const GuestProfile(id: 'd_marie', name: 'Marie', favoriteTypes: ['Rouge'], archetype: 'Curieux & Éclectique'),
        // L'écho de Caro au serveur : s'il remplaçait la place donnée par l'hôte, l'écran le dirait.
        const GuestProfile(id: 'd_caro', name: 'Caro', favoriteTypes: ['Rouge'], archetype: 'Écho du serveur'),
      ];
    await _ouvrirLaTable(tester, serveur);
    await tester.tap(find.widgetWithText(ActionChip, 'Caro'));
    await tester.pumpAndSettle();
    serveur.ouverture.complete(TableOuverte(sessionId: 's1', code: 'ABC123', expireLe: DateTime(2100)));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(_place('Marie'), findsOneWidget);
    expect(_place('Caro'), findsOneWidget, reason: 'Caro reste une seule place, celle que l\'hôte a donnée');
    expect(find.textContaining('Écho du serveur'), findsNothing);

    // L'hôte touche la ligne de Marie, puis « Retirer de la table ».
    await tester.tap(_place('Marie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retirer de la table'));
    await tester.pumpAndSettle();
    expect(_place('Marie'), findsNothing);
    expect(serveur.retires, ['Marie'], reason: 'sa place part aussi du serveur, pour tous les téléphones');
    serveur.distants.add(const GuestProfile(id: 'd_marie', name: 'Marie', favoriteTypes: ['Rouge'], archetype: 'Curieux & Éclectique'));

    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(_place('Marie'), findsNothing, reason: 'le sondage ne rassoit pas une invitée retirée');
    expect(serveur.inscrits.where((n) => n == 'Marie'), isEmpty);
  });

  group('La table en quatre temps (maquette validée le 02/12)', () {
    TableOuverte table() => TableOuverte(sessionId: 's1', code: 'ABC123', expireLe: DateTime(2100));

    testWidgets('hôte seul : « Inviter » en haut ; dès le deuxième convive, le choix de la table en haut', (tester) async {
      final serveur = _TableDuServeur();
      await _ouvrirLaTable(tester, serveur);
      serveur.ouverture.complete(table());
      await tester.pumpAndSettle();
      expect(find.text('Inviter à la table'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Inviter à la table')).dy, lessThan(tester.getTopLeft(find.text('Le choix de la table')).dy));

      await tester.tap(find.widgetWithText(ActionChip, 'Caro'));
      await tester.pumpAndSettle();
      expect(find.text('Inviter à la table'), findsNothing, reason: 'à deux, l\'invitation passe dans « + Inviter »');
      expect(tester.getTopLeft(find.text('Le choix de la table')).dy, lessThan(tester.getTopLeft(find.text('À table (2)')).dy));
    });

    testWidgets('un convive arrive : bandeau, badge « Nouveau », puis tout s\'apaise', (tester) async {
      final serveur = _TableDuServeur();
      await _ouvrirLaTable(tester, serveur);
      serveur.ouverture.complete(table());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 7)); // premier sondage : la table est vide
      await tester.pumpAndSettle();
      serveur.distants = [const GuestProfile(id: 'd_arthur', name: 'Arthur', favoriteTypes: ['Rouge'], archetype: 'Grands Rouges Puissants')];
      // Le prochain sondage (toutes les six secondes) l'assoit.
      for (var i = 0; i < 16 && find.text('Arthur vient d\'arriver à table').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Arthur vient d\'arriver à table'), findsOneWidget);
      expect(find.text('Nouveau'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Arthur vient d\'arriver à table'), findsNothing);
      expect(find.text('Nouveau'), findsNothing);
      expect(_place('Arthur'), findsOneWidget);
    });

    testWidgets('« On prend celle-ci » : « Ce soir, on boit » et « Noter ce vin »', (tester) async {
      final serveur = _TableDuServeur();
      await _ouvrirLaTable(tester, serveur);
      serveur.ouverture.complete(table());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, 'Caro'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('prendre-le-choix')));
      await tester.pumpAndSettle();
      expect(find.text('Ce soir, on boit'), findsOneWidget);
      expect(find.text('Noter ce vin'), findsOneWidget);
      expect(find.text('Le choix de la table'), findsNothing);
    });

    testWidgets('fermer puis rouvrir la feuille garde la même table, sans nouveau code', (tester) async {
      final serveur = _TableDuServeur();
      await _ouvrirLaTable(tester, serveur);
      serveur.ouverture.complete(table());
      await tester.pumpAndSettle();
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('ailleurs'))));
      await _ouvrirLaTable(tester, serveur);
      await tester.pumpAndSettle();
      expect(serveur.ouvertures, 1);
      expect(find.text('Table ABC123'), findsOneWidget);
    });

    testWidgets('rouvrir après « On prend celle-ci » : « Ce soir, on boit » revient, le plat de l\'hôte reste', (tester) async {
      final serveur = _TableDuServeur();
      await _ouvrirLaTable(tester, serveur);
      serveur.ouverture.complete(table());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, 'Caro'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('prendre-le-choix')));
      await tester.pumpAndSettle();
      // Sa place au serveur porte son plat (dit avant de fermer).
      serveur.distants = [const GuestProfile(id: 'h', name: 'Moi', plat: 'poisson')];
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('ailleurs'))));
      await _ouvrirLaTable(tester, serveur);
      await tester.pumpAndSettle();
      expect(serveur.ouvertures, 1);
      expect(find.text('Ce soir, on boit'), findsOneWidget, reason: 'le choix se relit au serveur');
      expect(serveur.places['Moi']?.plat, 'poisson', reason: 'la place neuve de l\'hôte garde son plat');
    });

    testWidgets('03/12 : rouvrir une table, l\'hôte n\'y est qu\'une fois (pas « Moi » + son écho du serveur)', (tester) async {
      final serveur = _TableDuServeur();
      await _ouvrirLaTable(tester, serveur);
      serveur.ouverture.complete(table());
      await tester.pumpAndSettle();
      // Au serveur, sa place porte son prénom (ici « Moi », sans compte dans l'essai) et son plat.
      serveur.distants = [const GuestProfile(id: 'h', name: 'Moi', plat: 'poisson')];
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('ailleurs'))));
      await _ouvrirLaTable(tester, serveur);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('À table (1)'), findsOneWidget, reason: 'l\'hôte compte une fois, dès la première lecture');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('03/12 : seul à table mais la bouteille prise, « Inviter » reste actif', (tester) async {
      final serveur = _TableDuServeur();
      await _ouvrirLaTable(tester, serveur);
      serveur.ouverture.complete(table());
      await tester.pumpAndSettle();
      serveur.choix = [VinChoisi.depuisLaCarte(_carte.wines.first)];
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('ailleurs'))));
      await _ouvrirLaTable(tester, serveur);
      await tester.pumpAndSettle();
      expect(find.text('Ce soir, on boit'), findsOneWidget);
      expect(find.text('Inviter'), findsWidgets, reason: 'la bouteille est prise : on peut encore inviter des amis à la noter');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('rien de neuf à la table : pas de republication toutes les six secondes', (tester) async {
      final serveur = _TableDuServeur();
      await _ouvrirLaTable(tester, serveur);
      serveur.ouverture.complete(table());
      serveur.distants = [const GuestProfile(id: 'd', name: 'Arthur', favoriteTypes: ['Rouge'])];
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      final avant = serveur.publications;
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 6));
      }
      expect(serveur.publications, avant);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Au débouchage, les convives de la table', () {
    const profils = [
      TasteProfile(id: 'moi', name: 'Moi', isPrimary: true),
      TasteProfile(id: 'papa', name: 'Papa'),
    ];
    test('cochés d\'office quand ils sont un profil ou un ami, sous le nom affiché', () {
      expect(ConvivesDeLaTable.coches(['papa', ' CARO ', 'Convive 3'], profils, const [_caro]), {'Papa', 'Caro'});
    });
    test('les autres proposés, une fois chacun, dans l\'ordre de la table', () {
      expect(ConvivesDeLaTable.sansFiche(['Convive 3', 'Papa', 'Marie', 'convive 3', ' ', 'Caro'], profils, const [_caro]),
          ['Convive 3', 'Marie']);
    });
    test('l\'hôte lui-même (le profil principal) n\'est ni coché ni proposé', () {
      expect(ConvivesDeLaTable.coches(['Moi'], profils, const []), isEmpty);
      expect(ConvivesDeLaTable.sansFiche(['Moi'], profils, const []), isEmpty);
    });
  });
}
