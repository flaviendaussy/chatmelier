import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/vins_connus/vins_connus.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/domain/wine_world/wine_world.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/recherche/domain/recherche_de_vin.dart';
import 'package:chatmelier/features/recherche/domain/region_d_une_appellation.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/shared/utils/valeurs_rangees.dart';
import 'package:flutter_test/flutter_test.dart';

/// La recherche d'un vin par son nom (24/12) : dans le téléphone, sans réseau et sans IA.
void main() {
  tearDown(() => Langue.code = 'fr');

  List<ResultatDeRecherche> groupe(String q, OrigineDuResultat o) =>
      RechercheDeVin.chercher(q).where((g) => g.$1 == o).firstOrNull?.$2 ?? const [];
  List<String> titres(String q, OrigineDuResultat o) => [for (final r in groupe(q, o)) r.titre];
  const appellation = OrigineDuResultat.appellation, vin = OrigineDuResultat.vin, domaine = OrigineDuResultat.domaine;

  group('ce que l\'app sait', () {
    test('une appellation d\'abord, une ligne par couleur qu\'elle produit, puis ses vins et ses domaines', () {
      final g = RechercheDeVin.chercher('bandol');
      expect(g.first.$1, appellation);
      expect([for (final r in g.first.$2.take(3)) r.titre], unorderedEquals(['Bandol rouge', 'Bandol rosé', 'Bandol blanc']));
      expect(titres('bandol', vin), contains('Domaine Tempier'));
      expect(titres('bandol', domaine), contains('Domaine Tempier'));
    });

    test('un vin d\'abord quand c\'est lui qu\'on nomme, et l\'année tapée date sa fiche', () {
      final g = RechercheDeVin.chercher('tempier 2018');
      expect(g.first.$1, vin);
      final r = g.first.$2.firstWhere((r) => r.type == 'red');
      expect(r.titre, 'Domaine Tempier 2018');
      final fiche = r.fiche()!;
      expect((fiche.vintage, fiche.appellation, fiche.region, fiche.country, fiche.wineType),
          (2018, 'Bandol', 'Provence', 'France', 'red'));
      expect(fiche.grapes.map((c) => c.name), contains('Mourvèdre'));
    });

    test('jamais un vin qui n\'existe pas : pas de Gevrey-Chambertin blanc, on propose le vrai', () {
      expect([for (final r in groupe('gevrey chambertin', appellation)) (r.titre, r.type)], [('Gevrey-Chambertin', 'red')]);
      expect(titres('gevrey chambertin blanc', appellation), ['Gevrey-Chambertin']);
      expect([for (final r in groupe('pommard', appellation)) r.type], ['red']);
      expect(groupe('clairette de die', appellation).first.type, 'sparkling');
    });

    test('un cépage mène aux vins de sa couleur, les plus connus d\'abord', () {
      expect(groupe('nebbiolo', appellation).map((r) => r.type), isNot(contains('white')));
      expect(titres('nebbiolo', appellation).take(4), containsAll(['Barolo', 'Barbaresco']));
      expect(titres('riesling', appellation).first, 'Alsace blanc');
      expect(groupe('pinot noir', appellation).take(12).map((r) => r.type).toSet().difference({'red', 'sparkling'}), isEmpty);
    });

    test('chaque appellation garde son nom : « Côtes du Jura » n\'est pas « Arbois », ni Rully un Mercurey', () {
      expect(titres('cotes du jura', appellation).first, startsWith('Côtes du Jura'));
      expect(titres('rully', appellation), ['Rully rouge', 'Rully blanc']);
      expect(titres('oakville', appellation), ['Oakville rouge', 'Oakville blanc']);
    });

    test('la couleur se tape dans les quatre langues, celle des bulles et des mutés aussi', () {
      expect(titres('rioja blanco', appellation), ['Rioja blanc']);
      expect(titres('toscana rosso', appellation).first, 'Toscana rouge');
      expect(groupe('champagne rose', vin).map((r) => r.titre), contains('Ruinart Rosé'));
      expect(titres('porto blanc', appellation).first, 'Porto');
    });

    test('un pays se cherche dans les quatre langues', () {
      for (final q in ['italie', 'italy', 'italia', 'liban', 'lebanon', 'libano']) {
        expect(RechercheDeVin.chercher(q), isNotEmpty, reason: q);
      }
      expect(titres('lebanon', vin), contains('Château Musar'));
    });

    test('une faute de frappe se pardonne, mais seulement quand rien d\'autre ne répond', () {
      expect(titres('chateaunef du pape', appellation).first, startsWith('Châteauneuf-du-Pape'));
      expect(titres('gevry chambertin', appellation), ['Gevrey-Chambertin']);
      expect(titres('champange', appellation), ['Champagne']);
      expect(RechercheDeVin.chercher('xyzabc'), isEmpty);
      expect(RechercheDeVin.chercher('b'), isEmpty);
      expect(RechercheDeVin.chercher('  '), isEmpty);
    });

    test('pas de doublon : « Cabassaou » est dans la base et parmi les fiches de cuvées', () {
      expect(titres('cabassaou', vin), ['Cabassaou']);
    });
  });

  group('ce que j\'ai', () {
    Bottle bouteille(String id, String nom, {int quantite = 1, int? annee}) => Bottle(
          id: id,
          cellarId: 'c',
          wineId: 'w$id',
          addedBy: 'moi',
          ownerId: 'moi',
          quantity: quantite,
          createdAt: DateTime(2026),
          wine: Wine(
              id: 'w$id', name: nom, producer: 'Domaine Tempier', type: 'red', country: 'France', region: 'Provence',
              appellation: 'Bandol', vintage: annee),
        );
    TastingEntry gout(String nom, DateTime quand) => TastingEntry.fromJson({
          'id': '$nom$quand',
          'user_id': 'moi',
          'wine_name': nom,
          'producer': 'Domaine Tempier',
          'wine_type': 'red',
          'consumed_at': quand.toIso8601String(),
        });

    test('la cave, puis le journal, puis les envies, avant tout le reste', () {
      final g = RechercheDeVin.chercher(
        'tempier',
        cave: [bouteille('1', 'La Migoua', annee: 2015), bouteille('2', 'La Tourtine', quantite: 0)],
        journal: [gout('Cuvée Classique', DateTime(2026, 5)), gout('Cuvée Classique', DateTime(2026, 7))],
        envies: [EnvieVin(id: 'e', nomLibre: 'Tempier rosé', createdAt: DateTime(2026, 12))],
      );
      expect(g.map((x) => x.$1).take(3), [OrigineDuResultat.cave, OrigineDuResultat.journal, OrigineDuResultat.envie]);
      expect([for (final r in g[0].$2) r.titre], ['La Migoua 2015'], reason: 'une bouteille bue n\'est plus en cave');
      expect(g[1].$2.single.degustation!.consumedAt.month, 7, reason: 'bu deux fois : une ligne, la dernière');
    });

    test('une année seule cherche chez soi ; ailleurs elle n\'écarte rien', () {
      final cave = [bouteille('1', 'La Migoua', annee: 2015), bouteille('3', 'La Tourtine', annee: 2019)];
      final g = RechercheDeVin.chercher('2019', cave: cave);
      expect(g.single.$2.single.titre, 'La Tourtine 2019');
      final tous = RechercheDeVin.chercher('tempier 2019', cave: cave).first.$2;
      expect([for (final r in tous) r.titre], ['La Tourtine 2019', 'La Migoua 2015']);
    });
  });

  group('la région d\'une appellation', () {
    test('celle de tous les jours', () {
      for (final (nom, pays, region) in [
        ('Pauillac', 'France', 'Bordeaux'),
        ('Gevrey-Chambertin', 'France', 'Bourgogne'),
        ('Crémant d\'Alsace', 'France', 'Alsace'),
        ('Barolo', 'Italie', 'Piémont'),
        ('Vernaccia di Serrapetrona', 'Italie', 'Marches'),
        ('Cannonau di Sardegna', 'Italie', 'Sardaigne'),
        ('Campo de Borja', 'Espagne', 'Aragon'),
        ('Nemea', 'Grèce', 'Péloponnèse'),
        ('Campania', 'Italie', 'Campanie'),
        ('Ticino', 'Suisse', 'Tessin'),
      ]) {
        expect(RegionDUneAppellation.de(nom, pays), region, reason: nom);
      }
      expect(RegionDUneAppellation.de('', 'France'), isNull);
    });

    test('aucune ne reste en français dans une autre langue', () {
      final francais = RegExp(r'\b(Vallée|Île|du|des|de la|Nord|Sud|État|Basse|Haute|Canton de|Rhénanie|Archipel|Façade)\b');
      final restees = <String>{};
      for (final (nom, pays) in [
        for (final a in VinsConnus.appellations) (a.nom, a.pays),
        for (final a in AopEurope.toutes) (a.nom, a.pays),
        for (final g in GiMonde.toutes) (g.nom, g.pays),
      ]) {
        final r = RegionDUneAppellation.de(nom, pays);
        if (r == null) continue;
        Langue.code = 'en';
        if (francais.hasMatch(valeurAffichee(r))) restees.add(r);
      }
      expect(restees, isEmpty);
    });
  });
}
