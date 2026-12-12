import 'package:chatmelier/features/cellar/domain/ancre_du_vin.dart';
import 'package:chatmelier/features/cellar/domain/wine_service_advisor.dart';
import 'package:flutter_test/flutter_test.dart';

/// Les repères de la base pour un vin lu (11/12) : ce que le serveur donne au sommelier avant qu'il décrive.
void main() {
  test('un domaine connu : ses cépages, son élevage, sa fenêtre à lui', () {
    final a = AncreDuVin.calculer({
      'name': 'Château de Pibarnon', 'producer': 'Château de Pibarnon', 'vintage': 2019, 'wine_type': 'red',
      'country': 'France', 'region': 'Provence', 'appellation': 'Bandol',
    });
    expect(a['appellation'], 'Bandol');
    expect(a['cuvee'], 'Château de Pibarnon');
    expect(a['cepages_de_la_cuvee'], isTrue);
    expect((a['cepages'] as List).first, 'Mourvèdre');
    expect(a['fenetre_par'], 'domaine');
    final f = a['fenetre'] as Map;
    expect(f['debut'], greaterThanOrEqualTo(2019));
    expect(f['fin'], greaterThan(2030), reason: 'un Bandol de Pibarnon se garde');
    expect(f['pic_debut'], inInclusiveRange(f['debut'] as int, f['fin'] as int));
    expect((a['elevage'] as Map)['contenant'], 'foudre');
  });

  test('la fenêtre est exactement celle de l’estimation locale de l’app', () {
    final lu = {
      'name': 'Château Potensac', 'vintage': 2011, 'wine_type': 'red', 'country': 'France', 'region': 'Bordeaux',
      'appellation': 'Médoc', 'classification': 'Cru Bourgeois',
    };
    final a = AncreDuVin.calculer(lu);
    final app = WineOenologyAdvisor.computeDrinkingWindow(
      wineType: 'red', vintage: 2011, country: 'France', region: 'Bordeaux', appellation: 'Médoc',
      classification: 'Cru Bourgeois', wineName: 'Château Potensac', grapes: [for (final c in a['cepages'] as List) '$c'],
    );
    expect(a['fenetre'], {
      'debut': app.drinkStart, 'fin': app.drinkEnd, 'pic_debut': app.peakStart, 'pic_fin': app.peakEnd,
    });
    expect(a['millesime'], 'precoce', reason: '2011 à Bordeaux : un millésime à boire plus tôt');
  });

  test('un vin inconnu d’une appellation connue : les cépages de l’appellation, une fenêtre de catégorie', () {
    final a = AncreDuVin.calculer({
      'name': 'Esprit des Trois Pierres', 'producer': 'Domaine des Trois Pierres', 'vintage': '2022',
      'wine_type': 'red', 'country': 'France', 'region': 'Rhône', 'appellation': 'Côtes du Rhône',
    });
    expect(a.containsKey('cuvee'), isFalse);
    expect(a['cepages'], contains('Grenache'));
    expect(a['fenetre_par'], 'categorie');
    expect((a['fenetre'] as Map)['debut'], 2023);
  });

  test('Alsace (banc du 11/12) : un grand cru vit vingt ans, une vendange tardive quarante, l’Alsace générique huit', () {
    Map fenetre(Map<String, Object?> lu) => AncreDuVin.calculer({'country': 'France', 'region': 'Alsace', ...lu})['fenetre'] as Map;
    // Zind-Humbrecht annonce 2043 et plus pour ce vin ; le grand cru passait par l'Alsace générique : 2030.
    final brand = fenetre({'name': 'Riesling Grand Cru Brand', 'producer': 'Domaine Zind-Humbrecht', 'vintage': 2018,
        'wine_type': 'white', 'appellation': 'Alsace Grand Cru Brand'});
    expect(brand['fin'], inInclusiveRange(2038, 2045));
    final generique = fenetre({'name': 'Riesling', 'producer': 'Trimbach', 'vintage': 2022, 'wine_type': 'white',
        'appellation': 'Alsace'});
    expect((generique['fin'] as int) - 2022, lessThanOrEqualTo(9));
    // Une vendange tardive en recevait soixante-deux (le rang « sommet » sur un profil déjà réglé à quarante).
    final vt = fenetre({'name': 'Pinot Gris Vendanges Tardives', 'producer': 'Hugel', 'vintage': 2017, 'wine_type': 'sweet',
        'appellation': 'Alsace Vendanges Tardives'});
    expect((vt['fin'] as int) - 2017, lessThanOrEqualTo(40));
  });

  test('rien d’inventé : un spiritueux, un vin sans millésime, une lecture vide', () {
    expect(AncreDuVin.calculer({'name': 'Ricard', 'wine_type': 'spirit'}), isEmpty);
    final sansMillesime = AncreDuVin.calculer({'name': 'Brut Réserve', 'wine_type': 'sparkling', 'appellation': 'Champagne'});
    expect(sansMillesime.containsKey('fenetre'), isFalse);
    expect(sansMillesime['appellation'], 'Champagne');
    expect(AncreDuVin.calculer({}).containsKey('fenetre'), isFalse);
    expect(AncreDuVin.calculer({'name': 42, 'vintage': 1700}).containsKey('fenetre'), isFalse);
  });
}
