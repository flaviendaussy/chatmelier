// Point du lot 0, § 8 : pour qui aime les rouges souples, un Barolo restait à 74 % (86 % sur les
// captures) : hors des plages qui plaisent, un axe rapportait encore des points jusqu'à 2,5 d'écart.
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/menu_scan/domain/explication_du_score.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => Langue.code = 'fr');

  MenuWine vin(String nom, {required double t, required double a, required double b, double o = 3}) => MenuWine(
      id: nom, name: nom, producer: 'Domaine', wineType: 'red',
      metrics: MenuWineRadarMetrics(tannins: t, acidity: a, body: b, fruit: 6, oak: o, minerality: 5, butteriness: 0, sweetness: 0));

  // Un palais des rouges bien établi (huit vins notés) : des tanins de 2 à 5, un corps moyen.
  const souple = TasteProfile(
    id: 'moi', name: 'Moi', isPrimary: true, favoriteTypes: ['Rouge'],
    palais: {'rouge': {'tannin': 0.35, 'body': 0.5, 'acidity': 0.55, 'oak': 0.25, 'sweetness': 0.05, 'evolution': 0.3}},
    observationsPalais: {'rouge': {'tannin': 8, 'body': 8, 'acidity': 8, 'oak': 6, 'sweetness': 8, 'evolution': 4}},
    zonesPalais: {'rouge': {'tannin': [(2.0, 5.0)], 'body': [(3.5, 6.5)], 'acidity': [(4.0, 7.0)], 'oak': [(1.0, 4.0)]}},
  );

  ExplicationDuScore score(MenuWine w) => ExplicationDuScore.expliquer(w, souple)!;

  test('un Barolo et un Madiran tombent sous les deux tiers ; Pinot et Morgon restent en tête', () {
    final barolo = score(vin('Barolo', t: 9, a: 8, b: 8, o: 5)).score;
    final madiran = score(vin('Madiran', t: 9.5, a: 6, b: 9, o: 6)).score;
    final pinot = score(vin('Bourgogne', t: 4, a: 7, b: 5)).score;
    final morgon = score(vin('Morgon', t: 5, a: 6.5, b: 6, o: 2)).score;
    final rhone = score(vin('Côtes du Rhône', t: 6, a: 5.5, b: 6.5)).score;
    expect(barolo, lessThanOrEqualTo(65));
    expect(madiran, lessThanOrEqualTo(65));
    expect(pinot, greaterThanOrEqualTo(88));
    expect(morgon, greaterThanOrEqualTo(88));
    expect(rhone, inInclusiveRange(78, 88), reason: 'un peu plus tannique : un peu moins, pas écarté');
    expect(pinot - barolo, greaterThanOrEqualTo(25));
  });

  test('« plus … que ce que vous aimez » coûte toujours ; « comme vous l\'aimez » ne coûte jamais', () {
    for (final w in [vin('Barolo', t: 9, a: 8, b: 8, o: 5), vin('Côtes du Rhône', t: 6, a: 5.5, b: 6.5), vin('Bourgogne', t: 4, a: 7, b: 5)]) {
      for (final r in score(w).raisons) {
        if (r.phrase.contains('que ce que vous aimez')) expect(r.points, lessThan(0), reason: '${w.name} : ${r.phrase}');
        if (r.phrase.contains('comme vous l')) expect(r.points, greaterThanOrEqualTo(0), reason: '${w.name} : ${r.phrase}');
      }
    }
  });

  test('sans plage connue, la tolérance autour du point préféré demeure', () {
    const sansPlage = TasteProfile(
      id: 'moi', name: 'Moi', isPrimary: true, favoriteTypes: ['Rouge'],
      palais: {'rouge': {'tannin': 0.35, 'body': 0.5, 'acidity': 0.55}},
      observationsPalais: {'rouge': {'tannin': 8, 'body': 8, 'acidity': 8}},
    );
    final e = ExplicationDuScore.expliquer(vin('Côtes du Rhône', t: 5, a: 5.5, b: 6.5), sansPlage)!;
    final tanins = e.raisons.where((r) => r.phrase.contains('tanni')).firstOrNull;
    expect(tanins?.points ?? 0, greaterThanOrEqualTo(0), reason: '1,5 point au-dessus du préféré, sans plage : encore dans la tolérance');
  });
}
