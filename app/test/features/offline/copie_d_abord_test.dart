// Retours des 22 et 23/12 : rien de visible sans réseau, et trente secondes d'écran vide en réseau
// faible. La copie du téléphone se montre tout de suite, le serveur la remplace quand il répond.

import 'dart:async';
import 'dart:io';

import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/features/offline/data/offline_storage_service.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/providers/copie_puis_serveur.dart';
import 'package:chatmelier/shared/providers/supabase_provider.dart';
import 'package:chatmelier/shared/services/nettoyage_de_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'faux_serveur.dart';

const _cave = '22222222-2222-4222-8222-222222222222';
const _vin = '33333333-3333-4333-8333-333333333333';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late FauxServeur serveur;
  late SupabaseClient supabase;

  Map<String, dynamic> bouteille(String id) => {
        'id': id, 'cellar_id': _cave, 'wine_id': _vin, 'quantity': 1, 'status': 'in_cellar', //
        'created_at': '2026-09-01T00:00:00Z',
      };

  setUp(() async {
    // Les étiquettes se préchargent sur le disque : un dossier pour les y mettre.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
    SharedPreferences.setMockInitialValues({NettoyageDeSession.cleCompte: FauxServeur.moi});
    prefs = await SharedPreferences.getInstance();
    serveur = FauxServeur();
    serveur.table('cellars')[_cave] = {'id': _cave, 'name': 'London', 'owner_id': 'caro', 'created_at': '2026-09-01T00:00:00Z'};
    serveur.table('wines')[_vin] = {'id': _vin, 'name': 'Tempier', 'wine_type': 'red'};
    serveur.table('cellar_members')['m1'] = {
      'id': 'm1', 'cellar_id': _cave, 'user_id': FauxServeur.moi, 'role': 'viewer', //
      'cellars': serveur.table('cellars')[_cave],
    };
    serveur.table('bottles')['b1'] = bouteille('b1');
    serveur.table('cellar_furniture')['f1'] = {'id': 'f1', 'cellar_id': _cave, 'name': 'Cave à vin', 'columns': 6, 'rows': 6};
    serveur.table('tasting_log')['44444444-4444-4444-8444-444444444444'] = {
      'id': '44444444-4444-4444-8444-444444444444', 'user_id': FauxServeur.moi, 'wine_id': _vin, 'rating': 8, //
      'consumed_at': '2026-12-20T20:00:00Z',
    };
    supabase = await serveur.client();
  });

  /// L'app, à un lancement : mêmes réglages du téléphone, rien en mémoire.
  ProviderContainer lancer({String? compte = FauxServeur.moi}) {
    final c = ProviderContainer(overrides: [
      sharedPreferencesInstanceProvider.overrideWithValue(prefs),
      supabaseProvider.overrideWithValue(supabase),
      monIdentifiantProvider.overrideWithValue(compte),
      currentUserProvider.overrideWithValue(null),
    ]);
    addTearDown(c.dispose);
    c.listen(userCellarsProvider, (_, __) {});
    c.listen(bottlesProvider(_cave), (_, __) {});
    c.listen(cellarFurnitureProvider(_cave), (_, __) {});
    c.listen(tastingLogProvider, (_, __) {});
    return c;
  }

  Future<void> toutLire(ProviderContainer c) => Future.wait([
        c.read(userCellarsProvider.future),
        c.read(bottlesProvider(_cave).future),
        c.read(cellarFurnitureProvider(_cave).future),
        c.read(tastingLogProvider.future),
      ]);

  Future<void> laisserPasser() => Future<void>.delayed(const Duration(milliseconds: 60));

  test('sans réseau, tout ce que le téléphone a lu est là : caves, rôle, bouteilles, meubles, journal', () async {
    await toutLire(lancer());
    serveur.coupe = true;

    final c = lancer();
    await toutLire(c);
    expect(c.read(userCellarsProvider).value!.single['role'], 'viewer', reason: 'pas « admin » par défaut');
    expect(c.read(bottlesProvider(_cave)).value!.single.wine?.name, 'Tempier');
    expect(c.read(cellarFurnitureProvider(_cave)).value!.single.name, 'Cave à vin');
    expect(c.read(tastingLogProvider).value!.single.rating, 8);
  });

  test('réseau lent : la copie d\'abord, puis la réponse du serveur, sans écran vide entre les deux', () async {
    await toutLire(lancer());
    serveur.table('bottles')['b2'] = bouteille('b2');

    final c = lancer();
    final vues = <int?>[];
    c.listen(bottlesProvider(_cave), (_, etat) => vues.add(etat.valueOrNull?.length), fireImmediately: true);
    expect(await c.read(bottlesProvider(_cave).future), hasLength(1), reason: 'la copie, sans attendre');
    await laisserPasser();
    expect(c.read(bottlesProvider(_cave)).value, hasLength(2));
    expect(vues.skipWhile((n) => n == null), everyElement(isNotNull), reason: 'jamais revidé');
  });

  test('le réseau revient : ce qui n\'avait pas pu se lire se relit tout seul', () async {
    var coupe = true;
    final p = FutureProvider<List<int>>((ref) => copiePuisServeur(
          ref,
          cle: 'essai',
          copie: () => [1],
          serveur: () async => coupe ? throw TimeoutException('coupé') : [1, 2],
        ));
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.listen(p, (_, __) {});
    expect(await c.read(p.future), [1]);
    await laisserPasser();
    expect(c.read(lecturesDuServeurProvider).dejaLue('essai'), isFalse);

    coupe = false;
    c.read(lecturesDuServeurProvider).reprendre();
    await laisserPasser();
    expect(c.read(p).value, [1, 2]);
    expect(c.read(lecturesDuServeurProvider).dejaLue('essai'), isTrue);
  });

  test('hors ligne déclaré : un geste se voit tout de suite, sans attendre le serveur', () async {
    var copie = [1];
    var lectures = 0;
    final p = FutureProvider<List<int>>((ref) => copiePuisServeur(ref, cle: 'essai', copie: () => copie, serveur: () async {
          if (++lectures > 1) await Completer<void>().future;
          return copie;
        }));
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.listen(p, (_, __) {});
    await c.read(p.future);
    await laisserPasser();
    c.read(isOnlineProvider.notifier).state = false;
    copie = [1, 2];
    c.invalidate(p);
    expect(await c.read(p.future).timeout(const Duration(seconds: 1)), [1, 2]);
  });

  test('après un geste, la relecture attend le serveur : jamais l\'ancienne copie', () async {
    await toutLire(lancer());
    final c = lancer();
    await toutLire(c);
    await laisserPasser();
    serveur.table('bottles')['b2'] = bouteille('b2');
    c.invalidate(bottlesProvider(_cave));
    expect(await c.read(bottlesProvider(_cave).future), hasLength(2));
  });

  test('ni copie ni réseau : une erreur qui se dit, pas une cave vide', () async {
    FutureProvider<List<int>> lire({List<int> Function()? aDefaut}) => FutureProvider((ref) => copiePuisServeur(
        ref, cle: 'essai', copie: () => null, serveur: () async => throw TimeoutException('coupé'), aDefaut: aDefaut));
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await expectLater(c.read(lire().future), throwsA(isA<TimeoutException>()));
    expect(await c.read(lire(aDefaut: () => const []).future), isEmpty);
  });

  test('la copie d\'un autre compte ne se montre pas', () async {
    await toutLire(lancer());
    final depot = CellarRepository(supabase, OfflineStorageService(prefs));
    expect(depot.copieDesCaves(), hasLength(1));
    expect(depot.copieDesBouteilles(_cave), hasLength(1));
    await prefs.setString(NettoyageDeSession.cleCompte, 'un-autre-compte');
    expect(depot.copieDesCaves(), isNull);
    expect(depot.copieDesBouteilles(_cave), isNull);
    expect(depot.copieDesMeubles(_cave), isNull);
  });

  test('une vieille copie ne réécrit aucune fiche en base', () async {
    serveur.table('wines')[_vin]!.addAll({
      'region': 'Provence', 'appellation': 'Bandol', 'vintage': 2020, //
      'ideal_drinking_start': 1990, 'ideal_drinking_end': 1991,
    });
    await toutLire(lancer());
    await OfflineStorageService(prefs).saveLastSelectedCellarId(_cave);
    serveur.coupe = true;
    final c = lancer();
    final avant = serveur.ecritures;
    expect(await c.read(apogeeBackfillProvider.future), 0);
    expect(await c.read(elevageBackfillProvider.future), 0);
    expect(serveur.ecritures, avant);
  });
}
