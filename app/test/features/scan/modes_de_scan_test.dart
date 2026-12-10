import 'dart:convert';

import 'package:chatmelier/features/chat/domain/sujet_de_chat.dart';
import 'package:chatmelier/features/checkout/data/post_tasting_notification_service.dart';
import 'package:chatmelier/features/notifications/data/local_notification_service.dart';
import 'package:chatmelier/features/journal/data/degustation_rapide.dart';
import 'package:chatmelier/features/journal/domain/degustations_a_noter.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/scan/data/historique_consultations.dart';
import 'package:chatmelier/features/scan/domain/correspondance_en_cave.dart';
import 'package:chatmelier/features/scan/domain/mode_de_scan.dart';
import 'package:chatmelier/features/scan/domain/rappel_de_degustation.dart';
import 'package:chatmelier/features/scan/domain/scan_result.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/providers/oublier_le_compte.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Les modes de scan Consulter et Déguster (05/12) : le mode, l'historique, la cave, le rappel, « À noter »,
/// la fiche du scan gardée, les relances rétrocompatibles.
void main() {
  ScanResult vin(String nom, {String? domaine, int? millesime}) =>
      ScanResult(name: nom, producer: domaine, vintage: millesime, wineType: 'red', country: 'France', region: 'Rhône');

  group('le mode de scan', () {
    test('se lit de l\'adresse, ajouter par défaut', () {
      expect(ModeDeScan.depuis('consulter'), ModeDeScan.consulter);
      expect(ModeDeScan.depuis(' DEGUSTER '), ModeDeScan.deguster);
      expect(ModeDeScan.depuis(null), ModeDeScan.ajouter);
      expect(ModeDeScan.depuis('inconnu'), ModeDeScan.ajouter);
      expect(ModeDeScan.ajouter.adresse, '/scan');
      expect(ModeDeScan.consulter.adresse, '/scan?mode=consulter');
      expect(ModeDeScan.deguster.route, '/scan/deguster');
      expect(ModeDeScan.ajouter.route, '/review');
      expect(ModeDeScan.ajouter.consigne, isNull, reason: 'l\'ajout garde sa consigne d\'avant');
    });
  });

  group('l\'historique des consultations', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('quarante au plus (07/12), la plus récente d\'abord, sans doublon', () async {
      final h = HistoriqueConsultations(await SharedPreferences.getInstance());
      for (var i = 0; i < 45; i++) {
        await h.ajouter(vin('Vin $i', domaine: 'Domaine', millesime: 2000 + i), quand: DateTime(2026, 12, 1, i));
      }
      expect(h.lire().length, HistoriqueConsultations.maximum);
      expect(h.lire().first.vin.name, 'Vin 44');
      await h.ajouter(vin('Vin 10', domaine: 'domaine ', millesime: 2010));
      expect(h.lire().length, HistoriqueConsultations.maximum);
      expect(h.lire().first.vin.name, 'Vin 10');
      expect(h.lire().where((f) => f.vin.name == 'Vin 10').length, 1, reason: 'remonté, pas répété');
      await h.ajouter(vin('Vin 10', domaine: 'Domaine', millesime: 2011));
      expect(h.lire().where((f) => f.vin.name == 'Vin 10').length, 2, reason: 'un autre millésime est un autre vin');
    });

    test('se vide (déconnexion), et une valeur abîmée ne casse rien', () async {
      SharedPreferences.setMockInitialValues({HistoriqueConsultations.cle: '{pas du json'});
      final h = HistoriqueConsultations(await SharedPreferences.getInstance());
      expect(h.lire(), isEmpty);
      await h.ajouter(vin('Gigondas', millesime: 2019));
      expect(h.lire().single.vin.vintage, 2019);
      await h.vider();
      expect(h.lire(), isEmpty);
    });
  });

  group('la correspondance en cave et au journal', () {
    test('le même vin malgré les mots du domaine, pas un autre millésime ni une autre cuvée', () {
      expect(
          CorrespondanceEnCave.memeVin(
              nom1: 'Gigondas', domaine1: 'Domaine Santa Duc', millesime1: 2019, nom2: 'Gigondas rouge', domaine2: 'Santa Duc', millesime2: 2019),
          isTrue);
      expect(
          CorrespondanceEnCave.memeVin(nom1: 'Gigondas', domaine1: 'Santa Duc', millesime1: 2019, nom2: 'Gigondas', domaine2: 'Santa Duc', millesime2: 2018),
          isFalse);
      expect(
          CorrespondanceEnCave.memeVin(
              nom1: 'Côte-Rôtie', domaine1: 'Jamet', cuvee1: 'Fructus Voluptas', nom2: 'Côte-Rôtie', domaine2: 'Jamet', cuvee2: 'Côte Brune'),
          isFalse);
    });

    test('accents repliés, bulles avant le blanc, cuvée respectée, bouteille offerte écartée', () {
      expect(CorrespondanceEnCave.memeVin(nom1: 'Côte-Rôtie', domaine1: 'Jamet', nom2: 'Cote-Rotie', domaine2: 'Jamet'), isTrue);
      expect(CorrespondanceEnCave.memeVin(nom1: 'Saint-Émilion', domaine1: 'Château Figeac', nom2: 'Saint-Emilion', domaine2: 'Chateau Figeac'),
          isTrue);
      expect(CorrespondanceEnCave.couleur('Champagne Blanc de Blancs'), 'sparkling');
      expect(CorrespondanceEnCave.couleur('Crémant de Loire blanc'), 'sparkling');
      expect(CorrespondanceEnCave.couleur('liquoreux'), 'sweet');
      expect(CorrespondanceEnCave.couleur('blanc'), 'white');
      Bottle b(String statut) => Bottle(
            id: statut,
            cellarId: 'c',
            wineId: 'w',
            addedBy: 'moi',
            ownerId: 'moi',
            createdAt: DateTime(2026),
            quantity: 1,
            status: statut,
            wine: const Wine(id: 'w', name: 'Cornas', producer: 'Clape', vintage: 2017, type: 'red', country: 'France', region: 'Rhône'),
          );
      final cave = [b('in_cellar'), b('gifted'), b('sold')];
      expect(CorrespondanceEnCave.enStock(cave, nom: 'Cornas', domaine: 'Domaine Clape', millesime: 2017).map((x) => x.id), ['in_cellar']);
    });

    test('déjà goûté : la cuvée et la couleur départagent', () {
      final journal = [
        TastingEntry(id: 'a', wineId: 'w', wineName: 'Côte-Rôtie', producer: 'Jamet', vintage: 2018, cuveeParcel: 'Côte Brune',
            wineType: 'red', consumedAt: DateTime(2026, 3, 1)),
      ];
      expect(CorrespondanceEnCave.dejaGoute(journal, nom: 'Côte-Rôtie', domaine: 'Jamet', millesime: 2018, cuvee: 'Fructus Voluptas'), isNull);
      expect(CorrespondanceEnCave.dejaGoute(journal, nom: 'Cote-Rotie', domaine: 'Jamet', millesime: 2018, cuvee: 'Côte Brune')?.id, 'a');
      expect(CorrespondanceEnCave.dejaGoute(journal, nom: 'Côte-Rôtie', domaine: 'Jamet', millesime: 2018, type: 'white'), isNull);
    });

    test('déjà goûté : la dégustation la plus récente, à moi', () {
      TastingEntry e(String id, DateTime quand, {String? user, double? note}) => TastingEntry(
            id: id,
            wineId: 'w',
            userId: user,
            wineName: 'Gigondas',
            producer: 'Santa Duc',
            vintage: 2019,
            rating: note,
            consumedAt: quand,
          );
      final journal = [
        e('a', DateTime(2026, 1, 1), user: 'moi', note: 7),
        e('b', DateTime(2026, 6, 1), user: 'moi', note: 8.5),
        e('c', DateTime(2026, 9, 1), user: 'ami', note: 9),
      ];
      final goute = CorrespondanceEnCave.dejaGoute(journal, nom: 'Gigondas', domaine: 'Domaine Santa Duc', millesime: 2019, moi: 'moi');
      expect(goute?.id, 'b');
      expect(CorrespondanceEnCave.dejaGoute(journal, nom: 'Vacqueyras', millesime: 2019, moi: 'moi'), isNull);
    });
  });

  group('l\'oubli du compte', () {
    test('« Consultés récemment » se relit pour le compte suivant', () async {
      SharedPreferences.setMockInitialValues({});
      final h = HistoriqueConsultations(await SharedPreferences.getInstance());
      await h.ajouter(vin('Gigondas', millesime: 2019));
      final c = ProviderContainer(overrides: [currentCellarIdProvider.overrideWith((ref) => _Cave('c1'))]);
      addTearDown(c.dispose);
      expect((await c.read(historiqueConsultationsProvider.future)).single.vin.name, 'Gigondas');
      await h.vider();
      oublierLeCompte(c);
      expect(await c.read(historiqueConsultationsProvider.future), isEmpty);
    });
  });

  group('« À noter »', () {
    final maintenant = DateTime(2026, 12, 5, 12);
    TastingEntry e(String id, int joursAvant, {String? user = 'moi', double? note, String? defaut}) => TastingEntry(
          id: id,
          wineId: 'w$id',
          userId: user,
          wineName: 'Vin $id',
          rating: note,
          fault: defaut,
          consumedAt: maintenant.subtract(Duration(days: joursAvant)),
        );

    test('les miennes, sans note ni défaut, des trente derniers jours, la plus récente d\'abord', () {
      final liste = degustationsANoter([
        e('vieille', 40),
        e('notee', 2, note: 8),
        e('bouchonnee', 3, defaut: 'cork'),
        e('ami', 1, user: 'ami'),
        e('hier', 1),
        e('semaine', 7),
      ], moi: 'moi', maintenant: maintenant);
      expect(liste.map((x) => x.id), ['hier', 'semaine']);
      expect(degustationsANoter([e('semaine', 7), e('deux', 2)], moi: 'moi', maintenant: maintenant, jours: 5).map((x) => x.id),
          ['deux']);
    });
  });

  group('le rappel', () {
    test('par défaut : le lendemain 11 h pour un vin du soir, sinon dans deux heures', () {
      expect(RappelDeDegustation.parDefaut(DateTime(2026, 12, 5, 20)), RappelDeDegustation.demainMatin);
      expect(RappelDeDegustation.parDefaut(DateTime(2026, 12, 5, 13)), RappelDeDegustation.deuxHeures);
    });

    test('les heures visées', () {
      final soir = DateTime(2026, 12, 5, 22, 30);
      expect(RappelDeDegustation.ceSoir.cible(soir), DateTime(2026, 12, 6, 21));
      expect(RappelDeDegustation.ceSoir.cible(DateTime(2026, 12, 5, 18)), DateTime(2026, 12, 5, 21));
      expect(RappelDeDegustation.demainMatin.cible(soir), DateTime(2026, 12, 6, 11));
      expect(RappelDeDegustation.demainMatin.cible(DateTime(2026, 12, 5, 8)), DateTime(2026, 12, 5, 11));
      expect(RappelDeDegustation.deuxHeures.cible(soir), DateTime(2026, 12, 6, 0, 30));
      expect(RappelDeDegustation.sans.cible(soir), isNull);
      expect(RappelDeDegustation.depuis('ce_soir'), RappelDeDegustation.ceSoir);
      expect(RappelDeDegustation.depuis('x'), isNull);
    });
  });

  group('la fiche du scan gardée par la dégustation', () {
    test('les colonnes de wines, sans les vides', () {
      const v = VinBuDehors(
        nom: 'Gigondas',
        appellation: 'Gigondas',
        cuvee: '  ',
        alcool: 14.5,
        accords: ['agneau'],
        debutGarde: 2023,
        finGarde: 2034,
        elevageMois: 18,
        metaApogee: {'apogee_source': 'ia_sommelier'},
      );
      final c = v.colonnesDeLaFiche;
      expect(c['appellation'], 'Gigondas');
      expect(c.containsKey('cuvee_parcel'), isFalse);
      expect(c['alcohol_pct'], 14.5);
      expect(c['ai_food_pairings'], ['agneau']);
      expect(c['ideal_drinking_start'], 2023);
      expect(c['ideal_drinking_end'], 2034);
      expect(c['elevage_months'], 18);
      expect(c['external_links'], {'apogee_source': 'ia_sommelier'});
      expect(const VinBuDehors(nom: 'Vin').colonnesDeLaFiche, isEmpty, reason: 'rétrocompatible : rien de plus qu\'avant');
    });
  });

  group('le sommelier depuis Consulter', () {
    test('un sujet stable, de la forme que la fonction chat accepte, qui se relit de l\'adresse', () {
      final id = SujetDeChat.identifiantDeConsultation(nom: 'Gigondas', domaine: 'Santa Duc', millesime: 2019);
      expect(id, SujetDeChat.identifiantDeConsultation(nom: ' gigondas ', domaine: 'SANTA DUC', millesime: 2019));
      expect(id, isNot(SujetDeChat.identifiantDeConsultation(nom: 'Gigondas', domaine: 'Santa Duc', millesime: 2018)));
      expect(RegExp(r'^(vin|carte):[A-Za-z0-9_-]{1,100}$').hasMatch('vin:$id'), isTrue);
      final sujet = SujetDeChat.vin(wineId: id, nom: 'Gigondas', millesime: '2019', domaine: 'Santa Duc', type: 'red')!;
      final relu = SujetDeChat.depuisLAdresse(sujet.adresse)!;
      expect(relu.cle, sujet.cle);
      expect(relu.titre, 'Gigondas 2019');
      expect(relu.domaine, 'Santa Duc');
    });
  });

  group('la fiche gardée respecte la base', () {
    test('élevage borné (0 à 600 mois, types connus), cépages avec leur part', () {
      final c = const VinBuDehors(
        nom: 'Rioja',
        elevageType: 'Barrique',
        elevageMois: 900,
        cepages: ['Tempranillo'],
        grapes: [Grape(name: 'Tempranillo', pct: 90), Grape(name: 'Graciano', pct: 10)],
      ).colonnesDeLaFiche;
      expect(c['elevage_type'], 'barrique');
      expect(c.containsKey('elevage_months'), isFalse, reason: 'au-delà de 600 mois, la base refuserait la ligne');
      expect(const VinBuDehors(nom: 'x', elevageType: 'chêne neuf').colonnesDeLaFiche.containsKey('elevage_type'), isFalse);
      expect(const VinBuDehors(nom: 'x', elevageMois: -1).colonnesDeLaFiche.containsKey('elevage_months'), isFalse);
      const v = VinBuDehors(nom: 'Rioja', cepages: ['Tempranillo'], grapes: [Grape(name: 'Tempranillo', pct: 90)]);
      expect(v.cepagesDeLaFiche, [
        {'name': 'Tempranillo', 'pct': 90}
      ]);
      expect(const VinBuDehors(nom: 'x', cepages: ['Syrah']).cepagesDeLaFiche, [
        {'name': 'Syrah', 'pct': null}
      ]);
    });
  });

  group('les relances', () {
    test('le rappel groupé (77777) s\'éteint quand il n\'en reste qu\'une, qui sonne seule', () async {
      SharedPreferences.setMockInitialValues({});
      final notif = _FausseNotif();
      final service = PostTastingNotificationService(localNotifications: notif);
      await service.scheduleForTasting(tastingId: 't1', wineName: 'Gigondas', targetTime: DateTime.now().add(const Duration(hours: 3)));
      await service.scheduleForTasting(tastingId: 't2', wineName: 'Cornas', targetTime: DateTime.now().add(const Duration(hours: 3)));
      notif.annulees.clear();
      notif.reprogrammees.clear();
      await service.dismiss('t1');
      expect(notif.annulees, contains(77777));
      expect(notif.reprogrammees, ['t2']);
    });

    test('l\'heure annoncée est l\'heure effective de la relance', () async {
      SharedPreferences.setMockInitialValues({});
      final service = PostTastingNotificationService();
      final voulue = DateTime.now().add(const Duration(hours: 2));
      final prevue = await service.scheduleForTasting(tastingId: 't9', wineName: 'Gigondas', targetTime: voulue);
      expect((await service.getPending()).single.scheduledAt, prevue);
    });

    test('un JSON d\'avant (bouteille seule) se relit ; une relance de dégustation se range sous sa clé', () {
      final ancienne = PendingTastingNotification.fromJson(jsonDecode(jsonEncode({
        'bottleId': 'b1',
        'wineName': 'Gigondas',
        'vintage': 2019,
        'scheduledAt': '2026-12-05T20:00:00.000',
        'checkedOutAt': '2026-12-05T19:00:00.000',
      })) as Map<String, dynamic>);
      expect(ancienne.cle, 'b1');
      expect(ancienne.tastingId, isNull);
      expect(ancienne.isExternal, isFalse);
      expect(ancienne.vise('b1'), isTrue);

      final nouvelle = PendingTastingNotification(
        bottleId: '',
        wineName: 'Gigondas',
        scheduledAt: DateTime(2026, 12, 6, 11),
        checkedOutAt: DateTime(2026, 12, 5, 22),
        tastingId: 't1',
        wineId: 'w1',
        wineGrapes: const ['Grenache'],
        isExternal: true,
        locationName: 'Le Vagabond',
      );
      final relue = PendingTastingNotification.fromJson(jsonDecode(jsonEncode(nouvelle.toJson())) as Map<String, dynamic>);
      expect(relue.cle, 't1');
      expect(relue.vise('t1'), isTrue);
      expect(relue.vise(''), isFalse);
      expect(relue.wineGrapes, ['Grenache']);
      expect(relue.isExternal, isTrue);
      expect(relue.locationName, 'Le Vagabond');
      expect(relue.reportee(DateTime(2026, 12, 6, 21)).tastingId, 't1');
    });

    test('noter ou supprimer la dégustation éteint sa relance (dismiss par l\'identifiant de la dégustation)', () async {
      SharedPreferences.setMockInitialValues({});
      final service = PostTastingNotificationService();
      await service.scheduleForTasting(
        tastingId: 't1',
        wineName: 'Gigondas',
        targetTime: DateTime.now().add(const Duration(hours: 2)),
      );
      await service.schedulePostCheckout(bottleId: 'b2', wineName: 'Cornas');
      expect((await service.getPending()).map((n) => n.cle).toSet(), {'t1', 'b2'});
      await service.dismiss('t1');
      expect((await service.getPending()).map((n) => n.cle), ['b2']);
      await service.dismiss('');
      expect((await service.getPending()).length, 1);
    });
  });
}

class _Cave extends StateNotifier<String?> implements CurrentCellarNotifier {
  _Cave(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FausseNotif extends LocalNotificationService {
  final annulees = <int>[];
  final reprogrammees = <String>[];

  @override
  Future<void> cancelReminder(int id) async => annulees.add(id);

  @override
  Future<void> scheduleTastingReminder({
    required String bottleId,
    required String wineName,
    int? vintage,
    Duration delay = const Duration(hours: 1, minutes: 30),
    bool deguste = false,
  }) async =>
      reprogrammees.add(bottleId);

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}
