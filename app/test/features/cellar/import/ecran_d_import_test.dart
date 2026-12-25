import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:chatmelier/features/cellar/data/extraits_d_import.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/lecteur_de_classeur.dart';
import 'package:chatmelier/features/cellar/domain/vin_importe.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/presentation/excel_import_screen.dart';
import 'package:chatmelier/features/offline/data/offline_storage_service.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/utils/app_logger.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'classeur_d_essai.dart';

class _MaCave extends StateNotifier<String?> implements CurrentCellarNotifier {
  _MaCave() : super('cave');
  @override
  void selectCellar(String? cellarId) => state = cellarId;
}

/// Une cave en mémoire, qui peut perdre le réseau au bout de [envoisAvantLaPanne] lots.
class _Cave extends Fake implements CellarRepository {
  final ranges = <ImportedWineCandidate>[];
  final retires = <String>[];
  int? envoisAvantLaPanne;

  @override
  bool peutRangerParLots(String cellarId) => true;

  @override
  Future<void> rangerUnLot(String cellarId, List<ImportedWineCandidate> lot) async {
    await Future<void>.delayed(const Duration(milliseconds: 30));
    if (envoisAvantLaPanne case final n?) {
      if (n <= 0) throw const SocketException('Failed host lookup');
      envoisAvantLaPanne = n - 1;
    }
    ranges.addAll(lot);
  }

  @override
  Future<Set<String>> retirerUnLot(String cellarId, List<String> ids) async {
    retires.addAll(ids);
    return ids.toSet();
  }
}

