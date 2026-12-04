// L'équilibre de la cave par régions et pays (1.20.0) : d'où viennent les bouteilles, ce qui domine, et les
// grandes régions absentes — d'abord hors du pays qui domine.
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/carte_des_regions.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

Bottle _b(String id, String region, String pays, {int n = 1, String type = 'red', String? appellation}) => Bottle(
      id: id,
      cellarId: 'c',
      wineId: 'w$id',
      addedBy: 'u',
      ownerId: 'u',
      createdAt: DateTime(2026, 12, 4),
      quantity: n,
      wine: Wine(id: 'w$id', name: 'Vin $id', type: type, country: pays, region: region, appellation: appellation),
    );

void main() {
  setUp(() => Langue.code = 'fr');

  test('une cave de Provence : la concentration se dit, et les découvertes viennent d\'abord d\'ailleurs', () {
    final c = CarteDesRegions.analyser([
      _b('1', 'Provence', 'France', n: 5),
      _b('2', 'Bourgogne', 'France', n: 2, appellation: 'Mercurey'),
      _b('3', 'Provence', 'France', n: 1),
    ]);
    expect(c.total, 8);
    expect(c.regions.first.nom, 'Provence');
    expect(c.concentration, contains('France'), reason: 'un seul pays');
    expect(c.aDecouvrir.map((r) => r.nom), isNot(contains('Bourgogne')), reason: 'déjà en cave');
    expect(c.aDecouvrir.first.pays, isNot('France'), reason: 'hors du pays qui domine d\'abord');
    expect(c.aDecouvrir.map((r) => r.pays).toSet().length, c.aDecouvrir.length, reason: 'un pays par découverte');
  });

  test('ni spiritueux, ni bouteilles bues, ni lignes vides', () {
    final bue = _b('4', 'Rioja', 'Espagne');
    final c = CarteDesRegions.analyser([
      _b('1', 'Islay', 'Écosse', type: 'whisky'),
      _b('2', 'Loire', 'France', n: 0),
      bue.copyWith(status: 'consumed'),
    ]);
    expect(c.total, 0);
    expect(c.aDecouvrir, isEmpty);
  });

  test('une région à plus de la moitié de la cave, dans plusieurs pays', () {
    final c = CarteDesRegions.analyser([
      _b('1', 'Bordeaux', 'France', n: 6, appellation: 'Pauillac'),
      _b('2', 'Toscane', 'Italie', n: 2),
    ]);
    expect(c.concentration, contains('Bordeaux'));
    expect(c.aDecouvrir.map((r) => r.nom), isNot(contains('Toscane')));
  });
}
