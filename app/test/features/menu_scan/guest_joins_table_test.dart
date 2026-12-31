import 'package:chatmelier/features/auth/data/auth_repository.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/journal/data/degustation_rapide.dart';
import 'package:chatmelier/features/menu_scan/domain/fin_de_soiree.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_table_matcher_engine.dart';
import 'package:chatmelier/features/menu_scan/data/menu_table_session_manager.dart';
import 'package:chatmelier/features/menu_scan/data/table_session_service.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/menu_table_consensus_guest_screen.dart';
import 'package:chatmelier/features/menu_scan/presentation/palais_express.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../../helpers/noter.dart';

final _carte = ScannedMenu(
  id: 'carte',
  restaurantName: 'The Kitchin',
  scannedAt: DateTime(2026, 9, 23),
  pagePhotoPaths: const [],
  wines: const [
    MenuWine(id: '1', name: 'Barolo', producer: 'Vietti', wineType: 'red'),
    MenuWine(id: '2', name: 'Chablis', producer: 'Fèvre', wineType: 'white'),
  ],
);

/// La table côté serveur : l'hôte y est assis, avec son vrai palais.
class _FausseTable extends Fake implements TableSessionService {
  final arrivees = <(String, String)>[];
  final profils = <GuestProfile?>[];
  List<GuestProfile> aTable = const [
    GuestProfile(id: 'hote', name: 'Flavien', favoriteTypes: ['Rouge']),
  ];

  @override
  Future<TableRejointe> rejoindre({required String code, required String nom, GuestProfile? profil}) async {
    arrivees.add((code, nom));
    profils.add(profil);
    aTable = [
      for (final g in aTable)
        if (g.name != nom) g,
      GuestProfile.fromJson(nom, {...?profil?.toJson(), 'name': nom}),
    ];
    return TableRejointe(sessionId: 'session', menu: _carte, expireLe: DateTime(2030));
  }

  @override
  Future<List<GuestProfile>> convives(String code) async => aTable;

  int lectures = 0;

  @override
  Future<List<GuestProfile>?> lireConvives(String code) async {
    lectures++;
    return aTable;
  }

  /// Ce que l'hôte a indiqué avoir commandé (E2), et le résultat qu'il a publié.
  List<VinChoisi> choix = const [];
  Map<String, dynamic>? resultat;

  @override
  Future<EtatDeTable?> lireEtat(String code) async => EtatDeTable(choix: choix, resultat: resultat);
}

/// Le palais Chatmelier de l'appareil : douze dégustations, un goût des rouges charpentés.
class _PalaisDeLAppareil extends Fake implements TasteProfileService {
  final TasteProfile? palais;
  _PalaisDeLAppareil(this.palais);

  @override
  Future<TasteProfile> getPrimaryProfile() async => palais ?? const TasteProfile(id: 'vide', name: 'Moi');
}

/// La dégustation rapide, sans base : on garde ce qui aurait été enregistré.
class _FausseDegustation extends Fake implements DegustationRapide {
  VinBuDehors? recu;
  final corrigees = <(String, double?)>[];

  @override
  Future<void> renoter(String tastingId, VinBuDehors v) async => corrigees.add((tastingId, v.note));

  @override
  Future<({String id, String wineId, bool enLigne})> enregistrer(VinBuDehors v) async {
    recu = v;
    return (id: 'degustation', wineId: 'vin', enLigne: true);
  }
}

class _FauxCompte extends Fake implements AuthRepository {
  @override
  Future<User?> assurerUneSession() async => null;

  // Pas de session : l'écran ne propose pas de garder la soirée.
  @override
  bool get aUneSession => false;

  @override
  bool get estAnonyme => false;
}

