import 'dart:io';

import 'package:chatmelier/features/cellar/domain/estimation_locale.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/domain/wine_world/wine_world.dart';
import 'package:chatmelier/features/terroir/data/fiche_domaine_service.dart';
import 'package:chatmelier/features/terroir/domain/carnet_terroir_resolver.dart';
import 'package:chatmelier/features/terroir/domain/chroniques_millesimes.dart';
import 'package:chatmelier/features/terroir/domain/fiche_terroir_models.dart';
import 'package:chatmelier/features/terroir/domain/fiches_cuvees_resolver.dart';
import 'package:chatmelier/features/terroir/domain/fiches_domaines_resolver.dart';
import 'package:chatmelier/features/terroir/presentation/carnet_terroir_sheet.dart';
import 'package:chatmelier/features/terroir/presentation/widgets/coupe_geologique_card.dart';
import 'package:chatmelier/features/terroir/presentation/widgets/terroir_resume_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeDomaineService extends FicheDomaineService {
  final FicheDomaineCulture? reponse;
  int appels = 0;

  _FakeDomaineService(this.reponse);

  @override
  Future<FicheDomaineCulture?> charger(Wine vin, {bool forcer = false}) async {
    appels++;
    return reponse;
  }
}

Wine _vinTest({
  required String name,
  String? producer,
  String? appellation,
  String region = '',
  String country = '',
  String type = 'red',
  int? vintage,
  int? drinkStart,
  int? drinkEnd,
}) =>
    Wine(
      id: 'test-id',
      name: name,
      producer: producer,
      appellation: appellation,
      region: region,
      country: country,
      type: type,
      vintage: vintage,
      drinkStart: drinkStart,
      drinkEnd: drinkEnd,
    );

