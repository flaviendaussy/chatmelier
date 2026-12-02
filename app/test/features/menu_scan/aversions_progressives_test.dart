// Flavien, 02/12 : « les pénalités doivent être progressives, pas fixes ». Camille, qui n'aime pas les
// tanins, était à 74 % pour un Saint-Joseph (tanins 7 : sous le seuil de 7,5, aucun malus).
import 'package:chatmelier/features/auth/domain/aversion.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/menu_scan/domain/explication_du_score.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_table_matcher_engine.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

MenuWine vin(String nom, {required double t, double a = 6, double b = 6, double o = 3}) => MenuWine(
    id: nom, name: nom, producer: '', wineType: 'red',
    metrics: MenuWineRadarMetrics(tannins: t, acidity: a, body: b, fruit: 6, oak: o, minerality: 5, butteriness: 0, sweetness: 0));

final morgon = vin('Morgon', t: 5, a: 6.5, b: 6, o: 2);
final saintJoseph = vin('Saint-Joseph', t: 7, a: 5.5, b: 7, o: 4);
final madiran = vin('Madiran', t: 9.5, a: 6, b: 9, o: 6);

void main() {
  setUp(() => Langue.code = 'fr');

  test('la part réveillée croît avec les tanins, de rien au plein', () {
    expect(Aversion.tanins.partReveillee(4), 0);
    expect(Aversion.tanins.partReveillee(6.5), closeTo(0.5, 1e-9));
    expect(Aversion.tanins.partReveillee(8.5), 1);
    expect(Aversion.tanins.partReveillee(9.5), 1);
    expect(Aversion.alcool.partReveillee(9), 0);
  });

  test('« pour vous » : le malus suit les tanins, sans saut', () {
    const camille = TasteProfile(id: 'c', name: 'Camille', isPrimary: true, favoriteTypes: ['Rouge'],
        favoriteRegions: ['Beaujolais'], favoriteGrapes: ['Gamay'], dislikedCharacteristics: ['tanin'], palaisDeDepart: {'tannin': 3});
    double malus(MenuWine w) =>
        ExplicationDuScore.expliquer(w, camille)!.raisons.where((r) => r.phrase.startsWith('Des tanins marqués')).firstOrNull?.points ?? 0;
    expect(malus(morgon), greaterThan(-5), reason: 'à 5, à peine');
    expect(malus(saintJoseph), inInclusiveRange(-18, -12), reason: 'à 7, déjà sensible');
    expect(malus(madiran), -25, reason: 'à 9,5, le plafond');
  });

  test('à table : Camille n\'est plus à son aise avec le Saint-Joseph, et le choix ne tombe plus sur lui', () {
    const guests = [
      GuestProfile(id: 'f', name: 'Flavien', favoriteTypes: ['Rouge']),
      GuestProfile(id: 'a', name: 'Arthur', favoriteTypes: ['Rouge'], archetype: 'Grands Rouges Puissants'),
      GuestProfile(id: 'c', name: 'Camille', favoriteTypes: ['Rouge'], dislikedCharacteristics: ['tanin']),
    ];
    final classement = MenuTableMatcherEngine.classerLaCarte(menuWines: [saintJoseph, morgon, madiran], guests: guests);
    double camilleSur(MenuWine w) => classement.firstWhere((r) => r.menuWine.id == w.id).guestScores['c']!;
    expect(camilleSur(morgon) - camilleSur(saintJoseph), greaterThanOrEqualTo(10));
    expect(camilleSur(saintJoseph) - camilleSur(madiran), greaterThanOrEqualTo(10), reason: 'progressif : le Madiran coûte encore plus');
    expect(classement.first.menuWine.id, isNot('Saint-Joseph'));
    expect(classement.firstWhere((r) => r.menuWine.id == 'Madiran').aversionAlerts, hasLength(1));
    expect(classement.firstWhere((r) => r.menuWine.id == 'Morgon').aversionAlerts, isEmpty);
  });

  group('plus aucune falaise (03/12)', () {
    const camille = GuestProfile(id: 'c', name: 'Camille', favoriteTypes: ['Rouge'], dislikedCharacteristics: ['tanin']);
    double accord(MenuWine w) => MenuTableMatcherEngine.classerLaCarte(menuWines: [w], guests: const [camille]).single.harmonyScore;

    test('l\'accord de la table glisse avec les tanins, sans saut à l\'alerte', () {
      final juste = accord(vin('Avant', t: 7.4));
      final apres = accord(vin('Apres', t: 7.6));
      expect((juste - apres).abs(), lessThan(4), reason: 'avant : 18 points d\'un coup en passant 0,75');
      expect(accord(vin('Peu', t: 5)), greaterThan(accord(vin('Beaucoup', t: 9))));
    });

    test('une valeur illisible ne réveille rien', () {
      expect(Aversion.tanins.partReveillee(double.nan), 0);
      expect(Aversion.douceur.partReveillee(double.infinity), 0);
    });

    test('les tanins ne se reprochent qu\'à un rouge', () {
      MenuWine blanc(double t) => MenuWine(id: 'b$t', name: 'Blanc', producer: '', wineType: 'white',
          metrics: MenuWineRadarMetrics(tannins: t, acidity: 6, body: 5, fruit: 6, oak: 2, minerality: 5, butteriness: 0, sweetness: 0));
      final c = const GuestProfile(id: 'c', name: 'Camille', favoriteTypes: ['Blanc'], dislikedCharacteristics: ['tanin']);
      final sans = const GuestProfile(id: 's', name: 'Sans', favoriteTypes: ['Blanc']);
      double score(GuestProfile g) => MenuTableMatcherEngine.classerLaCarte(menuWines: [blanc(8)], guests: [g]).single.guestScores[g.id]!;
      expect(score(c), score(sans), reason: 'un blanc lu à 8 de tanins ne coûte rien à qui ne les aime pas');
    });

    test('un vin muté (Porto) réveille l\'aversion au sucre, même sans famille de palais', () {
      final porto = MenuWine(id: 'p', name: 'Porto Tawny 10 ans', producer: '', wineType: 'fortified', region: 'Douro',
          metrics: MenuWineRadarMetrics(tannins: 4, acidity: 5, body: 7, fruit: 7, oak: 3, minerality: 3, butteriness: 0, sweetness: 0));
      const sucre = GuestProfile(id: 'x', name: 'Léa', favoriteTypes: ['Rouge'], dislikedCharacteristics: ['sucré']);
      const neutre = GuestProfile(id: 'y', name: 'Paul', favoriteTypes: ['Rouge']);
      double score(GuestProfile g) => MenuTableMatcherEngine.classerLaCarte(menuWines: [porto], guests: [g]).single.guestScores[g.id]!;
      expect(score(neutre) - score(sucre), greaterThanOrEqualTo(15));
    });

    test('« pour vous » : un peu de tanins se dit en nuance', () {
      const p = TasteProfile(id: 'c', name: 'Camille', isPrimary: true, favoriteTypes: ['Rouge'],
          favoriteRegions: ['Beaujolais'], favoriteGrapes: ['Gamay'], dislikedCharacteristics: ['tanin'], palaisDeDepart: {'tannin': 3});
      final phrases = ExplicationDuScore.expliquer(vin('Souple', t: 6), p)!.raisons.map((r) => r.phrase);
      expect(phrases, contains('Un peu de tanins, que vous n\'aimez pas'));
      expect(phrases, isNot(contains('Des tanins marqués, que vous n\'aimez pas')));
    });
  });
}
