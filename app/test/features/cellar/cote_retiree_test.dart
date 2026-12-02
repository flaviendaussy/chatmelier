// Flavien, 02/12 : « on va complètement enlever le concept de cote si ça coûte si cher ». La fiche ne
// montre plus que la valeur saisie par la personne ; une cote relevée en ligne ne s'affiche plus.
import 'package:chatmelier/features/cellar/data/cote_a_la_demande.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Wine vin({double? valeur, String? source, List<String> saisis = const []}) => Wine(
        id: 'w', name: 'Château Musset Chevalier', type: 'red', country: 'France', region: 'Bordeaux', estimatedMarketValue: valeur, valeurSource: source, userOverrides: saisis);

  test('la cote est retirée, ici comme sur le serveur', () => expect(coteActive, isFalse));

  test('la valeur saisie par la personne reste ; une cote relevée en ligne ne se montre plus', () {
    final saisie = vin(valeur: 18, saisis: ['estimated_market_value']);
    final relevee = vin(valeur: 14.09, source: 'https://courses.monoprix.fr/x');
    expect(saisie.valeurSaisie, isTrue, reason: 'le modèle reconnaît la valeur saisie');
    expect(relevee.valeurSourcee, isTrue, reason: 'le modèle reconnaît la cote relevée');
    expect(valeurAMontrer(saisie), isTrue);
    expect(valeurAMontrer(relevee), isFalse);
    expect(valeurAMontrer(vin()), isFalse);
  });
}
