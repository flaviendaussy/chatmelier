import 'dart:io';

import 'package:chatmelier/features/auth/domain/aversion.dart';
import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:flutter_test/flutter_test.dart';

/// Audit du 01/12 : une seule lecture des aversions, et chacune une fois.
void main() {
  group('lire une phrase', () {
    test('toutes celles que l\'app propose ou range', () {
      const attendu = {
        // Le palais de départ et les curseurs d'une table.
        'tanin': {Aversion.tanins}, 'boisé': {Aversion.boise}, 'acide': {Aversion.acidite}, 'sucré': {Aversion.douceur},
        'Trop tannique': {Aversion.tanins}, 'Trop boisé': {Aversion.boise}, 'Trop acide': {Aversion.acidite}, 'Trop sucré': {Aversion.douceur},
        // L'éditeur du profil.
        'Tanins trop astringents / râpeux': {Aversion.tanins}, 'Boisé ou vanille excessif': {Aversion.boise},
        'Acidité agressive': {Aversion.acidite}, 'Alcool trop chaleureux / lourd': {Aversion.alcool},
        'Sucre résiduel / Vins trop doux': {Aversion.douceur},
        // Le questionnaire.
        'Tanins trop râpeux': {Aversion.tanins}, 'Boisé / vanillé excessif': {Aversion.boise},
        'Vins lourds et trop alcoolisés': {Aversion.alcool}, 'Vins trop sucrés': {Aversion.douceur},
        // Les autres langues, saisies à la main.
        'Too tannic': {Aversion.tanins}, 'Harsh, drying tannins': {Aversion.tanins}, 'too oaky': {Aversion.boise}, 'sharp': {Aversion.acidite},
        'sweet wines': {Aversion.douceur}, 'heavy, boozy': {Aversion.alcool}, 'Taninos duros': {Aversion.tanins}, 'Madera marcada': {Aversion.boise},
        'troppo dolce': {Aversion.douceur}, 'Acidità spiccata': {Aversion.acidite},
        // Deux à la fois.
        'Vins lourds et trop boisés': {Aversion.alcool, Aversion.boise},
      };
      for (final e in attendu.entries) {
        expect(Aversion.dans(e.key), e.value, reason: e.key);
      }
    });

    test('ce qui n\'en est pas', () {
      for (final p in ['framboise', 'Notes végétales / poivron vert', 'sous-bois', 'Vins industriels standardisés', 'vin durable',
        'Manque de fruit', 'Manque d\'acidité', 'Pas assez boisé', 'not enough acidity', 'Rapport qualité-prix décevant', 'boisson', 'ouverture', '', '  ']) {
        expect(Aversion.dans(p), isEmpty, reason: p);
      }
    });

    test('dite trois fois, elle compte une fois', () {
      expect(Aversion.lire(['Trop tannique', 'Tanins trop râpeux', 'tanin']), {Aversion.tanins});
    });
  });

  test('elle place son axe bas dans le palais, quelle que soit la phrase', () {
    for (final phrase in ['tanin', 'Trop tannique', 'Tanins trop râpeux', 'Too tannic']) {
      final p = TasteProfile(id: 'x', name: 'x', dislikedCharacteristics: [phrase]).palaisPour(FamillesDeVins.rouge);
      expect(p.valeurs[AxesDuPalais.tanins], 2.5, reason: phrase);
    }
    final leger = const TasteProfile(id: 'x', name: 'x', dislikedCharacteristics: ['Vins trop légers / dilués']).palaisPour(FamillesDeVins.rouge);
    expect(leger.valeurs[AxesDuPalais.corps], 7.0);
    final framboise = const TasteProfile(id: 'x', name: 'x', dislikedCharacteristics: ['framboise']).palaisPour(FamillesDeVins.rouge);
    expect(framboise.valeurs[AxesDuPalais.boise], AxesDuPalais.neutre(FamillesDeVins.rouge, AxesDuPalais.boise));
  });

  test('plus aucun moteur ne relit les phrases à sa façon', () {
    final fautes = <String>[];
    final lecture = RegExp(r"contains\('(tann|tanin|bois|acid|sucr)");
    for (final f in Directory('lib/features').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final code = f.readAsStringSync();
      if (!code.contains('dislikedCharacteristics') || f.path.endsWith('aversion.dart')) continue;
      for (final ligne in code.split('\n').where((l) => lecture.hasMatch(l) && !l.contains('clearAxes') && !l.contains('+= weight'))) {
        fautes.add('${f.path} : ${ligne.trim()}');
      }
    }
    expect(fautes, isEmpty);
  });
}
