import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/questionnaire_de_degustation.dart';
import 'package:chatmelier/features/journal/domain/signaux_de_degustation.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/domain/tasting_questionnaire_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SignauxDeDegustation (Cycle 1 · W3)', () {
    test('depuisQuestionnaire sérialise uniquement les axes mesurés et trie les listes', () {
      const r = TastingQuestionnaireResult(
        emojiImpression: 4,
        noteOutOf10: 9.0,
        perceivedAromas: {'floral', 'agrumes'},
        customAromas: ['pierre à fusil'],
        aromaIntensity: 0.7,
        acidity: 0.823,
        tannins: null,
        mineralite: 0.9,
        body: null,
        length: 0.5,
        oak: 0.15,
        wouldBuyAgain: 'yes',
        idealMoment: 'apero',
        whatLikedMost: {'minerale', 'fraicheur'},
        whatDislikedMost: {},
        foodPairingSynergy: 'sublime',
        mouthfeelTexture: 'crisp_salivating',
        fruitProfile: 'crunchy_tart',
        jugements: {'acidity': 'juste', 'oak': 'trop'},
        isExpressMode: false,
        profileId: 'me',
        profileName: 'Moi',
      );

      final json = SignauxDeDegustation.depuisQuestionnaire(r);
      expect(json['v'], SignauxDeDegustation.version);
      expect(json['express'], isFalse);
      expect(json['jugements'], {'acidity': 'juste', 'oak': 'trop'});

      final mesures = json['mesures'] as Map<String, dynamic>;
      expect(mesures['acidity'], 0.82);
      expect(mesures['mineralite'], 0.9);
      expect(mesures['oak'], 0.15);
      expect(mesures.containsKey('tannins'), isFalse, reason: 'axe non mesuré omis');
      expect(mesures.containsKey('body'), isFalse, reason: 'axe non mesuré omis');
      expect(mesures.containsKey('effervescence'), isFalse);

      expect(json['aromes'], ['agrumes', 'floral']);
      expect(json['aromes_libres'], ['pierre à fusil']);
      expect(json['aime'], ['fraicheur', 'minerale']);
      expect(json.containsKey('aime_pas'), isFalse);
      expect(json['racheter'], 'yes');
      expect(json['accord_plat'], 'sublime');
      expect(json['moment'], 'apero');
      expect(json['texture'], 'crisp_salivating');
      expect(json['fruit'], 'crunchy_tart');
    });

    test('depuisGorgee renvoie null si aucun signal et sérialise si au moins un signal', () {
      expect(SignauxDeDegustation.depuisGorgee(), isNull);
      final g = SignauxDeDegustation.depuisGorgee(
        texture: 'silky_lacy',
        racheter: 'yes',
        jugements: const {'tannin': 'juste'},
      );
      expect(g, isNotNull);
      expect(g!['v'], 1);
      expect(g['express'], isTrue);
      expect(g['texture'], 'silky_lacy');
      expect(g['racheter'], 'yes');
      expect(g['jugements'], {'tannin': 'juste'});
      expect(g.containsKey('fruit'), isFalse);
    });

    test('snapshotVin fige la famille et les axes sur 0..10 pour un vin, null pour un spiritueux', () {
      const chablis = Wine(
        id: 'w1',
        name: 'Chablis Premier Cru',
        type: 'white',
        country: 'France',
        region: 'Bourgogne',
        appellation: 'Chablis',
        vintage: 2022,
        grapes: [Grape(name: 'Chardonnay', pct: 100)],
      );
      final snap = SignauxDeDegustation.snapshotVin(chablis, le: DateTime(2026, 12, 7));
      expect(snap, isNotNull);
      expect(snap!['famille'], 'blanc');
      final axes = snap['axes'] as Map<String, dynamic>;
      expect(axes['acidity'], isA<num>());
      expect((axes['acidity'] as num), greaterThan(5.0));

      const whisky = Wine(
        id: 'w2',
        name: 'Lagavulin 16',
        type: 'spirit',
        country: 'Écosse',
        region: 'Islay',
      );
      expect(SignauxDeDegustation.snapshotVin(whisky), isNull);
    });

    test('LigneDuQuestionnaire et TastingEntry font un roundtrip complet des 4 colonnes Cycle 1', () {
      const r = TastingQuestionnaireResult(
        emojiImpression: 3,
        noteOutOf10: 8.5,
        perceivedAromas: {'fruits_rouges'},
        aromaIntensity: 0.6,
        acidity: 0.65,
        tannins: 0.4,
        length: 0.7,
        wouldBuyAgain: 'yes',
        idealMoment: 'repas',
        whatLikedMost: {'elegance'},
        whatDislikedMost: {},
        profileId: 'me',
        profileName: 'Moi',
      );
      final ligne = LigneDuQuestionnaire(
        id: '11111111-1111-1111-1111-111111111111',
        wineId: '22222222-2222-2222-2222-222222222222',
        userId: '33333333-3333-3333-3333-333333333333',
        resultat: r,
        quand: DateTime(2026, 12, 7, 20, 0),
        predictedMatchScore: 84.0,
        wineVectorSnapshot: const {'famille': 'rouge', 'axes': {'acidity': 6.5}},
        surpriseReason: 'mieux_que_prevu',
      );
      final complete = ligne.complete();
      expect(complete['sensory_signals'], isA<Map>());
      expect(complete['predicted_match_score'], 84.0);
      expect(complete['wine_vector_snapshot'], {'famille': 'rouge', 'axes': {'acidity': 6.5}});
      expect(complete['surprise_reason'], 'mieux_que_prevu');

      final repli = ligne.sansSignauxRecents();
      for (final col in SignauxDeDegustation.colonnesRecentes) {
        expect(repli.containsKey(col), isFalse);
      }
      expect(repli['rating_scale'], 10);

      final entree = TastingEntry.fromJson(complete);
      expect(entree.sensorySignals?['v'], 1);
      expect(entree.predictedMatchScore, 84.0);
      expect(entree.wineVectorSnapshot?['famille'], 'rouge');
      expect(entree.surpriseReason, 'mieux_que_prevu');

      final relu = TastingEntry.fromJson(entree.toJson());
      expect(relu.predictedMatchScore, 84.0);
      expect(relu.sensorySignals?['racheter'], 'yes');
      expect(relu.surpriseReason, 'mieux_que_prevu');
    });
  });
}
