import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Audit du 01/12 : un autre compte sur le même téléphone ne doit pas voir la cave du premier.
class _Caves extends Fake implements CellarRepository {
  String compte = 'flavien';
  int lectures = 0;

  @override
  List<Map<String, dynamic>>? copieDesCaves() => null;

  @override
  Future<List<Map<String, dynamic>>> cavesDuServeur() => getUserCellarsWithRole();

  @override
  Future<List<Map<String, dynamic>>> getUserCellarsWithRole() async {
    lectures++;
    return [
      {'cellar_id': 'cave-$compte', 'role': 'admin', 'cellars': {'id': 'cave-$compte', 'name': compte}},
    ];
  }

  @override
  Future<List<Bottle>> getBottles(String cellarId) async => const [];
}

void main() {
  test('la cave se relit quand le compte change, et pas à chaque renouvellement de session', () async {
    final caves = _Caves();
    final compte = StateProvider<String?>((ref) => 'flavien');
    final c = ProviderContainer(overrides: [
      cellarRepositoryProvider.overrideWithValue(caves),
      monIdentifiantProvider.overrideWith((ref) => ref.watch(compte)),
    ]);
    addTearDown(c.dispose);
    c.listen(userCellarsProvider, (_, __) {});
    expect((await c.read(userCellarsProvider.future)).single['cellar_id'], 'cave-flavien');

    // Le même compte, une session renouvelée : rien ne se relit.
    c.read(compte.notifier).state = 'flavien';
    await c.read(userCellarsProvider.future);
    expect(caves.lectures, 1);

    caves.compte = 'caro';
    c.read(compte.notifier).state = 'caro';
    expect((await c.read(userCellarsProvider.future)).single['cellar_id'], 'cave-caro');

    caves.compte = 'personne';
    c.read(compte.notifier).state = null;
    await c.read(userCellarsProvider.future);
    expect(caves.lectures, 3);
  });
}
