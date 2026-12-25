import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/features/recherche/presentation/recherche_de_vin_screen.dart';
import 'package:chatmelier/features/scan/data/historique_consultations.dart';
import 'package:chatmelier/features/scan/domain/scan_result.dart';
import 'package:chatmelier/features/terroir/domain/fiches_domaines_resolver.dart';
import 'package:chatmelier/features/terroir/presentation/carnet_terroir_sheet.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// L'écran « Un vin, un domaine, un cépage… » (24/12).
void main() {
  final bouteille = Bottle(
    id: 'b1',
    cellarId: 'c',
    wineId: 'w1',
    addedBy: 'moi',
    ownerId: 'moi',
    quantity: 3,
    createdAt: DateTime(2026),
    wine: const Wine(
        id: 'w1', name: 'La Migoua', producer: 'Domaine Tempier', type: 'red', country: 'France', region: 'Provence',
        appellation: 'Bandol', vintage: 2015),
  );

  /// Les routes ouvertes : le chemin, et ce qu'on leur passe.
  Future<List<(String, Object?)>> ouvrir(WidgetTester tester, {List<FicheConsultee> recents = const []}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final ouvertes = <(String, Object?)>[];
    final routeur = GoRouter(initialLocation: '/recherche', routes: [
      GoRoute(path: '/recherche', builder: (_, __) => const RechercheDeVinScreen()),
      for (final chemin in ['/scan/consulter', '/scan', '/chat', '/bottle/:id'])
        GoRoute(path: chemin, builder: (_, etat) {
          ouvertes.add(('${etat.uri}', etat.extra));
          return const Scaffold(body: Text('Ailleurs'));
        }),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        bouteillesDeMesCavesProvider.overrideWith((ref) async => [bouteille]),
        mesDegustationsProvider.overrideWith((ref) async => const <TastingEntry>[]),
        enviesProvider.overrideWith((ref) async => const <EnvieVin>[]),
        historiqueConsultationsProvider.overrideWith((ref) async => recents),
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

  Future<void> taper(WidgetTester tester, String texte) async {
    await tester.enterText(find.byKey(const ValueKey('recherche-de-vin')), texte);
    await tester.pumpAndSettle();
  }

  /// Fait défiler jusqu'à cette ligne, puis la touche.
  Future<void> choisir(WidgetTester tester, String titre) async {
    final ligne = find.widgetWithText(ListTile, titre).last;
    await tester.ensureVisible(ligne);
    await tester.pumpAndSettle();
    await tester.tap(ligne);
    await tester.pumpAndSettle();
  }

  testWidgets('ma bouteille d\'abord, avec sa quantité, et elle s\'ouvre', (tester) async {
    final ouvertes = await ouvrir(tester);
    await taper(tester, 'tempier');
    expect(find.text('DANS VOTRE CAVE'), findsOneWidget);
    expect(find.text('×3'), findsOneWidget);
    await tester.tap(find.text('La Migoua 2015'));
    await tester.pumpAndSettle();
    expect(ouvertes.single.$1, '/bottle/b1');
  });

  testWidgets('un vin connu ouvre sa fiche, datée de l\'année tapée, sans repasser par une photo', (tester) async {
    final ouvertes = await ouvrir(tester);
    await taper(tester, 'pibarnon 2019');
    await tester.tap(find.text('Château de Pibarnon 2019').first);
    await tester.pumpAndSettle();
    final extra = ouvertes.single.$2! as Map;
    expect(ouvertes.single.$1, '/scan/consulter');
    expect(extra['recherche'], isTrue);
    final fiche = extra['scanResult'] as ScanResult;
    expect((fiche.name, fiche.vintage, fiche.appellation), ('Château de Pibarnon', 2019, 'Bandol'));
  });

  testWidgets('couleur inconnue : on la demande, et « Je ne sais pas » laisse sur la recherche', (tester) async {
    final ouvertes = await ouvrir(tester);
    await taper(tester, 'valtiendas');
    await choisir(tester, 'Valtiendas');
    expect(find.text('Quelle couleur de « Valtiendas » cherchez-vous ?'), findsOneWidget);
    await tester.tap(find.text('Je ne sais pas'));
    await tester.pumpAndSettle();
    expect(ouvertes, isEmpty);
    await choisir(tester, 'Valtiendas');
    await tester.tap(find.byKey(const ValueKey('couleur-white')));
    await tester.pumpAndSettle();
    expect(((ouvertes.single.$2! as Map)['scanResult'] as ScanResult).wineType, 'white');
  });

  testWidgets('un groupe se déplie, et se replie à la recherche suivante', (tester) async {
    await ouvrir(tester);
    await taper(tester, 'pauillac');
    final plus = find.byKey(const ValueKey('plus-vin'));
    expect(plus, findsOneWidget);
    final avant = find.byType(ListTile).evaluate().length;
    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(find.byType(ListTile).evaluate().length, greaterThan(avant));
    await taper(tester, 'margaux');
    expect(find.byKey(const ValueKey('plus-vin')), findsOneWidget);
  });

  testWidgets('rien trouvé : la photo, la note ou le sommelier, qui ne part qu\'au toucher', (tester) async {
    final ouvertes = await ouvrir(tester);
    await taper(tester, 'xyzabc');
    expect(find.text('Rien sous « xyzabc ».'), findsOneWidget);
    for (final sortie in ['recherche-photo', 'recherche-noter', 'recherche-sommelier']) {
      expect(find.byKey(ValueKey(sortie)), findsOneWidget);
    }
    expect(ouvertes, isEmpty);
    await tester.tap(find.byKey(const ValueKey('recherche-sommelier')));
    await tester.pumpAndSettle();
    expect(ouvertes.single.$1, '/chat');
    expect(ouvertes.single.$2, contains('« xyzabc »'));
  });

  testWidgets('avant de taper : des exemples qui remplissent le champ, et ce qu\'on a consulté', (tester) async {
    final ouvertes = await ouvrir(tester, recents: [
      FicheConsultee(
          const ScanResult(name: 'Pithos', producer: 'COS', vintage: 2022, wineType: 'red', country: 'Italie', region: 'Sicile'),
          DateTime(2026, 12, 20),
          magasin: 'Vagabond'),
    ]);
    expect(find.text('CONSULTÉS RÉCEMMENT'), findsOneWidget);
    expect(find.text('COS · chez Vagabond'), findsOneWidget);
    await tester.tap(find.text('Nebbiolo'));
    await tester.pumpAndSettle();
    expect(find.text('Barolo'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('effacer-la-recherche')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pithos 2022'));
    await tester.pumpAndSettle();
    expect(ouvertes.single.$1, '/scan/consulter');
  });

  testWidgets('chaque domaine ouvre sa propre fiche, même celui dont le nom seul ne suffit pas à le reconnaître', (tester) async {
    await ouvrir(tester);
    await taper(tester, 'domaine de la garenne');
    await choisir(tester, 'Domaine de la Garenne');
    expect(find.byKey(const ValueKey('carnet-terroir-sheet')), findsOneWidget);
    final feuille = tester.widget<CarnetTerroirSheet>(find.byType(CarnetTerroirSheet));
    expect(feuille.domaine, FichesDomainesResolver.tousDomaines.firstWhere((d) => d.nomOfficiel == 'Domaine de la Garenne'));
    expect(find.textContaining('sources publiques'), findsNothing, reason: 'aucun appel réseau');
  });
}
