// Jeu de vérité des fenêtres de garde (étape 1 du plan base de vins, 13/12/2026).
//
// Mesure l'erreur réelle d'`AncreDuVin.calculer(...)` contre des fenêtres publiées et lues
// directement sur des pages publiques (Berry Bros. & Rudd, critiques MW publiés, domaines).
// Ce banc mesure avant/après chaque enrichissement de la base et empêche les régressions.
import 'dart:convert';
import 'dart:io';

import 'package:chatmelier/features/cellar/domain/aging_reference.dart';
import 'package:chatmelier/features/cellar/domain/ancre_du_vin.dart';
import 'package:chatmelier/features/cellar/domain/qualite_millesime.dart';
import 'package:chatmelier/features/cellar/domain/wine_world/wine_world.dart';
import 'package:flutter_test/flutter_test.dart';

File _fichierJeuDeVerite() {
  const relatif = 'test/features/cellar/jeu_de_verite_apogees.json';
  final direct = File(relatif);
  if (direct.existsSync()) return direct;
  return File('app/$relatif');
}

double _percentile(List<int> tries, double p) {
  if (tries.isEmpty) return 0;
  final idx = ((tries.length - 1) * p).clamp(0, tries.length - 1);
  final lo = idx.floor();
  final hi = idx.ceil();
  if (lo == hi) return tries[lo].toDouble();
  return (tries[lo] + (tries[hi] - tries[lo]) * (idx - lo)).toDouble();
}

