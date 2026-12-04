import 'package:flutter_test/flutter_test.dart';

import 'package:chatmelier/features/cellar/domain/apogee_backfill.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/domain/wine_service_advisor.dart';

/// La correction des apogées déjà écrites en base.
///
/// L'app lit tout à travers la hiérarchie de vérité (04/12) : la personne, puis une vérification en ligne,
/// puis le sommelier, puis l'estimation locale. Le rattrapage n'écrit plus que ce qui manque ou ce qui est
/// absurde : une fenêtre de l'IA qui tient physiquement n'est plus « corrigée » par une moyenne
/// d'appellation, et une fenêtre écrite par la personne n'est jamais touchée.
void main() {
  Wine vin({
    required String nom,
    required String region,
    String? appellation,
    String type = 'red',
    int? millesime,
    int? debut,
    int? fin,
    int? pic1,
    int? pic2,
    String? producteur,
    List<String> userOverrides = const [],
    Map<String, dynamic> liens = const {},
  }) =>
      Wine(
        id: 'w_$nom',
        name: nom,
        type: type,
        country: 'France',
        region: region,
        appellation: appellation,
        producer: producteur,
        vintage: millesime,
        drinkStart: debut,
        drinkEnd: fin,
        peakStart: pic1,
        peakEnd: pic2,
        userOverrides: userOverrides,
        liensExternes: liens,
      );

  group('🔧 Ce qui est corrigé', () {
    test('une fenêtre absente est toujours renseignée', () {
      // On passe de « rien » à « quelque chose » : ça vaut quel que soit l'écart.
      final c = ApogeeBackfill.aCorriger([
        vin(nom: 'Sans fenêtre', region: 'Bourgogne', appellation: 'Gevrey-Chambertin', millesime: 2018),
      ]);
      expect(c, hasLength(1));
      expect(c.first.ancienDebut, isNull);
      expect(c.first.source, SourceApogee.estimationStyle);
    });

    test('la charge écrite porte les quatre colonnes', () {
      final c = ApogeeBackfill.aCorriger([
        vin(nom: 'Château Suduiraut', region: 'Bordeaux', appellation: 'Sauternes', type: 'Moelleux', millesime: 2022),
      ]).single;
      expect(c.payload.keys, containsAll(<String>['ideal_drinking_start', 'ideal_drinking_end', 'peak_drinking_start', 'peak_drinking_end']));
      expect(c.payload['ideal_drinking_end'], greaterThan(2050), reason: 'Un grand Sauternes se garde plusieurs décennies.');
    });

    test('04/12 : une fenêtre absurde est remplacée (« 4–8 », avant la vendange)', () {
      final c = ApogeeBackfill.aCorriger([
        vin(nom: 'Pic en années', region: 'Bordeaux', appellation: 'Pauillac', millesime: 2015, debut: 2018, fin: 2035, pic1: 4, pic2: 8),
        vin(nom: 'Avant la vendange', region: 'Rhône', appellation: 'Côtes du Rhône', millesime: 2022, debut: 2019, fin: 2025),
      ], annee: 2026);
      expect(c, hasLength(2));
      expect(c[0].nouveauPicDebut, greaterThanOrEqualTo(2015));
      expect(c[1].nouveauDebut, greaterThanOrEqualTo(2022), reason: 'rien avant la vendange');
    });

    test('04/12 : un décalage à durée égale se voit (2020–2030 → 2025–2035)', () {
      const c = CorrectionApogee(
        wineId: 'w',
        ancienDebut: 2020,
        ancienneFin: 2030,
        nouveauDebut: 2025,
        nouvelleFin: 2035,
        nouveauPicDebut: 2028,
        nouveauPicFin: 2032,
      );
      expect(c.ecartAnnees, 5, reason: 'même durée, cinq ans plus tard : ce n\'est pas un écart nul');
      const pics = CorrectionApogee(
        wineId: 'w',
        ancienDebut: 2020,
        ancienneFin: 2030,
        ancienPicDebut: 2022,
        ancienPicFin: 2024,
        nouveauDebut: 2020,
        nouvelleFin: 2030,
        nouveauPicDebut: 2025,
        nouveauPicFin: 2028,
      );
      expect(pics.ecartAnnees, 4, reason: 'les pics comptent aussi');
    });

    test('04/12 : une ancienne estimation locale se recalcule quand la table a changé', () {
      final c = ApogeeBackfill.aCorriger([
        vin(
          nom: 'Domaine Rougier',
          region: 'Provence',
          appellation: 'IGP Mont-Caume',
          millesime: 2023,
          debut: 2027,
          fin: 2041,
          liens: const {'apogee_source': 'estimation_style'},
        ),
      ]);
      expect(c, hasLength(1), reason: 'le Châteauneuf-du-Pape deviné par le cépage (18 ans) n\'est plus la référence');
      expect(c.single.nouvelleFin - 2023, lessThan(12));
    });
  });

  group('🚫 Ce qui n\'est PAS touché', () {
    test('04/12 : une fenêtre de l\'IA qui tient physiquement est gardée, même courte', () {
      // Le Margaux 1987 « 1989–1999 », le Sauternes 2022 « 2023–2030 », So Sauternes, le Morgon : la
      // hiérarchie les garde. La vérification en ligne et le script de la base les reprendront.
      expect(
        ApogeeBackfill.aCorriger([
          vin(nom: 'Château X', region: 'Bordeaux', appellation: 'Margaux', millesime: 1987, debut: 1989, fin: 1999),
          vin(nom: 'So Sauternes', region: 'Bordeaux', appellation: 'Sauternes', type: 'Moelleux', millesime: 2022, debut: 2023, fin: 2030),
          vin(nom: 'Morgon Roches Noires', region: 'Beaujolais', appellation: 'Morgon', millesime: 2022, debut: 2024, fin: 2030),
        ]),
        isEmpty,
      );
    });

    test('04/12 : une fenêtre écrite par la personne est sacrée', () {
      expect(
        ApogeeBackfill.aCorriger([
          vin(
            nom: 'Ma cuvée',
            region: 'Bordeaux',
            appellation: 'Pauillac',
            millesime: 2015,
            debut: 2016,
            fin: 2018,
            userOverrides: const ['ideal_drinking_start', 'ideal_drinking_end'],
          ),
        ]),
        isEmpty,
      );
    });

    test('un vin sans millésime n\'est pas figé', () {
      expect(
        ApogeeBackfill.aCorriger([
          vin(nom: 'Champagne Brut', region: 'Champagne', appellation: 'Champagne', type: 'sparkling'),
        ]),
        isEmpty,
        reason: 'Sans millésime, la fenêtre n\'a pas de sens à être écrite en base.',
      );
    });

    test('un spiritueux n\'a pas d\'apogée', () {
      expect(
        ApogeeBackfill.aCorriger([
          vin(nom: 'Tomatin 12 ans', region: 'Highland', type: 'Spiritueux', millesime: 2012),
        ]),
        isEmpty,
        reason: 'On y suit le niveau de la bouteille, pas une courbe de garde.',
      );
    });
  });

  test('un domaine nommé sans fenêtre reçoit celle de SON domaine, pas de sa catégorie', () {
    final c = ApogeeBackfill.aCorriger([
      vin(nom: 'Château d\'Yquem', region: 'Bordeaux', appellation: 'Sauternes', type: 'Moelleux', millesime: 2010),
    ]).single;
    expect(c.nouvelleFin - 2010, greaterThan(60), reason: 'Yquem dépasse largement la catégorie Sauternes.');
  });
}
