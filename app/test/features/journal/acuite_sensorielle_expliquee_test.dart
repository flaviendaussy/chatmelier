import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_pedagogy_engine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

/// Régression Flavien (13/12) : « pourquoi je n'ai pas l'explication de pourquoi j'ai 85% et pas 100 ».
void main() {
  tearDown(() => Langue.estFr = true);

  const coteRotie = Wine(
    id: 'cr-1',
    name: 'Corps du Loup',
    producer: 'Domaine du Corps du Loup',
    vintage: 2021,
    type: 'red',
    country: 'France',
    region: 'Vallée du Rhône',
    appellation: 'Côte-Rôtie',
    grapes: [Grape(name: 'Syrah', pct: 100)],
    elevageType: 'barrique',
    elevageMois: 18,
  );

  test('nez parfait + bouche dans la cible atteignent 100 %, quelle que soit la note de plaisir', () {
    final aime = TastingPedagogyEngine.analyze(
      wine: coteRotie,
      perceivedAromaIds: const {'fruits_noirs', 'epices_vives', 'boise', 'chocolat', 'animal'},
      userAcidity: 0.58,
      userTannins: 0.85,
      userBody: 0.85,
      userLength: 0.80,
      userRating: 9.5,
    );
    final pasAime = TastingPedagogyEngine.analyze(
      wine: coteRotie,
      perceivedAromaIds: const {'fruits_noirs', 'epices_vives', 'boise', 'chocolat', 'animal'},
      userAcidity: 0.58,
      userTannins: 0.85,
      userBody: 0.85,
      userLength: 0.80,
      userRating: 5.5,
    );

    expect(aime.acuityScore, 100);
    expect(pasAime.acuityScore, 100, reason: 'ne pas aimer un vin ne doit jamais pénaliser son acuité sensorielle');
    expect(aime.detailAcuite, isNotNull);
    expect(aime.detailAcuite!.scoreNez, 60);
    expect(aime.detailAcuite!.scoreBouche, 40);
    expect(aime.detailAcuite!.scoreNez + aime.detailAcuite!.scoreBouche, aime.acuityScore);
  });

  test('5/5 au nez mais écart en bouche explique précisément les points manquants', () {
    final report = TastingPedagogyEngine.analyze(
      wine: coteRotie,
      perceivedAromaIds: const {'fruits_noirs', 'epices_vives', 'boise', 'chocolat', 'animal'},
      userAcidity: 0.55,
      userTannins: 0.45, // nettement plus souples que 0.85
      userBody: 0.80,
      userLength: 0.40, // nettement plus courte que 0.80
      userRating: 8.5,
    );

    expect(report.acuityScore, lessThan(100));
    expect(report.detailAcuite, isNotNull);
    expect(report.detailAcuite!.scoreNez, 60);
    expect(report.detailAcuite!.scoreBouche, lessThan(40));
    expect(report.detailAcuite!.scoreNez + report.detailAcuite!.scoreBouche, report.acuityScore);
    expect(report.detailAcuite!.resumeBouche, contains('tanins perçus plus souples'));
    expect(report.detailAcuite!.resumeBouche, contains('finale jugée plus courte'));
  });

  test('mode express (sans curseurs bouche) indique clairement que la structure n\'est pas renseignée', () {
    final report = TastingPedagogyEngine.analyze(
      wine: coteRotie,
      perceivedAromaIds: const {'fruits_noirs', 'epices_vives', 'boise', 'chocolat'},
      userRating: 8.5,
    );

    expect(report.detailAcuite, isNotNull);
    expect(report.detailAcuite!.scoreNez, 60);
    expect(report.detailAcuite!.scoreBouche, 30);
    expect(report.acuityScore, 90);
    expect(report.detailAcuite!.resumeBouche, contains('non renseignée'));
  });

  test('en anglais, detailAcuite est intégralement traduit', () {
    Langue.estFr = false;
    final report = TastingPedagogyEngine.analyze(
      wine: coteRotie,
      perceivedAromaIds: const {'fruits_noirs', 'epices_vives', 'boise', 'chocolat', 'animal'},
      userAcidity: 0.85,
      userTannins: 0.45,
      userBody: 0.80,
      userLength: 0.80,
      userRating: 8.0,
    );

    expect(report.detailAcuite, isNotNull);
    expect(report.detailAcuite!.resumeNez, contains('spot-on nose'));
    expect(report.detailAcuite!.resumeBouche, contains('tannins felt softer'));
    expect(report.detailAcuite!.resumeBouche, contains('acidity felt brighter'));
  });
}
