// Flavien, 24/10 : sur la carte, « discuter plus petit, groupe plus grand » ; au comptoir, choisir une
// bouteille ensemble (avec nos palais, ou en glissant) ou noter chacun ses verres.

import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/enriched_menu_screen.dart';
import 'package:chatmelier/features/menu_scan/presentation/options_du_comptoir_sheet.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ScannedMenu carte({bool ardoise = false, bool longue = false}) => ScannedMenu(
      id: 'c',
      restaurantName: 'Vagabond',
      scannedAt: DateTime(2026, 11, 6),
      pagePhotoPaths: const [],
      wines: longue
          ? [for (var i = 0; i < 40; i++) MenuWine(id: '$i', name: 'Cuvée $i', producer: 'Domaine $i', wineType: i.isEven ? 'red' : 'white')]
          : const [
              MenuWine(id: '1', name: 'Barolo', producer: 'Vietti', wineType: 'red'),
              MenuWine(id: '2', name: 'Chablis', producer: 'Fèvre', wineType: 'white'),
            ],
      ardoise: ardoise,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Langue.code = 'fr';
  });

  Future<void> ouvrir(WidgetTester t, {bool ardoise = false, bool longue = false}) async {
    t.view.physicalSize = const Size(1080, 2600);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        tasteProfilesListProvider.overrideWith((ref) async => const <TasteProfile>[]),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: EnrichedMenuScreen(menu: carte(ardoise: ardoise, longue: longue)),
      ),
    ));
    await t.pump(const Duration(milliseconds: 600));
  }

  testWidgets('choisir en groupe en grand, discuter et les parcours en petit, dessous', (t) async {
    await ouvrir(t);
    final groupe = t.getRect(find.byKey(const Key('choisir_en_groupe')));
    final discuter = t.getRect(find.byKey(const Key('discuter_avec_la_carte')));
    final parcours = t.getRect(find.byKey(const Key('parcours_de_verres')));
    expect(groupe.width, greaterThan(discuter.width * 1.8));
    expect(groupe.height, greaterThan(discuter.height));
    expect(discuter.top, greaterThan(groupe.bottom));
    expect(discuter.top, parcours.top);
  });

  testWidgets('descendre dans la liste replie les blocs du haut ; le chevron et le haut de la liste les rouvrent', (t) async {
    await ouvrir(t, longue: true);
    final groupe = find.byKey(const Key('choisir_en_groupe'));
    final liste = find.byType(ListView).first;
    expect(groupe, findsOneWidget);
    final hautDeLaListe = t.getTopLeft(liste).dy;

    await t.drag(liste, const Offset(0, -400));
    await t.pumpAndSettle();
    expect(groupe, findsNothing);
    expect(find.text('Tous'), findsNothing, reason: 'les filtres de couleur se replient aussi');
    expect(find.byType(TextField), findsOneWidget, reason: 'la recherche reste');
    expect(t.getTopLeft(liste).dy, lessThan(hautDeLaListe - 100), reason: 'la place rendue va aux vins');

    await t.tap(find.byKey(const Key('replier_les_blocs')));
    await t.pumpAndSettle();
    expect(groupe, findsOneWidget);

    await t.drag(liste, const Offset(0, -300));
    await t.pumpAndSettle();
    expect(groupe, findsNothing);
    await t.drag(liste, const Offset(0, 3000));
    await t.pumpAndSettle();
    expect(groupe, findsOneWidget, reason: 'revenu tout en haut, la tête de la carte revient');
  });

  for (final ardoise in [true, false]) {
    testWidgets('« Inviter sur la carte » (${ardoise ? 'ardoise' : 'carte de bouteilles'}) : choisir ensemble, ou noter nos verres', (t) async {
      await ouvrir(t, ardoise: ardoise);
      expect(find.text('Inviter sur la carte'), findsOneWidget);
      await t.tap(find.byKey(const Key('choisir_en_groupe')));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(OptionsDuComptoirSheet), findsOneWidget);
      expect(find.text('Choisir une bouteille ensemble'), findsOneWidget);
      expect(find.text('Avec nos palais'), findsOneWidget);
      expect(find.text('En glissant'), findsOneWidget);
      expect(find.text('Noter nos verres à plusieurs'), findsOneWidget);
      expect(find.text('Noter chacun nos verres'), findsOneWidget);
    });
  }

  testWidgets('chaque option rend ce qu\'elle dit', (t) async {
    final rendues = <OptionDuComptoir?>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(onPressed: () async => rendues.add(await OptionsDuComptoirSheet.demander(c)), child: const Text('ouvrir')),
        ),
      ),
    ));
    for (final o in OptionDuComptoir.values) {
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(ValueKey(o)));
      await t.pumpAndSettle();
    }
    expect(rendues, OptionDuComptoir.values);
  });
}
