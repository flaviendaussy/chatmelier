import 'package:chatmelier/features/auth/data/corrections_de_la_carte.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_evidence.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('resetProfile complet & leastKnownAxis V2.6 (Cycle 1 · W2)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('resetProfile vide palais, observations, zones, ledger et corrections en gardant friendUserId', () async {
      final service = TasteProfileService();
      const principal = TasteProfile(
        id: 'p-moi',
        name: 'Moi',
        isPrimary: true,
        favoriteTypes: ['Rouge'],
        favoriteRegions: ['Bourgogne'],
        favoriteGrapes: ['Pinot Noir'],
        dislikedCharacteristics: ['Tanins durs'],
        questionnairesCompleted: 5,
        avgAcidityPreference: 0.8,
        avgTanninPreference: 0.3,
        palais: {
          FamillesDeVins.rouge: {AxesDuPalais.tanins: 0.3, AxesDuPalais.corps: 0.5},
        },
        observationsPalais: {
          FamillesDeVins.rouge: {AxesDuPalais.tanins: 4},
        },
        zonesPalais: {
          FamillesDeVins.rouge: {
            AxesDuPalais.boise: [(1.0, 3.0), (7.0, 9.0)],
          },
        },
        palaisDeDepart: {
          AxesDuPalais.tanins: 4.0,
        },
        concentrationsConnues: ['pinot_noir'],
        wishlistGrapes: {'Syrah': 2},
        cellarGrapes: {'Pinot Noir': 4},
      );
      const ami = TasteProfile(
        id: 'p-ami',
        name: 'Caro',
        isPrimary: false,
        friendUserId: 'uid-caro-123',
        questionnairesCompleted: 2,
        palais: {
          FamillesDeVins.blanc: {AxesDuPalais.fraicheur: 0.8},
        },
      );
      await service.saveProfiles([principal, ami]);

      final ledger = await TasteEvidenceLedger.ouvrir();
      await ledger.ajouter([
        TasteEvidenceEntry(
          tastingId: 't1',
          profilId: 'p-moi',
          quand: DateTime(2026, 12, 1),
          source: 'degustation',
          cible: 'axe:rouge:tannin',
          effet: 'baissé',
        ),
        TasteEvidenceEntry(
          tastingId: 't2',
          profilId: 'p-ami',
          quand: DateTime(2026, 12, 1),
          source: 'degustation',
          cible: 'axe:blanc:acidity',
          effet: 'monté',
        ),
      ]);
      final corrections = await CorrectionsDeLaCarte.ouvrir();
      await corrections.enregistrer('cle-vin', AxesDuPalais.boise, 7.5);

      // Reset du profil principal : vide tout y compris CorrectionsDeLaCarte, sans toucher aux traces de p-ami.
      await service.resetProfile('p-moi');
      final apresPrincipal = (await service.getProfiles()).firstWhere((p) => p.id == 'p-moi');
      expect(apresPrincipal.palais, isEmpty);
      expect(apresPrincipal.observationsPalais, isEmpty);
      expect(apresPrincipal.zonesPalais, isEmpty);
      expect(apresPrincipal.palaisDeDepart, isEmpty);
      expect(apresPrincipal.concentrationsConnues, isEmpty);
      expect(apresPrincipal.wishlistGrapes, isEmpty);
      expect(apresPrincipal.cellarGrapes, isEmpty);
      expect(apresPrincipal.questionnairesCompleted, 0);
      expect(apresPrincipal.avgAcidityPreference, isNull);
      expect(apresPrincipal.avgTanninPreference, isNull);

      final ledgerApres = await TasteEvidenceLedger.ouvrir();
      expect(ledgerApres.pourDegustation('t1', profil: 'p-moi'), isEmpty);
      expect(ledgerApres.pourDegustation('t2', profil: 'p-ami'), hasLength(1),
          reason: 'le reset d\'un profil ne doit pas effacer les traces d\'un autre');

      final correctionsApres = await CorrectionsDeLaCarte.ouvrir();
      expect(correctionsApres.lire(), isEmpty);

      // Reset d'un profil ami : garde friendUserId intact !
      await service.resetProfile('p-ami');
      final apresAmi = (await service.getProfiles()).firstWhere((p) => p.id == 'p-ami');
      expect(apresAmi.friendUserId, 'uid-caro-123', reason: 'le lien ami doit survivre au reset');
      expect(apresAmi.palais, isEmpty);
    });

    test('leastKnownAxis lit observationsPalais en V2.6 et retombe sur axisObservations en legacy', () {
      const profilV26 = TasteProfile(
        id: 'v26',
        name: 'Moi',
        favoriteTypes: ['Rouge'],
        observationsPalais: {
          FamillesDeVins.rouge: {
            AxesDuPalais.fraicheur: 5,
            AxesDuPalais.corps: 4,
            AxesDuPalais.tanins: 3,
            AxesDuPalais.boise: 2,
            // evolution non observé (0)
          },
        },
      );
      expect(profilV26.leastKnownAxis, AxesDuPalais.evolution);

      const profilLegacy = TasteProfile(
        id: 'legacy',
        name: 'Moi',
        axisObservations: {
          'acidity': 4,
          'tannin': 4,
          'body': 4,
          'oak': 4,
          'ripeFruit': 4,
          'freshFruit': 4,
          'spice': 4,
          'minerality': 1,
        },
      );
      expect(profilLegacy.leastKnownAxis, 'minerality');
    });
  });
}
