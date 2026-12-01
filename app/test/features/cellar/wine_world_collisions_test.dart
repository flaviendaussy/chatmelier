import 'package:chatmelier/features/cellar/domain/wine_world/wine_world.dart';
import 'package:flutter_test/flutter_test.dart';

/// Audit du 01/12 : les lieux et les crus se cherchaient par morceaux de mots. « Castilla » contient
/// « asti », « Jurançon » « jura », « Lagrange » « grange » : des vins espagnols passaient pour italiens.
/// Le corpus : les 289 fiches du catalogue et les 4 197 noms de la base des vins connus, ancien et
/// nouveau comparés un à un ; toutes les différences restantes corrigent une erreur.
void main() {
  String? region(String? appellation, {String? pays, String? region}) =>
      WineWorld.region(appellation: appellation, pays: pays, region: region)?.id;
  String? ref(String nom, {String? producteur, String? pays}) => WineWorld.reference(nom: nom, producteur: producteur, pays: pays)?.nom;

  group('les régions', () {
    test('Castilla y León n\'est pas l\'Asti', () {
      for (final p in [null, 'Espagne', 'Spain']) {
        expect(region('Castilla y León', pays: p), isNot('it_piemonte_autres'), reason: '$p');
        expect(region('Vino de la Tierra de Castilla', pays: p), isNot('it_piemonte_autres'), reason: '$p');
      }
      expect(region('Moscato d\'Asti', pays: 'Italie'), 'it_piemonte_autres', reason: 'le vrai Asti reste');
    });

    test('le Jurançon n\'est pas le Jura', () {
      expect(region('Jurançon', pays: 'France'), 'fr_jurancon');
      expect(region('Jurançon sec'), 'fr_jurancon');
      expect(region('Côtes du Jura', pays: 'France'), 'fr_jura');
    });

    test('Porto-Vecchio est en Corse, le Porto au Portugal', () {
      for (final p in [null, 'France', 'Francia']) {
        expect(region('Vin de Corse Porto-Vecchio', pays: p), 'fr_corse', reason: '$p');
        expect(region('Porto-Vecchio', pays: p), 'fr_corse', reason: '$p');
      }
      expect(region('Porto', pays: 'Portugal'), 'pt_porto');
      expect(region('Porto'), 'pt_porto');
      expect(region('Portalegre', pays: 'Portugal'), isNot('pt_porto'));
      expect(region(null, region: 'Portugal', pays: 'Portugal'), isNull, reason: 'un pays n\'est pas une région');
    });

    test('un pays connu écarte les homonymes ; un pays inconnu n\'écarte rien', () {
      expect(region('Chablis', pays: 'États-Unis'), isNot('fr_chablis'));
      expect(region('Chablis', pays: 'Burgundy'), 'fr_chablis', reason: 'un pays qui n\'en est pas un');
      expect(region('Albariño', pays: 'Espagne'), 'es_galice', reason: 'et non l\'Alba du Piémont');
      expect(region('Conca de Barberà', pays: 'Espagne'), 'es_catalogne', reason: 'et non la Barbera');
    });

    test('les apostrophes et les traits d\'union sont des espaces', () {
      expect(region('Nero d\'Avola', pays: 'Italie'), 'it_sicile');
      expect(region('Nero d’Avola', pays: 'Italie'), 'it_sicile');
      expect(region('Coteaux d\'Aix-en-Provence', pays: 'France'), 'fr_provence');
      expect(region('Côtes-du-Rhône', pays: 'France'), region('Côtes du Rhône', pays: 'France'));
    });
  });

  group('les crus', () {
    test('Château Lagrange n\'est pas le Grange de Penfolds, la Grange des Pères non plus', () {
      expect(ref('Château Lagrange', pays: 'France'), isNull);
      expect(ref('Château Lagrange'), isNull);
      expect(ref('La Grange des Pères', pays: 'France'), isNull);
      expect(ref('Grange', producteur: 'Penfolds', pays: 'Australie'), 'Penfolds Grange');
      expect(ref('Penfolds Grange Bin 95'), 'Penfolds Grange');
    });

    test('le Carillon de l\'Angélus n\'est pas Château Angélus, même avec le nom du domaine', () {
      for (final nom in ['Carillon de l\'Angélus', 'Le Carillon de l’Angelus', 'Carillon d\'Angélus']) {
        expect(ref(nom, pays: 'France'), isNull, reason: nom);
        expect(ref(nom, producteur: 'Château Angélus', pays: 'France'), isNull, reason: nom);
      }
      expect(ref('Château Angélus'), 'Château Angélus');
      expect(ref('Angélus', pays: 'France'), 'Château Angélus');
    });

    test('les autres seconds vins, et les voisins de nom', () {
      for (final nom in ['Carruades de Lafite', 'Le Petit Mouton de Mouton Rothschild', 'Echo de Lynch-Bages', 'Le Clarence de Haut-Brion',
        'Château Larrivet Haut-Brion', 'Château Les Carmes Haut-Brion', 'Y d\'Yquem', 'Château La Fleur-Pétrus', 'Pavillon Rouge du Château Margaux']) {
        expect(ref(nom, pays: 'France'), isNull, reason: nom);
      }
      expect(ref('Château Lafite Rothschild Pauillac 1er Grand Cru Classé'), 'Château Lafite Rothschild');
      expect(ref('Pauillac Château Latour'), 'Château Latour');
      expect(ref('Grand Vin de Château Latour'), 'Château Latour');
      expect(ref('La Mission Haut-Brion', pays: 'France'), 'Château La Mission Haut-Brion');
      expect(ref('Château L\'Évangile'), 'Château L\'Évangile');
    });

    test('des mots entiers', () {
      expect(ref('Domaines Ott Château Romassan'), isNotNull);
      expect(ref('Cuvée Lotte'), isNull);
      expect(ref('Kellerei Terlan', pays: 'Italie'), isNull);
      expect(ref('Porcupine Ridge Syrah', pays: 'Afrique du Sud'), isNull);
      expect(ref('Moët Impérial', producteur: 'Moët & Chandon', pays: 'France'), 'Moët & Chandon');
    });
  });
}
