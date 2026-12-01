import 'dart:io';

import 'package:chatmelier/features/cellar/data/excel_import_service.dart';
import 'package:chatmelier/features/cellar/domain/import_de_cave.dart';
import 'package:flutter_test/flutter_test.dart';

/// Audit du 01/12 (P0) : l'import Excel ne rangeait que quinze vins, disait « Import terminé ! » et
/// refermait l'écran. Le reste de la cave était perdu.
void main() {
  List<ImportedWineCandidate> vins(int n) =>
      [for (var i = 0; i < n; i++) ImportedWineCandidate.fromJson({'name': 'Vin $i', 'type': 'red', 'quantity': 2})];

  test('deux cents vins choisis, deux cents rangés, sans compte payant', () async {
    final choisis = vins(200);
    final faits = <int>[];
    final r = await ImportDeCave.ranger(choisis, (_) async {}, progres: faits.add);
    expect(r.ranges, choisis);
    expect(r.bouteilles, 400);
    expect(r.erreur, isNull);
    expect(faits.last, 200);
  });

  test('un vin refusé n\'arrête pas les autres, et reste seul dans la liste', () async {
    final choisis = vins(10);
    final r = await ImportDeCave.ranger(choisis, (v) async {
      if (v.name == 'Vin 4') throw StateError('refusé');
    });
    expect(r.ranges, hasLength(9));
    expect(r.ranges.map((v) => v.name), isNot(contains('Vin 4')));
    expect(r.erreur, isA<StateError>());
  });

  test('trois refus d\'affilée : on s\'arrête, ce qui est rangé ne se refait pas', () async {
    final choisis = vins(20);
    var essais = 0;
    final r = await ImportDeCave.ranger(choisis, (v) async {
      essais++;
      if (essais > 5) throw StateError('plus de réseau');
    });
    expect(r.ranges, hasLength(5));
    expect(essais, 8);
    final restants = choisis.where((v) => !r.ranges.contains(v));
    expect(restants, hasLength(15));
  });

  test('l\'écran fermé arrête l\'import', () async {
    var n = 0;
    final r = await ImportDeCave.ranger(vins(50), (_) async => n++, continuer: () => n < 7);
    expect(r.ranges, hasLength(7));
  });

  test('plus un mot de « Privilège » ni de vidéo dans l\'écran d\'import', () {
    final code = File('lib/features/cellar/presentation/excel_import_screen.dart').readAsStringSync();
    for (final mot in ['_freeBatchSize', 'Privilège', 'pause vidéo', 'Gratuit : 15', 'showRewardedAd']) {
      expect(code, isNot(contains(mot)));
    }
  });
}
