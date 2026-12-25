import 'package:chatmelier/features/cellar/domain/vins_connus/vins_connus.dart';
import 'package:chatmelier/features/cellar/domain/wine_world/aop_europe.dart';
import 'package:chatmelier/features/cellar/domain/wine_world/gi_monde.dart';
import 'package:chatmelier/features/recherche/domain/appellation_d_un_vin_connu.dart';
import 'package:chatmelier/features/recherche/domain/recherche_de_vin.dart';
import 'package:chatmelier/features/recherche/domain/region_d_une_appellation.dart';
import 'package:flutter_test/flutter_test.dart';

/// La base des vins connus range ensemble des appellations voisines, qui partagent leurs cépages. La fiche d'un vin,
/// elle, ne doit pas dire « Arbois » d'un côtes-du-jura (24/12).
void main() {
  final parNom = {for (final a in VinsConnus.appellations) a.nom: a};

  test('la table ne parle que de vins et d\'entrées qui existent', () {
    expect(AppellationDUnVinConnu.regroupements.difference(parNom.keys.toSet()), isEmpty);
    for (final MapEntry(key: entree, value: appellations) in AppellationDUnVinConnu.vins.entries) {
      final vins = {for (final v in parNom[entree]!.vins) v.nom}, cites = [for (final noms in appellations.values) ...noms];
      expect(cites.toSet().difference(vins), isEmpty, reason: entree);
      expect(cites.toSet(), hasLength(cites.length), reason: '$entree : un vin n\'a qu\'une appellation');
    }
  });

  test('chaque appellation dite existe vraiment, et l\'app en sait la région', () {
    // Des indications de pays, que les deux registres ne portent pas.
    final inconnues = <String>{}, sansRegion = <String>{};
    const indications = {'Alpilles', 'Terre Siciliane', 'Isola dei Nuraghi', 'Alentejano', 'Peloponnese', 'Gippsland', 'Kumeu'};
    for (final MapEntry(key: entree, value: appellations) in AppellationDUnVinConnu.vins.entries) {
      final pays = parNom[entree]!.pays;
      for (final nom in appellations.keys) {
        final connue = indications.contains(nom) ||
            parNom.containsKey(nom) ||
            AopEurope.trouver(appellation: nom, pays: pays) != null ||
            GiMonde.trouver(appellation: nom, pays: pays) != null;
        if (!connue) inconnues.add('$nom ($pays)');
        if (RegionDUneAppellation.de(nom, pays) == null) sansRegion.add('$nom ($pays)');
      }
    }
    expect((inconnues.join(', '), sansRegion.join(', ')), ('', ''));
  });

  test('la vraie appellation, ou rien', () {
    String? de(String entree, String vin) => AppellationDUnVinConnu.de(parNom[entree]!.vins.firstWhere((v) => v.nom == vin), parNom[entree]!);
    expect(de('Arbois', 'Domaine Pignier'), 'Côtes du Jura');
    expect(de('Arbois', 'Domaine Jacques Puffeney'), 'Arbois');
    expect(de('Yarra Valley', 'Tolpuddle'), 'Tasmania');
    expect(de('Barossa', 'Hill of Grace'), 'Eden Valley');
    expect(de('Barossa', 'Grange'), isNull, reason: 'Grange assemble toute l\'Australie-Méridionale');
    expect(de('Saint-Émilion', 'Château Figeac'), 'Saint-Émilion Grand Cru');
    expect(de('Languedoc', 'Gérard Bertrand'), isNull);
    expect(de('Bandol', 'Château de Pibarnon'), 'Bandol');
  });

  test('la recherche d\'un vin la dit aussi, ou sa région à défaut', () {
    ResultatDeRecherche vin(String requete) => RechercheDeVin.chercher(requete).firstWhere((g) => g.$1 == OrigineDuResultat.vin).$2.first;
    expect(vin('pignier').fiche()!.appellation, 'Côtes du Jura');
    expect(vin('pignier').detail, contains('Côtes du Jura'));
    final grange = vin('grange penfolds').fiche()!;
    expect((grange.appellation, grange.region), (null, 'Australie-Méridionale'));
  });
}
