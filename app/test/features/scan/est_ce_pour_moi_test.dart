// « Est-ce pour moi ? » (Flavien, 02/12 au soir) : devant le rayon, l'étiquette lue, la réponse tout en haut —
// « Pour votre palais : X % » et une phrase —, puis trois sorties : Ajouter à ma cave, Je le bois maintenant,
// Juste vérifier (fermer). Et fermer après un simple scan ne demande plus « Abandonner la saisie ? ».

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/menu_scan/domain/carte_de_la_cave.dart';
import 'package:chatmelier/features/menu_scan/domain/explication_du_score.dart';
import 'package:chatmelier/features/scan/presentation/est_ce_pour_moi.dart';
import 'package:chatmelier/features/scan/presentation/review_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';

const _bandol = Wine(id: 'w', name: 'Bandol', producer: 'Domaine Tempier', type: 'red', country: 'France', region: 'Provence', appellation: 'Bandol', vintage: 2019);

const _amateurDeRouges = TasteProfile(
  id: 'moi',
  name: 'Moi',
  isPrimary: true,
  questionnairesCompleted: 6,
  favoriteTypes: ['Rouge'],
  favoriteRegions: ['Provence'],
);

const _vierge = TasteProfile(id: 'moi', name: 'Moi', isPrimary: true);

Widget _app(Widget enfant, {required TasteProfile palais}) => ProviderScope(
      overrides: [tasteProfilesListProvider.overrideWith((ref) async => [palais])],
      child: MaterialApp(
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: SingleChildScrollView(child: enfant)),
      ),
    );

void main() {
  testWidgets('le pourcentage d\'abord, le même que sur une carte, et les trois sorties', (t) async {
    final gestes = <String>[];
    await t.pumpWidget(_app(
      EstCePourMoi(
        vin: _bandol,
        onAjouter: () => gestes.add('cave'),
        onBoire: () => gestes.add('boire'),
        onFermer: () => gestes.add('fermer'),
      ),
      palais: _amateurDeRouges,
    ));
    await t.pumpAndSettle();

    final attendu = ExplicationDuScore.expliquer(CarteDeLaCave.depuisLeVin(_bandol, id: 'etiquette'), _amateurDeRouges)!;
    expect(find.textContaining('Pour votre palais : ${attendu.score.round()} %', findRichText: true), findsOneWidget);
    expect(find.textContaining(ExplicationDuScore.verdict(attendu.score)), findsOneWidget);

    await t.tap(find.text('Ajouter à ma cave'));
    await t.tap(find.text('Je le bois maintenant'));
    await t.tap(find.text('Juste vérifier (fermer)'));
    expect(gestes, ['cave', 'boire', 'fermer']);
  });

  // 11/12 : avant la description, l'avis ne voit que l'étiquette (pas de cépages) ; il peut changer.
  testWidgets('description encore en route : l\'avis se dit provisoire, puis ne l\'est plus', (t) async {
    Widget fiche({required bool provisoire}) => _app(
          EstCePourMoi(vin: _bandol, onAjouter: () {}, onBoire: () {}, onFermer: () {}, provisoire: provisoire),
          palais: _amateurDeRouges,
        );
    await t.pumpWidget(fiche(provisoire: true));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('avis-provisoire')), findsOneWidget);
    expect(find.textContaining('les cépages arrivent'), findsOneWidget);

    await t.pumpWidget(fiche(provisoire: false));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('avis-provisoire')), findsNothing);
  });

  testWidgets('un palais trop vide ne fait pas deviner un accord : on propose de le dessiner', (t) async {
    await t.pumpWidget(_app(EstCePourMoi(vin: _bandol, onAjouter: () {}, onBoire: () {}, onFermer: () {}), palais: _vierge));
    await t.pumpAndSettle();
    expect(find.text('Pour votre palais : pas encore'), findsOneWidget);
    expect(find.byKey(const ValueKey('dessiner-mon-palais')), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('Je le bois maintenant'), findsOneWidget, reason: 'les sorties restent');
  });

  testWidgets('03/12 : un spiritueux n\'a pas de pourcentage, seulement les trois sorties', (t) async {
    const whisky = Wine(id: 'wh', name: 'Lagavulin 16', producer: 'Lagavulin', type: 'whisky', country: 'Écosse', region: 'Islay');
    await t.pumpWidget(_app(EstCePourMoi(vin: whisky, onAjouter: () {}, onBoire: () {}, onFermer: () {}), palais: _amateurDeRouges));
    await t.pumpAndSettle();
    expect(EstCePourMoi.juger(whisky, _amateurDeRouges), isNull);
    expect(find.textContaining('Pour votre palais'), findsNothing);
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('Ajouter à ma cave'), findsOneWidget);
    expect(find.text('Je le bois maintenant'), findsOneWidget);
    expect(find.text('Juste vérifier (fermer)'), findsOneWidget);
  });

  testWidgets('fermer une fiche qu\'on n\'a pas touchée ne demande rien ; ce qu\'on a tapé, si', (t) async {
    final bouteille = Bottle(
      id: 'b',
      cellarId: 'c',
      wineId: 'w',
      addedBy: 'moi',
      ownerId: 'moi',
      createdAt: DateTime(2026, 12, 3),
      wine: _bandol,
    );
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    Future<void> ouvrir() async {
      await t.pumpWidget(ProviderScope(
        overrides: [sharedPreferencesInstanceProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          locale: const Locale('fr'),
          supportedLocales: const [Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReviewScreen(imagePath: '', prefillBottle: bouteille))),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
    }

    await ouvrir();
    expect(find.byType(ReviewScreen), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Abandonner la saisie ?'), findsNothing);
    expect(find.byType(ReviewScreen), findsNothing);

    await ouvrir();
    await t.enterText(find.widgetWithText(TextFormField, 'Nom du vin *'), 'Bandol rouge');
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Abandonner la saisie ?'), findsOneWidget);
  });
}
