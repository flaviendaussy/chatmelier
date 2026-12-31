// Flavien, 21/11 : « permettre de changer les notes après ». Ce que la personne a dit du vin
// reste ; ce que sa note seule avait fait est défait, puis rappris avec la nouvelle.

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_evidence.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_questionnaire_result.dart';
import 'package:chatmelier/features/journal/presentation/modifier_ma_note_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/noter.dart';

const _bandol = Wine(
  id: 'w',
  name: 'Bandol',
  producer: 'Domaine Tempier',
  type: 'red',
  country: 'France',
  region: 'Provence',
  grapes: [Grape(name: 'Mourvèdre', pct: 90)],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<TasteEvidenceLedger> registre() => TasteEvidenceLedger.ouvrir();

  test('une note montée : le favori entre, sans compter une dégustation de plus', () async {
    final s = TasteProfileService();
    await s.recordTastingExperience(nameOrId: 'primary', wine: _bandol, rating: 6, tastingId: 't1');
    var p = await s.getPrimaryProfile();
    expect(p.favoriteRegions, isNot(contains('Provence')));
    final compte = p.questionnairesCompleted;

    await s.corrigerLaNote(tastingId: 't1', vin: _bandol, note: 9);
    p = await s.getPrimaryProfile();
    expect(p.favoriteRegions, contains('Provence'));
    expect(p.favoriteGrapes, contains('Mourvèdre'));
    expect(p.questionnairesCompleted, compte, reason: 'la même dégustation, pas une de plus');
  });

  test('une note baissée : ce que l\'ancienne avait fait est défait', () async {
    final s = TasteProfileService();
    await s.recordTastingExperience(nameOrId: 'primary', wine: _bandol, rating: 9, tastingId: 't1');
    final haut = await s.getPrimaryProfile();
    expect(haut.favoriteRegions, contains('Provence'));
    final axesDeduits = (await registre()).pourDegustation('t1').where((e) => e.cible.startsWith('axe:') && !e.compte);
    expect(axesDeduits, isNotEmpty, reason: 'un vin aimé tire des axes');

    await s.corrigerLaNote(tastingId: 't1', vin: _bandol, note: 5.5);
    final bas = await s.getPrimaryProfile();
    expect(bas.favoriteRegions, isNot(contains('Provence')));
    expect(bas.favoriteGrapes, isNot(contains('Mourvèdre')));
    for (final e in axesDeduits) {
      final morceaux = e.cible.split(':');
      expect(bas.valeurPropre(morceaux[1], morceaux[2]), e.avant, reason: '${e.cible} revient à ce qu\'il était');
    }
    expect((await registre()).pourDegustation('t1').where((e) => !e.compte), isEmpty);
  });

  test('ce que la personne a dit du vin reste appris', () async {
    final s = TasteProfileService();
    final moi = await s.getPrimaryProfile();
    await s.applyQuestionnaireResult(
      result: TastingQuestionnaireResult(
        noteOutOf10: 8,
        perceivedAromas: const {},
        aromaIntensity: 0.5,
        acidity: null,
        body: null,
        length: 0.5,
        wouldBuyAgain: 'yes',
        idealMoment: '',
        whatLikedMost: const {},
        whatDislikedMost: const {},
        jugements: const {'tannin': 'trop'},
        isExpressMode: true,
        profileId: moi.id,
        profileName: moi.name,
      ),
      vin: _bandol,
      tastingId: 't2',
    );
    final dit = (await registre()).pourDegustation('t2').where((e) => e.compte && e.cible == 'axe:rouge:tannin').single;
    await s.corrigerLaNote(tastingId: 't2', vin: _bandol, note: 5);
    final apres = await s.getPrimaryProfile();
    expect(apres.valeurPropre('rouge', 'tannin'), dit.apres, reason: '« trop tannique pour moi » ne dépend pas de la note');
    expect((await registre()).pourDegustation('t2').where((e) => e.cible == 'axe:rouge:tannin'), hasLength(1));
    expect(apres.favoriteRegions, isNot(contains('Provence')));
  });

  test('corriger deux fois ne cumule rien', () async {
    final s = TasteProfileService();
    await s.recordTastingExperience(nameOrId: 'primary', wine: _bandol, rating: 5.5, tastingId: 't1');
    await s.corrigerLaNote(tastingId: 't1', vin: _bandol, note: 9);
    final une = await s.getPrimaryProfile();
    await s.corrigerLaNote(tastingId: 't1', vin: _bandol, note: 9);
    final deux = await s.getPrimaryProfile();
    expect(deux.favoriteRegions, une.favoriteRegions);
    expect(deux.questionnairesCompleted, une.questionnairesCompleted);
    for (final axe in ['tannin', 'body', 'acidity', 'oak']) {
      expect(deux.valeurPropre('rouge', axe), une.valeurPropre('rouge', axe), reason: axe);
    }
  });

  testWidgets('la feuille part de la note actuelle et rend la nouvelle ; renoncer ne rend rien', (t) async {
    final rendues = <double?>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () async => rendues.add(await ModifierMaNoteSheet.demander(c, vin: 'Bandol 2019', note: 6.5)),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    expect(find.text('6,5 / 10'), findsOneWidget);
    await t.tap(find.text('Annuler'));
    await t.pumpAndSettle();
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    await noterAuCurseur(t, 9);
    await t.pump();
    expect(find.text('9 / 10'), findsOneWidget);
    await t.tap(find.byKey(const Key('modifier_ma_note_valider')));
    await t.pumpAndSettle();
    expect(rendues, [null, 9.0]);
  });
}
