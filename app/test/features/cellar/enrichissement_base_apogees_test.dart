import 'dart:io';

import 'package:chatmelier/features/cellar/domain/aging_reference.dart';
import 'package:chatmelier/features/cellar/domain/ancre_du_vin.dart';
import 'package:chatmelier/features/cellar/domain/qualite_millesime.dart';
import 'package:chatmelier/features/cellar/domain/wine_world/wine_world.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Chantier 1 — Classements officiels & délais légaux de mise en marché', () {
    test('33 Grands Crus de Bourgogne reconnus sans la mention « Grand Cru », sans faux positif village', () {
      for (final (nom, app, couleur) in [
        ('Domaine Armand Rousseau Chambertin', 'Chambertin', 'red'),
        ('Domaine Leflaive Montrachet', 'Montrachet', 'white'),
        ('Domaine de la Romanée-Conti La Tâche', 'La Tâche', 'red'),
        ('Domaine Bonneau du Martray Corton-Charlemagne', 'Corton-Charlemagne', 'white'),
        ('Domaine Raveneau Chablis Les Clos', 'Chablis Les Clos', 'white'),
        ('Domaine Dujac Clos Saint-Denis', 'Clos Saint-Denis', 'red'),
      ]) {
        final rang = AgingReference.rangDe(
          nom: nom,
          appellation: app,
          region: 'Bourgogne',
          pays: 'France',
          type: couleur,
        );
        expect(rang, WineTier.sommet, reason: '$nom doit être reconnu sommet');
      }

      // Les villages homonymes ne doivent JAMAIS passer en sommet.
      for (final (nom, app, couleur) in [
        ('Domaine Fourrier Gevrey-Chambertin Vieilles Vignes', 'Gevrey-Chambertin', 'red'),
        ('Domaine Roumier Chambolle-Musigny', 'Chambolle-Musigny', 'red'),
        ('Domaine Leflaive Puligny-Montrachet', 'Puligny-Montrachet', 'white'),
        ('Domaine Ramonet Chassagne-Montrachet', 'Chassagne-Montrachet', 'white'),
        ('Domaine Follin-Arbelet Aloxe-Corton', 'Aloxe-Corton', 'red'),
        ('Domaine Sylvain Cathiard Vosne-Romanée', 'Vosne-Romanée', 'red'),
      ]) {
        final rang = AgingReference.rangDe(
          nom: nom,
          appellation: app,
          region: 'Bourgogne',
          pays: 'France',
          type: couleur,
        );
        expect(rang, isNot(WineTier.sommet), reason: 'Village $nom ne doit pas passer en sommet');
      }
    });

    test('51 Grands Crus d\'Alsace reconnus sans la mention « Grand Cru »', () {
      for (final cru in ['Schlossberg', 'Rangen', 'Brand', 'Altenberg de Bergheim', 'Kaefferkopf']) {
        final rang = AgingReference.rangDe(
          nom: 'Domaine Weinbach Riesling $cru',
          appellation: 'Alsace',
          region: 'Alsace',
          pays: 'France',
          type: 'white',
        );
        expect(rang, WineTier.sommet, reason: 'Alsace Grand Cru $cru attendu sommet');
      }
    });

    test('Bordeaux 1855 / Graves / Saint-Émilion / Pomerol : grands vins classés, seconds vins écartés', () {
      expect(
        AgingReference.rangDe(
          nom: 'Château Palmer',
          appellation: 'Margaux',
          region: 'Bordeaux',
          pays: 'France',
          type: 'red',
        ),
        WineTier.sommet,
      );
      expect(
        AgingReference.rangDe(
          nom: 'Château Batailley',
          appellation: 'Pauillac',
          region: 'Bordeaux',
          pays: 'France',
          type: 'red',
        ),
        WineTier.superieur,
      );
      expect(
        AgingReference.rangDe(
          nom: 'Vieux Château Certan',
          appellation: 'Pomerol',
          region: 'Bordeaux',
          pays: 'France',
          type: 'red',
        ),
        WineTier.sommet,
      );

      // Les seconds vins ne prennent jamais le rang du grand vin.
      for (final (nom, prod, app) in [
        ('Pavillon Rouge du Château Margaux', 'Château Margaux', 'Margaux'),
        ('Le Petit Cheval', 'Château Cheval Blanc', 'Saint-Émilion'),
        ('Carillon d\'Angélus', 'Château Angélus', 'Saint-Émilion'),
        ('Alter Ego de Palmer', 'Château Palmer', 'Margaux'),
      ]) {
        final rang = AgingReference.rangDe(
          nom: nom,
          producteur: prod,
          appellation: app,
          region: 'Bordeaux',
          pays: 'France',
          type: 'red',
        );
        expect(rang, WineTier.entree, reason: 'Second vin $nom doit rester en rang entrée');
      }
    });

    test('délais légaux minimaux de mise en marché appliqués sur le début de fenêtre', () {
      // Rioja Gran Reserva : minimum 5 ans après vendange
      final riojaGr = AncreDuVin.calculer({
        'name': 'Marqués de Murrieta Castillo Ygay Gran Reserva',
        'vintage': 2020,
        'wine_type': 'red',
        'country': 'Spain',
        'appellation': 'Rioja',
      });
      expect((riojaGr['fenetre'] as Map)['debut'] as int, greaterThanOrEqualTo(2025));

      // Champagne millésimé : minimum 4 ans après vendange
      final champ = AncreDuVin.calculer({
        'name': 'Champagne Pol Roger Brut Vintage',
        'vintage': 2022,
        'wine_type': 'sparkling',
        'country': 'France',
        'appellation': 'Champagne',
      });
      expect((champ['fenetre'] as Map)['debut'] as int, greaterThanOrEqualTo(2026));

      // Brunello di Montalcino Riserva : minimum 6 ans après vendange
      final brunello = AncreDuVin.calculer({
        'name': 'Biondi-Santi Brunello di Montalcino Riserva',
        'vintage': 2020,
        'wine_type': 'red',
        'country': 'Italy',
        'appellation': 'Brunello di Montalcino',
      });
      expect((brunello['fenetre'] as Map)['debut'] as int, greaterThanOrEqualTo(2026));

      // Vin Jaune : minimum 7 ans après vendange (6 ans et 3 mois sous voile)
      final vinJaune = AncreDuVin.calculer({
        'name': 'Domaine Macle Château-Chalon Vin Jaune',
        'vintage': 2018,
        'wine_type': 'white',
        'country': 'France',
        'appellation': 'Château-Chalon',
      });
      expect((vinJaune['fenetre'] as Map)['debut'] as int, greaterThanOrEqualTo(2025));

      // Barolo standard : minimum 4 ans
      expect(
        ClassementsOfficiels.delaiLegalMinimum(
          regionId: 'it_barolo',
          couleur: 'red',
          texteNorme: 'barolo',
          rang: WineTier.standard,
        ),
        4,
      );
    });
  });

  group('Chantier 2 — QualiteMillesime V2 (46 zones, 1981–2024, grandesAnnees)', () {
    test('décennie 1980 et millésimes récents 2022–2023 couverts', () {
      expect(QualiteMillesime.facteur('fr_medoc_crus', 1982, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_cote_de_nuits', 1985, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('us_napa', 2023, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_medoc_crus', 2022, couleur: 'red'), QualiteMillesime.grandeGarde);
    });

    test('séparations fines : Rive Droite, Bordeaux blanc, Rhône Nord/Sud, Bourgogne blanc', () {
      // 1998 : historique Rive Droite (Pomerol/Saint-Émilion), classique Rive Gauche.
      expect(QualiteMillesime.facteur('fr_pomerol', 1998, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_medoc_crus', 1998, couleur: 'red'), QualiteMillesime.classique);

      // 2021 : grand en Bordeaux blanc sec, précoce en Bordeaux rouge.
      expect(QualiteMillesime.facteur('fr_pessac', 2021, couleur: 'white'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_pessac', 2021, couleur: 'red'), QualiteMillesime.precoce);

      // 2017 : grand en Rhône Nord, classique en Rhône Sud.
      expect(QualiteMillesime.facteur('fr_rhone_nord', 2017, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_chateauneuf', 2017, couleur: 'red'), QualiteMillesime.classique);

      // 2014 : grand en Bourgogne blanc, précoce en Bourgogne rouge.
      expect(QualiteMillesime.facteur('fr_cote_de_beaune', 2014, couleur: 'white'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_cote_de_nuits', 2014, couleur: 'red'), QualiteMillesime.precoce);
    });

    test('grandesAnnees retourne une liste triée exploitable par les fiches terroir', () {
      final annees = QualiteMillesime.grandesAnnees('fr_medoc_crus', couleur: 'red');
      expect(annees, containsAll([1982, 2000, 2010, 2016, 2022]));
      expect(annees, orderedEquals([...annees]..sort()));
      expect(QualiteMillesime.grandesAnnees('fr_pessac', couleur: 'white'), contains(2021));
    });
  });

  group('Chantier 3 & 4 — GiMonde (GI hors-UE), AopEurope.profilDeGarde & références calibrées', () {
    test('indications géographiques officielles hors UE résolues avec région mère et cépages', () {
      expect(GiMonde.toutes.length, greaterThanOrEqualTo(120));
      for (final (app, pays, regId, typeGi) in [
        ('Rutherford', 'United States', 'us_napa', 'AVA'),
        ('Willamette Valley', 'United States', 'us_oregon_washington', 'AVA'),
        ('Margaret River', 'Australia', 'au_margaret_victoria', 'GI'),
        ('Central Otago', 'New Zealand', 'nz_otago', 'GI'),
        ('Apalta', 'Chile', 'cl_colchagua', 'DO'),
        ('Gualtallary', 'Argentina', 'ar_mendoza', 'IG'),
        ('Hemel-en-Aarde Valley', 'South Africa', 'za_swartland', 'WO'),
        ('Dézaley', 'Switzerland', 'ch_suisse', 'AOC'),
        ('Okanagan Valley', 'Canada', 'ca_canada', 'VQA'),
      ]) {
        final gi = GiMonde.trouver(appellation: app, pays: pays);
        expect(gi, isNotNull, reason: 'GI introuvable : $app ($pays)');
        expect(gi!.regionId, regId, reason: 'Mauvaise région pour $app');
        expect(gi.type, typeGi, reason: 'Mauvais type pour $app');
        // Chaque GI doit pointer vers une région réelle de WineWorld.
        expect(WineWorld.regions.any((r) => r.id == gi.regionId), isTrue);
      }

      // Tous les regionId déclarés dans GiMonde doivent exister dans WineWorld.
      final regionIds = WineWorld.regions.map((r) => r.id).toSet();
      for (final gi in GiMonde.toutes) {
        expect(regionIds.contains(gi.regionId), isTrue, reason: '${gi.id} pointe vers ${gi.regionId} inconnu');
      }
    });

    test('AncreDuVin émet gi_hors_ue_* pour une AVA/GI hors UE et pas pour une AOP UE', () {
      final us = AncreDuVin.calculer({
        'name': 'Beaulieu Vineyard Georges de Latour Private Reserve',
        'vintage': 2019,
        'wine_type': 'red',
        'country': 'United States',
        'appellation': 'Rutherford',
      });
      expect(us['gi_hors_ue_id'], 'US-AVA-RUTHERFORD');
      expect(us['gi_hors_ue_type'], 'AVA');
      expect(us['aop_eu_id'], isNull);

      final fr = AncreDuVin.calculer({
        'name': 'Domaine Tempier Bandol',
        'vintage': 2020,
        'wine_type': 'red',
        'country': 'France',
        'appellation': 'Bandol',
      });
      expect(fr['aop_eu_id'], isNotNull);
      expect(fr['gi_hors_ue_id'], isNull);
    });

    test('AopEurope.profilDeGarde différencie cépages de garde et cépages primeurs', () {
      final garde = AopEurope.profilDeGarde(
        const AopEuropeenne(
          'TEST-GARDE',
          'Test Tannat',
          'France',
          rendementMaxHl: 52,
          cepagesRouge: ['Tannat', 'Cabernet Sauvignon'],
        ),
        'red',
      );
      final primeur = AopEurope.profilDeGarde(
        const AopEuropeenne(
          'TEST-PRIMEUR',
          'Test Gamay',
          'France',
          rendementMaxHl: 52,
          cepagesRouge: ['Gamay'],
        ),
        'red',
      );
      expect(garde.fin, greaterThan(primeur.fin));
    });

    test('WineWorld.reference préfère les cuvées calibrées (via cuvee) aux placeholders nus', () {
      final rangen = WineWorld.reference(
        nom: 'Pinot Gris',
        producteur: 'Domaine Zind-Humbrecht',
        cuvee: 'Clos Saint Urbain Rangen de Thann',
        pays: 'France',
        appellation: 'Alsace Grand Cru',
      );
      expect(rangen?.nom, 'Clos Saint Urbain');
      expect(rangen?.longevite, isNotNull);

      final tignanello = WineWorld.reference(
        nom: 'Tignanello',
        producteur: 'Marchesi Antinori',
        pays: 'Italy',
        appellation: 'Toscana IGT',
      );
      expect(tignanello?.nom, 'Tignanello');
      expect(tignanello?.longevite, isNotNull);

      final ridge = WineWorld.reference(
        nom: 'Monte Bello',
        producteur: 'Ridge Vineyards',
        pays: 'United States',
        appellation: 'Santa Cruz Mountains',
      );
      expect(ridge?.nom, 'Ridge Monte Bello');
      expect(ridge?.longevite, isNotNull);
    });
  });

  group('Chantier 5 — Parité serveur taches-ia & scan-label', () {
    test('taches-ia importe ancre_du_vin.js et l\'utilise dans ses tâches vin', () {
      final base = File('supabase/functions/taches-ia/index.ts').existsSync()
          ? 'supabase/functions/taches-ia/index.ts'
          : '../supabase/functions/taches-ia/index.ts';
      final src = File(base).readAsStringSync();
      expect(src, contains("import './ancre_du_vin.js'"));
      expect(src, contains('reperesPourDemandeTache'));
    });
  });
}