/// L'import d'une liste, de bout en bout : lire, vérifier, corriger, ranger (24/12).
void main() {
  setUpAll(initializeDateFormatting);
  setUp(() => Langue.code = 'fr');

  late _Cave cave;

  Future<void> ouvrir(WidgetTester tester, {List<Bottle> bouteilles = const []}) async {
    cave = _Cave();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final routeur = GoRouter(initialLocation: '/import', routes: [
      GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('ma cave'))),
      GoRoute(path: '/import', builder: (_, __) => const ExcelImportScreen(cellarId: 'cave')),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesInstanceProvider.overrideWithValue(prefs),
        offlineStorageServiceProvider.overrideWithValue(OfflineStorageService(prefs)),
        cellarRepositoryProvider.overrideWithValue(cave),
        currentUserProvider.overrideWithValue(null),
        userCellarsProvider.overrideWith((ref) async => [
              {'cellar_id': 'cave', 'cellars': {'id': 'cave', 'name': 'Ma Cave'}, 'role': 'owner'},
            ]),
        currentCellarIdProvider.overrideWith((ref) => _MaCave()),
        bottlesProvider.overrideWith((ref, id) async => bouteilles),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: routeur,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Finder cle(String c) => find.byKey(ValueKey(c));

  /// Laisse passer l'attente, jusqu'à ce que [voulu] se montre.
  Future<void> attendre(WidgetTester tester, Finder voulu) async {
    for (var i = 0; i < 3000 && voulu.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(voulu, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> lire(WidgetTester tester, Uint8List octets, String nom, {String jusqua = 'resume-de-l-import'}) async {
    tester.state<ExcelImportScreenState>(find.byType(ExcelImportScreen)).lire(octets, nom);
    await attendre(tester, cle(jusqua));
  }

  Future<void> toucher(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(f);
    // Un menu ou une feuille s'ouvre à la première image, et n'arrive en place qu'aux suivantes.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  String resume(WidgetTester tester) => tester.widget<Text>(cle('resume-de-l-import')).data!;

  testWidgets('deux cents vins : lus, montrés, rangés d\'un seul appui', (tester) async {
    await ouvrir(tester);
    await lire(tester, fichierDEssai('cave_triee.xlsx'), 'cave_triee.xlsx');
    expect(resume(tester), '203 vins · 686 bouteilles');
    expect(cave.ranges, isEmpty, reason: 'rien n\'entre avant le bouton');

    await tester.tap(cle('importer'));
    await attendre(tester, cle('voir-ma-cave'));
    expect((cave.ranges.length, cave.ranges.fold(0, (s, v) => s + v.quantity)), (203, 686));
    expect(find.text('Aucun vin reconnu'), findsNothing);

    await tester.tap(cle('voir-ma-cave'));
    await attendre(tester, find.text('ma cave'));
  });

  testWidgets('ce que l\'app ne sait pas, elle le demande : un appui suffit', (tester) async {
    await ouvrir(tester);
    await lire(tester, utf8.encode('Vin;Année;Nb\nMas de Daumas Gassac;2015;3\nChâteau Talbot;2005;2'), 'liste.csv');
    await toucher(tester, cle('filtre-aVerifier'));
    expect(find.text('Château Talbot', findRichText: true), findsNothing);
    final blanc = find.byWidgetPredicate((w) => w is ChoiceChip && w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('couleur-white-'));
    await toucher(tester, blanc);
    expect(cle('filtre-aVerifier'), findsNothing, reason: 'tout est vérifié : la liste entière revient');

    await tester.tap(cle('importer'));
    await attendre(tester, cle('voir-ma-cave'));
    expect([for (final v in cave.ranges) (v.name, v.type)], [('Mas de Daumas Gassac', 'white'), ('Château Talbot', 'red')]);
  });

  testWidgets('une colonne corrigée relit la liste, et garde ce que la personne a changé', (tester) async {
    await ouvrir(tester);
    await lire(tester, utf8.encode('Vin;Année;Nb;Prix\nChâteau Talbot;2005;2;62\nChâteau Meyney;2010;6;35'), 'liste.csv');
    await toucher(tester, find.byTooltip('Un de plus').first);
    expect(resume(tester), '2 vins · 9 bouteilles');

    await toucher(tester, cle('colonnes-reconnues'));
    await toucher(tester, cle('role-liste-3'));
    await toucher(tester, find.text('Prix du lot').last);
    await attendre(tester, cle('resume-de-l-import'));
    expect(resume(tester), '2 vins · 9 bouteilles');

    await tester.tap(cle('importer'));
    await attendre(tester, cle('voir-ma-cave'));
    expect([for (final v in cave.ranges) (v.name, v.quantity, v.purchasePrice)], [('Château Talbot', 3, 31.0), ('Château Meyney', 6, 5.83)]);
  });

  testWidgets('le réseau tombe en route : reprendre ne double aucun vin', (tester) async {
    await ouvrir(tester);
    await lire(tester, fichierDEssai('cave_triee.xlsx'), 'cave_triee.xlsx');
    cave.envoisAvantLaPanne = 2;
    await tester.tap(cle('importer'));
    await tester.pump(const Duration(milliseconds: 100));
    await attendre(tester, cle('resume-de-l-import'));
    expect(cave.ranges, hasLength(100));
    expect(resume(tester), startsWith('103 vins'));
    expect(find.textContaining('Le reste attend dans la liste'), findsOneWidget);

    cave.envoisAvantLaPanne = null;
    await tester.pump(const Duration(seconds: 6));
    await tester.tap(cle('importer'));
    await attendre(tester, cle('voir-ma-cave'));
    expect(cave.ranges.map((v) => v.idDeLaBouteille).toSet(), hasLength(203));
    expect(cave.ranges, hasLength(203));
  });

  testWidgets('un import raté se retire d\'un geste, avant de recommencer', (tester) async {
    final le = DateTime.utc(2026, 12, 24, 12);
    await ouvrir(tester, bouteilles: [
      for (var i = 0; i < 173; i++)
        Bottle(
          id: 'b$i', cellarId: 'cave', wineId: 'w$i', addedBy: 'u', ownerId: 'u', createdAt: le.add(Duration(milliseconds: 60 * i)), //
          wine: Wine(id: 'w$i', name: 'Unknown Wine ID 38-$i', type: 'red', country: '', region: ''),
        ),
    ]);
    expect(find.textContaining('a mal lu votre liste'), findsOneWidget);
    await toucher(tester, find.text('Retirer ces 173 bouteilles'));
    expect(cave.retires, isEmpty, reason: 'elles s\'effacent pour de bon : on demande d\'abord');
    await toucher(tester, cle('confirmer-le-retrait'));
    expect(cave.retires, hasLength(173));
  });

  testWidgets('un PDF est refusé avec quoi faire, puis la liste se colle', (tester) async {
    await ouvrir(tester);
    await lire(tester, utf8.encode('%PDF-1.7 abc'), 'cave.pdf', jusqua: 'fichier-refuse');
    expect(find.textContaining('collez-la ici'), findsOneWidget);

    await toucher(tester, cle('coller-une-liste'));
    await tester.enterText(cle('liste-collee'), '6 x Domaine Tempier Bandol rouge 2016\nChâteau Talbot 2005');
    await tester.pump();
    await tester.tap(cle('lire-la-liste'));
    await attendre(tester, cle('resume-de-l-import'));
    expect(resume(tester), '2 vins · 7 bouteilles');
  });

  testWidgets('un vin déjà en cave est décoché, et l\'écran dit pourquoi', (tester) async {
    await ouvrir(tester, bouteilles: [
      Bottle(
        id: 'b', cellarId: 'cave', wineId: 'w', addedBy: 'u', ownerId: 'u', createdAt: DateTime(2026), //
        wine: const Wine(id: 'w', name: 'Château Talbot', type: 'red', country: 'France', region: 'Bordeaux', vintage: 2005),
      ),
    ]);
    await lire(tester, utf8.encode('Vin;Année;Nb\nChâteau Talbot;2005;2\nChâteau Meyney;2010;6'), 'liste.csv');
    expect(resume(tester), '1 vin · 6 bouteilles');
    expect(find.text('Déjà dans votre cave'), findsOneWidget);
  });

  group('L\'extrait de la liste', () {
    List<LogEntry> extraits() => [for (final l in AppLogger.logs) if (l.tag == ExtraitsDImport.tag) l];
    setUp(AppLogger.clear);

    const chateaux = ['Talbot', 'Meyney', 'Gloria', 'Batailley', 'Cantemerle', 'Figeac', 'Pavie', 'Lagrange', 'Palmer', 'Kirwan'];
    List<String> ligne(int i) => ['Château ${chateaux[i ~/ 30]}', '${1990 + i % 30}', '${1 + i % 7}'];

    /// Une cave de 300 lignes, et la feuille des fournisseurs à côté.
    Uint8List cave() {
      String feuille(List<List<String>> lignes) => '<sheetData>${[
            for (final (i, l) in lignes.indexed)
              '<row r="${i + 1}">${[
                for (final (j, c) in l.indexed) '<c r="${'ABCD'[j]}${i + 1}" t="inlineStr"><is><t>$c</t></is></c>'
              ].join()}</row>'
          ].join()}</sheetData>';
      return classeur({
        'Cave': feuille([
          ['Vin', 'Millésime', 'Quantité'],
          for (var i = 0; i < 300; i++) ligne(i),
        ]),
        'Fournisseurs': feuille([
          ['Nom', 'Adresse'],
          for (final n in ['Dupont', 'Durand', 'Martin']) ['Cave $n', '12 rue des $n'],
        ]),
      });
    }

    testWidgets('part avec le journal, une fois la liste à l\'écran, et se relit', (tester) async {
      await ouvrir(tester);
      expect(find.text('Envoyer un extrait de la liste'), findsOneWidget, reason: 'dit avant de choisir un fichier');
      await lire(tester, cave(), 'ma_cave.xlsx');
      final extrait = extraits().single;
      expect(extrait.message, matches(RegExp(r'^« ma_cave\.xlsx » : 305 lignes, 30\d vins, 0 sans vin ; 25 lignes gardées$')));

      final petit = Uint8List.fromList(gzip.decode(base64.decode(extrait.donnees!['extrait'] as String)));
      final relu = LecteurDeClasseur.lire(petit, nomDuFichier: extrait.donnees!['nom'] as String);
      expect(relu.map((f) => f.nom), ['Cave'], reason: 'les fournisseurs restent chez la personne');
      expect(relu.single.lignes.length, extrait.donnees!['lignes']);
      for (final l in relu.single.lignes.skip(1)) {
        expect(l.cases, ligne(l.numero - 2));
      }

      // Le même fichier, relu : une fois suffit.
      await lire(tester, cave(), 'ma_cave.xlsx');
      expect(extraits(), hasLength(1));
    });

    testWidgets('refusé, il ne part pas, et le refus reste', (tester) async {
      await ouvrir(tester);
      await toucher(tester, cle('extrait-d-import'));
      expect(tester.widget<SwitchListTile>(cle('extrait-d-import')).value, isFalse);
      await lire(tester, utf8.encode('Vin;Année\nTalbot;2010\nMeyney;2012'), 'refus.csv');
      expect(extraits(), isEmpty);
      expect(await ExtraitsDImport.accorde(), isFalse);
    });

    testWidgets('un fichier refusé n\'en laisse aucun', (tester) async {
      await ouvrir(tester);
      await lire(tester, utf8.encode('BEGIN:VCARD\nFN:Jean Dupont\nTEL:0102030405\nEND:VCARD'), 'contact.vcf', jusqua: 'fichier-refuse');
      expect(extraits(), isEmpty);
    });
  });
}