void main() {
  test('le QR porte le code de la table côté serveur', () {
    final url = MenuTableSessionManager.buildQrUrl(sessionId: 'table-1', menu: _carte, code: 'kyz3yz');
    expect(Uri.parse(url).queryParameters['t'], 'KYZ3YZ');
    // Jamais `code` : sur le web, Supabase le prendrait pour un retour de connexion OAuth.
    expect(Uri.parse(url).queryParameters.containsKey('code'), isFalse);
  });

  testWidgets('l\'invité arrivé par le QR rejoint vraiment la table (Caro, 23/09)', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final table = _FausseTable();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(table),
        authRepositoryProvider.overrideWithValue(_FauxCompte()),
      ],
      child: MaterialApp(
        home: MenuTableConsensusGuestScreen(codeTable: 'kyz3yz', prechargedMenu: _carte),
      ),
    ));
    await tester.pumpAndSettle();

    // Le premier sondage remplace l'hôte générique par l'hôte réel.
    expect(find.textContaining('Flavien'), findsWidgets);
    expect(find.textContaining('Hôte de la table'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'Caro');
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    final valider = find.byIcon(Icons.group_add_rounded);
    await tester.ensureVisible(valider);
    await tester.tap(valider);
    await tester.pumpAndSettle();

    expect(table.arrivees, [('KYZ3YZ', 'Caro')]);
    expect(find.textContaining('Caro'), findsWidgets);
  });

  testWidgets('deux invités du même nom ne se confondent pas à table', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final table = _FausseTable()
      ..aTable = const [
        GuestProfile(id: 'hote', name: 'Flavien'),
        // Un invité a gardé le prénom proposé ; l'écran est en anglais, le prénom proposé
        // est donc « Guest » (il suit la langue depuis le 29/09).
        GuestProfile(id: 'invite', name: 'Guest'),
      ];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(table),
        authRepositoryProvider.overrideWithValue(_FauxCompte()),
      ],
      child: MaterialApp(
        home: MenuTableConsensusGuestScreen(codeTable: 'KYZ3YZ', prechargedMenu: _carte),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    final valider = find.byIcon(Icons.group_add_rounded);
    await tester.ensureVisible(valider);
    await tester.tap(valider); // le champ garde « Guest », déjà pris
    await tester.pumpAndSettle();

    expect(table.arrivees.single.$2, 'Guest (2)');
  });

  /// Assis, ses goûts et son plat s'ouvrent en touchant sa propre ligne (maquette du 02/12).
  Future<void> maPlace(WidgetTester tester) async {
    final ligne = find.textContaining('(you)');
    await tester.ensureVisible(ligne);
    await tester.tap(ligne);
    await tester.pumpAndSettle();
    expect(find.text('My tastes and my dish'), findsOneWidget);
  }

  Future<_FausseTable> ouvrir(WidgetTester tester, {TasteProfile? palais}) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final table = _FausseTable();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(table),
        authRepositoryProvider.overrideWithValue(_FauxCompte()),
        tasteProfileServiceProvider.overrideWithValue(_PalaisDeLAppareil(palais)),
      ],
      child: MaterialApp(
        home: MenuTableConsensusGuestScreen(codeTable: 'KYZ3YZ', prechargedMenu: _carte),
      ),
    ));
    await tester.pumpAndSettle();
    return table;
  }

  testWidgets('« Juste mon prénom » : assis à table, sans préférences transmises', (tester) async {
    final table = await ouvrir(tester);
    await tester.enterText(find.byType(TextField).first, 'Paul');
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    final refus = find.textContaining('Just my name');
    await tester.ensureVisible(refus);
    await tester.tap(refus);
    await tester.pumpAndSettle();

    expect(table.arrivees.single, ('KYZ3YZ', 'Paul'));
    expect(table.profils.single!.sansPreferences, isTrue);
    await maPlace(tester);
    expect(find.textContaining('You joined without preferences'), findsOneWidget);
  });

  testWidgets('son plat part avec sa place, et le changer assis la met à jour (R4)', (tester) async {
    final table = await ouvrir(tester);
    await tester.enterText(find.byType(TextField).first, 'Aude');
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(find.textContaining('What you\'re eating'), findsOneWidget);
    final poisson = find.text('🐟 Fish & Shellfish');
    await tester.ensureVisible(poisson);
    await tester.tap(poisson);
    await tester.pumpAndSettle();
    final refus = find.textContaining('Just my name');
    await tester.ensureVisible(refus);
    await tester.tap(refus);
    await tester.pumpAndSettle();

    expect(table.profils.single!.plat, 'poisson');
    expect(table.profils.single!.sansPreferences, isTrue);

    // Assise : elle change d'avis (sa ligne, puis le plat), sa place repart avec la volaille.
    await maPlace(tester);
    final volaille = find.text('🍗 Poultry');
    await tester.ensureVisible(volaille);
    await tester.tap(volaille);
    await tester.pumpAndSettle();
    expect(table.profils.last!.plat, 'volaille');
    expect(table.arrivees.last, ('KYZ3YZ', 'Aude'));
  });

  testWidgets('sans vin ce soir, pas de plat transmis', (tester) async {
    final table = await ouvrir(tester);
    await tester.enterText(find.byType(TextField).first, 'Marc');
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    final viande = find.text('🥩 Red Meat');
    await tester.ensureVisible(viande);
    await tester.tap(viande);
    await tester.pumpAndSettle();
    final sansBoire = find.text('I\'m not drinking tonight');
    await tester.ensureVisible(sansBoire);
    await tester.tap(sansBoire);
    await tester.pumpAndSettle();

    expect(table.profils.single!.neBoitPas, isTrue);
    expect(table.profils.single!.plat, isNull);
    expect(find.textContaining('What you\'re eating'), findsNothing);
  });

  testWidgets('« Je ne bois pas ce soir » : assis à table, sans voter (V2.3 · E3)', (tester) async {
    final table = await ouvrir(tester);
    await tester.enterText(find.byType(TextField).first, 'Léa');
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    final sansBoire = find.text('I\'m not drinking tonight');
    await tester.ensureVisible(sansBoire);
    await tester.tap(sansBoire);
    await tester.pumpAndSettle();

    expect(table.arrivees.single, ('KYZ3YZ', 'Léa'));
    expect(table.profils.single!.neBoitPas, isTrue);
    expect(find.text('Not drinking tonight'), findsOneWidget, reason: 'sa ligne le dit à toute la table');
    await maPlace(tester);
    expect(find.textContaining('without drinking tonight'), findsOneWidget);

    // Il change d'avis : il reprend le vin, sans tout redécrire.
    await tester.tap(find.byKey(const ValueKey('ne-boit-pas')));
    await tester.pumpAndSettle();
    expect(table.profils.last!.neBoitPas, isFalse);
    expect(find.text('Not drinking tonight'), findsNothing);
  });

  testWidgets('fin de soirée : l\'hôte a choisi, l\'invité le note d\'un geste (V2.3 · E2)', (tester) async {
    Langue.code = 'en';
    addTearDown(() => Langue.code = 'fr');
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final table = _FausseTable()
      ..choix = const [VinChoisi(cle: 'barolo', nom: 'Barolo', producteur: 'Vietti', millesime: 2019)];
    final degustation = _FausseDegustation();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(table),
        authRepositoryProvider.overrideWithValue(_FauxCompte()),
        tasteProfileServiceProvider.overrideWithValue(_PalaisDeLAppareil(null)),
        degustationRapideProvider.overrideWithValue(degustation),
      ],
      child: MaterialApp(
        home: MenuTableConsensusGuestScreen(codeTable: 'KYZ3YZ', prechargedMenu: _carte),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Paul');
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    final refus = find.textContaining('Just my name');
    await tester.ensureVisible(refus);
    await tester.tap(refus);
    await tester.pumpAndSettle();

    expect(find.text('Tonight we drink'), findsOneWidget);
    expect(find.text('Barolo 2019'), findsOneWidget);
    expect(find.text('Change our mind'), findsNothing, reason: 'seul l\'hôte revient sur le choix');
    final noter = find.text('Rate this wine');
    await tester.ensureVisible(noter);
    await tester.tap(noter);
    await tester.pumpAndSettle();
    await noterAuCurseur(tester, 8);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final recu = degustation.recu!;
    expect(recu.nom, 'Barolo');
    expect(recu.millesime, 2019);
    expect(recu.note, 8.0);
    expect(recu.lieu, 'The Kitchin');
    expect(recu.convives, ['Flavien'], reason: 'les autres convives, pas soi-même');
    expect(recu.convivesApprennent, isFalse, reason: 'chacun note sur son propre téléphone');
    expect(find.text('Rated 8/10'), findsOneWidget);

    // Le même bouton change la note : la même dégustation, pas une seconde (31/12).
    await tester.tap(find.text('Rated 8/10'));
    await tester.pumpAndSettle();
    await noterAuCurseur(tester, 7.5);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(degustation.corrigees, [('degustation', 7.5)]);
    expect(find.text('Rated 7.5/10'), findsOneWidget);
  });

  testWidgets('« Oui, j\'ai un compte » : le palais Chatmelier de l\'appareil part à table', (tester) async {
    final table = await ouvrir(tester, palais: const TasteProfile(
      id: 'moi',
      name: 'Moi',
      questionnairesCompleted: 12,
      favoriteTypes: ['Rouge'],
    ));
    await tester.enterText(find.byType(TextField).first, 'Caro');
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();

    expect(find.textContaining('12 tastings'), findsOneWidget);
    await tester.tap(find.text('Join with my palate'));
    await tester.pumpAndSettle();

    expect(table.arrivees.single, ('KYZ3YZ', 'Caro'));
    expect(table.profils.single!.favoriteTypes, ['Rouge']);
    expect(table.profils.single!.sansPreferences, isFalse);
  });

  // Caro, 24/10, connectée, par le lien d'une table : « on me demande si j'ai un compte », « à quoi
  // correspond la carte de mon palais », « cette zone doit disparaître ».
  testWidgets('connecté : on ne demande pas s\'il a un compte ; assis avec son palais, plus rien à décrire', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final table = _FausseTable();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(table),
        authRepositoryProvider.overrideWithValue(_FauxCompte()),
        currentUserProvider.overrideWithValue(const User(
            id: 'u-caro', appMetadata: {}, userMetadata: {'display_name': 'Caro'}, aud: 'authenticated', createdAt: '2026-09-01T00:00:00Z')),
        tasteProfileServiceProvider.overrideWithValue(_PalaisDeLAppareil(
            const TasteProfile(id: 'moi', name: 'Moi', questionnairesCompleted: 12, favoriteTypes: ['Rouge']))),
      ],
      child: MaterialApp(home: MenuTableConsensusGuestScreen(codeTable: 'KYZ3YZ', prechargedMenu: _carte)),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Do you have a Chatmelier account'), findsNothing);
    expect(find.textContaining('12 tastings'), findsOneWidget);
    expect(find.textContaining('the higher the curve, the more you like it'), findsOneWidget, reason: 'le dessin dit ce qu\'il montre');

    final rejoindre = find.text('Join with my palate');
    await tester.ensureVisible(rejoindre);
    await tester.tap(rejoindre);
    await tester.pumpAndSettle();
    expect(table.arrivees.single, ('KYZ3YZ', 'Caro'));
    expect(find.byType(PalaisExpress), findsNothing);
    await maPlace(tester);
    expect(find.textContaining('You\'re at the table with your palate, Caro'), findsOneWidget);
    expect(find.textContaining('What you\'re eating'), findsOneWidget, reason: 'le plat, lui, change d\'un soir à l\'autre');

    // Une autre envie ce soir : la zone revient à la demande.
    final autres = find.text('Different cravings tonight?');
    await tester.ensureVisible(autres);
    await tester.tap(autres);
    await tester.pumpAndSettle();
    expect(find.byType(PalaisExpress), findsOneWidget);
  });

  testWidgets('pas de palais sur l\'appareil : on le dit, et les curseurs s\'ouvrent', (tester) async {
    await ouvrir(tester);
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No Chatmelier palate on this device'), findsOneWidget);
    // Cinq curseurs en mots simples (V2.6) : sec ou doux, rond ou vif, léger ou puissant,
    // tanins souples ou fermes, sans bois ou boisé.
    expect(find.byType(Slider), findsNWidgets(5));
    expect(find.text('Dry'), findsOneWidget);
    expect(find.text('Sweet'), findsOneWidget);
  });

  testWidgets('mettre à jour ses goûts ne renomme pas l\'invité', (tester) async {
    final table = await ouvrir(tester);
    await tester.enterText(find.byType(TextField).first, 'Caro');
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    final valider = find.byIcon(Icons.group_add_rounded);
    await tester.ensureVisible(valider);
    await tester.tap(valider);
    await tester.pumpAndSettle();

    await maPlace(tester);
    final maj = find.text('Update my preferences');
    await tester.ensureVisible(maj);
    await tester.tap(maj);
    await tester.pumpAndSettle();

    expect(table.arrivees.map((a) => a.$2), ['Caro', 'Caro']);
    expect(find.text('My tastes and my dish'), findsNothing, reason: 'valider referme la feuille');
  });

  group('La table en quatre temps, côté invité (maquette validée le 02/12)', () {
    Future<_FausseTable> assis(WidgetTester tester, _FausseTable table) async {
      Langue.code = 'en';
      addTearDown(() => Langue.code = 'fr');
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          tableSessionServiceProvider.overrideWithValue(table),
          authRepositoryProvider.overrideWithValue(_FauxCompte()),
          tasteProfileServiceProvider.overrideWithValue(_PalaisDeLAppareil(null)),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MenuTableConsensusGuestScreen(codeTable: 'KYZ3YZ', prechargedMenu: _carte, dejaAssis: true, nomAssis: 'Paul'),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return table;
    }

    testWidgets('le chiffre est celui que l\'hôte a publié, et seul l\'hôte prend la bouteille', (tester) async {
      final table = _FausseTable()
        ..aTable = const [
          GuestProfile(id: 'hote', name: 'Flavien', favoriteTypes: ['Rouge']),
          GuestProfile(id: 'paul', name: 'Paul', favoriteTypes: ['Blanc']),
        ]
        ..resultat = {
          'version': 1,
          'podium': [
            {
              'cle': 'inconnue',
              'nom': 'Barolo',
              'millesime': 2019,
              'couleur': 'red',
              'prix': '90 £',
              'accord': 87,
              'raison': 'Raison de l\'hôte',
              'raisons': {'en': 'The host\'s reason'},
              'scores': {'Flavien': 91, 'Paul': 72},
            },
            {'cle': 'autre', 'nom': 'Chablis', 'accord': 64, 'raison': 'Plus vif.'},
          ],
        };
      await assis(tester, table);

      expect(find.text('The table\'s choice'), findsOneWidget);
      expect(find.text('Barolo 2019'), findsOneWidget);
      expect(find.text('87% match'), findsOneWidget, reason: 'le chiffre publié, pas un recalcul');
      expect(find.text('The host\'s reason'), findsOneWidget, reason: 'la raison, dans la langue de l\'invité');
      expect(find.text('Flavien 91'), findsOneWidget);
      expect(find.text('Paul 72'), findsOneWidget);
      expect(find.text('Other choices (1)'), findsOneWidget);
      expect(find.byKey(const ValueKey('prendre-le-choix')), findsNothing);
      expect(find.textContaining('The host confirms the bottle'), findsOneWidget);
      expect(find.text('At the table (2)'), findsOneWidget);
      expect(find.text('Paul (you)'), findsOneWidget);
      expect(find.text('Live'), findsOneWidget, reason: 'la pastille « En direct » dans la barre');
    });

    testWidgets('« Actualiser » relit la table sur le serveur', (tester) async {
      final table = await assis(tester, _FausseTable());
      final avant = table.lectures;
      await tester.tap(find.byKey(const ValueKey('actualiser')));
      await tester.pump();
      expect(table.lectures, avant + 1);
    });

    testWidgets('un convive arrive : bandeau, badge « New », puis tout s\'apaise', (tester) async {
      final table = await assis(tester, _FausseTable());
      expect(find.textContaining('just joined'), findsNothing, reason: 'ceux qui étaient là n\'arrivent pas');
      table.aTable = [...table.aTable, const GuestProfile(id: 'arthur', name: 'Arthur', favoriteTypes: ['Rouge'])];
      for (var i = 0; i < 16 && find.text('Arthur just joined the table').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Arthur just joined the table'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('just joined'), findsNothing);
      expect(find.text('New'), findsNothing);
      // Le sondage continue : on arrête l'écran proprement.
      await tester.pumpWidget(const SizedBox());
    });
  });

  test('un convive sans préférences ne change pas le classement de la table', () {
    const flavien = GuestProfile(id: 'f', name: 'Flavien', favoriteTypes: ['Rouge']);
    const paul = GuestProfile(id: 'p', name: 'Paul', sansPreferences: true);
    final seul = MenuTableMatcherEngine.rankTop3WinesForTable(menuWines: _carte.wines, guests: [flavien]);
    final aDeux = MenuTableMatcherEngine.rankTop3WinesForTable(menuWines: _carte.wines, guests: [flavien, paul]);
    expect(aDeux.map((r) => r.menuWine.name), seul.map((r) => r.menuWine.name));
    expect(aDeux.map((r) => r.harmonyScore), seul.map((r) => r.harmonyScore));
    for (final r in aDeux) {
      expect(r.consensusRationale, isNot(contains('Paul')));
    }
  });
}
