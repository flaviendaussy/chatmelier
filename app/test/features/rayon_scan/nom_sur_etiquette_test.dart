import 'dart:math' show min;

import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/identite_bouteille_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/nom_sur_etiquette.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  (VinAChercher, String) v(String producteur, String nom, String couleur, {double? prix}) =>
      (VinAChercher(nom: nom, producteur: producteur, couleur: couleur, prix: prix), '$producteur · $nom');

  final base = IndexDesNoms<String>([
    v('Brancott Estate', 'Marlborough Pinot Noir', 'red'),
    v('Brancott Estate', 'Marlborough Sauvignon Blanc', 'white'),
    v('Villa Maria', 'Private Bin Sauvignon Blanc', 'white'),
    v('Concha y Toro', 'Casillero del Diablo Cabernet Sauvignon', 'red'),
    v('Concha y Toro', 'Casillero del Diablo Merlot', 'red'),
    v('Trapiche', 'Mendoza Malbec', 'red'),
    v('Campo Viejo', 'Rioja Reserva', 'red'),
    v('Campo Viejo', 'Rioja Tempranillo', 'red'),
    v('Yellow Tail', 'Shiraz', 'red'),
    v('Barefoot', 'Pinot Grigio', 'white'),
    v('Domaine Tempier', 'Bandol La Tourtine', 'red'),
    v('Domaine Tempier', 'Bandol Rosé', 'rose'),
    v('Louis Jadot', 'Bourgogne Pinot Noir', 'red'),
    v('Louis Latour', 'Bourgogne Chardonnay', 'white'),
    v('E. Guigal', 'Côtes du Rhône', 'red'),
    v('Penfolds', 'Koonunga Hill Shiraz Cabernet', 'red'),
    v('Penfolds', 'Bin 28 Shiraz', 'red'),
    v('Wolf Blass', 'Yellow Label Cabernet Sauvignon', 'red'),
    v('Tesco Finest', 'Malbec', 'red'),
    v('Château Beaumont', 'Haut-Médoc', 'red'),
    v('Clos des Papes', 'Châteauneuf-du-Pape', 'red'),
    v('Château Latour', 'Pauillac', 'red', prix: 520),
    v('Château Margaux', 'Margaux', 'red', prix: 480),
    v('Domaine Thevenet', 'Viré-Clessé', 'white'),
    v('Domaine Thevenot Le Brun', "Perles d'Or", 'white'),
    v('Oyster Bay', 'Marlborough Merlot', 'red'),
    v('M&S Classics', 'Classics Rioja Reserva', 'red'),
    v('Château Miraval', 'Miraval', 'rose'),
    v('William Fèvre', 'Chablis', 'white'),
    v('Taste the Difference', 'Fleurie', 'red'),
    v('Santa Rita', '120 Cabernet Sauvignon', 'red'),
  ]);

  String? lire(String texte, {List<LigneOcrAr> lignes = const [], double? prix}) =>
      base.chercher(NomSurEtiquette(texte, lignes: lignes, prix: prix, motConnu: base.connait))?.vin;

  // Étiquette → le vin écrit dessus, ou `null` : la base ne l'a pas, il ne faut rien affirmer.
  const etiquettes = <String, String?>{
    'BRANCOTT ESTATE MARLBOROUGH SAUVIGNON BLANC 2023': 'Brancott Estate · Marlborough Sauvignon Blanc',
    'CASILLERO DEL DIABLO RESERVA MERLOT': 'Concha y Toro · Casillero del Diablo Merlot',
    'CASILLERO DEL DIABLO RESERVA CABERNET SAUVIGNON': 'Concha y Toro · Casillero del Diablo Cabernet Sauvignon',
    'CAMPO VIEJO RIOJA RESERVA': 'Campo Viejo · Rioja Reserva',
    'CAMPO VIEJO RIOJA TEMPRANILLO': 'Campo Viejo · Rioja Tempranillo',
    'DOMAINE TEMPIER BANDOL LA TOURTINE 2020': 'Domaine Tempier · Bandol La Tourtine',
    'DOMAINE TEMPIER BANDOL ROSÉ': 'Domaine Tempier · Bandol Rosé',
    'LOUIS JADOT BOURGOGNE PINOT NOIR 2021': 'Louis Jadot · Bourgogne Pinot Noir',
    'LOUIS LATOUR BOURGOGNE CHARDONNAY': 'Louis Latour · Bourgogne Chardonnay',
    'yellow tail SHIRAZ': 'Yellow Tail · Shiraz',
    'YELLOWTAIL Shiraz Product of Australia': 'Yellow Tail · Shiraz',
    'TESCO FINEST MALBEC MENDOZA': 'Tesco Finest · Malbec',
    'CHATEAU BEAUMONT HAUT-MEDOC CRU BOURGEOIS': 'Château Beaumont · Haut-Médoc',
    'E. GUIGAL COTES DU RHONE': 'E. Guigal · Côtes du Rhône',
    'BAREFOOT PINOT GRIGIO': 'Barefoot · Pinot Grigio',
    'Villa Maria Private Bin SAUVIGNON BLANC': 'Villa Maria · Private Bin Sauvignon Blanc',
    'PENFOLDS BIN 28 SHIRAZ': 'Penfolds · Bin 28 Shiraz',
    'CLOS DES PAPES CHATEAUNEUF DU PAPE': 'Clos des Papes · Châteauneuf-du-Pape',
    'CHATEAU MARGAUX PREMIER GRAND CRU CLASSE MARGAUX': 'Château Margaux · Margaux',
    'THEVENOT LE BRUN PERLES D OR 2023': "Domaine Thevenot Le Brun · Perles d'Or",
    'M&S CLASSICS RIOJA RESERVA': 'M&S Classics · Classics Rioja Reserva',
    'TASTE THE DIFFERENCE FLEURIE': 'Taste the Difference · Fleurie',
    'SANTA RITA 120 CABERNET SAUVIGNON': 'Santa Rita · 120 Cabernet Sauvignon',
    'MIRAVAL COTES DE PROVENCE': 'Château Miraval · Miraval',
    // Le voisin de rayon : même région, même cépage, autre maison.
    'Oyster Bay MARLBOROUGH PINOT NOIR 2022': null,
    'Oyster Bay MARLBOROUGH SAUVIGNON BLANC': null,
    'Catena MALBEC High Mountain Vines MENDOZA': null,
    'CUNE RIOJA RESERVA 2018': null,
    'Joseph Drouhin BOURGOGNE PINOT NOIR': null,
    'JACOBS CREEK SHIRAZ CABERNET': null,
    '19 CRIMES CABERNET SAUVIGNON': null,
    'CHATEAU PEYRABON HAUT-MEDOC CRU BOURGEOIS': null,
    'FAMILLE PERRIN COTES DU RHONE RESERVE': null,
    'CLOS SAINT JEAN CHATEAUNEUF DU PAPE': null,
    'CHATEAU PALMER MARGAUX': null,
    'TASTE THE DIFFERENCE CHABLIS': null,
    // La même maison, un autre vin.
    'CASILLERO DEL DIABLO RESERVA CARMENERE': null,
    'CAMPO VIEJO RIOJA GARNACHA': null,
    'CAMPO VIEJO RIOJA GRAN RESERVA': null,
    'DOMAINE TEMPIER BANDOL': null,
    'LOUIS LATOUR BOURGOGNE PINOT NOIR': null,
    'Louis Latour ARDECHE CHARDONNAY': null,
    "PENFOLDS MAX'S SHIRAZ": null,
    'PENFOLDS BIN 389 CABERNET SHIRAZ': null,
    'yellow tail MERLOT': null,
    'yellow tail': null,
    'TESCO FINEST RIOJA RESERVA': null,
    'BAREFOOT PINOT NOIR': null,
    'VILLA MARIA PRIVATE BIN PINOT GRIS': null,
    'WOLF BLASS RED LABEL SHIRAZ CABERNET': null,
    'WILLIAM FEVRE CHABLIS PREMIER CRU MONTMAINS': null,
    // Une lettre change tout quand elle fait un autre nom.
    'DOMAINE THEVENOT BOURGOGNE ALIGOTE': null,
    'SAVE 20% MALBEC': null,
    'BANDOL 2022': null,
  };

  test('un vin n’est nommé que si son nom est écrit sur l’étiquette', () {
    final faux = <String>[], manques = <String>[];
    etiquettes.forEach((texte, attendu) {
      final dit = lire(texte);
      if (dit == attendu) return;
      (dit == null ? manques : faux).add('$texte → $dit (attendu : $attendu)');
    });
    expect(faux, isEmpty, reason: 'Un faux nom est la pire des réponses.');
    expect(manques, isEmpty);
  });

  test('un nom écrit en grand que la base n’explique pas : ce n’est pas ce vin', () {
    LigneOcrAr l(String t, double y, double h) => LigneOcrAr(texte: t, ymin: y, xmin: 0.4, ymax: y + h, xmax: 0.5);
    // « Château Latour » se lit bien dans « Château Latour-Martillac », vendu vingt fois moins cher.
    final lignes = [l('CHATEAU', 0.40, 0.010), l('LATOUR-MARTILLAC', 0.42, 0.014), l('Pessac-Léognan', 0.45, 0.006)];
    expect(lire('CHATEAU LATOUR-MARTILLAC', lignes: lignes), isNull);
    expect(lire('CHATEAU LATOUR PAUILLAC', lignes: [l('CHATEAU LATOUR', 0.4, 0.014), l('PAUILLAC', 0.43, 0.01)]),
        'Château Latour · Pauillac');
    expect(lire('CHATEAU LATOUR PAUILLAC', prix: 14.5), isNull);
    // Les petites lignes, elles, ne comptent pas.
    expect(
      lire('DOMAINE TEMPIER BANDOL LA TOURTINE Le Plan du Castellet',
          lignes: [l('DOMAINE TEMPIER', 0.4, 0.014), l('LA TOURTINE', 0.43, 0.012), l('Le Plan du Castellet', 0.47, 0.004)]),
      'Domaine Tempier · Bandol La Tourtine',
    );
  });

  test('une faute de lecture se pardonne, quand le reste du nom est là', () {
    expect(lire('CASILLERO DEL DIABIO MERLOT'), 'Concha y Toro · Casillero del Diablo Merlot');
    expect(lire('BRANCOTF ESTATE MARLBOROUGH PINOT NOIR'), isNull);
    expect(lire('CHATEAU BEAUMON HAUT-MEDOC'), isNull);
  });

  test('assez de mots pour nommer le vin sans l’image', () {
    expect(NomSurEtiquette('CASILLERO DEL DIABLO MERLOT').assezRiche, isTrue);
    expect(NomSurEtiquette('BAREFOOT PINOT GRIGIO').assezRiche, isTrue);
    expect(NomSurEtiquette('MALBEC 2022 SAVE 20%').assezRiche, isFalse);
    expect(NomSurEtiquette('Sauvignon Bordeaux').assezRiche, isFalse);
  });

  test('la couleur que dit l’étiquette', () {
    expect(NomSurEtiquette('Bandol Rosé').couleur, 'rose');
    expect(NomSurEtiquette('Oyster Bay Sauvignon Blanc').couleur, 'white');
    expect(NomSurEtiquette('Pinot Noir').couleur, 'red');
    expect(NomSurEtiquette('Moët & Chandon Champagne').couleur, 'sparkling');
    expect(NomSurEtiquette('Château Beaumont').couleur, isNull);
  });

  test('deux vins d’une même maison ne sont pas le même vin', () {
    bool memes((String, String) a, (String, String) b) {
      BouteilleEnRayon vin((String, String) v) =>
          BouteilleEnRayon(vin: MenuWine(id: v.$2, name: v.$2, producer: v.$1, wineType: 'red'));
      return IdentiteBouteilleAr.memeIdentiteVin(vin(a), vin(b));
    }

    expect(memes(('Campo Viejo', 'Rioja Reserva'), ('Campo Viejo', 'Rioja Tempranillo')), isFalse);
    expect(memes(('Campo Viejo', 'Rioja Reserva'), ('Campo Viejo', 'Rioja Gran Reserva')), isFalse);
    expect(memes(('Concha y Toro', 'Casillero del Diablo Merlot'), ('Concha y Toro', 'Casillero del Diablo Malbec')), isFalse);
    expect(memes(('Louis Jadot', 'Fleurie'), ('Louis Jadot', 'Brouilly')), isFalse);
    expect(memes(('Penfolds', 'Bin 28 Shiraz'), ('Penfolds', 'Bin 128 Shiraz')), isFalse);
    expect(memes(('William Fèvre', 'Chablis'), ('William Fèvre', 'Chablis Premier Cru')), isFalse);
    expect(memes(('Domaine Tempier', 'Bandol'), ('Domaine Tempier', 'Bandol Rouge')), isTrue);
    expect(memes(('Domaines Bunan', 'Château La Rouvière'), ('Domaines Bunan', 'Bandol Château La Rouvière')), isTrue);
    expect(memes(('Yellow Tail', 'Shiraz'), ('Yellow Tail', 'Syrah')), isTrue);
  });

  test('deux maisons de la même appellation ne sont pas le même vin', () {
    bool memes((String, String) a, (String, String) b) {
      BouteilleEnRayon vin((String, String) v) =>
          BouteilleEnRayon(vin: MenuWine(id: v.$1, name: v.$2, producer: v.$1, wineType: 'white'));
      return IdentiteBouteilleAr.memeIdentiteVin(vin(a), vin(b));
    }

    expect(memes(('Domaine Perrival', 'Chablis Premier Cru'), ('Maison Lutrand', 'Chablis Premier Cru')), isFalse);
    expect(memes(('Domaine Perrival', 'Chablis Premier Cru'), ('Domaine Perival', 'Chablis Premier Cru')), isTrue);
    expect(memes(('', 'Bordeaux Supérieur'), ('Château Verlange', 'Bordeaux Supérieur')), isFalse);
  });

  test('2 500 vins et 30 étiquettes : quelques millisecondes', () {
    final grands = [
      for (var i = 0; i < 2500; i++)
        v('Maison ${String.fromCharCode(97 + i % 26)}${i.toRadixString(26)}ard', 'Cuvée ${i.toRadixString(30)}elle Pinot Noir', 'red'),
    ];
    final t0 = Stopwatch()..start();
    final index = IndexDesNoms<String>(grands);
    final construire = t0.elapsedMilliseconds;
    // Le meilleur de trois passages : un ordinateur chargé s'arrête parfois une seconde entière.
    final temps = <int>[];
    for (var tour = 0; tour < 3; tour++) {
      t0.reset();
      for (var k = 30 * tour; k < 30 * (tour + 1); k++) {
        index.chercher(NomSurEtiquette('Maison Untel Grande Etiquette Bourgogne Pinot Noir $k', motConnu: index.connait));
      }
      temps.add(t0.elapsedMilliseconds);
    }
    // ignore: avoid_print
    print('MESURE index $construire ms, 30 étiquettes $temps ms');
    expect(temps.reduce(min), lessThan(400));
  });
}
