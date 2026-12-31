import 'dart:io';

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/presentation/deguster_a_plusieurs.dart';
import 'package:chatmelier/features/journal/data/degustation_rapide.dart';
import 'package:chatmelier/features/menu_scan/data/table_session_service.dart';
import 'package:chatmelier/features/menu_scan/domain/comptoir.dart';
import 'package:chatmelier/features/menu_scan/domain/fin_de_soiree.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/comptoir_screen.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/shared/widgets/stylized_chatmelier_qr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/noter.dart';

const _bandol = MenuWine(id: 'b1', name: 'Bandol', producer: 'Terrebrune', vintage: 2018, wineType: 'red');
const _chablis = MenuWine(id: 'b2', name: 'Chablis', producer: 'Raveneau', vintage: 2020, wineType: 'white');

final _cave = ScannedMenu(id: 'cave_c', restaurantName: 'La cave de Zoé', scannedAt: DateTime(2026, 12, 31),
    pagePhotoPaths: const [], wines: const [_bandol, _chablis], cave: true);
final _carte = DegusterAPlusieurs.carteDeLaDegustation(_cave, const [_bandol, _chablis], le: DateTime(2026, 12, 31, 20));

/// La table côté serveur : Paul a déjà tout noté.
class _FausseTable extends Fake implements TableSessionService {
  _FausseTable(this.aTable);
  List<GuestProfile> aTable;
  bool enPanne = false;

  @override
  Future<TableOuverte> ouvrir({required String restaurantName, required ScannedMenu menu}) async =>
      TableOuverte(sessionId: 's', code: 'DEG123', expireLe: DateTime(2030));

  @override
  Future<TableRejointe> rejoindre({required String code, required String nom, GuestProfile? profil}) async {
    if (enPanne) throw const TableSessionException(EchecDeTable.reseau, 'coupé');
    aTable = [
      for (final g in aTable)
        if (g.name != nom) g,
      GuestProfile.fromJson(nom, {...?profil?.toJson(), 'name': nom}),
    ];
    return TableRejointe(sessionId: 's', menu: _carte, expireLe: DateTime(2030));
  }

  @override
  Future<List<GuestProfile>?> lireConvives(String code) async => aTable;

  @override
  Future<EtatDeTable?> lireEtat(String code) async => null;
}

class _Journal extends Fake implements DegustationRapide {
  final recues = <VinBuDehors>[];
  @override
  Future<({String id, String wineId, bool enLigne})> enregistrer(VinBuDehors v) async {
    recues.add(v);
    return (id: 'd', wineId: 'v', enLigne: true);
  }
}

GuestProfile _paul({double bandol = 9.5, double chablis = 2.5, bool revele = false}) =>
    GuestProfile(id: 'Paul', name: 'Paul', verres: {_bandol.cacheKey: bandol, _chablis.cacheKey: chablis}, revele: revele);

