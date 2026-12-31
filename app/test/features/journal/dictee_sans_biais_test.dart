import 'package:chatmelier/features/journal/data/tasting_ai_assistant_service.dart';
import 'package:chatmelier/features/journal/domain/questionnaire_de_degustation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Dictée sans biais & puces express sans double-comptage (Cycle 1 · W2)', () {
    test('appliquerLaDictee ne marque decrits que pour les axes réellement mentionnés', () {
      final r = ReponsesDuConvive();
      final rouge = QuestionnaireDuVin('red');

      r.appliquerLaDictee(
        vin: rouge,
        note: 8.0,
        aromes: const {'fruits_rouges'},
        acidite: 0.8,
        tanins: null,
        mineralite: 0.9, // ignorée sur un rouge !
        corps: null,
        longueur: null,
      );

      expect(r.decrits, {'acidity'});
      expect(r.acidite, 0.8);
      expect(r.aromes, {'fruits_rouges'});

      final resultat = r.resultat(profileId: 'me', profileName: 'Moi', vin: rouge, express: false);
      expect(resultat.acidity, 0.8);
      expect(resultat.tannins, isNull);
      expect(resultat.body, isNull);
      expect(resultat.mineralite, isNull, reason: 'un rouge ne demande pas la minéralité');
    });

    test('appliquerLaDictee accepte la minéralité sur un blanc', () {
      final r = ReponsesDuConvive();
      final blanc = QuestionnaireDuVin('white');

      r.appliquerLaDictee(
        vin: blanc,
        note: 8.5,
        aromes: const {'mineral'},
        mineralite: 0.85,
      );

      expect(r.decrits, {'minerality'});
      expect(r.mineralite, 0.85);
      final resultat = r.resultat(profileId: 'me', profileName: 'Moi', vin: blanc, express: false);
      expect(resultat.mineralite, 0.85);
      expect(resultat.acidity, isNull);
    });

    test('basculerLaTexture ne pollue pas decrits et laisse zéro mesure fantôme au déclic', () {
      final r = ReponsesDuConvive();
      final rouge = QuestionnaireDuVin('red');

      // L'utilisateur règle lui-même le corps au curseur
      r.decrire('body', 0.9);
      // Puis clique une puce de texture (ne pollue pas decrits)
      r.basculerLaTexture('silky_lacy');
      expect(r.texture, 'silky_lacy');
      expect(r.decrits, {'body'});

      final avecPuce = r.resultat(profileId: 'me', profileName: 'Moi', vin: rouge, express: true);
      expect(avecPuce.mouthfeelTexture, 'silky_lacy');
      expect(avecPuce.acidity, isNull, reason: 'évite le double-comptage avec mouthfeelTexture');
      expect(avecPuce.tannins, isNull);
      expect(avecPuce.body, 0.9, reason: 'le curseur réglé manuellement est préservé');

      // Il déclique la puce : aucune mesure fantôme ne reste
      r.basculerLaTexture('silky_lacy');
      expect(r.texture, isNull);
      final sansPuce = r.resultat(profileId: 'me', profileName: 'Moi', vin: rouge, express: true);
      expect(sansPuce.mouthfeelTexture, isNull);
      expect(sansPuce.acidity, isNull);
      expect(sansPuce.tannins, isNull);
      expect(sansPuce.body, 0.9);
    });

    test('basculerLeFruit décliqué retire son arôme et ne pollue pas decrits', () {
      final r = ReponsesDuConvive();
      final rouge = QuestionnaireDuVin('red');

      r.basculerLeFruit('crunchy_tart');
      expect(r.decrits, isEmpty);
      expect(r.aromes.contains('fruits_rouges'), isTrue);

      r.basculerLeFruit('crunchy_tart');
      expect(r.fruit, isNull);
      expect(r.aromes.contains('fruits_rouges'), isFalse);
      final resultat = r.resultat(profileId: 'me', profileName: 'Moi', vin: rouge, express: true);
      expect(resultat.acidity, isNull);
      expect(resultat.fruitProfile, isNull);
    });

    test('une dictée sans note n\'en invente pas, et garde celle déjà donnée', () {
      final r = ReponsesDuConvive();
      final rouge = QuestionnaireDuVin('red');
      r.appliquerLaDictee(vin: rouge, note: null, aromes: const {'fruits_noirs'});
      expect(r.note, isNull);
      r.note = 7.5;
      r.appliquerLaDictee(vin: rouge, note: null, aromes: const {'fruits_noirs'});
      expect(r.note, 7.5);
    });

    test('TastingParsedProfile garde null pour les axes non cités en dictée', () {
      const parsed = TastingParsedProfile(
        profileName: 'Moi',
        noteOutOf10: 8.0,
        perceivedAromas: {'fruits_noirs'},
        tannins: 0.8,
        rawComment: 'Tanins marqués et cassis',
      );
      expect(parsed.acidity, isNull);
      expect(parsed.body, isNull);
      expect(parsed.length, isNull);
      expect(parsed.tannins, 0.8);
    });
  });
}
