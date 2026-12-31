import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ColonneOcrBouteille rail(List<(String, double)> lignes) => MoteurReconnaissanceLocaleAr.colonneDepuisEtiquette(
        boite: const BoiteBouteille(ymin: 0.2, xmin: 0.4, ymax: 0.6, xmax: 0.5),
        lignes: const [LigneOcrAr(texte: 'OYSTER BAY', ymin: 0.4, xmin: 0.41, ymax: 0.42, xmax: 0.49)],
        lignesPrix: [
          for (var i = 0; i < lignes.length; i++)
            LigneOcrAr(texte: lignes[i].$1, ymin: 0.62 + i * 0.02, xmin: 0.41, ymax: 0.62 + i * 0.02 + lignes[i].$2, xmax: 0.49),
        ],
      );
  double? prix(String t) => rail([(t, 0.01)]).prixLu;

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
      '£120': 120,
      // Le volume n'est pas des centimes
      '8€ 75cl': 8,
      '£7 75cl': 7,
      // Sans symbole, sur une étiquette de rail
      '8,95': 8.95,
      '13.99': 13.99,
      // Ni un degré, ni une contenance, ni un prix au litre
      '12,50% vol': null,
      '0,75 L': null,
      '10,67 €/L': 10.67,
      'per 75cl': null,
    };
    attendus.forEach((t, p) => expect(prix(t), p, reason: t));
  });

  test('le prix au litre laisse la place au prix', () {
    final c = rail([('11,93 €/L', 0.004), ('8,95 €', 0.012)]);
    expect(c.prixLu, 8.95);
    expect(c.prixBarreLu, isNull);
  });

  test('sans symbole, c’est le plus grand nombre de l’étiquette', () {
    expect(rail([('11,93', 0.004), ('8,95', 0.012)]).prixLu, 8.95);
  });

  test('l’ancien prix, l’offre et la monnaie', () {
    final c = rail([('£10', 0.012), ('Was £14', 0.005), ('Sparks', 0.004), ('2 for £18', 0.004)]);
    expect(c.prixLu, 10);
    expect(c.prixBarreLu, 14);
    expect(c.promoLotLu, '2 for £18');
    expect(c.deviseLue, 'GBP');
    expect(rail([('8,95 €', 0.01)]).deviseLue, 'EUR');
    expect(rail([('8,95', 0.01)]).deviseLue, isNull);
  });

  test('le nom écrit sur le rail complète l’étiquette, sans ses prix', () {
    final c = rail([('Oyster Bay Pinot Noir', 0.005), ('£9 50', 0.012), ('SAVE 20%', 0.004)]);
    expect(c.texte, 'OYSTER BAY oyster bay pinot noir 20');
    expect(c.couleurIndice, 'red');
    expect(c.prixLu, 9.50);
  });
}
