import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/prix_de_rail.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('un prix nu, sans symbole, avec le prix au litre à côté', () {
    PrixDuRail lire(List<(String, double)> l) => PrixDuRail.lire([for (final (t, h) in l) (texte: t, hauteur: h)]);
    expect(lire([('4.99', 0.02)]).prix, 4.99);
    expect(lire([('.6,99', 0.02)]).prix, 6.99);
    // « 1L = », tel que le téléphone le lit vraiment.
    for (final litre in ['75cl 1L = £6.65', '1L-£6.65', 'IL=£ 6.65', '1L = 6.65']) {
      expect(lire([(litre, 0.008), ('4.99', 0.02)]).prix, 4.99, reason: litre);
      expect(lire([(litre, 0.008)]).prix, isNull, reason: litre);
    }
    // Ce qui reste du prix au litre quand la ligne est coupée : son « £ » ne le fait pas passer devant le grand prix.
    expect(lire([('£9.99', 0.006), ('4.99', 0.02)]).prix, 4.99);
    expect(lire([('£9.99', 0.018), ('75.00', 0.02)]).prix, 9.99);
  });

  ColonneOcrBouteille rail(List<(String, double)> lignes) => MoteurReconnaissanceLocaleAr.colonneDepuisEtiquette(
        boite: const BoiteBouteille(ymin: 0.2, xmin: 0.4, ymax: 0.6, xmax: 0.5),
        lignes: const [LigneOcrAr(texte: 'OYSTER BAY', ymin: 0.4, xmin: 0.41, ymax: 0.42, xmax: 0.49)],
        lignesPrix: [
          for (var i = 0; i < lignes.length; i++)
            LigneOcrAr(texte: lignes[i].$1, ymin: 0.62 + i * 0.02, xmin: 0.41, ymax: 0.62 + i * 0.02 + lignes[i].$2, xmax: 0.49),
        ],
      );
  PrixDuRail lire(List<String> lignes, {double? niveau}) =>
      PrixDuRail.lire([for (final t in lignes) (texte: t, hauteur: 0.01)], niveau: niveau);

  test('un prix de rayon, comme l’appareil le lit vraiment', () {
    const attendus = <String, double?>{
      '£8.50': 8.50,
      '8,95 €': 8.95,
      '8.95€': 8.95,
      '£9': 9,
      '£14.00': 14,
      '€ 12,90': 12.90,
      'CHF 19.80': 19.80,
      // Les centimes à part, en petit
      '4€50': 4.50,
      '4 € 50': 4.50,
      '12€90': 12.90,
      '£8 50': 8.50,
      // Le point perdu
      '£850': 8.50,
      '£1450': 14.50,
      '£950': 9.50,
      // Le volume n'est pas des centimes
      '8€ 75cl': 8,
      '£7 75cl': 7,
      // Sans symbole, sur une étiquette de rail
      '8,95': 8.95,
      '13.99': 13.99,
      // Le symbole lu comme une lettre, les chiffres comme d'autres lettres
      'E2860': 28.60,
      'E12': 12,
      'L8.50': 8.50,
      'SI780': 17.80,
      // Ni un degré, ni une contenance, ni un prix au litre
      '12,50% vol': null,
      '0,75 L': null,
      '10,67 €/L': null,
      'per 75cl': null,
      // Ni un code, ni une cuvée
      'L1': null,
      'S07': null,
      'Lot 20': null,
    };
    attendus.forEach((t, p) => expect(lire([t]).prix, p, reason: t));
  });

  test('sans sa virgule, un prix reste à confirmer : la partie entière seule est juste', () {
    expect(lire(['£28.60']).sur, isTrue);
    expect(lire(['8,95 €']).sur, isTrue);
    expect(lire(['12€90']).sur, isTrue);
    final sans = lire(['E2860']);
    expect((sans.sur, sans.centimes), (false, true));
    final entier = lire(['E28']);
    expect((entier.sur, entier.centimes, entier.prix), (false, false, 28));
    // Deux lectures identiques ne prouvent rien : la même image, mal lue deux fois.
    expect(lire(['E2849', 'E2849']).sur, isFalse);
    // Une seule lecture avec la virgule l'emporte sur toutes les autres.
    expect(lire(['E2849', 'E2849', '£28.60']).prix, 28.60);
  });

  test('« £120 » : cent vingt chez un caviste, douze au supermarché, rien si l’on ne sait pas où l’on est', () {
    expect(lire(['£120']).prix, isNull);
    expect(lire(['£120'], niveau: 90).prix, 120);
    expect(lire(['£120'], niveau: 11).prix, 12);
    expect(lire(['E97'], niveau: 90).prix, 97);
    expect(lire(['E97'], niveau: 11).prix, 9);
    expect(lire(['E97']).prix, isNull);
  });

  test('le prix au litre laisse la place au prix', () {
    final p = rail([('11,93 €/L', 0.004), ('8,95 €', 0.012)]).prix;
    expect(p.prix, 8.95);
    expect(p.ancien, isNull);
  });

  test('sans symbole, c’est le plus grand nombre de l’étiquette', () {
    expect(rail([('11,93', 0.004), ('8,95', 0.012)]).prix.prix, 8.95);
  });

  test('l’ancien prix, l’offre et la monnaie', () {
    final p = rail([('£10', 0.012), ('Was £14', 0.005), ('Sparks', 0.004), ('2 for £18', 0.004)]).prix;
    expect(p.prix, 10);
    expect(p.ancien, 14);
    expect(p.lot, '2 for £18');
    expect(p.mention, 'Sparks');
    expect(p.devise, 'GBP');
    expect(lire(['8,95 €']).devise, 'EUR');
    expect(lire(['8,95']).devise, isNull);
  });

  test('une remise dit de combien le prix a baissé', () {
    final net = lire(['£10.00', 'Save £3']);
    expect((net.prix, net.remise, net.ancien), (10, 3, 13));
    expect(lire(['£10.00', 'SAVE £150']).remise, 1.50, reason: 'le point perdu');
    expect(lire(['£10.00', 'save 25%']).mention, '-25%');
    // Sans la virgule du prix, l'ancien ne se calcule pas : il serait faux au centime.
    final approche = lire(['E10', 'Save £3']);
    expect((approche.prix, approche.remise, approche.ancien), (10, 3, null));
    expect(lire(['£4.00', 'Save £50']).remise, isNull, reason: 'plus que le prix : un chiffre mal lu');
  });

  test('le nom écrit sur le rail complète l’étiquette, sans ses prix', () {
    final c = rail([('Oyster Bay Pinot Noir', 0.005), ('£9 50', 0.012), ('SAVE 20%', 0.004)]);
    expect(c.texte, 'OYSTER BAY oyster bay pinot noir');
    expect(c.couleurIndice, 'red');
    expect(c.prix.prix, 9.50);
    expect(c.prix.mention, '-20%');
  });
}
