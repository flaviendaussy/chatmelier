import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/presentation/toutes_mes_caves_screen.dart';
import 'package:chatmelier/features/scan/presentation/est_ce_pour_moi.dart';
import 'package:chatmelier/features/scan/presentation/pour_votre_palais.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _bandol = Wine(id: 'w1', name: 'Bandol', producer: 'Domaine Tempier', type: 'red', country: 'France', region: 'Provence', appellation: 'Bandol', vintage: 2019);
const _chablis = Wine(id: 'w2', name: 'Chablis', producer: 'Raveneau', type: 'white', country: 'France', region: 'Bourgogne', vintage: 2020);

const _amateurDeRouges = TasteProfile(
  id: 'moi',
  name: 'Moi',
  isPrimary: true,
  questionnairesCompleted: 6,
  favoriteTypes: ['Rouge'],
  favoriteRegions: ['Provence'],
);

Bottle _bouteille(String id, String cave, Wine w, {int n = 1}) =>
    Bottle(id: id, cellarId: cave, wineId: w.id, addedBy: 'moi', ownerId: 'moi', quantity: n, wine: w, createdAt: DateTime(2026));

Widget _app(Widget enfant, {List<Override> overrides = const []}) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: enfant),
      ),
    );

void main() {
  group('Pour votre palais sur la fiche d\'une bouteille (08/12)', () {
    testWidgets('le même pourcentage que devant le rayon, et ses raisons au toucher', (t) async {
      await t.pumpWidget(_app(const SingleChildScrollView(child: PourVotrePalais(vin: _bandol)),
          overrides: [tasteProfilesListProvider.overrideWith((ref) async => [_amateurDeRouges])]));
      await t.pumpAndSettle();
      final attendu = EstCePourMoi.juger(_bandol, _amateurDeRouges)!;
      expect(find.textContaining('Pour votre palais : ${attendu.score.round()} %', findRichText: true), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('pour-votre-palais')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('raisons-du-palais')), findsOneWidget);
      for (final r in attendu.raisons) {
        expect(find.text(r.phrase), findsWidgets, reason: r.phrase);
      }
    });

    testWidgets('un palais vide : rien, la fiche ne fait pas la leçon', (t) async {
      await t.pumpWidget(_app(const PourVotrePalais(vin: _bandol), overrides: [
        tasteProfilesListProvider.overrideWith((ref) async => const [TasteProfile(id: 'moi', name: 'Moi', isPrimary: true)]),
      ]));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('pour-votre-palais')), findsNothing);
    });
  });

  group('Toutes mes caves (07/12)', () {
    final bouteilles = [
      _bouteille('b1', 'londres', _bandol, n: 2),
      _bouteille('b2', 'paris', _chablis),
      _bouteille('b3', 'paris', _bandol, n: 0),
    ];
    const noms = {'londres': 'London', 'paris': 'Paris'};

    test('rangées par cave, les bouteilles bues à part, la recherche sur le domaine', () {
      final groupes = ToutesMesCavesScreen.parCave(bouteilles, noms);
      expect(groupes.map((g) => '${g.$1}:${g.$2.map((b) => b.id).join(',')}'), ['londres:b1', 'paris:b2']);
      expect(ToutesMesCavesScreen.parCave(bouteilles, noms, recherche: 'raveneau').single.$1, 'paris');
    });

    testWidgets('l\'écran montre chaque cave et son compte', (t) async {
      await t.pumpWidget(_app(const ToutesMesCavesScreen(), overrides: [
        userCellarsProvider.overrideWith((ref) async => [
              {'role': 'admin', 'cellar_id': 'londres', 'cellars': {'id': 'londres', 'name': 'London'}},
              {'role': 'editor', 'cellar_id': 'paris', 'cellars': {'id': 'paris', 'name': 'Paris'}},
            ]),
        bouteillesDeMesCavesProvider.overrideWith((ref) async => bouteilles),
      ]));
      await t.pumpAndSettle();
      expect(find.text('London · 2'), findsOneWidget);
      expect(find.text('Paris · 1'), findsOneWidget);
      expect(find.textContaining('3 bouteilles dans 2 caves'), findsOneWidget);
    });
  });
}
