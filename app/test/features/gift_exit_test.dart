import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chatmelier/features/checkout/data/post_tasting_notification_service.dart';
import 'package:chatmelier/features/checkout/domain/gift_exit.dart';
import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';

/// Sortir une bouteille pour l'offrir.
///
/// Jusqu'ici le seul chemin hors de la cave passait par l'écran de dégustation, qui
/// réclame une note. On notait donc un vin qu'on n'avait pas bu, et cette note partait
/// nourrir le profil de goût : le modèle apprenait un palais à partir d'un cadeau.
void main() {
  group('🎁 Ce qu\'offrir veut dire', () {
    test('un cadeau sans destinataire n\'en est pas un', () {
      const sansNom = SortieCadeau(
        destinataire: '   ',
        quantite: 1,
        suite: SuiteDuCadeau.aucuneSuite,
      );
      expect(sansNom.valide, isFalse,
          reason: 'la question « à qui ? » est la seule qui compte ici');
    });

    test('offrir zéro bouteille n\'est pas offrir', () {
      const rien = SortieCadeau(
        destinataire: 'Édith',
        quantite: 0,
        suite: SuiteDuCadeau.aucuneSuite,
      );
      expect(rien.valide, isFalse);
    });

    test('la relance tombe assez loin pour que l\'occasion ait eu lieu', () {
      expect(SortieCadeau.delaiDeRelance.inDays, greaterThanOrEqualTo(14),
          reason: 'relancer le lendemain d\'un cadeau serait absurde');
      expect(SortieCadeau.delaiDeRelance.inDays, lessThanOrEqualTo(60),
          reason: 'six mois plus tard, personne ne s\'en souvient');
    });
  });

  group('🧠 Un cadeau n\'apprend rien sur son propre palais', () {
    final sheetSource =
        File('lib/features/checkout/presentation/gift_exit_sheet.dart')
            .readAsStringSync();
    final repoSource =
        File('lib/features/cellar/data/cellar_repository.dart')
            .readAsStringSync();
    final debutCadeau = repoSource.indexOf('preparerDon(');
    final finCadeau = repoSource.indexOf('// Update & Delete', debutCadeau);
    final cadeauRepoSource = repoSource.substring(debutCadeau, finCadeau);

    test('la feuille cadeau et CellarRepository.giftBottle ne touchent jamais au profil de goût', () {
      // C'est le pendant exact de l'exclusion des bouteilles REÇUES en cadeau
      // (`_originesExclues`), que le modèle comptait jusqu'ici comme des préférences.
      for (final interdit in const [
        'recordTastingExperience',
        'applyQuestionnaireResult',
        'updateProfile',
      ]) {
        expect(sheetSource.contains(interdit), isFalse,
            reason: 'offrir ne dit rien de ce qu\'on aime : $interdit');
        expect(cadeauRepoSource.contains(interdit), isFalse,
            reason: 'giftBottle ne doit jamais toucher le palais : $interdit');
      }
    });

    test('ils n\'écrivent aucune ligne de dégustation', () {
      expect(sheetSource.contains("'tasting_log'"), isFalse,
          reason: 'une bouteille offerte n\'a pas été goûtée');
      expect(cadeauRepoSource.contains("'tasting_log'"), isFalse,
          reason: 'giftBottle n\'écrit aucune ligne de dégustation');
    });

    test('ils marquent la date et la quantité du cadeau, pas une consommation', () {
      expect(cadeauRepoSource.contains("'gifted_at'"), isTrue);
      expect(cadeauRepoSource.contains("'gifted_quantity'"), isTrue);
      expect(sheetSource.contains("'consumed_at'"), isFalse,
          reason: 'consumed_at affirmerait qu\'elle a été bue');
      expect(cadeauRepoSource.contains("'consumed_at'"), isFalse,
          reason: 'consumed_at affirmerait qu\'elle a été bue');
    });
  });

  group('📦 Don complet vs don partiel (zéro perte, zéro faux push)', () {
    final mere = Bottle(
      id: 'b-mere',
      cellarId: 'c1',
      wineId: 'w1',
      addedBy: 'u1',
      ownerId: 'u1',
      quantity: 3,
      purchasePrice: 45,
      currency: 'EUR',
      purchaseLocation: 'Caviste',
      bottleSize: '75cl',
      createdAt: DateTime(2026, 1, 1),
    );
    final quand = DateTime(2026, 12, 7, 19, 0);

    test('don partiel (1 sur 3) : décrémente la mère à 2 et insère une ligne cadeau à quantity = 0', () {
      final res = CellarRepository.preparerDon(
        bottle: mere,
        quantity: 1,
        recipient: 'Caro',
        giftedAt: quand,
        splitId: 'b-split',
      );
      expect(res.majMere, {'quantity': 2});
      expect(res.ligneCadeau, isNotNull);
      final cadeau = res.ligneCadeau!;
      expect(cadeau['id'], 'b-split');
      expect(cadeau['quantity'], 0,
          reason: 'quantity=0 impératif pour ne pas déclencher le trigger push activite_cave_ajout ni réapparaître en stock');
      expect(cadeau['status'], 'gifted');
      expect(cadeau['gifted_to'], 'Caro');
      expect(cadeau['gifted_at'], quand.toIso8601String());
      expect(cadeau['gifted_quantity'], 1);
      expect(cadeau['cellar_id'], 'c1');
      expect(cadeau['wine_id'], 'w1');
      expect(cadeau['purchase_price'], 45);
    });

    test('don total (3 sur 3) : passe la ligne mère en gifted sans split inutile', () {
      final res = CellarRepository.preparerDon(
        bottle: mere,
        quantity: 3,
        recipient: 'Dimitri',
        giftedAt: quand,
      );
      expect(res.ligneCadeau, isNull);
      expect(res.majMere['quantity'], 0);
      expect(res.majMere['status'], 'gifted');
      expect(res.majMere['gifted_to'], 'Dimitri');
      expect(res.majMere['gifted_at'], quand.toIso8601String());
      expect(res.majMere['gifted_quantity'], 3);
    });
  });

  group('📗 Une bouteille offerte se relit', () {
    test('le modèle distingue offerte de bue', () {
      final offerte = Bottle.fromJson({
        'id': 'b1',
        'cellar_id': 'c1',
        'wine_id': 'w1',
        'added_by': 'u1',
        'owner_id': 'u1',
        'status': 'gifted',
        'gifted_to': 'Édith',
        'gifted_at': '2026-09-16T19:00:00.000Z',
      });
      expect(offerte.isGifted, isTrue);
      expect(offerte.isConsumed, isFalse,
          reason: 'une bouteille offerte n\'a pas été bue');
      expect(offerte.giftedTo, equals('Édith'));
      expect(offerte.consumedAt, isNull,
          reason: 'consumed_at ferait entrer un vin jamais goûté dans l\'histoire du palais');
    });

    test('le destinataire fait l\'aller-retour par le JSON', () {
      final b = Bottle.fromJson({
        'id': 'b1',
        'cellar_id': 'c1',
        'wine_id': 'w1',
        'added_by': 'u1',
        'owner_id': 'u1',
        'status': 'gifted',
        'gifted_to': 'mes parents',
        'gifted_at': '2026-09-16T19:00:00.000Z',
        'gifted_quantity': 2,
      });
      final relu = Bottle.fromJson(b.toJson());
      expect(relu.giftedTo, equals('mes parents'));
      expect(relu.giftedAt, isNotNull);
      expect(relu.giftedQuantity, 2);
    });
  });

  group('⏰ Une relance programmée doit pouvoir sonner', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('un report d\'un mois survit à l\'enregistrement', () async {
      final service = PostTastingNotificationService();
      await service.schedulePostCheckout(
        bottleId: 'b1',
        wineName: 'Bandol rouge',
        delayAfterCheckout: SortieCadeau.delaiDeRelance,
      );

      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString('pending_tasting_notifications');
      expect(brut, isNotNull);
      expect(brut, contains('Bandol rouge'),
          reason: 'la purge se mesurait depuis la SORTIE de la bouteille : toute '
              'relance au-delà de 48 h était effacée avant même de sonner');
    });

    test('une échéance passée depuis longtemps, elle, disparaît', () async {
      final service = PostTastingNotificationService();
      await service.schedulePostCheckout(
        bottleId: 'b2',
        wineName: 'Vieux souvenir',
        delayAfterCheckout: const Duration(hours: 1),
      );
      // Rejouer l'enregistrement avec une échéance vieille de plusieurs jours.
      final prefs = await SharedPreferences.getInstance();
      final ancien = DateTime.now().subtract(const Duration(days: 5));
      await prefs.setString(
        'pending_tasting_notifications',
        '[{"bottleId":"b2","wineName":"Vieux souvenir",'
            '"scheduledAt":"${ancien.toIso8601String()}",'
            '"checkedOutAt":"${ancien.toIso8601String()}"}]',
      );
      await service.schedulePostCheckout(
        bottleId: 'b3',
        wineName: 'Nouvelle',
        delayAfterCheckout: const Duration(hours: 1),
      );
      final apres = prefs.getString('pending_tasting_notifications') ?? '';
      expect(apres.contains('Vieux souvenir'), isFalse,
          reason: 'la purge doit toujours empêcher l\'accumulation');
      expect(apres, contains('Nouvelle'));
    });
  });
}
