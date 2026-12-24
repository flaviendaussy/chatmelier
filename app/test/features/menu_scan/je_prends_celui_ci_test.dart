import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/menu_scan/data/verres_de_la_soiree_store.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/enriched_menu_screen.dart';
import 'package:chatmelier/features/menu_scan/presentation/mes_verres_sheet.dart';
import 'package:chatmelier/features/menu_scan/presentation/menu_wine_compare_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 22/12 : on choisit avec l'aide au choix, sans trouver comment le dire, et on cherche les vins au verre.
MenuWine _vin(String nom, {double? bouteille, double? verre}) => MenuWine(
      id: nom,
      name: nom,
      producer: '',
      wineType: 'Rouge',
      bottlePrice: bouteille,
      glassPrices: [if (verre != null) MenuWineGlassPrice(format: '12cl', price: verre)],
    );

Widget _app(Widget ecran) => ProviderScope(
      overrides: [tasteProfilesListProvider.overrideWith((ref) async => const <TasteProfile>[])],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('fr')],
        home: ecran,
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void grandEcran(WidgetTester tester) {
    tester.view.physicalSize = const Size(1100, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('au comparatif, « Je prends celui-ci » met le vin dans mes verres et propose de le noter', (tester) async {
    grandEcran(tester);
    const carte = (id: 'carte-temoin', lieu: 'Chez Témoin');
    final vins = [_vin('Morgon', bouteille: 32, verre: 7), _vin('Fleurie', bouteille: 30)];
    await tester.pumpWidget(_app(Scaffold(body: MenuWineCompareSheet(selectedWines: vins, carte: carte))));
    await tester.pumpAndSettle();
    expect(find.text('Je prends celui-ci'), findsNWidgets(2));

    final bouton = find.byKey(const ValueKey('je-prends-Morgon'));
    await tester.ensureVisible(bouton);
    await tester.tap(bouton);
    await tester.pumpAndSettle();
    final conteneur = ProviderScope.containerOf(tester.element(find.byType(MenuWineCompareSheet)));
    expect(conteneur.read(verresDeLaSoireeProvider(carte)).contient('Morgon'), isTrue);
    expect(find.text('Mon verre'), findsOneWidget);
    expect(find.text('Je prends celui-ci'), findsOneWidget, reason: 'l\'autre vin reste à prendre');

    await tester.tap(find.byKey(const ValueKey('le-noter-Morgon')));
    await tester.pumpAndSettle();
    expect(find.byType(MesVerresSheet), findsOneWidget);
  });

  testWidgets('sans carte ouverte, pas de bouton', (tester) async {
    grandEcran(tester);
    await tester.pumpWidget(_app(Scaffold(body: MenuWineCompareSheet(selectedWines: [_vin('Morgon'), _vin('Fleurie')]))));
    await tester.pumpAndSettle();
    expect(find.text('Je prends celui-ci'), findsNothing);
  });

  group('« Au verre »', () {
    ScannedMenu menu(List<MenuWine> vins) => ScannedMenu(
        id: 'c', restaurantName: 'Chez Témoin', scannedAt: DateTime(2026, 12, 22), pagePhotoPaths: const [], currency: 'EUR', wines: vins);
    final puce = find.byKey(const ValueKey('filtre-au-verre'));

    testWidgets('ne garde que les vins servis au verre, et compte le budget au verre', (tester) async {
      grandEcran(tester);
      await tester.pumpWidget(_app(EnrichedMenuScreen(
        menu: menu([
          _vin('Morgon', bouteille: 32, verre: 6),
          _vin('Brouilly', bouteille: 28, verre: 7),
          _vin('Chinon', bouteille: 36, verre: 9),
          _vin('Pauillac', bouteille: 95),
        ]),
      )));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pauillac'), findsWidgets);
      expect(find.text('Au verre (3)'), findsOneWidget);

      await tester.ensureVisible(puce);
      await tester.tap(puce);
      await tester.pumpAndSettle();
      expect(find.textContaining('Pauillac'), findsNothing);
      expect(find.textContaining('Morgon'), findsWidgets);
      expect(find.textContaining('Chinon'), findsWidgets);
    });

    testWidgets('une carte toute en bouteilles n\'a pas la puce', (tester) async {
      grandEcran(tester);
      await tester.pumpWidget(_app(EnrichedMenuScreen(menu: menu([_vin('Morgon', bouteille: 32), _vin('Pauillac', bouteille: 95)]))));
      await tester.pumpAndSettle();
      expect(puce, findsNothing);
    });
  });
}