void main() {
  late List<Map<String, dynamic>> vins;

  setUpAll(() {
    final fichier = _fichierJeuDeVerite();
    expect(fichier.existsSync(), isTrue, reason: 'Fichier introuvable : ${fichier.path}');
    final brut = jsonDecode(fichier.readAsStringSync()) as Map<String, dynamic>;
    vins = (brut['vins'] as List<dynamic>).cast<Map<String, dynamic>>();
  });

  test('intégrité du jeu de vérité : ≥ 100 vins réels sourcés et cohérents', () {
    expect(vins.length, greaterThanOrEqualTo(100));
    final ids = <String>{};
    final urls = <String>{};
    final categories = <String>{};
    for (final v in vins) {
      final id = v['id'] as String? ?? '';
      final url = v['source_url'] as String? ?? '';
      final label = v['source_label'] as String? ?? '';
      final cat = v['category'] as String? ?? '';
      final mil = (v['vintage'] as num?)?.toInt() ?? 0;
      final d = (v['ref_start'] as num?)?.toInt() ?? 0;
      final f = (v['ref_end'] as num?)?.toInt() ?? 0;
      expect(id, isNotEmpty);
      expect(ids.add(id), isTrue, reason: 'id dupliqué : $id');
      expect(url, startsWith('https://'), reason: '$id sans source_url');
      expect(urls.add(url), isTrue, reason: 'url dupliquée : $url');
      expect(label, isNotEmpty, reason: '$id sans source_label');
      expect(mil, inInclusiveRange(1990, 2026), reason: '$id millésime invalide : $mil');
      expect(d, greaterThanOrEqualTo(mil), reason: '$id ref_start < vintage');
      expect(f, greaterThanOrEqualTo(d), reason: '$id ref_end < ref_start');
      categories.add(cat);
    }
    expect(categories.length, greaterThanOrEqualTo(12));
  });

  test('mesure d\'erreur et couverture d\'AncreDuVin sur le jeu de vérité', () {
    final errDebut = <int>[];
    final errFin = <int>[];
    final biaisFin = <int>[];
    var avecApp = 0;
    var avecRegion = 0;
    var avecCepages = 0;
    var avecMillesime = 0;
    var chevauchement = 0;

    final parCat = <String, List<({int absFin, int biaisFin})>>{};
    final details = <({
      String cat,
      int mil,
      String nom,
      String app,
      String type,
      String regGarde,
      String rang,
      String millesimeQual,
      int predD,
      int predF,
      int refD,
      int refF,
      int absFin,
      int deltaFin,
    })>[];

    for (final v in vins) {
      final mil = (v['vintage'] as num).toInt();
      final refD = (v['ref_start'] as num).toInt();
      final refF = (v['ref_end'] as num).toInt();
      final cat = v['category'] as String;
      final entree = <String, Object?>{
        'name': v['name'],
        'producer': v['producer'],
        'vintage': mil,
        'wine_type': v['wine_type'],
        'country': v['country'],
        'region': v['region'],
        'sub_region': v['sub_region'],
        'appellation': v['appellation'],
        if (v['classification'] != null) 'classification': v['classification'],
        if (v['cuvee_parcel'] != null) 'cuvee_parcel': v['cuvee_parcel'],
      };

      final r = AncreDuVin.calculer(entree);
      if (r['appellation'] != null || r['groupe_d_appellation'] != null) avecApp++;
      if (r['region_de_garde'] != null) avecRegion++;
      if ((r['cepages'] as List?)?.isNotEmpty == true) avecCepages++;
      if (r['millesime'] != null && r['millesime'] != 'classique') avecMillesime++;

      final fen = r['fenetre'] as Map<String, Object?>?;
      expect(fen, isNotNull, reason: 'Fenêtre absente pour ${v['id']}');
      final predD = fen!['debut']! as int;
      final predF = fen['fin']! as int;
      final eD = (predD - refD).abs();
      final dF = predF - refF;
      final eF = dF.abs();
      errDebut.add(eD);
      errFin.add(eF);
      biaisFin.add(dF);

      if (predD <= refF && refD <= predF) chevauchement++;
      (parCat[cat] ??= []).add((absFin: eF, biaisFin: dF));
      details.add((
        cat: cat,
        mil: mil,
        nom: '${v['name']}',
        app: '${v['appellation'] ?? ''}',
        type: '${v['wine_type']}',
        regGarde: '${r['region_de_garde'] ?? 'NONE'}',
        rang: '${r['rang'] ?? '-'}',
        millesimeQual: '${r['millesime'] ?? '-'}',
        predD: predD,
        predF: predF,
        refD: refD,
        refF: refF,
        absFin: eF,
        deltaFin: dF,
      ));
    }

    errDebut.sort();
    errFin.sort();
    biaisFin.sort();
    final n = vins.length;
    final medDebut = _percentile(errDebut, 0.5);
    final medFin = _percentile(errFin, 0.5);
    final p90Fin = _percentile(errFin, 0.9);
    final moyFin = errFin.reduce((a, b) => a + b) / n;
    final maxFin = errFin.last;
    final medBiais = _percentile(biaisFin, 0.5);

    // ignore: avoid_print
    print('\n══════════ JEU DE VÉRITÉ APOGÉES (N = $n) ══════════');
    // ignore: avoid_print
    print('Couverture : appellation=${(100 * avecApp / n).toStringAsFixed(1)}% ($avecApp/$n)'
        ' | region_de_garde=${(100 * avecRegion / n).toStringAsFixed(1)}% ($avecRegion/$n)'
        ' | cepages=${(100 * avecCepages / n).toStringAsFixed(1)}% ($avecCepages/$n)'
        ' | millesime_module=${(100 * avecMillesime / n).toStringAsFixed(1)}% ($avecMillesime/$n)');
    // ignore: avoid_print
    print('Erreur DÉBUT : médiane=${medDebut.toStringAsFixed(1)} ans | P90=${_percentile(errDebut, 0.9).toStringAsFixed(1)} ans');
    // ignore: avoid_print
    print('Erreur FIN   : médiane=${medFin.toStringAsFixed(1)} ans | moyenne=${moyFin.toStringAsFixed(1)} ans'
        ' | P90=${p90Fin.toStringAsFixed(1)} ans | max=$maxFin ans | biais médian=${medBiais >= 0 ? '+' : ''}${medBiais.toStringAsFixed(1)} ans');
    // ignore: avoid_print
    print('Chevauchement fenêtre : ${(100 * chevauchement / n).toStringAsFixed(1)}% ($chevauchement/$n)');

    // ignore: avoid_print
    print('\n--- PAR CATÉGORIE ---');
    final catsTriees = parCat.entries.toList()
      ..sort((a, b) {
        final ma = _percentile(a.value.map((x) => x.absFin).toList()..sort(), 0.5);
        final mb = _percentile(b.value.map((x) => x.absFin).toList()..sort(), 0.5);
        return mb.compareTo(ma);
      });
    for (final e in catsTriees) {
      final absL = e.value.map((x) => x.absFin).toList()..sort();
      final biaL = e.value.map((x) => x.biaisFin).toList()..sort();
      final medA = _percentile(absL, 0.5);
      final medB = _percentile(biaL, 0.5);
      // ignore: avoid_print
      print('${e.key.padRight(20)} n=${e.value.length.toString().padLeft(2)} | med|errFin|=${medA.toStringAsFixed(1).padLeft(4)} | medBiais=${(medB >= 0 ? '+' : '')}${medB.toStringAsFixed(1)}');
    }

    // ignore: avoid_print
    print('\n--- TOP 20 ÉCARTS (FIN DE GARDE) ---');
    details.sort((a, b) => b.absFin.compareTo(a.absFin));
    for (final d in details.take(20)) {
      final sign = d.deltaFin >= 0 ? '+' : '';
      // ignore: avoid_print
      print('$sign${d.deltaFin.toString().padLeft(3)} ans | ${d.cat.padRight(16)} | ${d.mil} ${d.nom}'
          ' [${d.type}] | pred=${d.predD}-${d.predF} vs ref=${d.refD}-${d.refF}'
          ' | reg=${d.regGarde} rang=${d.rang} mil=${d.millesimeQual}');
    }

    // Garde-fous serrés sur les métriques mesurées après l'étape 3 (avant : moy 8,9 / P90 20,0 / max 63).
    expect(avecRegion / n, 1.0);
    expect(chevauchement / n, greaterThanOrEqualTo(0.95));
    expect(medDebut, lessThanOrEqualTo(2.5));
    expect(medFin, lessThanOrEqualTo(5.0));
    expect(moyFin, lessThanOrEqualTo(7.2));
    expect(p90Fin, lessThanOrEqualTo(16.5));
    expect(maxFin, lessThanOrEqualTo(35));
    expect(avecMillesime / n, greaterThanOrEqualTo(0.25));
  });

  group('Étape 2 — Provenance obligatoire sur la base WineWorld', () {
    final isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

    test('chaque ReferenceVin à longévité personnalisée ou Certitude.verifiee porte source et revuLe', () {
      final manquantes = <String>[];
      var controlees = 0;
      for (final reg in WineWorld.regions) {
        for (final ref in reg.references) {
          final aLong = ref.longevite != null || (ref.longevitesParCouleur?.isNotEmpty ?? false);
          if (!aLong && ref.certitude != Certitude.verifiee) continue;
          controlees++;
          if ((ref.source ?? '').trim().isEmpty || !isoDate.hasMatch(ref.revuLe ?? '')) {
            manquantes.add('${reg.id} / ${ref.nom}');
          }
        }
      }
      expect(controlees, greaterThanOrEqualTo(60));
      expect(manquantes, isEmpty, reason: 'Références sans source ou revuLe ISO : $manquantes');
    });
  });

  group('Étape 3 — Zones de millésimes, IGP et correctifs mesurés', () {
    test('nouvelles zones de QualiteMillesime (Loire, Alsace, Beaujolais, Provence, Languedoc, Douro, Porto, Autriche, Mendoza, Chili, Afrique du Sud)', () {
      expect(QualiteMillesime.facteur('fr_loire_chenin', 2019), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_loire_layon', 2018, couleur: 'sweet'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_loire_rouge', 2021), QualiteMillesime.precoce);
      expect(QualiteMillesime.facteur('fr_alsace_grand_cru', 2019), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_beaujolais_crus', 2020), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_beaujolais_villages', 2020), QualiteMillesime.classique);
      expect(QualiteMillesime.facteur('fr_bandol', 2016, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_bandol', 2016, couleur: 'rose'), QualiteMillesime.classique);
      expect(QualiteMillesime.facteur('fr_languedoc', 2022, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_languedoc', 2022, couleur: 'rose'), QualiteMillesime.classique);
      expect(QualiteMillesime.facteur('pt_douro', 2017, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('pt_vintage_port', 2011, couleur: 'fortified'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('at_wachau', 2021, couleur: 'white'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('ar_mendoza', 2019, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('ar_mendoza', 2016, couleur: 'red'), QualiteMillesime.precoce);
      expect(QualiteMillesime.facteur('cl_maipo', 2018, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('za_stellenbosch', 2015, couleur: 'red'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('it_chianti_classico', 2021, couleur: 'red'), QualiteMillesime.grandeGarde);
    });

    test('seconds vins et cuvées sœurs ne prennent plus la garde du grand vin', () {
      expect(WineWorld.reference(nom: 'Guidalberto', producteur: 'Sassicaia', pays: 'Italy', appellation: 'Bolgheri'), isNull);
      expect(WineWorld.reference(nom: 'Flor de Pingus', producteur: 'Dominio de Pingus', pays: 'Spain', appellation: 'Ribera del Duero'), isNull);
      expect(WineWorld.reference(nom: 'Le Petit Cheval', producteur: 'Château Cheval Blanc', pays: 'France', appellation: 'Saint-Émilion'), isNull);
      // Egon Müller Kabinett (white) ne prend pas les 70 ans des TBA (sweet).
      final kab = AncreDuVin.calculer({
        'name': 'Riesling Kabinett Scharzhofberger', 'producer': 'Egon Müller', 'vintage': 2023,
        'wine_type': 'white', 'country': 'Germany', 'appellation': 'Mosel',
      });
      expect((kab['fenetre'] as Map)['fin'] as int, lessThanOrEqualTo(2065));
    });

    test('IGP fréquents, Vin de France et appellations manquantes ont une région de garde propre', () {
      for (final (app, reg, pays, attendu) in [
        ('IGP Mont-Caume', 'Provence', 'France', 'fr_igp'),
        ('Vin de France', 'Provence', 'France', 'fr_igp'),
        ('IGP Bouches-du-Rhône', 'Provence', 'France', 'fr_igp'),
        ('IGP Pays d\'Oc', 'Languedoc', 'France', 'fr_igp'),
        ('côte de Provence', 'Var', 'France', 'fr_provence'),
        ('Saint-Pourçain', 'Loire Valley', 'France', 'fr_loire_autres'),
        ('Vinos de Madrid', 'Sierra de Gredos', 'Spain', 'es_castille'),
        ('Hawke\'s Bay', 'Hawke\'s Bay', 'New Zealand', 'nz_otago'),
        ('Valais', 'Valais', 'Switzerland', 'ch_suisse'),
        ('Texas', 'Texas', 'United States', 'us_autres'),
      ]) {
        expect(AgingReference.regionDe(pays: pays, region: reg, appellation: app)?.id, attendu, reason: app);
      }
      // En Sol (IGP Méditerranée) reste reconnu par sa fiche domaine !
      expect(WineWorld.reference(nom: 'En Sol', producteur: 'Domaine de La Tour du Bon', pays: 'France', appellation: 'IGP Méditerranée')?.nom, 'En Sol');
      // Châteauneuf-du-Pape Blanc ne tombe plus dans le blanc générique (5 ans).
      final cnpBlanc = AncreDuVin.calculer({
        'name': 'Châteauneuf-du-Pape Blanc', 'vintage': 2023, 'wine_type': 'white',
        'country': 'France', 'appellation': 'Châteauneuf-du-Pape',
      });
      expect(((cnpBlanc['fenetre'] as Map)['fin'] as int) - 2023, greaterThanOrEqualTo(10));
    });
  });
}