void main() {
  group('Invariants « Zéro Bullshit » de la base FichesAppellations', () {
    final isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

    test('chaque fiche porte source officielle, date ISO, région WineWorld valide, zéro doublon d\'alias et textes FR/EN', () {
      const fiches = CarnetTerroirResolver.toutesFiches;
      expect(fiches.length, greaterThanOrEqualTo(360));

      final ids = <String>{};
      final aliasParPays = <String>{};
      final regionIds = WineWorld.regions.map((r) => r.id).toSet();

      for (final f in fiches) {
        expect(ids.add(f.id), isTrue, reason: 'ID dupliqué : ${f.id}');
        for (final al in f.alias) {
          final cle = '${f.pays.toLowerCase()}|${al.toLowerCase().trim()}';
          expect(aliasParPays.add(cle), isTrue, reason: 'Alias dupliqué dans ${f.pays} : $al (${f.id})');
        }
        expect(f.nomOfficiel.trim(), isNotEmpty);
        expect(f.source.trim(), isNotEmpty, reason: '${f.id} sans source officielle');
        expect(isoDate.hasMatch(f.verifieLe), isTrue, reason: '${f.id} date verifieLe non ISO');
        expect(f.alias, isNotEmpty, reason: '${f.id} sans alias');
        expect(f.histoire.fr.trim(), isNotEmpty);
        expect(f.histoire.en.trim(), isNotEmpty);
        expect(f.solDetail.fr.trim(), isNotEmpty);
        expect(f.solDetail.en.trim(), isNotEmpty);
        expect(f.climat.fr.trim(), isNotEmpty);
        expect(f.climat.en.trim(), isNotEmpty);
        expect(f.regles, isNotEmpty, reason: '${f.id} sans règle');
        expect(f.impactVerre, isNotEmpty, reason: '${f.id} sans impact dans le verre');
        if (f.regionWineWorldId != null) {
          expect(regionIds.contains(f.regionWineWorldId), isTrue,
              reason: '${f.id} pointe vers regionWineWorldId inconnu : ${f.regionWineWorldId}');
        }
        if (f.anneeCreation != null) {
          expect(f.anneeCreation, inInclusiveRange(1700, 2026), reason: '${f.id} anneeCreation absurde');
        }
        if (f.rendementMaxHl != null) {
          expect(f.rendementMaxHl, inInclusiveRange(15, 120), reason: '${f.id} rendement absurde');
        }
      }
    });

    test('chaque asset WebP référencé par ArchetypeSol existe réellement sur disque', () {
      for (final a in ArchetypeSol.values) {
        final path = a.assetPath;
        if (path == null) continue;
        final direct = File(path);
        final viaApp = File('app/$path');
        expect(direct.existsSync() || viaApp.existsSync(), isTrue, reason: 'Asset manquant : $path');
      }
    });

    test('chaque fiche domaine embarquée est sourcée, datée ISO, sans doublon d\'alias ni URL invalide', () {
      const domaines = FichesDomainesResolver.tousDomaines;
      expect(domaines.length, greaterThanOrEqualTo(680));
      final bandolCount = domaines.where((d) => d.region.toLowerCase().contains('bandol')).length;
      expect(bandolCount, greaterThanOrEqualTo(70), reason: 'Couverture intégrale AOC Bandol attendue');
      final cassisCount = domaines.where((d) => d.region.toLowerCase().contains('cassis')).length;
      expect(cassisCount, greaterThanOrEqualTo(12), reason: 'Couverture intégrale 12/12 AOC Cassis attendue');
      final rhoneCount = domaines.where((d) => d.region.toLowerCase().contains('rhône')).length;
      expect(rhoneCount, greaterThanOrEqualTo(60), reason: 'Couverture élargie Vallée du Rhône attendue');

      final ids = <String>{};
      final aliasParPays = <String>{};
      for (final d in domaines) {
        expect(ids.add(d.id), isTrue, reason: 'ID domaine dupliqué : ${d.id}');
        expect(d.nomOfficiel.trim(), isNotEmpty);
        expect(d.alias, isNotEmpty, reason: '${d.id} sans alias');
        for (final al in d.alias) {
          final cle = '${d.pays.toLowerCase()}|${al.toLowerCase().trim()}';
          expect(aliasParPays.add(cle), isTrue, reason: 'Alias domaine dupliqué dans ${d.pays} : $al (${d.id})');
        }
        expect(d.lieu.fr.trim(), isNotEmpty);
        expect(d.lieu.en.trim(), isNotEmpty);
        expect(d.histoire.fr.trim(), isNotEmpty);
        expect(d.histoire.en.trim(), isNotEmpty);
        if (d.specificites != null) {
          expect(d.specificites!.fr.trim(), isNotEmpty);
          expect(d.specificites!.en.trim(), isNotEmpty);
        }
        for (final p in d.pratiques) {
          expect(p.fr.trim(), isNotEmpty);
          expect(p.en.trim(), isNotEmpty);
        }
        expect(d.source.trim(), isNotEmpty, reason: '${d.id} sans source officielle');
        expect(isoDate.hasMatch(d.verifieLe), isTrue, reason: '${d.id} verifieLe non ISO');
        if (d.urlSiteOfficiel != null) {
          expect(d.urlSiteOfficiel, startsWith('https://'), reason: '${d.id} URL non https');
        }
      }
    });

    test('FichesDomainesResolver résout les grands domaines sans jamais confondre un homonyme ou une appellation', () {
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Bandol Rouge La Tourtine',
          producer: 'Domaine Tempier',
          appellation: 'Bandol',
          country: 'France',
        ))?.id,
        'fr_domaine_tempier',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Sassicaia 2016',
          producer: 'Tenuta San Guido',
          appellation: 'Bolgheri Sassicaia',
          country: 'Italy',
        ))?.id,
        'it_tenuta_san_guido',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Único 2012',
          producer: 'Vega Sicilia',
          appellation: 'Ribera del Duero',
          country: 'Spain',
        ))?.id,
        'es_vega_sicilia',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Monte Bello 2018',
          producer: 'Ridge Vineyards',
          appellation: 'Santa Cruz Mountains',
          country: 'United States',
        ))?.id,
        'us_ridge_vineyards',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Château Musar Red 2016',
          producer: 'Chateau Musar',
          region: 'Bekaa Valley',
          country: 'Lebanon',
        ))?.id,
        'lb_chateau_musar',
      );
      // Domaines d'exception hors grandes appellations (Vin de France, Savoie IGP, Canaries, Açores, Grisons, Beechworth, Kumeu, Patagonie, Japon)
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Les Noëls de Montbenault 2019',
          producer: 'Richard Leroy',
          appellation: 'Vin de France',
          country: 'France',
          type: 'white',
        ))?.id,
        'fr_richard_leroy',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Schiste 2020',
          producer: 'Domaine des Ardoisières',
          appellation: 'IGP Vin des Allobroges',
          country: 'France',
          type: 'white',
        ))?.id,
        'fr_domaine_des_ardoisieres',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Táganan Parcela Margalagua',
          producer: 'Envínate',
          region: 'Tenerife',
          country: 'Spain',
        ))?.id,
        'es_envinate',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Arinto dos Açores',
          producer: 'Azores Wine Company',
          appellation: 'Pico',
          country: 'Portugal',
          type: 'white',
        ))?.id,
        'pt_azores_wine_company',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Pinot Noir 2019',
          producer: 'Weingut Gantenbein',
          region: 'Graubünden',
          country: 'Switzerland',
        ))?.id,
        'ch_gantenbein',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Mate\'s Vineyard Chardonnay',
          producer: 'Kumeu River',
          region: 'Auckland',
          country: 'New Zealand',
          type: 'white',
        ))?.id,
        'nz_kumeu_river',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Treinta y Dos Pinot Noir',
          producer: 'Bodega Chacra',
          region: 'Patagonia',
          country: 'Argentina',
        ))?.id,
        'ar_bodega_chacra',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Grace Koshu Private Reserve',
          producer: 'Grace Wine',
          region: 'Yamanashi',
          country: 'Japan',
          type: 'white',
        ))?.id,
        'jp_grace_wine',
      );
      // Vague 3 : nouveaux pays et terroirs singuliers (Croatie, Tchéquie, Slovaquie, Colares, Carema, Mexique, Chine, Brésil, Côte Roannaise)
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Stagnum Plavac Mali',
          producer: 'Vina Miloš',
          region: 'Pelješac',
          country: 'Croatia',
        ))?.id,
        'hr_milos',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Forks and Knives',
          producer: 'Milan Nestarec',
          region: 'Moravia',
          country: 'Czech Republic',
          type: 'white',
        ))?.id,
        'cz_milan_nestarec',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Fred #10',
          producer: 'Strekov 1075',
          country: 'Slovakia',
        ))?.id,
        'sk_strekov_1075',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Colares Ramisco 2015',
          producer: 'Viúva Gomes',
          appellation: 'Colares',
          country: 'Portugal',
        ))?.id,
        'pt_viuva_gomes',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Carema Etichetta Nera',
          producer: 'Ferrando',
          appellation: 'Carema',
          country: 'Italy',
        ))?.id,
        'it_ferrando_carema',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Gran Reserva Cabernet Sauvignon',
          producer: 'Casa Madero',
          region: 'Coahuila',
          country: 'Mexico',
        ))?.id,
        'mx_casa_madero',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Emma\'s Reserve',
          producer: 'Silver Heights',
          region: 'Ningxia',
          country: 'China',
        ))?.id,
        'cn_silver_heights',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Terroir Nature',
          producer: 'Família Geisse',
          region: 'Pinto Bandeira',
          country: 'Brazil',
          type: 'sparkling',
        ))?.id,
        'br_familia_geisse',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Les Millerands',
          producer: 'Domaine Sérol',
          appellation: 'Côte Roannaise',
          country: 'France',
        ))?.id,
        'fr_domaine_serol',
      );
      // Vague 4 : Couverture intégrale Bandol + garde-fous anti-homonymie Bandol + nouveaux pays (Roumanie, Bulgarie, Somló, Vulture, Sta. Rita Hills, Geelong)
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Bandol Rouge 2019',
          producer: 'Château Pradeaux',
          appellation: 'Bandol',
          country: 'France',
        ))?.id,
        'fr_chateau_pradeaux',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Bandol Rosé Cœur de Grain',
          producer: 'Château Romassan',
          appellation: 'Bandol',
          country: 'France',
          type: 'rose',
        ))?.id,
        'fr_chateau_romassan_ott',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Bandol Rouge',
          producer: 'Domaine Les Œuvres Vives',
          appellation: 'Bandol',
          country: 'France',
        ))?.id,
        'fr_domaine_les_oeuvres_vives',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Bandol Blanc',
          producer: 'Domaine de l\'Hermitage',
          appellation: 'Bandol',
          country: 'France',
          type: 'white',
        ))?.id,
        'fr_domaine_de_lhermitage_bandol',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Bandol Rouge',
          producer: 'Domaine de la Garenne',
          appellation: 'Bandol',
          country: 'France',
        ))?.id,
        'fr_domaine_de_la_garenne',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Bandol Rouge',
          producer: 'Domaine Saint Côme',
          appellation: 'Bandol',
          country: 'France',
        ))?.id,
        'fr_domaine_saint_come',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Flamboyant',
          producer: 'Davino',
          region: 'Dealu Mare',
          country: 'Romania',
        ))?.id,
        'ro_davino',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'AplauZ Melnik',
          producer: 'Villa Melnik',
          region: 'Struma Valley',
          country: 'Bulgaria',
        ))?.id,
        'bg_villa_melnik',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Titolo 2019',
          producer: 'Elena Fucci',
          appellation: 'Aglianico del Vulture',
          country: 'Italy',
        ))?.id,
        'it_elena_fucci',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Bloom\'s Field Pinot Noir',
          producer: 'Domaine de la Côte',
          appellation: 'Sta. Rita Hills',
          country: 'United States',
        ))?.id,
        'us_domaine_de_la_cote',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Sangreal Pinot Noir',
          producer: 'By Farr',
          region: 'Geelong',
          country: 'Australia',
        ))?.id,
        'au_by_farr',
      );
      // Vague 5 : 100 % Cassis + Ouest Var hors Bandol + Vallée du Rhône complète
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Cassis Blanc Marquis de Fesques',
          producer: 'Domaine du Bagnol',
          appellation: 'Cassis',
          country: 'France',
          type: 'white',
        ))?.id,
        'fr_domaine_du_bagnol',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Cassis Blanc',
          producer: 'Domaine Saint-Louis',
          appellation: 'Cassis',
          country: 'France',
          type: 'white',
        ))?.id,
        'fr_domaine_saint_louis_cassis',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Côtes de Provence Rosé',
          producer: 'Domaine de la Mourrette',
          appellation: 'Côtes de Provence',
          country: 'France',
          type: 'rose',
        ))?.id,
        'fr_domaine_de_la_mourrette',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Les Mûres',
          producer: 'Château de Roquefort',
          appellation: 'Côtes de Provence',
          country: 'France',
        ))?.id,
        'fr_chateau_de_roquefort_provence',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Coteaux Varois Rouge',
          producer: 'Château de Cancerilles',
          appellation: 'Coteaux Varois en Provence',
          country: 'France',
        ))?.id,
        'fr_chateau_de_cancerilles',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Cornas Reynard',
          producer: 'Thierry Allemand',
          appellation: 'Cornas',
          country: 'France',
        ))?.id,
        'fr_domaine_thierry_allemand',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Gigondas Hominis Fides',
          producer: 'Château de Saint Cosme',
          appellation: 'Gigondas',
          country: 'France',
        ))?.id,
        'fr_chateau_de_saint_cosme',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Laudun Blanc',
          producer: 'Domaine Pélaquié',
          appellation: 'Laudun',
          country: 'France',
          type: 'white',
        ))?.id,
        'fr_domaine_pelaquie',
      );
      // Garde-fous anti-homonymie stricts !
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Château Cos d\'Estournel 2016',
          producer: 'Château Cos d\'Estournel',
          appellation: 'Saint-Estèphe',
          country: 'France',
        ))?.id,
        'fr_chateau_cos_destournel',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Château Siran Margaux 2019',
          producer: 'Château Siran',
          appellation: 'Margaux',
          country: 'France',
        )),
        isNull,
        reason: 'Château Siran en appellation Margaux ne doit JAMAIS correspondre à Château Margaux',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Brut Réserve',
          producer: 'Champagne Palmer & Co',
          appellation: 'Champagne',
          country: 'France',
        )),
        isNull,
        reason: 'Champagne Palmer & Co ne doit JAMAIS correspondre à Château Palmer',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Bandol Rouge 2020',
          producer: 'Domaine Inconnu',
          appellation: 'Bandol',
          country: 'France',
        )),
        isNull,
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Châteauneuf-du-Pape Colombis',
          producer: 'Isabel Ferrando',
          appellation: 'Châteauneuf-du-Pape',
        )),
        isNull,
        reason: 'Isabel Ferrando (sans pays) ne doit jamais matcher Ferrando Carema',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Hermitage Blanc',
          producer: 'Domaine Inconnu',
          appellation: 'Hermitage',
          country: 'France',
          type: 'white',
        )),
        isNull,
        reason: 'Hermitage en Rhône Nord ne doit jamais matcher Domaine de l\'Hermitage (Bandol)',
      );
    });

    test('chaque domaine embarqué est retrouvé par son propre nom officiel (avec région et pays)', () {
      final manques = <String>[];
      for (final d in FichesDomainesResolver.tousDomaines) {
        final trouve = FichesDomainesResolver.trouver(
          producteur: d.nomOfficiel,
          appellation: d.region,
          pays: d.pays,
        );
        if (trouve?.id != d.id) {
          manques.add('${d.id} (« ${d.nomOfficiel} », ${d.region}, ${d.pays}) → ${trouve?.id}');
        }
      }
      expect(manques, isEmpty, reason: 'Domaines non reconnus par nom officiel :\n${manques.join('\n')}');
    });
  });

  group('Résolution factuelle CarnetTerroirResolver', () {
    test('appellations phares retournent ficheComplete avec règles, géologie et grandes années', () {
      final bandol = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Domaine Tempier Bandol',
        producer: 'Domaine Tempier',
        appellation: 'Bandol',
        region: 'Provence',
        country: 'France',
        vintage: 2020,
      ));
      expect(bandol, isNotNull);
      expect(bandol!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(bandol.titreAppellation, 'Bandol AOC');
      expect(bandol.archetypeSol, ArchetypeSol.calcaireLittoral);
      expect(bandol.rendementMaxHl, 40);
      expect(bandol.urlRegistreOfficiel, startsWith('https://'));
      expect(bandol.grandesAnnees, containsAll([2020, 2016, 2010]));
      expect(bandol.qualiteMillesimeVin, 'grande_garde');

      final etna = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Terre Nere Etna Rosso',
        producer: 'Tenuta delle Terre Nere',
        appellation: 'Etna Rosso',
        region: 'Sicily',
        country: 'Italy',
        vintage: 2021,
      ));
      expect(etna, isNotNull);
      expect(etna!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(etna.archetypeSol, ArchetypeSol.volcanique);
      expect(etna.altitude, '400–1 000 m');

      // Vérifie les nouveaux villages de Bourgogne et crus dédiés.
      final gevrey = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Armand Rousseau Gevrey-Chambertin',
        producer: 'Domaine Armand Rousseau',
        appellation: 'Gevrey-Chambertin',
        region: 'Bourgogne',
        country: 'France',
        vintage: 2019,
      ));
      expect(gevrey!.titreAppellation, 'Gevrey-Chambertin AOC');

      final morgon = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Jean Foillard Morgon Côte du Py',
        producer: 'Domaine Jean Foillard',
        appellation: 'Morgon',
        region: 'Beaujolais',
        country: 'France',
        vintage: 2020,
      ));
      expect(morgon!.titreAppellation, 'Morgon AOC');
      expect(morgon.archetypeSol, ArchetypeSol.volcanique);

      // Appellations Vague 3 : Colares, Valle de Guadalupe, Ningxia, Moravia
      final colares = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Viúva Gomes Colares',
        producer: 'Viúva Gomes',
        appellation: 'Colares',
        country: 'Portugal',
        vintage: 2016,
      ));
      expect(colares!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(colares.titreAppellation, contains('Colares'));

      final valleGuadalupe = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Monte Xanic Gran Ricardo',
        producer: 'Monte Xanic',
        appellation: 'Valle de Guadalupe',
        country: 'Mexico',
        vintage: 2019,
      ));
      expect(valleGuadalupe!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(valleGuadalupe.titreAppellation, contains('Guadalupe'));

      final ningxia = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Silver Heights The Summit',
        producer: 'Silver Heights',
        region: 'Ningxia',
        country: 'China',
        vintage: 2020,
      ));
      expect(ningxia!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(ningxia.titreAppellation, contains('Ningxia'));

      // Appellations Vague 5 : IGP Mont Caume, Laudun (Cru 2024), Saint-Péray, Séguret (Villages nommé)
      final montCaume = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'La Cadiérenne Mont Caume',
        appellation: 'IGP Mont Caume',
        country: 'France',
        vintage: 2022,
      ));
      expect(montCaume!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(montCaume.titreAppellation, contains('Mont Caume'));

      final laudun = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Domaine Pélaquié Laudun',
        appellation: 'Laudun',
        country: 'France',
        vintage: 2022,
      ));
      expect(laudun!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(laudun.titreAppellation, contains('Laudun'));

      final saintPeray = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Domaine du Tunnel Saint-Péray',
        appellation: 'Saint-Péray',
        country: 'France',
        type: 'white',
        vintage: 2021,
      ));
      expect(saintPeray!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(saintPeray.titreAppellation, contains('Saint-Péray'));

      final seguret = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Domaine de Mourchon Séguret',
        appellation: 'Côtes du Rhône Villages Séguret',
        country: 'France',
        vintage: 2021,
      ));
      expect(seguret!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(seguret.titreAppellation, contains('Villages'));

      // Appellations Vague 6 : 10/10 Crus Beaujolais, Barsac, Arbois, Klevener, Toro, Bairrada, Apalta, Trentodoc, Wiener Gemischter Satz
      for (final cru in ['Brouilly', 'Juliénas', 'Chénas', 'Chiroubles', 'Régnié', 'Saint-Amour']) {
        final fCru = CarnetTerroirResolver.resoudrePourVin(_vinTest(
          name: 'Cuvée $cru',
          appellation: cru,
          region: 'Beaujolais',
          country: 'France',
          vintage: 2022,
        ));
        expect(fCru!.niveau, NiveauDonneesTerroir.ficheComplete, reason: 'Cru $cru manquant');
        expect(fCru.titreAppellation, contains(cru));
      }

      final barsac = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Château Climens Barsac',
        producer: 'Château Climens',
        appellation: 'Barsac',
        country: 'France',
        type: 'sweet',
        vintage: 2015,
      ));
      expect(barsac!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(barsac.titreAppellation, 'Barsac AOC');
      expect(barsac.solDetail, contains('calcaire'));

      final klevener = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Paul Dock Klevener de Heiligenstein',
        appellation: 'Klevener de Heiligenstein',
        country: 'France',
        type: 'white',
        vintage: 2022,
      ));
      expect(klevener!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(klevener.titreAppellation, contains('Klevener'));

      final apalta = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Ventisquero Pangea',
        producer: 'Ventisquero',
        appellation: 'D.O. Valle de Apalta',
        country: 'Chile',
        vintage: 2019,
      ));
      expect(apalta!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(apalta.titreAppellation, contains('Apalta'));

      final vienna = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Wieninger Nussberg',
        producer: 'Weingut Wieninger',
        appellation: 'Wiener Gemischter Satz',
        country: 'Austria',
        type: 'white',
        vintage: 2022,
      ));
      expect(vienna!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(vienna.titreAppellation, contains('Wiener Gemischter Satz'));

      // Domaines Vague 6 (Grands classiques + producteurs prod réels)
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Gran Reserva 904 2015',
          producer: 'La Rioja Alta S.A.',
          appellation: 'Rioja',
          country: 'Spain',
        ))?.id,
        'es_la_rioja_alta',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Chablis Grand Cru Les Clos',
          producer: 'Domaine William Fèvre',
          appellation: 'Chablis Grand Cru',
          country: 'France',
          type: 'white',
        ))?.id,
        'fr_domaine_william_fevre',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Saint-Joseph Préface',
          producer: 'Pierre Jean Villa',
          region: 'Rhône Valley',
          country: 'France',
        ))?.id,
        'fr_domaine_pierre_jean_villa',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Dido La Universal',
          producer: 'Venus la Universal',
          appellation: 'Montsant',
          country: 'Spain',
        ))?.id,
        'es_venus_la_universal',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Réserve du Couvent',
          producer: 'Château Ksara',
          region: 'Bekaa Valley',
          country: 'Lebanon',
        ))?.id,
        'lb_chateau_ksara',
      );
      expect(
        FichesDomainesResolver.trouverPourVin(_vinTest(
          name: 'Georgia\'s Paddock Shiraz',
          producer: 'Jasper Hill',
          appellation: 'Heathcote',
          country: 'Australia',
        ))?.id,
        'au_jasper_hill',
      );
    });

    test('repli honnête sur AopEurope (eAmbrosia) sans jamais inventer de coupe géologique', () {
      final cabardes = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Château Ventenac Cabardès',
        appellation: 'Cabardès',
        region: 'Languedoc',
        country: 'France',
        vintage: 2020,
      ));
      expect(cabardes, isNotNull);
      expect(cabardes!.niveau, NiveauDonneesTerroir.registreOfficiel);
      expect(cabardes.archetypeSol, isNull, reason: 'Ne doit jamais inventer de coupe géologique sur un repli');
      expect(cabardes.urlRegistreOfficiel, startsWith('https://'));
      expect(cabardes.regles, isNotEmpty);

      // Garde-fou anti-substitution : Lussac-Saint-Émilion ne reçoit PAS la fiche Saint-Émilion.
      final lussac = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Château Test Lussac-Saint-Émilion',
        appellation: 'Lussac-Saint-Émilion',
        region: 'Bordeaux',
        country: 'France',
        vintage: 2020,
      ));
      expect(lussac!.niveau, NiveauDonneesTerroir.registreOfficiel);
      expect(lussac.titreAppellation, contains('Lussac'));
      expect(lussac.archetypeSol, isNull);

      // Petit Chablis a désormais sa propre fiche dédiée (Portlandien, pas Kimméridgien !).
      final petitChablis = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Domaine Test Petit Chablis',
        appellation: 'Petit Chablis',
        region: 'Bourgogne',
        country: 'France',
        type: 'white',
        vintage: 2022,
      ));
      expect(petitChablis!.niveau, NiveauDonneesTerroir.ficheComplete);
      expect(petitChablis.titreAppellation, 'Petit Chablis AOC');
      expect(petitChablis.solDetail, contains('Portlandien'));
    });

    test('repli honnête sur GiMonde (GI hors-UE) sans coupe géologique inventée', () {
      final lodi = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Michael David Freakshow Zinfandel',
        appellation: 'Lodi',
        region: 'California',
        country: 'United States',
        vintage: 2020,
      ));
      expect(lodi, isNotNull);
      expect(lodi!.niveau, NiveauDonneesTerroir.registreOfficiel);
      expect(lodi.archetypeSol, isNull);
      expect(lodi.statut, 'AVA');
    });

    test('spiritueux retourne null ; vin inconnu avec producteur retourne domaineSeul ; vide retourne null', () {
      final whisky = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Lagavulin 16',
        producer: 'Lagavulin',
        region: 'Islay',
        country: 'Scotland',
        type: 'whisky',
      ));
      expect(whisky, isNull);

      final domSeul = CarnetTerroirResolver.resoudrePourVin(_vinTest(
        name: 'Cuvée Mystère',
        producer: 'Domaine Inconnu',
      ));
      expect(domSeul?.niveau, NiveauDonneesTerroir.domaineSeul);

      final vide = CarnetTerroirResolver.resoudrePourVin(_vinTest(name: 'Vin de table'));
      expect(vide, isNull);
    });
  });

  group('Anti-hallucination FicheDomaineCulture & garde-fou serveur', () {
    test('refuse verifie=true quand aucune source ni site domaine n\'est présent', () {
      final sansSource = FicheDomaineCulture.lire({
        'verifie': true,
        'nom_domaine': 'Domaine Imaginaire',
        'histoire': 'Fondé en 1850.',
      });
      expect(sansSource, isNotNull);
      expect(sansSource!.verifie, isFalse);
      expect(sansSource.aContenuUtile, isFalse);

      final avecSource = FicheDomaineCulture.lire(
        {
          'verifie': true,
          'nom_domaine': 'Domaine Tempier',
          'lieu': 'Le Plan du Castellet',
          'annee_fondation': '1943',
          'pratiques': ['Biodynamie'],
          'histoire': 'Domaine familial historique de Bandol.',
        },
        sourcesBrutes: [
          {'titre': 'Domaine Tempier', 'url': 'https://www.domainetempier.com/'},
        ],
      );
      expect(avecSource!.verifie, isTrue);
      expect(avecSource.aContenuUtile, isTrue);
      expect(avecSource.sources.length, 1);
    });

    test('taches-ia contient fiche_domaine_culture et le garde-fou anti-hallucination serveur', () {
      final f = File('supabase/functions/taches-ia/index.ts').existsSync()
          ? File('supabase/functions/taches-ia/index.ts')
          : File('../supabase/functions/taches-ia/index.ts');
      final src = f.readAsStringSync();
      expect(src, contains("case 'fiche_domaine_culture':"));
      expect(src, contains('n === 0 || sources.length === 0 || resultat.verifie !== true'));
    });
  });

  group('Widgets CarnetTerroirSheet & ResumeTerroirCaveCard', () {
    testWidgets('affiche instantanément la fiche domaine embarquée (0 appel réseau) pour un domaine vérifié',
        (tester) async {
      final vin = _vinTest(
        name: 'Domaine Tempier Bandol',
        producer: 'Domaine Tempier',
        appellation: 'Bandol',
        region: 'Provence',
        country: 'France',
        vintage: 2019,
        drinkStart: 2023,
        drinkEnd: 2039,
      );
      final fiche = CarnetTerroirResolver.resoudrePourVin(vin)!;
      final fakeService = _FakeDomaineService(null);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 800,
            child: CarnetTerroirSheet(
              vin: vin,
              fiche: fiche,
              serviceDomaine: fakeService,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Onglet 1 actif, aucun appel réseau
      expect(find.text('Bandol AOC'), findsOneWidget);
      expect(fakeService.appels, 0);

      // Onglet 2 : Sol & climat -> CoupeGeologiqueCard + altitude
      await tester.tap(find.byKey(const ValueKey('onglet-solClimat')));
      await tester.pumpAndSettle();
      expect(find.byType(CoupeGeologiqueCard), findsOneWidget);
      expect(find.textContaining('50–350 m'), findsOneWidget);

      // Onglet 4 : Grandes années -> met en avant 2019 et affiche 2020
      await tester.tap(find.byKey(const ValueKey('onglet-grandesAnnees')));
      await tester.pumpAndSettle();
      expect(find.textContaining('2019'), findsWidgets);
      expect(find.text('2020'), findsOneWidget);

      // Onglet 3 : Le domaine -> résolu instantanément en Couche 1 embarquée (0 appel réseau !)
      await tester.tap(find.byKey(const ValueKey('onglet-domaine')));
      await tester.pumpAndSettle();
      expect(fakeService.appels, 0);
      expect(find.text('Domaine Tempier'), findsWidgets);
      expect(find.text('La Migoua'), findsOneWidget);
      expect(find.textContaining('Base vérifiée'), findsOneWidget);
      expect(find.byKey(const ValueKey('carnet-ouvrir-storyteller')), findsOneWidget);
    });

    testWidgets('déclenche la couche 2 paresseuse (1 appel) uniquement au clic sur un domaine hors base embarquée',
        (tester) async {
      final vin = _vinTest(
        name: 'Domaine de la Côte Bleue Bandol',
        producer: 'Domaine de la Côte Bleue',
        appellation: 'Bandol',
        region: 'Provence',
        country: 'France',
        vintage: 2020,
      );
      final fiche = CarnetTerroirResolver.resoudrePourVin(vin)!;
      final fakeService = _FakeDomaineService(const FicheDomaineCulture(
        verifie: true,
        nomDomaine: 'Domaine de la Côte Bleue',
        lieu: 'Le Castellet',
        pratiques: ['Agriculture biologique'],
        parcellesCles: ['Cuvée des Restanques'],
        histoire: 'Petit domaine familial de Bandol.',
        sources: [(titre: 'Site officiel', url: 'https://example.com/')],
      ));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 800,
            child: CarnetTerroirSheet(
              vin: vin,
              fiche: fiche,
              serviceDomaine: fakeService,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Pas encore d'appel avant le clic sur l'onglet Domaine
      expect(fakeService.appels, 0);

      await tester.tap(find.byKey(const ValueKey('onglet-domaine')));
      await tester.pumpAndSettle();
      expect(fakeService.appels, 1);
      expect(find.text('Domaine de la Côte Bleue'), findsWidgets);
      expect(find.text('Cuvée des Restanques'), findsOneWidget);
    });

    testWidgets('ResumeTerroirCaveCard affiche les tuiles factuelles et déclenche l\'ouverture', (tester) async {
      final fiche = CarnetTerroirResolver.resoudre(
        appellation: 'Bandol',
        region: 'Provence',
        pays: 'France',
        millesime: 2020,
      )!;
      var ouvert = false;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: ResumeTerroirCaveCard(
              fiche: fiche,
              onOuvrirCarnet: () => ouvert = true,
            ),
          ),
        ),
      ));

      expect(find.text('40 hl/ha'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ouvrir-carnet-terroir-cave')));
      expect(ouvert, isTrue);
    });

    test('invariants ChroniquesMillesimes et FichesCuvees + témoin Tour du Bon Saint-Ferréol 2002', () {
      // 1. Invariants zéro bullshit sur les chroniques climatiques mondiales (20+ zones) et cuvées embarquées
      expect(ChroniquesMillesimesResolver.nombreTotal, greaterThanOrEqualTo(180));
      for (final (zone, c) in ChroniquesMillesimesResolver.toutes) {
        expect(c.annee, inInclusiveRange(1945, 2026), reason: '$zone ${c.annee} absurde');
        expect(c.badge.fr.trim(), isNotEmpty);
        expect(c.badge.en.trim(), isNotEmpty);
        expect(c.resume.fr.trim(), isNotEmpty);
        expect(c.resume.en.trim(), isNotEmpty);
        expect(c.source.trim(), isNotEmpty);
        expect(c.sourceUrl, isNotNull, reason: '$zone ${c.annee} sans URL officielle');
        expect(c.sourceUrl, startsWith('https://'), reason: '$zone ${c.annee} URL non https');
        expect(c.sourceUrl, isNot(contains('google.')), reason: '$zone ${c.annee} URL Google interdite');
      }

      final idsCuvees = <String>{};
      final idsDomaines = FichesDomainesResolver.tousDomaines.map((d) => d.id).toSet();
      expect(FichesCuveesResolver.toutesCuvees.length, greaterThanOrEqualTo(60));
      for (final c in FichesCuveesResolver.toutesCuvees) {
        expect(idsCuvees.add(c.id), isTrue, reason: 'ID cuvée dupliqué : ${c.id}');
        expect(idsDomaines.contains(c.domaineId), isTrue,
            reason: '${c.id} pointe vers domaineId inconnu : ${c.domaineId}');
        expect(c.alias, isNotEmpty);
        expect(c.cepages.fr.trim(), isNotEmpty);
        expect(c.cepages.en.trim(), isNotEmpty);
        expect(c.parcelleTerroir.fr.trim(), isNotEmpty);
        expect(c.elevage.fr.trim(), isNotEmpty);
        expect(c.gardeIndicative.fr.trim(), isNotEmpty);
        expect(c.style.fr.trim(), isNotEmpty);
        expect(c.source.trim(), isNotEmpty);
        if (c.sourceUrl != null) {
          expect(c.sourceUrl, startsWith('https://'), reason: '${c.id} URL non https');
          expect(c.sourceUrl, isNot(contains('google.')), reason: '${c.id} URL Google interdite');
        }
      }

      // 1b. Résolution mondiale des grandes cuvées + anti-homonymie stricte (Lot 4)
      expect(
        FichesCuveesResolver.trouver(nom: 'Côte-Rôtie La Mouline 2015', producteur: 'E. Guigal', pays: 'France', type: 'red')?.id,
        'fr_cuvee_guigal_la_mouline',
      );
      expect(
        FichesCuveesResolver.trouver(nom: 'Cuvée La Mouline', producteur: 'Domaine Inconnu', pays: 'France', type: 'red'),
        isNull,
      );
      expect(
        FichesCuveesResolver.trouver(nom: 'Clos du Mesnil 2008', producteur: 'Krug', pays: 'France', type: 'sparkling')?.id,
        'fr_cuvee_krug_clos_du_mesnil',
      );
      expect(
        FichesCuveesResolver.trouver(nom: 'Riesling Clos Sainte Hune 2016', producteur: 'Trimbach', pays: 'France', type: 'white')?.id,
        'fr_cuvee_trimbach_clos_sainte_hune',
      );
      expect(
        FichesCuveesResolver.trouver(nom: 'Barolo Riserva Monfortino 2014', producteur: 'Giacomo Conterno', pays: 'Italy', type: 'red')?.id,
        'it_cuvee_conterno_monfortino',
      );
      expect(
        FichesCuveesResolver.trouver(nom: 'Único 2012', producteur: 'Vega Sicilia', pays: 'Spain', type: 'red')?.id,
        'es_cuvee_vega_sicilia_unico',
      );
      expect(
        FichesCuveesResolver.trouver(nom: 'Viña Tondonia Gran Reserva 2001', producteur: 'López de Heredia', pays: 'Spain', type: 'red')?.id,
        'es_cuvee_lopez_tondonia_gr',
      );
      expect(
        FichesCuveesResolver.trouver(nom: 'Monte Bello 2018', producteur: 'Ridge Vineyards', pays: 'United States', type: 'red')?.id,
        'us_cuvee_ridge_monte_bello',
      );
      expect(
        FichesCuveesResolver.trouver(nom: 'Grange 2018', producteur: 'Penfolds', pays: 'Australia', type: 'red')?.id,
        'au_cuvee_penfolds_grange',
      );

      // 1c. Chroniques historiques pré-1998 jusqu'en 1945 (Bordeaux, Bourgogne, Toscane, Porto)
      expect(ChroniquesMillesimesResolver.trouver('bordeaux', 1945)?.sourceUrl, isNotNull);
      expect(ChroniquesMillesimesResolver.trouver('bourgogne', 1945)?.sourceUrl, isNotNull);
      expect(ChroniquesMillesimesResolver.trouver('toscane', 1945)?.sourceUrl, isNotNull);
      expect(ChroniquesMillesimesResolver.trouver('porto', 1945)?.sourceUrl, isNotNull);
      expect(ChroniquesMillesimesResolver.trouver('rhone_nord', 1978)?.sourceUrl, isNotNull);
      expect(ChroniquesMillesimesResolver.trouver('piemont', 1971)?.sourceUrl, isNotNull);
      expect(ChroniquesMillesimesResolver.trouver('rioja', 1970)?.sourceUrl, isNotNull);
      expect(ChroniquesMillesimesResolver.trouver('moselle', 1971)?.sourceUrl, isNotNull);
      expect(ChroniquesMillesimesResolver.trouver('napa', 1974)?.sourceUrl, isNotNull);

      // 2. Cas témoin exact : Domaine de la Tour du Bon — Bandol Rouge Saint-Ferréol 2002
      final vin = _vinTest(
        name: 'Tour du Bon Rouge Saint Féréol',
        producer: 'Domaine de la Tour du Bon',
        appellation: 'Bandol',
        region: 'Provence',
        country: 'France',
        type: 'red',
        vintage: 2002,
      );
      final fiche = CarnetTerroirResolver.resoudrePourVin(vin)!;
      expect(fiche.cuveeVerifiee?.id, 'fr_cuvee_tour_du_bon_saint_ferreol');
      expect(fiche.qualiteMillesimeVin, 'precoce');
      expect(fiche.chroniqueMillesimeVin?.annee, 2002);
      expect(fiche.chroniqueMillesimeVin?.climat, ProfilClimatMillesime.pluvieux);
      expect(fiche.grandesAnnees, containsAll([1970, 1978, 1979, 1985, 1989, 1990, 1998, 2001, 2010, 2016, 2020]));

      // Apogée calibrée par la cuvée Saint-Ferréol (5–25 ans × 0,85 sur 2002 → 2006–2023)
      final est = EstimationLocale.detail(
        couleur: 'red',
        vintage: 2002,
        country: 'France',
        region: 'Provence',
        appellation: 'Bandol',
        wineName: 'Tour du Bon Rouge Saint Féréol',
        producer: 'Domaine de la Tour du Bon',
      );
      expect(est.parLeDomaine, isTrue);
      expect(est.profil.id, startsWith('tour_du_bon_saint_ferreol'));
      expect(2002 + est.profil.fin, inInclusiveRange(2022, 2024));

      // Anti-homonyme : un « Saint-Ferréol » d'un autre producteur ne reçoit PAS la cuvée de La Tour du Bon
      final autre = FichesCuveesResolver.trouver(
        nom: 'Cuvée Saint-Ferréol',
        producteur: 'Domaine de la Combe',
        pays: 'France',
        type: 'red',
      );
      expect(autre, isNull);

      // Anti-homonyme Pibarnon : Les Restanques de Pibarnon vs un autre Bandol « Cuvée des Restanques »
      expect(
        WineWorld.reference(
          nom: 'Les Restanques de Pibarnon',
          producteur: 'Château de Pibarnon',
          appellation: 'Bandol',
          pays: 'France',
        )?.nom,
        'Les Restanques de Pibarnon',
      );
      expect(
        WineWorld.reference(
          nom: 'Cuvée des Restanques',
          producteur: 'Domaine de la Côte Bleue',
          appellation: 'Bandol',
          pays: 'France',
        ),
        isNull,
      );
    });

    testWidgets('CarnetTerroirSheet affiche la carte cuvée et l\'explication interactive du millésime', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final vin = _vinTest(
        name: 'Tour du Bon Rouge Saint Féréol',
        producer: 'Domaine de la Tour du Bon',
        appellation: 'Bandol',
        region: 'Provence',
        country: 'France',
        type: 'red',
        vintage: 2002,
        drinkStart: 2006,
        drinkEnd: 2023,
      );
      final fiche = CarnetTerroirResolver.resoudrePourVin(vin)!;
      final fakeService = _FakeDomaineService(null);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CarnetTerroirSheet(
            vin: vin,
            fiche: fiche,
            serviceDomaine: fakeService,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Onglet 3 : Le domaine -> affiche la carte « CETTE CUVÉE · SAINT-FERRÉOL » (0 appel réseau)
      await tester.tap(find.byKey(const ValueKey('onglet-domaine')));
      await tester.pumpAndSettle();
      expect(fakeService.appels, 0);
      expect(find.byKey(const ValueKey('carnet-carte-cuvee-verifiee')), findsOneWidget);
      expect(find.textContaining('SAINT-FERRÉOL'), findsWidgets);

      // Onglet 4 : Grandes années -> explique automatiquement 2002 et permet d'inspecter 1989 au tap
      await tester.tap(find.byKey(const ValueKey('onglet-grandesAnnees')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pluies de septembre'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('pilule-annee-1989')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pilule-annee-1989')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chronique-millesime-1989')), findsOneWidget);
      expect(find.textContaining('Chaud, sec'), findsOneWidget);
    });
  });
}