void main() {
  setUp(() {
    Langue.code = 'fr';
    SharedPreferences.setMockInitialValues({});
  });

  Future<_Journal> poser(WidgetTester tester, _FausseTable table, {String? code, String? nom}) async {
    tester.view.physicalSize = const Size(1600, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final journal = _Journal();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tableSessionServiceProvider.overrideWithValue(table),
        degustationRapideProvider.overrideWithValue(journal),
        currentUserProvider.overrideWithValue(null),
        bouteillesDeMesCavesProvider.overrideWith((_) async => const <Bottle>[]),
        tasteProfilesListProvider.overrideWith((_) async => [const TasteProfile(id: 'moi', name: 'Zoé', isPrimary: true)]),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ComptoirScreen(ardoise: _carte, codeExistant: code, nomAssis: nom))),
              child: const Text('OUVRIR'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('OUVRIR'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    return journal;
  }

  Future<void> laisser(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }

  Future<void> noterLeBandol(WidgetTester tester) async {
    await tester.tap(find.text('Le noter d\'un geste').first);
    await tester.pumpAndSettle();
    await noterAuCurseur(tester, 8);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
  }

  testWidgets('les notes de Paul se cachent, on sait seulement qu\'il a noté ; la révélation montre tout', (tester) async {
    final table = _FausseTable([_paul()]);
    final journal = await poser(tester, table);
    expect(find.text('✓ Paul'), findsNWidgets(2));
    expect(find.textContaining('9,5'), findsNothing);
    expect(find.textContaining('Qui a aimé quoi'), findsNothing);
    expect(find.text('2 notes sur 4'), findsOneWidget);

    await noterLeBandol(tester);
    expect(find.text('3 notes sur 4'), findsOneWidget);
    expect(find.textContaining('9,5'), findsNothing, reason: 'la mienne donnée, celle de Paul reste cachée');
    expect(journal.recues, isEmpty, reason: 'la bouteille de l\'hôte entre au journal en sortant de sa cave, pas deux fois');

    await tester.tap(find.byKey(const ValueKey('reveler-les-notes')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Il manque encore des notes de Zoé'), findsOneWidget);
    await tester.tap(find.text('Révéler'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.text('Paul 9,5'), findsOneWidget);
    expect(find.text('✓ Paul'), findsNothing);
    expect(find.byType(StylizedChatmelierQr), findsNothing, reason: 'le résultat prend la place du QR');
    expect(find.textContaining('Celui qui met tout le monde d\'accord : Bandol 2018'), findsOneWidget);
    expect(table.aTable.firstWhere((g) => g.name == 'Zoé').revele, isTrue);
    await laisser(tester);
  });

  testWidgets('sans réseau, la révélation ne fait pas semblant', (tester) async {
    final table = _FausseTable([_paul()]);
    await poser(tester, table);
    await noterLeBandol(tester);
    table.enPanne = true;
    await tester.tap(find.byKey(const ValueKey('reveler-les-notes')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Révéler'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('n\'ont pas pu être révélées'), findsOneWidget);
    expect(find.text('✓ Paul'), findsNWidgets(2));
    await laisser(tester);
  });

  testWidgets('quitter avec une bouteille notée et pas sortie : on prévient', (tester) async {
    await poser(tester, _FausseTable([_paul()]));
    await noterLeBandol(tester);
    expect(find.byKey(const ValueKey('sortir-b1')), findsOneWidget);
    expect(find.byKey(const ValueKey('sortir-b2')), findsNothing, reason: 'pas encore notée');
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Une bouteille notée n\'est pas encore sortie'), findsOneWidget);
    await tester.tap(find.text('Rester'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ComptoirScreen), findsOneWidget);
    await laisser(tester);
  });

  testWidgets('l\'invité ne révèle pas, note à son journal, et voit tout quand l\'hôte a révélé', (tester) async {
    final hote = GuestProfile(id: 'Zoé', name: 'Zoé', verres: {_bandol.cacheKey: 8.0});
    final table = _FausseTable([hote, _paul(), const GuestProfile(id: 'Léo', name: 'Léo')]);
    final journal = await poser(tester, table, code: 'DEG123', nom: 'Léo');
    expect(find.byKey(const ValueKey('reveler-les-notes')), findsNothing);
    expect(find.textContaining('L\'hôte les révèle à la fin'), findsOneWidget);
    await noterLeBandol(tester);
    expect(journal.recues.single.nom, 'Bandol');
    expect(find.byKey(const ValueKey('sortir-b1')), findsNothing);
    table.aTable = [hote.copie(revele: true), for (final g in table.aTable) if (g.name != 'Zoé') g];
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('Paul 9,5'), findsOneWidget);
    await laisser(tester);
  });

  testWidgets('on coche ses vins dans l\'ordre de service, huit au plus', (tester) async {
    List<MenuWine>? choix;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => choix = await ChoixDesVinsSheet.demander(
                context, [for (var i = 0; i < 9; i++) MenuWine(id: 'v$i', name: 'Vin $i', producer: '', wineType: 'red')]),
            child: const Text('OUVRIR'),
          ),
        ),
      ),
    ));
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.tap(find.text('OUVRIR'));
    await tester.pumpAndSettle();
    for (final i in [3, 0, 1, 2, 4, 5, 6, 7, 8]) {
      await tester.tap(find.byKey(ValueKey('vin-v$i')));
      await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey('ouvrir-la-degustation')));
    await tester.pumpAndSettle();
    expect([for (final v in choix!) v.id], ['v3', 'v0', 'v1', 'v2', 'v4', 'v5', 'v6', 'v7']);
  });

  test('la dégustation et la révélation voyagent ; une carte ordinaire et un comptoir de bar ne changent pas', () {
    final relue = ScannedMenu.fromJson(_carte.toJson());
    expect((relue.notesCachees, relue.ardoise, relue.cave), (true, true, true));
    expect(_carte.copie(restaurantName: 'X').notesCachees, isTrue);
    expect(_cave.toJson().containsKey('notes_cachees'), isFalse);
    expect(BilanDuComptoir.notesVisibles(_cave, const []), isTrue);
    expect(BilanDuComptoir.notesVisibles(relue, [_paul()]), isFalse);
    expect(BilanDuComptoir.notesVisibles(relue, [_paul(revele: true)]), isTrue);
    expect(const GuestProfile(id: 'a', name: 'A').toJson().containsKey('revele'), isFalse);
    // Se rasseoir (changer une note) ne recache pas ce qui est révélé.
    expect(TableSessionService.avecLaPlace(const GuestProfile(id: 'a', name: 'A'), _paul(revele: true))!.revele, isTrue);
  });

  test('la page des invités sans app cache et révèle comme l\'app', () {
    final js = File('web/table/table.js').readAsStringSync();
    expect(js, contains("etat.menu?.notes_cachees === true"));
    expect(js, contains("revele: g.profile?.revele === true"));
    for (final cle in ['aLaDegustation', 'rejoindreDegustation', 'degustationTitre', 'notesCacheesAide', 'prefereDegustation', 'daccord']) {
      expect(RegExp('^    $cle: ', multiLine: true).allMatches(js), hasLength(4), reason: '$cle, dans les quatre langues');
    }
  });
}
