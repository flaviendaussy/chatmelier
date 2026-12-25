import 'dart:io';

import 'package:chatmelier/features/cellar/data/lignes_d_import.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/import_de_cave.dart';
import 'package:chatmelier/features/cellar/domain/vin_importe.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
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

  group('Par lots (24/12)', () {
    Future<ResultatDImport> parLots(List<ImportedWineCandidate> v, Future<void> Function(List<ImportedWineCandidate>) ranger,
            {void Function(int)? progres, bool Function()? continuer}) =>
        ImportDeCave.rangerParLots(v, ranger, estUneCoupure: (e) => e is SocketException, progres: progres, continuer: continuer, pause: Duration.zero);

    test('cinq cents vins en dix envois, dans l\'ordre de la liste', () async {
      final choisis = vins(500), envois = <int>[], faits = <int>[];
      final r = await parLots(choisis, (lot) async => envois.add(lot.length), progres: faits.add);
      expect((r.ranges.length, r.bouteilles, r.erreur), (500, 1000, null));
      expect(r.ranges, choisis);
      expect(envois, List.filled(10, 50));
      expect(faits, [for (var i = 50; i <= 500; i += 50) i]);
    });

    test('une coupure se retente une fois, avec les mêmes vins', () async {
      final envois = <List<String>>[];
      final r = await parLots(vins(120), (lot) async {
        envois.add([for (final v in lot) v.idDeLaBouteille]);
        if (envois.length == 2) throw const SocketException('coupé');
      });
      expect((r.ranges.length, r.erreur), (120, null));
      expect(envois[2], envois[1], reason: 'les mêmes identifiants : la base laisse ce qui est déjà entré');
    });

    test('plus de réseau : ce qui est rangé l\'est, le reste attend', () async {
      var envois = 0;
      final choisis = vins(200);
      final r = await parLots(choisis, (lot) async {
        if (++envois > 1) throw const SocketException('coupé');
      });
      expect(r.ranges, choisis.sublist(0, 50));
      expect(r.erreur, isA<SocketException>());
      expect(envois, 3);
    });

    test('un vin refusé par la base ne retient pas les quarante-neuf autres', () async {
      final choisis = vins(100);
      final r = await parLots(choisis, (lot) async {
        if (lot.any((v) => v.name == 'Vin 37')) throw StateError('refusé');
      });
      expect({for (final v in choisis) v.name}.difference({for (final v in r.ranges) v.name}), {'Vin 37'});
      expect(r.bouteilles, 198);
      expect(r.erreur, isA<StateError>());
    });

    test('tout est refusé : on n\'essaie pas cinq cents fois', () async {
      var envois = 0;
      final r = await parLots(vins(500), (_) async {
        envois++;
        throw StateError('cave fermée');
      });
      expect(r.ranges, isEmpty);
      expect(envois, lessThan(20));
    });

    test('« Arrêter » s\'entend entre deux envois', () async {
      var envois = 0;
      final r = await parLots(vins(500), (_) async => envois++, continuer: () => envois < 3);
      expect((r.ranges.length, r.erreur), (150, null));
    });
  });

  group('Ce qu\'un vin importé devient en base', () {
    final bandol = ImportedWineCandidate(
        name: 'La Migoua', producer: 'Domaine Tempier', vintage: 2016, region: 'Provence', country: 'France', appellation: 'Bandol', quantity: 3, bottleSize: '1.5L', rack: '4');

    test('une fiche et une bouteille liées, avec des identifiants qui ne changent pas', () {
      final fiche = LignesDImport.fiche(bandol), bouteille = LignesDImport.bouteille(bandol, cave: 'cave', moi: 'moi');
      expect((fiche['id'], fiche['name'], fiche['producer'], fiche['vintage'], fiche['wine_type'], fiche['appellation']),
          (bouteille['wine_id'], 'La Migoua', 'Domaine Tempier', 2016, 'red', 'Bandol'));
      expect((bouteille['cellar_id'], bouteille['owner_id'], bouteille['quantity'], bouteille['bottle_size'], bouteille['rack'], bouteille['status']),
          ('cave', 'moi', 3, '1.5L', '4', 'in_cellar'));
      expect(LignesDImport.fiche(bandol)['id'], fiche['id']);
      expect(fiche.containsKey('created_by'), isFalse, reason: 'la base l\'écrit elle-même');
    });

    test('la garde est estimée tout de suite, au lieu de mille requêtes à l\'ouverture de la cave', () {
      final fiche = LignesDImport.fiche(bandol);
      expect(fiche['ideal_drinking_start'], greaterThanOrEqualTo(2016));
      expect(fiche['ideal_drinking_end'], greaterThan(fiche['ideal_drinking_start'] as int));
      expect(fiche['peak_drinking_start'], isNotNull);
      expect(fiche['elevage_type'], isNotNull);
      expect(fiche['user_overrides'], isEmpty);
    });

    test('la garde écrite dans la liste est celle de la personne', () {
      final fiche = LignesDImport.fiche(ImportedWineCandidate(name: 'Talbot', vintage: 2005, appellation: 'Saint-Julien', country: 'France', drinkStart: 2015, drinkEnd: 2030));
      expect((fiche['ideal_drinking_start'], fiche['ideal_drinking_end']), (2015, 2030));
      expect(fiche['user_overrides'], containsAll(['ideal_drinking_start', 'ideal_drinking_end']));
    });

    test('un champagne sans année n\'a pas de garde inventée', () {
      final fiche = LignesDImport.fiche(ImportedWineCandidate(name: 'Grande Cuvée', producer: 'Krug', type: 'sparkling', appellation: 'Champagne', country: 'France'));
      expect((fiche['vintage'], fiche['ideal_drinking_start']), (null, null));
    });
  });

  group('Un import déjà fait se retrouve, et se retire d\'un geste', () {
    Bottle bouteille(int i, DateTime le, {String nom = 'Château Talbot', String status = 'in_cellar'}) => Bottle(
          id: '$i', cellarId: 'c', wineId: 'w$i', addedBy: 'u', ownerId: 'u', createdAt: le, status: status, //
          wine: Wine(id: 'w$i', name: nom, type: 'red', country: 'France', region: ''),
        );
    final midi = DateTime.utc(2026, 12, 24, 12);

    test('cent soixante-treize « Unknown Wine » entrés en dix secondes', () {
      final cave = [
        for (var i = 0; i < 173; i++) bouteille(i, midi.add(Duration(milliseconds: 60 * i)), nom: i % 6 == 0 ? 'Château Margaux Selection 2024' : 'Unknown Wine ID 38-$i'),
        // Le reste de la cave, ajouté à la main les autres jours, n'y est pour rien.
        for (var i = 200; i < 230; i++) bouteille(i, midi.subtract(Duration(days: i, minutes: 3 * i))),
      ]..shuffle();
      final import = ImportPasse.trouver(cave).single;
      expect((import.nombre, import.rate, import.le), (173, true, midi));
      expect(import.bouteilles.map((b) => int.parse(b.id)), everyElement(lessThan(173)));
    });

    test('un import réussi aussi, sans être dit raté', () {
      final import = ImportPasse.trouver([for (var i = 0; i < 203; i++) bouteille(i, midi.add(Duration(milliseconds: 40 * i)))]).single;
      expect((import.nombre, import.rate), (203, false));
    });

    test('six bouteilles scannées à la suite ne sont pas un import, ni celles déjà bues', () {
      expect(ImportPasse.trouver([for (var i = 0; i < 6; i++) bouteille(i, midi.add(Duration(seconds: 5 * i)))]), isEmpty);
      expect(ImportPasse.trouver([for (var i = 0; i < 20; i++) bouteille(i, midi.add(Duration(seconds: 90 * i)))]), isEmpty);
      expect(ImportPasse.trouver([for (var i = 0; i < 20; i++) bouteille(i, midi, status: 'consumed')]), isEmpty);
    });
  });

  test('plus un mot de « Privilège » ni de vidéo dans l\'écran d\'import', () {
    final code = File('lib/features/cellar/presentation/excel_import_screen.dart').readAsStringSync();
    for (final mot in ['_freeBatchSize', 'Privilège', 'pause vidéo', 'Gratuit : 15', 'showRewardedAd']) {
      expect(code, isNot(contains(mot)));
    }
  });
}
