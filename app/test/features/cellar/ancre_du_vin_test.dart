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

  test('rien d’inventé : un spiritueux, un vin sans millésime, une lecture vide', () {
    expect(AncreDuVin.calculer({'name': 'Ricard', 'wine_type': 'spirit'}), isEmpty);
    final sansMillesime = AncreDuVin.calculer({'name': 'Brut Réserve', 'wine_type': 'sparkling', 'appellation': 'Champagne'});
    expect(sansMillesime.containsKey('fenetre'), isFalse);
    expect(sansMillesime['appellation'], 'Champagne');
    expect(AncreDuVin.calculer({}).containsKey('fenetre'), isFalse);
    expect(AncreDuVin.calculer({'name': 42, 'vintage': 1700}).containsKey('fenetre'), isFalse);
  });
}
