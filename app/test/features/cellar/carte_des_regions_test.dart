// L'équilibre de la cave par régions et pays (1.20.0) : d'où viennent les bouteilles, ce qui domine, et les
// grandes régions absentes — d'abord hors du pays qui domine.
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/carte_des_regions.dart';
import 'package:chatmelier/features/cellar/domain/styles_de_vin.dart';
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

  // ── 04/12 : pays et régions regroupés ──

  test('« Italy » et « Italie » ne font qu\'un pays : le Piémont et la Toscane ne passent pas pour un ailleurs', () {
    final c = CarteDesRegions.analyser([
      _b('1', 'Veneto', 'Italy', n: 4),
      _b('2', 'Sicilia', 'Italie', n: 3),
    ]);
    expect(c.pays, hasLength(1));
    expect(c.pays.single.bouteilles, 7);
    expect(c.concentration, contains('Italie'), reason: 'un seul pays, dit dans la langue de l\'écran');
    expect(c.aDecouvrir.map((r) => r.pays), isNot(contains('Italie')));
    expect(c.aDecouvrir.map((r) => r.nom), containsAll(['Bourgogne']), reason: 'la première classique hors d\'Italie');
  });

  test('la casse ne fait pas deux pays ; les alias ne font pas deux régions', () {
    final c = CarteDesRegions.analyser([
      _b('1', 'Burgundy', 'FRANCE', appellation: 'Volnay'),
      _b('2', 'Bourgogne', 'France'),
      _b('3', 'Rhône', 'France'),
      _b('4', 'Rhone Valley', 'france'),
      _b('5', 'Vallée du Rhône', 'France'),
      _b('6', 'TOSCANA', 'Italy'),
      _b('7', 'Tuscany', 'Italie'),
      _b('8', 'Piedmont', 'Italy'),
      _b('9', 'languedoc', 'France'),
      _b('10', 'Languedoc', 'France'),
    ]);
    expect(c.pays.map((p) => p.bouteilles), [7, 3]);
    final regions = {for (final r in c.regions) r.nom: r.bouteilles};
    expect(regions, {'Vallée du Rhône': 3, 'Bourgogne': 2, 'Toscane': 2, 'languedoc': 2, 'Piémont': 1});
    Langue.code = 'en';
    expect(CarteDesRegions.nomDeRegion('Bourgogne'), 'Burgundy');
    expect(CarteDesRegions.nomDeRegion('languedoc'), 'languedoc', reason: 'une région inconnue reste telle quelle');
  });

  // ── 04/12 : les découvertes suivent le palais ──

  final caveDeProvence = [_b('1', 'Provence', 'France', n: 6)];
  List<String> noms(CarteDesRegions c) => [for (final r in c.aDecouvrir) r.nom];

  test('toutes les régions classiques ont leurs styles, et ils existent', () {
    for (final r in CarteDesRegions.classiques) {
      expect(r.styles, isNotEmpty, reason: r.nom);
      for (final id in r.styles) {
        expect(() => StylesDeVin.parId(id), returnsNormally, reason: '${r.nom} : $id');
      }
    }
  });

  test('qui fuit les tanins ne reçoit pas le Piémont ; qui fuit le bois, pas la Rioja', () {
    const sansTanins = TasteProfile(id: 'moi', name: 'Moi', isPrimary: true, dislikedCharacteristics: ['Trop tannique']);
    const sansBois = TasteProfile(id: 'moi', name: 'Moi', isPrimary: true, dislikedCharacteristics: ['Trop boisé']);
    expect(noms(CarteDesRegions.analyser(caveDeProvence)).first, 'Piémont', reason: 'sans palais, l\'ordre des classiques');
    final a = CarteDesRegions.analyser(caveDeProvence, profil: sansTanins, combien: 20);
    expect(noms(a), isNot(contains('Piémont')));
    expect(noms(a), contains('Douro'), reason: 'le porto reste : une région n\'est écartée que si tous ses vins heurtent');
    final b = CarteDesRegions.analyser(caveDeProvence, profil: sansBois, combien: 20);
    expect(noms(b), isNot(contains('Rioja')));
    expect(noms(b), contains('Bordeaux'), reason: 'le merlot de la rive droite est moins boisé');
  });

  test('un amateur de blancs vifs : la Moselle et Marlborough avant le Douro et Mendoza, « selon vos goûts »', () {
    const blancsVifs = TasteProfile(
      id: 'moi',
      name: 'Moi',
      isPrimary: true,
      palais: {
        'blanc': {'acidity': 0.85, 'body': 0.3, 'oak': 0.1, 'sweetness': 0.05},
      },
      observationsPalais: {
        'blanc': {'acidity': 6, 'body': 6, 'oak': 6, 'sweetness': 6},
      },
    );
    final c = CarteDesRegions.analyser(caveDeProvence, profil: blancsVifs);
    expect(noms(c).take(2).toSet(), {'Moselle', 'Marlborough'});
    expect(c.aDecouvrir.take(2).every((r) => r.procheDuPalais), isTrue);
    final tout = noms(CarteDesRegions.analyser(caveDeProvence, profil: blancsVifs, combien: 20));
    for (final rouge in ['Douro', 'Mendoza']) {
      expect(tout.indexOf(rouge), greaterThan(tout.indexOf('Moselle')), reason: rouge);
      expect(tout.indexOf(rouge), greaterThan(tout.indexOf('Marlborough')), reason: rouge);
    }
    expect(c.aDecouvrir.map((r) => r.pays).toSet().length, c.aDecouvrir.length, reason: 'toujours un pays par découverte');
  });

  test('un palais vierge garde l\'ordre des classiques, sans « selon vos goûts »', () {
    const vierge = TasteProfile(id: 'moi', name: 'Moi', isPrimary: true);
    final c = CarteDesRegions.analyser(caveDeProvence, profil: vierge);
    expect(noms(c), noms(CarteDesRegions.analyser(caveDeProvence)));
    expect(c.aDecouvrir.any((r) => r.procheDuPalais), isFalse);
  });
}
