import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/journal/data/degustation_rapide.dart';
import 'package:chatmelier/features/menu_scan/data/table_session_service.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/menu_table_consensus_guest_screen.dart';
import 'package:chatmelier/features/menu_scan/presentation/comptoir_screen.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/noter.dart';

const _morgon = MenuWine(
  id: 'm',
  name: 'Morgon',
  producer: 'Foillard',
  vintage: 2022,
  wineType: 'red',
  glassPrices: [MenuWineGlassPrice(format: 'verre', price: 9)],
);
const _muscadet = MenuWine(
  id: 'u',
  name: 'Muscadet',
  producer: 'L\'Écu',
  vintage: 2023,
  wineType: 'white',
  glassPrices: [MenuWineGlassPrice(format: '12cl', price: 7)],
);
final _ardoise = ScannedMenu(
  id: 'ardoise',
  restaurantName: 'Le Bar à Vins',
  scannedAt: DateTime(2026, 10, 2),
  pagePhotoPaths: const [],
  wines: const [_morgon, _muscadet],
  currency: 'EUR',
  ardoise: true,
);

/// Le comptoir côté serveur : Paul y a déjà noté le Morgon.
class _FauxComptoir extends Fake implements TableSessionService {
  final profils = <GuestProfile?>[];
  List<GuestProfile> aTable = [
    GuestProfile(id: 'Paul', name: 'Paul', verres: {_morgon.cacheKey: 9.5}),
  ];

  int ouvertures = 0;

  @override
  Future<TableOuverte> ouvrir({required String restaurantName, required ScannedMenu menu}) async {
    ouvertures++;
    return TableOuverte(sessionId: 'session', code: 'BAR123', expireLe: DateTime(2030));
  }

  @override
  Future<TableRejointe> rejoindre({required String code, required String nom, GuestProfile? profil}) async {
    profils.add(profil);
    aTable = [
      for (final g in aTable)
        if (g.name != nom) g,
      GuestProfile.fromJson(nom, {...?profil?.toJson(), 'name': nom}),
    ];
    return TableRejointe(sessionId: 'session', menu: _ardoise, expireLe: DateTime(2030));
  }

  @override
  Future<List<GuestProfile>?> lireConvives(String code) async => aTable;
}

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

