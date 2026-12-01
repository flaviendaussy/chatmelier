// Caro, 06/11 : deux entrées pour le même verre (l'invitation à noter, sans note ; la dégustation
// que Flavien proposait, notée), et « Moi » parmi les convives.

import 'package:chatmelier/features/journal/domain/meme_verre.dart';
import 'package:chatmelier/features/journal/domain/questionnaire_de_degustation.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/domain/tasting_questionnaire_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final soir = DateTime(2026, 11, 6, 20);
  TastingEntry d(String id, {String nom = 'Côtes du Rhône', String? prod = 'Jamet', int? an = 2024, double? note, Duration apres = Duration.zero}) =>
      TastingEntry(id: id, wineId: 'w$id', wineName: nom, producer: prod, vintage: an, rating: note, consumedAt: soir.add(apres));

  TastingEntry? trouver(List<TastingEntry> journal, {String nom = 'cotes du rhone', String? prod = 'JAMET', int? an = 2024}) =>
      MemeVerre.dejaAuJournal(journal, nom: nom, producteur: prod, millesime: an, quand: soir);

  test('le même vin, le même soir : sans accents ni casse, la ligne notée d\'abord', () {
    expect(trouver([d('1'), d('2', note: 8.5, apres: const Duration(hours: 1))])?.id, '2');
    expect(trouver([d('1')])?.id, '1');
  });

  test('un autre jour, un autre millésime, un autre domaine : un autre verre', () {
    expect(trouver([d('1', apres: const Duration(days: 2))]), isNull);
    expect(trouver([d('1', an: 2022)]), isNull);
    expect(trouver([d('1', prod: 'Guigal')]), isNull);
    expect(trouver([d('1', nom: 'Crozes-Hermitage')]), isNull);
    expect(trouver([d('1')], nom: ''), isNull);
  });

  test('un domaine ou un millésime inconnu n\'empêche pas de le reconnaître', () {
    expect(trouver([d('1', prod: null, an: null)])?.id, '1');
    expect(trouver([d('1')], prod: null, an: null)?.id, '1');
  });

  test('« Moi » ne part plus chez l\'ami, et les anciennes lignes ne le montrent plus', () {
    expect(MemeVerre.convives(['Moi', 'Caro', ' caro ', '', 'Paul', 'me']), ['Caro', 'Paul']);
    final p = propositionDeDegustation(
      amiId: 'a',
      nomDuVin: 'Muscat',
      resultat: const TastingQuestionnaireResult(
          emojiImpression: 3, noteOutOf10: 8, perceivedAromas: {}, aromaIntensity: 0.5, length: 0.5, wouldBuyAgain: 'yes',
          idealMoment: '', whatLikedMost: {}, whatDislikedMost: {}, profileId: 'p', profileName: 'Flavien'),
      convives: const ['Moi', 'Caro'],
    );
    expect(p['p_convives'], ['Caro']);
    expect(TastingEntry.fromJson(const {'id': '1', 'wine_id': 'w', 'co_tasters': ['Flavien', 'Moi']}).coTasters, ['Flavien']);
  });
}
