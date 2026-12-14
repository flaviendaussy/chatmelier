import 'package:chatmelier/features/cellar/domain/aging_reference.dart';
import 'package:chatmelier/features/cellar/domain/ancre_du_vin.dart';
import 'package:chatmelier/features/cellar/domain/vins_connus/vins_connus.dart';
import 'package:chatmelier/features/cellar/domain/wine_world/wine_world.dart';
import 'package:flutter_test/flutter_test.dart';

/// Inventaire réglementaire des 1 177 AOP européennes (Candiago et al. 2022 CC0 + eAmbrosia CC BY 4.0).
void main() {
  group('Inventaire des 1 177 AOP UE', () {
    test('contient les 1 177 AOP européennes avec identifiant officiel eAmbrosia et pays lisible', () {
      expect(AopEurope.toutes.length, 1177);
      for (final aop in AopEurope.toutes) {
        expect(aop.pdoId, startsWith('PDO-'));
        expect(aop.nom.trim(), isNotEmpty);
        expect(aop.pays.trim(), isNotEmpty);
        expect(aop.urlEAmbrosia, contains(aop.pdoId));
      }
    });

    test('reconnaît les AOP manquantes en France, Italie, Espagne, Autriche, Grèce et Bulgarie', () {
      final palette = AopEurope.trouver(appellation: 'Palette', pays: 'France');
      expect(palette, isNotNull);
      expect(palette!.pdoId, 'PDO-FR-A0185');
      expect(palette.rendementMaxHl, 45);

      final roannaise = AopEurope.trouver(appellation: 'Côte Roannaise', pays: 'France');
      expect(roannaise, isNotNull);
      expect(roannaise!.cepagesPour('red'), ['Gamay']);

      final chateaumeillant = AopEurope.trouver(appellation: 'Châteaumeillant', pays: 'France');
      expect(chateaumeillant, isNotNull);
      expect(chateaumeillant!.cepagesPour('red'), containsAll(['Gamay', 'Pinot Noir']));

      final taburno = AopEurope.trouver(appellation: 'Aglianico del Taburno', pays: 'Italie');
      expect(taburno, isNotNull);
      expect(taburno!.pays, 'Italie');

      final rapsani = AopEurope.trouver(appellation: 'Rapsani', pays: 'Grèce');
      expect(rapsani, isNotNull);
      expect(rapsani!.cepagesPour('red'), contains('Xinomavro'));

      final sakar = AopEurope.trouver(appellation: 'Sakar', pays: 'Bulgarie');
      expect(sakar, isNotNull);
      expect(sakar!.pays, 'Bulgarie');

      final carnuntum = AopEurope.trouver(appellation: 'Carnuntum', pays: 'Austria');
      expect(carnuntum, isNotNull);
      expect(carnuntum!.pays, 'Autriche');
    });

    test('ne produit pas de faux positifs sur les noms courts ou ambigus en nom libre', () {
      // « Palette » dans un nom de cuvée hors champ appellation ne doit pas déclencher l'AOP Palette.
      expect(AopEurope.trouver(nom: 'Cuvée Palette d\'Or', pays: 'France'), isNull);
      // En revanche, dans le champ appellation avec le bon pays, elle est reconnue.
      expect(AopEurope.trouver(appellation: 'Palette', pays: 'France')?.nom, 'Palette');
      // Et jamais dans un autre pays :
      expect(AopEurope.trouver(appellation: 'Palette', pays: 'Espagne'), isNull);
    });
  });

  group('Intégration sans régression avec WineWorld, VinsConnus, AgingReference et AncreDuVin', () {
    test('WineWorld.paysDe résout désormais les AOP UE secondaires', () {
      expect(WineWorld.paysDe(appellation: 'Falerno del Massico'), 'Italie');
      expect(WineWorld.paysDe(appellation: 'Châteaumeillant'), 'France');
      expect(WineWorld.paysDe(appellation: 'Carnuntum'), 'Autriche');
      expect(WineWorld.paysDe(appellation: 'Tacoronte-Acentejo'), 'Espagne');
      expect(WineWorld.paysDe(appellation: 'Rapsani'), 'Grèce');
    });

    test('VinsConnus.cepagesPour utilise les cépages focalisés AOP UE sans jamais écraser nos appellations calibrées', () {
      // Appellation calibrée à la main : intouchée.
      expect(VinsConnus.cepagesPour(appellation: 'Bandol', pays: 'France', type: 'red'), ['Mourvèdre', 'Grenache', 'Cinsault']);
      expect(VinsConnus.cepagesPour(appellation: 'Côte-Rôtie', pays: 'France', type: 'red'), ['Syrah', 'Viognier']);

      // Nouvelles AOP UE focalisées : cépages officiels résolus !
      expect(VinsConnus.cepagesPour(appellation: 'Côte Roannaise', pays: 'France', type: 'red'), ['Gamay']);
      expect(VinsConnus.cepagesPour(appellation: 'Châteaumeillant', pays: 'France', type: 'red'), containsAll(['Gamay', 'Pinot Noir']));
      expect(VinsConnus.cepagesPour(appellation: 'Rapsani', pays: 'Grèce', type: 'red'), contains('Xinomavro'));
      expect(VinsConnus.cepagesPour(appellation: 'Kremstal', pays: 'Autriche', type: 'white'), containsAll(['Grüner Veltliner', 'Riesling']));
    });

    test('AgingReference utilise le rendement maximal officiel pour les AOP UE hors régions calibrées', () {
      // Une AOP rouge à rendement strict (<= 45 hl/ha) hors région calibrée a plus de garde qu'une AOP > 65 hl/ha.
      final stricte = AopEurope.profilDeGarde(
        AopEurope.trouver(appellation: 'Palette', pays: 'France')!,
        'red',
      );
      final genereuse = AopEurope.profilDeGarde(
        AopEurope.trouver(appellation: 'Côte Roannaise', pays: 'France')!,
        'red',
      );
      expect(stricte.fin, greaterThan(genereuse.fin));

      // Sur une AOP inconnue de WineWorld (ex. Rapsani en Grèce, rendement 80 hl/ha), AgingReference utilise AopEurope.
      final rapsani = AgingReference.chercher(appellation: 'Rapsani', pays: 'Grèce', type: 'red');
      expect(rapsani, isNotNull);
      expect(rapsani!.id, startsWith('aop_pdo-gr-a0116_'));
    });

    test('AncreDuVin expose l\'identifiant officiel eAmbrosia et le rendement maximal', () {
      final ancre = AncreDuVin.calculer({
        'name': 'Domaine Test',
        'appellation': 'Côte Roannaise',
        'country': 'France',
        'wine_type': 'red',
        'vintage': 2022,
      });
      expect(ancre['aop_eu_id'], 'PDO-FR-A0201');
      expect(ancre['aop_eu_nom'], 'Côte Roannaise');
      expect(ancre['aop_eu_rendement_max_hl'], 66);
      expect(ancre['cepages'], ['Gamay']);
    });
  });
}
