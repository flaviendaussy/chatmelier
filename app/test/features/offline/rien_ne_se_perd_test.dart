// Lot 1.1 (audit du 01/12) : ce qui est fait hors ligne arrive au serveur, une fois et entier.
//
// Avant : une réponse perdue créait un second vin et une seconde bouteille ; boire une bouteille
// ajoutée hors ligne passait pour fait sans rien écrire ; la note donnée pendant l'envoi de sa
// dégustation s'effaçait ; un geste refusé repartait toutes les quinze secondes, sans fin.

import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:chatmelier/features/journal/data/degustation_rapide.dart';
import 'package:chatmelier/features/journal/data/tasting_deletion_service.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/offline/data/offline_storage_service.dart';
import 'package:chatmelier/features/offline/data/sync_service.dart';
import 'package:chatmelier/features/offline/domain/offline_action.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'faux_serveur.dart';

const _cave = '22222222-2222-4222-8222-222222222222';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FauxServeur serveur;
  late SupabaseClient supabase;
  late OfflineStorageService stockage;
  late CellarRepository depot;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    stockage = OfflineStorageService(await SharedPreferences.getInstance());
    serveur = FauxServeur();
    serveur.table('cellars')[_cave] = {'id': _cave, 'name': 'Ma Cave', 'owner_id': FauxServeur.moi, 'created_at': '2026-09-01T00:00:00Z'};
    supabase = await serveur.client();
    depot = CellarRepository(supabase, stockage);
  });

  Future<SyncResult> synchroniser({bool automatique = false}) => http.runWithClient(
        () => SyncService(supabase: supabase, offlineStorage: stockage, enrichir: false)
            .processPendingActions(automatique: automatique),
        () => MockClient((r) async => serveur.coupe ? throw http.ClientException('coupé', r.url) : http.Response('', 200)),
      );

  Future<String> ajouter() async =>
      (await depot.addBottle(cellarId: _cave, wineName: 'Crozes-Hermitage', vintage: 2021, region: 'Rhône', quantity: 2)).id;

  group('une réponse perdue ne fait pas de doublon', () {
    test('la bouteille est arrivée, sa réponse non : une seule, au bout du compte', () async {
      serveur.reponsesPerdues.add('bottles');
      final id = await ajouter();
      expect(id, startsWith('temp_'), reason: 'faute de réponse, l\'app la garde en attente');
      expect(serveur.table('bottles'), hasLength(1), reason: 'elle est pourtant arrivée');

      final r = await synchroniser();
      expect(r.failed, 0, reason: r.errors.join('\n'));
      expect(serveur.table('bottles'), hasLength(1));
      expect(serveur.table('wines'), hasLength(1));
      expect(serveur.table('bottles').keys.single, OfflineAction.idReel(id));
      expect(stockage.getQueue(), isEmpty);
      expect(stockage.getCachedBottles(_cave).map((b) => b.id), [OfflineAction.idReel(id)]);
    });

    test('le vin est arrivé, sa réponse non', () async {
      serveur.reponsesPerdues.add('wines');
      await ajouter();
      expect((await synchroniser()).failed, 0);
      expect(serveur.table('wines'), hasLength(1));
      expect(serveur.table('bottles'), hasLength(1));
    });

    test('perdue aussi pendant la synchronisation', () async {
      serveur.coupe = true;
      await ajouter();
      serveur
        ..coupe = false
        ..reponsesPerdues.addAll(['wines', 'bottles']);
      expect((await synchroniser()).failed, 1);
      expect((await synchroniser()).failed, 1);
      expect((await synchroniser()).failed, 0);
      expect(serveur.table('wines'), hasLength(1));
      expect(serveur.table('bottles'), hasLength(1));
    });

    test('la cave aussi', () async {
      serveur.reponsesPerdues.add('cellars');
      final cave = await depot.createCellar(name: 'Chez Mamie');
      expect(cave.id, startsWith('temp_'));
      expect((await synchroniser()).failed, 0);
      expect(serveur.table('cellars').values.where((c) => c['name'] == 'Chez Mamie'), hasLength(1));
    });

    test('un envoi d\'avant la 90 (sans identifiant préparé) ne se dédouble pas non plus', () async {
      await stockage.enqueueAction(OfflineAction(type: OfflineActionType.addBottle, cellarId: _cave, data: {
        'temp_bottle_id': 'temp_1764600000000',
        'cellar_id': _cave,
        'wine_name': 'Chablis',
        'vintage': 2022,
        'region': 'Bourgogne',
      }));
      serveur.reponsesPerdues.add('bottles');
      expect((await synchroniser()).failed, 1);
      expect((await synchroniser()).failed, 0);
      expect(serveur.table('bottles'), hasLength(1));
      expect(serveur.table('wines'), hasLength(1));
    });
  });

  group('ce qu\'on fait d\'une bouteille ajoutée hors ligne', () {
    test('la boire : décomptée et notée, avec ses vrais identifiants', () async {
      serveur.coupe = true;
      final id = await ajouter();
      await depot.consumeBottle(id, cellarId: _cave, rating: 8);
      serveur.coupe = false;

      final r = await synchroniser();
      expect(r.failed, 0, reason: r.errors.join('\n'));
      final bouteille = serveur.table('bottles').values.single;
      expect(bouteille['quantity'], 1);
      final degustation = serveur.table('tasting_log').values.single;
      expect(degustation['rating'], 8);
      expect(degustation['bottle_id'], bouteille['id']);
      expect(degustation['wine_id'], bouteille['wine_id']);
      expect(stockage.getQueue(), isEmpty);
    });

    test('la déplacer, la supprimer, la corriger : rien ne passe pour fait avant elle', () async {
      const autre = '33333333-3333-4333-8333-333333333333';
      serveur.table('cellars')[autre] = {'id': autre, 'name': 'Autre', 'owner_id': FauxServeur.moi};
      serveur.coupe = true;
      final id = await ajouter();
      await depot.updateBottle(id, notes: 'Cadeau de Caro');
      await depot.moveBottleToCellar(bottleId: id, sourceCellarId: _cave, targetCellarId: autre, quantityToMove: 2);
      serveur.coupe = false;
      expect((await synchroniser()).failed, 0);
      final bouteille = serveur.table('bottles').values.single;
      expect(bouteille['notes'], 'Cadeau de Caro');
      expect(bouteille['cellar_id'], autre);
    });

    test('si la bouteille est refusée, la dégustation attend ; elle ne se perd pas', () async {
      serveur.coupe = true;
      final id = await ajouter();
      await depot.consumeBottle(id, cellarId: _cave, rating: 9);
      serveur
        ..coupe = false
        ..refusees.add('bottles');
      expect((await synchroniser()).failed, 2);
      final attente = stockage.getQueue().firstWhere((a) => a.type == OfflineActionType.consumeBottle);
      expect(attente.status, OfflineActionStatus.pending);
      expect(attente.retryCount, 0, reason: 'attendre son tour n\'est pas échouer');

      serveur.refusees.clear();
      expect((await synchroniser()).failed, 0);
      expect(serveur.table('tasting_log').values.single['rating'], 9);
    });

    test('bue, puis l\'ajout retiré de la file : la dégustation s\'écrit avec son vin', () async {
      serveur.coupe = true;
      final id = await ajouter();
      await stockage.queueAction(OfflineAction(type: OfflineActionType.consumeBottle, cellarId: _cave, data: {
        'bottle_id': id,
        'wine_name': 'Crozes-Hermitage',
        'rating': 7,
      }));
      final ajout = stockage.getQueue().firstWhere((a) => a.type == OfflineActionType.addBottle);
      await stockage.removeAction(ajout.id);
      serveur.coupe = false;
      expect((await synchroniser()).failed, 0);
      expect(serveur.table('tasting_log').values.single['rating'], 7);
      expect(serveur.table('wines').values.single['name'], 'Crozes-Hermitage');
    });

    test('une bouteille provisoire que plus rien n\'annonce ne reste pas en double dans la cave', () async {
      serveur.coupe = true;
      await ajouter();
      serveur.coupe = false;
      expect((await depot.getBottles(_cave)).where((b) => b.id.startsWith('temp_')), hasLength(1));
      await stockage.saveQueue(const []);
      expect(await depot.getBottles(_cave), isEmpty);
    });
  });

  group('la note donnée au mauvais moment', () {
    const vin = '44444444-4444-4444-8444-444444444444';
    const ligne = '55555555-5555-4555-8555-555555555555';
    DegustationRapide rapide() => DegustationRapide(supabase, stockage, TasteProfileService());
    Future<void> degustationEnFile() => stockage.queueAction(OfflineAction(
          id: ligne,
          type: OfflineActionType.consumeBottle,
          data: {'wine_id': vin, 'wine_name': 'Barolo', 'is_external': true},
        ));

    test('pendant que sa dégustation part : elle suit, au lieu de s\'effacer', () async {
      await degustationEnFile();
      serveur.pendant = (methode, table) async {
        if (table != 'tasting_log' || methode != 'POST') return;
        serveur.pendant = null;
        await rapide().completer(ligne, {'rating': 9.5, 'rating_scale': 10});
      };
      expect((await synchroniser()).failed, 0);
      expect((await synchroniser()).failed, 0);
      expect(serveur.table('tasting_log')[ligne]!['rating'], 9.5);
      expect(stockage.getQueue(), isEmpty);
    });

    test('en file avant sa dégustation refusée : elle entre dans la ligne qui attend', () async {
      await degustationEnFile();
      await stockage.queueAction(OfflineAction(type: OfflineActionType.updateTasting, data: {'tasting_id': ligne, 'rating': 4.0}));
      serveur.refusees.add('tasting_log');
      await synchroniser();
      serveur.refusees.clear();
      await synchroniser();
      expect(serveur.table('tasting_log')[ligne]!['rating'], 4.0);
      expect(stockage.getQueue(), isEmpty);
    });
  });

  group('ce que le serveur refuse', () {
    test('se représente de moins en moins souvent, sans jamais s\'effacer', () async {
      serveur.coupe = true;
      await ajouter();
      serveur
        ..coupe = false
        ..refusees.add('wines');
      expect((await synchroniser(automatique: true)).failed, 1);
      var a = stockage.getQueue().single;
      expect(a.retryCount, 1);
      expect(a.reprendreApres!.difference(DateTime.now()).inSeconds, inInclusiveRange(10, 15));

      final avant = serveur.ecritures;
      expect((await synchroniser(automatique: true)).failed, 0, reason: 'pas avant l\'heure');
      expect(serveur.ecritures, avant);
      expect(SyncService(supabase: supabase, offlineStorage: stockage).resteAEnvoyer(), isFalse);

      for (var i = 0; i < 6; i++) {
        await synchroniser();
      }
      a = stockage.getQueue().single;
      expect(a.retryCount, 7);
      expect(a.reprendreApres!.difference(DateTime.now()).inMinutes, inInclusiveRange(350, 360));

      await stockage.retryFailedActions();
      a = stockage.getQueue().single;
      expect((a.retryCount, a.reprendreApres), (0, null), reason: '« Réessayer » repart de zéro');
      serveur.refusees.clear();
      expect((await synchroniser(automatique: true)).failed, 0);
      expect(serveur.table('bottles'), hasLength(1));
    });

    test('une coupure n\'est pas un refus : rien ne s\'espace', () async {
      serveur.coupe = true;
      await ajouter();
      serveur.coupe = false;
      serveur.pendant = (_, __) async => throw http.ClientException('Connection reset by peer');
      expect((await synchroniser(automatique: true)).failed, 1);
      final a = stockage.getQueue().single;
      expect((a.retryCount, a.reprendreApres), (0, null));
    });

    test('un geste qu\'une autre version a inventé n\'est pas pris pour un ajout de bouteille', () async {
      SharedPreferences.setMockInitialValues({
        'chatmelier_offline_sync_queue': '[{"id":"x","type":"gesteDeDemain","data":{"wine_name":"?"}}]',
      });
      stockage = OfflineStorageService(await SharedPreferences.getInstance());
      expect(stockage.getQueue(), isEmpty);
    });
  });

  group('supprimer une dégustation', () {
    const vin = '44444444-4444-4444-8444-444444444444';
    const ligne = '55555555-5555-4555-8555-555555555555';
    TastingDeletionService service() => TastingDeletionService(supabase, stockage, TasteProfileService());

    test('hors ligne : la suppression attend, et part au retour du réseau', () async {
      serveur.table('wines')[vin] = {'id': vin, 'name': 'Barolo'};
      serveur.table('tasting_log')[ligne] = {'id': ligne, 'wine_id': vin};
      serveur.coupe = true;
      final r = await service().supprimer(ligne);
      expect((r.supprimeeEnLigne, r.enAttente), (false, true));
      serveur.coupe = false;
      expect((await synchroniser()).failed, 0);
      expect(serveur.table('tasting_log'), isEmpty);
    });

    test('un refus du serveur se dit, et n\'attend pas pour rien', () async {
      serveur.refusees.add('tasting_log');
      final r = await service().supprimer(ligne);
      expect((r.supprimeeEnLigne, r.enAttente), (false, false));
      expect(stockage.getQueue(), isEmpty);
    });

    test('pas encore partie (bue dehors) : elle ne ressuscite pas', () async {
      await stockage.queueAction(OfflineAction(
          id: ligne, type: OfflineActionType.consumeBottle, data: {'wine_id': vin, 'wine_name': 'Barolo', 'is_external': true}));
      await service().supprimer(ligne);
      expect((await synchroniser()).failed, 0);
      expect(serveur.table('tasting_log'), isEmpty);
      expect(stockage.getQueue(), isEmpty);
    });

    test('pas encore partie (de la cave) : la bouteille sort quand même', () async {
      final id = await ajouter();
      serveur.coupe = true;
      await stockage.queueAction(OfflineAction(
          id: ligne, type: OfflineActionType.consumeBottle, cellarId: _cave, data: {'bottle_id': id, 'quantity': 1, 'rating': 8}));
      await service().supprimer(ligne);
      serveur.coupe = false;
      expect((await synchroniser()).failed, 0);
      expect(serveur.table('bottles')[id]!['quantity'], 1);
      expect(serveur.table('tasting_log'), isEmpty);
    });
  });

  test('corriger un champ et changer la photo en une fois : les deux restent', () async {
    const vin = '44444444-4444-4444-8444-444444444444';
    serveur.table('wines')[vin] = {'id': vin, 'name': 'Barolo'};
    await depot.updateWine(vin, userOverrides: ['name'], imageUrl: 'https://x/y.jpg');
    expect(serveur.table('wines')[vin]!['external_links'], {'user_overrides': ['name'], 'image_url': 'https://x/y.jpg'});
  });
}
