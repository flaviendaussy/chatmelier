// 01/12, en préparant les captures des magasins : sur une carte lue en anglais, en espagnol ou en
// italien, les filtres « Fruity », « Mineral »… ne trouvaient aucun vin (ils cherchaient le mot
// français), et le préréglage « Rouges fruit croquant » s'affichait « Blancs Minéraux & Tendus ».

import 'dart:io';

import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/domain/palais_saisi.dart';
import 'package:flutter_test/flutter_test.dart';

MenuWine vin(List<String> gouts) =>
    MenuWine(id: 'v', name: 'Fleurie', producer: 'Domaine des Tilleuls', wineType: 'red', tags: gouts);

void main() {
  // Les mots que rend la fonction scan-menu, lus dans son code : un goût ajouté là-bas sans être connu
  // ici rendrait de nouveau le filtre muet.
  final source = File('../supabase/functions/scan-menu/index.ts').readAsStringSync();
  final gouts = RegExp(r"(\w+): \{ fr: '([^']+)', en: '([^']+)', es: '([^']+)', it: '([^']+)' \}").allMatches(
      source.substring(source.indexOf('const GOUTS'), source.indexOf('const TYPES')));

  const filtres = ['minéral', 'beurré', 'tannique', 'fruité', 'léger', 'puissant', 'boisé', 'rond', 'frais'];

  test('chaque filtre de la carte trouve ses vins, quelle que soit la langue du scan', () {
    final parMot = {for (final g in gouts) g[2]!: [g[2]!, g[3]!, g[4]!, g[5]!]};
    for (final filtre in filtres) {
      expect(parMot, contains(filtre), reason: 'le scan ne rend pas « $filtre »');
      for (final mot in parMot[filtre]!) {
        expect(vin([mot]).aLeGout(filtre), isTrue, reason: '$mot → $filtre');
        for (final autre in filtres.where((f) => f != filtre)) {
          expect(vin([mot]).aLeGout(autre), isFalse, reason: '$mot n\'est pas $autre');
        }
      }
    }
  });

  test('un vin sans goût connu n\'en a aucun', () {
    for (final f in filtres) {
      expect(vin(const []).aLeGout(f), isFalse);
      expect(vin(const ['floral']).aLeGout(f), isFalse);
    }
  });

  test('un préréglage porte le nom qu\'on a choisi', () {
    String nom(String cle) => PalaisSaisi.prereglages[cle]!.archetype(true);
    expect(nom('fruit'), 'Rouges Fruits Croquants');
    expect(nom('mineral'), 'Blancs Minéraux & Tendus');
    expect(nom('puissant'), 'Grands Rouges Puissants');
    expect(nom('tendre'), 'Blancs tendres ou doux');
    expect(nom('sans_tanin'), 'Aversion aux tanins durs');
  });
}
