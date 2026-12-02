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
}
