// 24/12 — l'import lit maintenant des listes entières ; une cave de plus de mille vins doit se relire en entier.
// Le serveur rend mille lignes au plus, sans dire qu'il en reste.

import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:chatmelier/features/offline/data/offline_storage_service.dart';
import 'package:chatmelier/shared/utils/toutes_les_lignes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../offline/faux_serveur.dart';

/// Le stockage d'un navigateur plein : tout s'y lit, une cave entière n'y entre pas.
class _StockagePlein extends OfflineStorageService {
  _StockagePlein(super.prefs);

  @override
  Future<void> saveCachedBottles(String cellarId, List bottles) async => throw StateError('QuotaExceededError');
}

void main() {
  test('les pages se suivent jusqu\'à la dernière, sans trou ni doublon', () async {
    for (final n in [0, 1, 999, 1000, 1001, 2500]) {
      final tout = [for (var i = 0; i < n; i++) {'id': i}];
      final demandes = <(int, int)>[];
      final lues = await toutesLesLignes((de, a) async {
        demandes.add((de, a));
        return tout.skip(de).take(a - de + 1).toList();
      });
      expect([for (final l in lues) l['id']], [for (var i = 0; i < n; i++) i], reason: '$n lignes');
      expect(demandes.length, n ~/ 1000 + 1, reason: '$n lignes');
    }
  });

  group('une cave de 1 200 vins', () {
    late FauxServeur serveur;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      serveur = FauxServeur();
      serveur.table('cellars')['cave'] = {'id': 'cave', 'name': 'Ma cave'};
      for (var i = 0; i < 1200; i++) {
        serveur.table('wines')['vin$i'] = {'id': 'vin$i', 'name': 'Vin $i', 'type': 'red', 'country': 'France', 'region': 'Bordeaux'};
        serveur.table('bottles')['b$i'] = {
          'id': 'b$i',
          'cellar_id': 'cave',
          'wine_id': 'vin$i',
          'quantity': 1,
          'status': 'in_cellar',
          'added_by': FauxServeur.moi,
          'owner_id': FauxServeur.moi,
          'created_at': '2026-12-24T10:00:00Z',
        };
      }
    });

    test('se relit en entier, chaque vin une fois', () async {
      final prefs = await SharedPreferences.getInstance();
      final depot = CellarRepository(await serveur.client(), OfflineStorageService(prefs));
      final lues = await depot.getBottles('cave');
      expect({for (final b in lues) b.id}, hasLength(1200));
      expect(lues, hasLength(1200));
      expect(serveur.lectures, 2);
      expect(depot.copieDesBouteilles('cave'), anyOf(isNull, hasLength(1200)));
    });

    test('s\'affiche même si le navigateur n\'a plus la place de la garder', () async {
      final prefs = await SharedPreferences.getInstance();
      final depot = CellarRepository(await serveur.client(), _StockagePlein(prefs));
      expect(await depot.getBottles('cave'), hasLength(1200));
    });
  });
}
