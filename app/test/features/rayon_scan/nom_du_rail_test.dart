import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/empreinte_etiquette.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/nom_du_rail.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:flutter_test/flutter_test.dart';

/// Le nom imprimé sur l'étiquette de prix, tel que le téléphone l'a vraiment lu dans un supermarché.
void main() {
  List<LigneOcrAr> lignes(List<String> textes, {double y = 0.62}) => [
        for (final (i, t) in textes.indexed)
          LigneOcrAr(texte: t, ymin: y + i * 0.02, xmin: 0.41, ymax: y + 0.012 + i * 0.02, xmax: 0.49),
      ];
  NomDuRail nom(List<String> rail, {String etiquette = ''}) => NomDuRail(lignes(rail), etiquette: etiquette);
  ColonneOcrBouteille colonne(List<String> etiquette, List<String> rail) => MoteurReconnaissanceLocaleAr.colonneDepuisEtiquette(
        boite: const BoiteBouteille(ymin: 0.2, xmin: 0.4, ymax: 0.6, xmax: 0.5),
        lignes: lignes(etiquette, y: 0.4),
        lignesPrix: lignes(rail),
      );

  group('Le nom', () {
    test('sans le pays, la contenance, le prix ni le goût', () {
      final n = nom(['Italy', 'Primitivo Puglia', 'Dry, Dark Fruits & Spiced Notes', '75cl 1L = £8.79', '6.59']);
      expect(n.nom, 'Primitivo Puglia');
      expect(n.pays, 'Italie');
      expect(n.couleur, 'red');
    });

    test('« Nero d’Avola », avec sa liaison', () {
      expect(nom(["Nero d'Avola Sicilia", '5.99']).nom, "Nero d'Avola Sicilia");
    });

    test('un mot que l’application ne connaît pas doit aussi être sur la bouteille', () {
      expect(nom(['Zgrblat Merlot', '4.99']).nom, 'Merlot');
      expect(nom(['Zgrblat Merlot', '4.99'], etiquette: 'ZGRBLAT').nom, 'Zgrblat Merlot');
    });

    test('un nom coupé en deux lignes', () {
      expect(nom(['Breath of', 'Paradise Rose', '7.49'], etiquette: 'PARADISE').nom, 'Breath of Paradise Rose');
    });

    test('une ligne mal lue n’apporte rien', () {
      expect(nom(['Mrlxt Pqrs dXc', 'Kzzr Vbnm']).nom, isEmpty);
    });

    test('ce qui ne nomme personne', () {
      expect(nom(['Reserva']).nom, isEmpty);
      expect(nom(['Dry, Crisp & Citrus']).nom, isEmpty);
      // La fin de « Cabernet Sauvignon », qui est rouge.
      expect(nom(['Sauvignon']).nom, isEmpty);
      expect(nom(['Cabernet'], etiquette: 'CABERNET SAUVIGNON').nom, 'Cabernet Sauvignon');
    });
  });

  test('le pays, même en deux mots ou mal lu', () {
    expect(nom(['South Africa', 'Pinotage']).pays, 'Afrique du Sud');
    expect(nom(['New Zealand', 'Sauvignon Blanc']).pays, 'Nouvelle-Zélande');
    expect(nom(['Ttaly', 'Merlot']).pays, 'Italie');
    expect(nom(['South Africa', 'Pinotage']).nom, 'Pinotage');
  });

  test('un « Rioja » tout court est rouge, un « Chablis » est blanc', () {
    expect(nom(['Rioja Crianza']).couleur, 'red');
    expect(nom(['Chablis Premier Cru']).couleur, 'white');
  });

  group('Une bulle avant l’IA', () {
    test('le nom, le prix, la couleur et le goût qu’a d’ordinaire ce vin', () {
      final b = MoteurReconnaissanceLocaleAr.depuisLeRail(colonne(['CORTE AURELIO'], ['Primitivo Puglia', '6.59']));
      expect(b?.vin.name, 'Primitivo Puglia');
      expect(b?.vin.producer, isEmpty);
      expect(b?.vin.wineType, 'red');
      expect(b?.vin.bottlePrice, 6.59);
      expect(b!.vin.metrics.body, greaterThan(0));
      expect(b.vin.metrics.tannins, greaterThan(0));
    });

    test('rien, quand le rail ne nomme aucun vin ou qu’on ignore sa couleur', () {
      expect(MoteurReconnaissanceLocaleAr.depuisLeRail(colonne(['CORTE AURELIO'], ['6.59'])), isNull);
      expect(MoteurReconnaissanceLocaleAr.depuisLeRail(colonne(['CORTE AURELIO'], ['Spicy & Smooth', '6.59'])), isNull);
    });
  });

  group('Un vin sans maison', () {
    test('se montre s’il est écrit, mais ne se retient pas', () {
      final c = colonne(['PRIMITIVO', 'PUGLIA'], ['6.59']);
      expect(MoteurReconnaissanceLocaleAr.texteConfirme(c, nom: 'Primitivo Puglia', producteur: '', couleur: 'red'), isTrue);
      expect(MoteurReconnaissanceLocaleAr.texteConfirme(c, nom: 'Merlot Puglia', producteur: '', couleur: 'red'), isFalse);
      expect(EmpreinteEtiquette.estNomme(nom: 'Cabernet Sauvignon'), isTrue);
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: 'Cabernet Sauvignon'), isFalse);
      expect(EmpreinteEtiquette.estNomme(nom: 'Red Wine'), isFalse);
      expect(EmpreinteEtiquette.estNomme(nom: 'Château'), isFalse);
    });

    test('pas s’il y a un autre nom en grand sur la bouteille', () {
      final c = colonne(['PENFOLDS', 'PRIMITIVO', 'PUGLIA'], ['6.59']);
      expect(MoteurReconnaissanceLocaleAr.texteConfirme(c, nom: 'Primitivo Puglia', producteur: '', couleur: 'red'), isFalse);
    });
  });

  test('« Spicy » n’est pas une maison', () {
    expect(NomDuRail.nEstQueDuGout('Spicy'), isTrue);
    expect(NomDuRail.nEstQueDuGout('Dry Crisp'), isTrue);
    expect(NomDuRail.nEstQueDuGout('Penfolds'), isFalse);
    expect(NomDuRail.nEstQueDuGout(''), isFalse);
  });

  test('un millésime à moitié lu, ou de l’an prochain, n’en est pas un', () {
    final an = DateTime.now().year;
    expect(colonne(['CATENA', 'MALBEC', '$an'], ['6.59']).millesime, an);
    expect(colonne(['CATENA', 'MALBEC', '${an + 1}'], ['6.59']).millesime, isNull);
    expect(colonne(['CATENA', 'MALBEC', '202'], ['6.59']).millesime, isNull);
  });
}