/// Le comptoir à plusieurs (V2.3 · J4), vu par celui qui l'ouvre.
void main() {
  setUp(() {
    Langue.code = 'fr';
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('ouvrir le comptoir, noter un verre d\'un geste, et voir qui a aimé quoi', (tester) async {
    tester.view.physicalSize = const Size(1600, 3600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final comptoir = _FauxComptoir();
    final degustation = _FausseDegustation();

    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(comptoir),
        degustationRapideProvider.overrideWithValue(degustation),
        tasteProfilesListProvider.overrideWith((ref) async => const [TasteProfile(id: 'moi', name: 'Léa', isPrimary: true)]),
        currentUserProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ComptoirScreen(ardoise: _ardoise),
      ),
    ));
    await tester.pumpAndSettle();

    // Le comptoir est ouvert, l'hôte s'y est assis sous son prénom.
    expect(find.textContaining('BAR123'), findsWidgets);
    expect(comptoir.profils.single?.name, 'Léa');
    expect(find.text('Paul 9,5'), findsOneWidget, reason: 'la note de Paul est visible sur le Morgon');

    // Noter le Morgon d'un geste.
    await tester.tap(find.text('Le noter d\'un geste').first);
    await tester.pumpAndSettle();
    await noterAuCurseur(tester, 8);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(degustation.recu?.nom, 'Morgon', reason: 'la note entre au journal');
    expect(degustation.recu?.lieu, 'Le Bar à Vins');
    expect(comptoir.profils.last?.verres, {_morgon.cacheKey: 8.0}, reason: 'et part au comptoir avec le profil');
    expect(find.text('Qui a aimé quoi'), findsOneWidget);
    expect(find.text('Le préféré du comptoir : Morgon 2022 (Paul 9,5 · Léa 8).'), findsOneWidget);

    // Changer d'avis corrige la même dégustation : le Morgon n'est pas deux fois au journal (31/12).
    degustation.recu = null;
    await tester.tap(find.text('8 / 10 · changer'));
    await tester.pumpAndSettle();
    expect(find.text('8 / 10'), findsOneWidget, reason: 'la feuille part de la note donnée');
    await noterAuCurseur(tester, 6);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(degustation.recu, isNull);
    expect(degustation.corrigees, [('degustation', 6.0)]);
    expect(comptoir.profils.last?.verres, {_morgon.cacheKey: 6.0});
    expect(find.text('6 / 10 · changer'), findsOneWidget);
  });

  testWidgets('rejoindre le comptoir d\'un ami : on s\'y assoit sous son prénom, sans en ouvrir un autre', (tester) async {
    tester.view.physicalSize = const Size(1600, 3600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final comptoir = _FauxComptoir();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(comptoir),
        degustationRapideProvider.overrideWithValue(_FausseDegustation()),
        tasteProfilesListProvider.overrideWith((ref) async => const [TasteProfile(id: 'moi', name: 'Moi', isPrimary: true)]),
        currentUserProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ComptoirScreen(ardoise: _ardoise, codeExistant: 'KYZ3YZ', nomAssis: 'Caro'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(comptoir.ouvertures, 0, reason: 'le comptoir existe déjà');
    expect(comptoir.profils.single?.name, 'Caro');
    expect(find.textContaining('KYZ3YZ'), findsWidgets);
    expect(find.text('Paul 9,5'), findsOneWidget);
  });

  Future<_FauxComptoir> monterLeComptoir(WidgetTester tester, {required _FauxComptoir comptoir, String? nomAssis}) async {
    tester.view.physicalSize = const Size(1600, 3600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(comptoir),
        degustationRapideProvider.overrideWithValue(_FausseDegustation()),
        tasteProfilesListProvider.overrideWith((ref) async => const [TasteProfile(id: 'moi', name: 'Moi', isPrimary: true)]),
        currentUserProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ComptoirScreen(ardoise: _ardoise, codeExistant: 'KYZ3YZ', nomAssis: nomAssis),
      ),
    ));
    await tester.pumpAndSettle();
    return comptoir;
  }

  testWidgets('03/12 : revenir au comptoir garde ses verres notés et « Je ne bois pas »', (tester) async {
    final comptoir = _FauxComptoir()
      ..aTable = [
        GuestProfile(id: 'Paul', name: 'Paul', verres: {_morgon.cacheKey: 9.5}),
        GuestProfile(id: 'Moi', name: 'Moi', neBoitPas: true, verres: {_muscadet.cacheKey: 6.5}),
      ];
    await monterLeComptoir(tester, comptoir: comptoir);
    final renvoye = comptoir.profils.single!;
    expect(renvoye.verres[_muscadet.cacheKey], 6.5, reason: 'la note du Muscadet ne s\'efface pas');
    expect(renvoye.neBoitPas, isTrue);
  });

  testWidgets('03/12 : déjà assis par « Rejoindre une table » ou un lien, on ne se rassoit pas une seconde fois', (tester) async {
    final comptoir = _FauxComptoir()
      ..aTable = [
        GuestProfile(id: 'Paul', name: 'Paul', verres: {_morgon.cacheKey: 9.5}),
        GuestProfile(id: 'Caro', name: 'Caro', neBoitPas: true, verres: {_muscadet.cacheKey: 8}),
      ];
    await monterLeComptoir(tester, comptoir: comptoir, nomAssis: 'Caro');
    expect(comptoir.profils, isEmpty, reason: 'un seul rejoindre(), celui de la feuille');
    expect(comptoir.aTable.firstWhere((g) => g.name == 'Caro').neBoitPas, isTrue);
  });

  testWidgets('l\'invité qui a l\'app, assis devant une ardoise, arrive au comptoir (comme sur la page web)', (tester) async {
    tester.view.physicalSize = const Size(1600, 3600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final comptoir = _FauxComptoir();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(comptoir),
        degustationRapideProvider.overrideWithValue(_FausseDegustation()),
        tasteProfilesListProvider.overrideWith((ref) async => const [TasteProfile(id: 'moi', name: 'Moi', isPrimary: true)]),
        currentUserProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MenuTableConsensusGuestScreen(prechargedMenu: _ardoise, codeTable: 'KYZ3YZ', dejaAssis: true, nomAssis: 'Caro'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(ComptoirScreen), findsOneWidget);
    expect(comptoir.ouvertures, 0);
    expect(comptoir.profils.last?.name, 'Caro');
  });

  testWidgets('03/12 : une ardoise ouverte par lien, prénom vide — un seul rejoindre(), les verres déjà notés restent', (tester) async {
    tester.view.physicalSize = const Size(1600, 3600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final comptoir = _FauxComptoir()
      ..aTable = [
        GuestProfile(id: 'Paul', name: 'Paul', verres: {_morgon.cacheKey: 9.5}),
        // Sa place d'avant (revenu par le lien) : sous le prénom par défaut, avec une note.
        GuestProfile(id: 'Convive', name: 'Convive', verres: {_muscadet.cacheKey: 6.5}),
      ];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(comptoir),
        degustationRapideProvider.overrideWithValue(_FausseDegustation()),
        tasteProfilesListProvider.overrideWith((ref) async => const [TasteProfile(id: 'moi', name: 'Moi', isPrimary: true)]),
        currentUserProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MenuTableConsensusGuestScreen(prechargedMenu: _ardoise, codeTable: 'KYZ3YZ'),
      ),
    ));
    await tester.pumpAndSettle();
    // « Vous avez un compte Chatmelier ? » — non : le profilage express, puis « Juste mon prénom ».
    await tester.tap(find.text('Non'));
    await tester.pumpAndSettle();
    final juste = find.textContaining('Juste mon prénom').evaluate().isNotEmpty
        ? find.textContaining('Juste mon prénom')
        : find.text('Rejoindre la table');
    await tester.ensureVisible(juste.first);
    await tester.pumpAndSettle();
    await tester.tap(juste.first);
    await tester.pumpAndSettle();
    expect(find.byType(ComptoirScreen), findsOneWidget);
    expect(comptoir.profils, hasLength(1), reason: 'le comptoir reprend la place, il ne se rassoit pas');
    expect(comptoir.profils.single?.verres[_muscadet.cacheKey], 6.5, reason: 'la note d\'avant reste');
  });
}
