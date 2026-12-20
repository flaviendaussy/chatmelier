import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/cellar/domain/vivino_import_parser.dart';
import 'package:chatmelier/features/cellar/presentation/vivino_import_screen.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _zipAvecFichiers(Map<String, String> fichiers) {
  final archive = Archive();
  for (final e in fichiers.entries) {
    final data = utf8.encode(e.value);
    archive.addFile(ArchiveFile(e.key, data.length, data));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Langue.code = 'fr');

  group('VivinoImportParser', () {
    test('décode une archive .zip RGPD Vivino (cave + dégustations /5→/10 + envies)', () {
      final zipBytes = _zipAvecFichiers({
        '__MACOSX/._full_wine_list.csv': 'ignored',
        'vivino_export/full_wine_list.csv': '''Winery,Wine name,Vintage,Region,Country,Regional wine style,Average rating,User cellar count,Purchase price,Currency
Château Pichon Baron,Pauillac,2018,Pauillac,France,Bordeaux Pauillac,4.5,3,145.00,EUR
Domaine Leflaive,Puligny-Montrachet,2020,Puligny-Montrachet,France,Burgundy Côte de Beaune White,4.4,2,110,EUR
Billecart-Salmon,Brut Rosé,N.V.,Champagne,France,Champagne Rosé,4.3,1,78,EUR
''',
        'vivino_export/user_reviews.csv': '''Winery,Wine name,Vintage,Region,Country,Regional wine style,Average rating,Rating,Review,Review date
Raúl Pérez,La Clave,2023,Bierzo,Spain,Spanish Bierzo Red,4.0,4.5,"Superbe fruit rouge,
très fin et épicé",2026-12-18 20:14:00 UTC
Château d'Yquem,Sauternes,2015,Sauternes,France,Bordeaux Sauternes,4.7,5.0,Inoubliable,2025-11-24
''',
        'vivino_export/wish_list.csv': '''Winery,Wine name,Vintage,Region,Country,Regional wine style,Note
Château Rayas,Châteauneuf-du-Pape Réservé,2016,Châteauneuf-du-Pape,France,Southern Rhône Red,À trouver chez mon caviste
''',
      });

      final cleExistant = VivinoImportParser.cleVin(
        producteur: 'Château Pichon Baron',
        nom: 'Pauillac',
        millesime: 2018,
      );

      final res = VivinoImportParser.analyser(
        bytes: zipBytes,
        fileName: 'vivino_gdpr_export.zip',
        clesCaveExistantes: {cleExistant},
      );

      expect(res.fichiersLus, containsAll(['full_wine_list.csv', 'user_reviews.csv', 'wish_list.csv']));

      // 1. Cave (3 vins : Pichon déjà présent donc décoché par défaut, Leflaive blanc, Billecart bulles)
      expect(res.bouteilles, hasLength(3));
      final pichon = res.bouteilles.firstWhere((b) => b.producteur == 'Château Pichon Baron');
      expect(pichon.quantite, 3);
      expect(pichon.type, 'red');
      expect(pichon.dejaPresent, isTrue);
      expect(pichon.selectionne, isFalse);

      final leflaive = res.bouteilles.firstWhere((b) => b.producteur == 'Domaine Leflaive');
      expect(leflaive.type, 'white');
      expect(leflaive.quantite, 2);
      expect(leflaive.selectionne, isTrue);

      final billecart = res.bouteilles.firstWhere((b) => b.producteur == 'Billecart-Salmon');
      expect(billecart.type, 'sparkling');
      expect(billecart.millesime, isNull); // N.V.

      // 2. Dégustations (2 avis, notes 4.5→9.0 et 5.0→10.0, notes multilignes préservées, dates préservées)
      expect(res.degustations, hasLength(2));
      final clave = res.degustations.firstWhere((d) => d.nom == 'La Clave');
      expect(clave.noteSur10, 9.0);
      expect(clave.noteOriginaleSur5, 4.5);
      expect(clave.commentaire, contains('très fin et épicé'));
      expect(clave.dateDegustation?.year, 2026);
      expect(clave.dateDegustation?.month, 12);
      expect(clave.dateDegustation?.day, 18);

      final yquem = res.degustations.firstWhere((d) => d.nom == 'Sauternes');
      expect(yquem.type, 'sweet');
      expect(yquem.noteSur10, 10.0);

      // 3. Liste d'envies
      expect(res.envies, hasLength(1));
      expect(res.envies.first.producteur, 'Château Rayas');
      expect(res.envies.first.millesime, 2016);
      expect(res.envies.first.note, contains('À trouver chez mon caviste'));
    });

    test('accepte un CSV isolé avec point-virgule, BOM UTF-8 et virgule décimale', () {
      const csv = '\uFEFFDomaine;Nom du vin;Millésime;Région;Pays;Couleur;Ma note;Avis;Date\n'
          'Domaine Roulot;Meursault;2021;Bourgogne;France;Blanc;4,5;Tension magnifique;14/06/2026\n';
      final res = VivinoImportParser.analyser(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        fileName: 'user_reviews.csv',
      );
      expect(res.degustations, hasLength(1));
      final d = res.degustations.first;
      expect(d.producteur, 'Domaine Roulot');
      expect(d.nom, 'Meursault');
      expect(d.type, 'white');
      expect(d.noteSur10, 9.0);
      expect(d.dateDegustation, DateTime(2026, 6, 14));
    });

    test('ignore les fichiers annexes RGPD (user_prices.csv, profile.csv) et gère Vivino cellar export.csv + wishlisted.csv', () {
      final zipBytes = _zipAvecFichiers({
        'vivino/user_prices.csv': 'Winery,Wine name,Price\nFake Winery,Fake Wine,29.90\n',
        'vivino/profile.csv': 'Name,Country\nJean,France\n',
        'vivino/Vivino cellar export.csv':
            'Winery,Wine name,Vintage,Country,Wine type,Bottle size,Cellar note,Bin number,Cellar Location,Purchase Price,Purchase Price Currency\n'
            'Domaine Tempier,Bandol Rouge,2019,France,Red,1500ml,Garde longue,B3,Cave principale,62.00,EUR\n',
        'vivino/wishlisted.csv':
            'Winery,Wine name,Vintage,Region,Country,Wishlisted date\n'
            'Domaine Roulot,Meursault,2022,Bourgogne,France,2026-12-01\n',
      });

      final res = VivinoImportParser.analyser(bytes: zipBytes, fileName: 'export.zip');
      expect(res.fichiersLus, containsAll(['Vivino cellar export.csv', 'wishlisted.csv']));
      expect(res.fichiersLus, isNot(contains('user_prices.csv')));
      expect(res.fichiersLus, isNot(contains('profile.csv')));
      expect(res.bouteilles, hasLength(1));
      expect(res.bouteilles.first.producteur, 'Domaine Tempier');
      expect(res.bouteilles.first.formatBouteille, '150cl');
      expect(res.bouteilles.first.emplacement, 'Cave principale');
      expect(res.bouteilles.first.casier, 'B3');
      expect(res.bouteilles.first.noteCave, 'Garde longue');
      // Cellar note ne doit pas créer une fausse dégustation
      expect(res.degustations, isEmpty);
      expect(res.envies, hasLength(1));
      expect(res.envies.first.producteur, 'Domaine Roulot');
    });

    test('sépare les scans non notés de full_wine_list.csv (décochés par défaut) sans dupliquer cave ni envies', () {
      final zipBytes = _zipAvecFichiers({
        'vivino_data/label_scans.csv': 'Label Photo,Upload Date\nhttps://example.com/a.jpg,2024-01-01T10:00:00Z\n',
        'vivino_data/cellar.csv':
            'Winery,Wine name,Vintage,Region,Country,Wine type,User cellar count\n'
            'Xavier Vignon,Lirac,2015,Lirac,France,Red Wine,1\n',
        'vivino_data/wishlisted.csv':
            'Winery,Wine name,Vintage,Region,Country,Wine type,Wishlisted date\n'
            'Castellu di Baricci,Corse Sartène Rouge,,Corsica,France,Red Wine,2017-12-21 17:07:53\n',
        'vivino_data/full_wine_list.csv':
            'Winery,Wine name,Vintage,Region,Country,Regional wine style,Average rating,Scan date,Scan/Review Location,Your rating,Your review,Personal Note,Wine type,Drinking Window\n'
            'Xavier Vignon,Lirac,2015,Lirac,France,Southern Rhône Red,3.9,2021-06-26 11:04:50,,,,,Red Wine,\n'
            'Castellu di Baricci,Corse Sartène Rouge,,Corsica,France,French Corsica Red,4.0,,,,,,,Red Wine,\n'
            'Castellu di Baricci,Corse Sartène Rouge,2015,Corsica,France,French Corsica Red,4.0,,,5.0,,Top sur agneau,Red Wine,\n'
            'Château Montrose,Le Saint-Estephe de Montrose,2015,Saint-Estèphe,France,Bordeaux,4.2,2020-12-19 11:21:38,,,,,Red Wine,\n'
            'Château Montrose,Le Saint-Estephe de Montrose,2015,Saint-Estèphe,France,Bordeaux,4.2,2020-12-24 17:33:14,,,,,Red Wine,\n',
      });

      final res = VivinoImportParser.analyser(bytes: zipBytes, fileName: 'vivino-export.zip');
      expect(res.fichiersLus, ['cellar.csv', 'wishlisted.csv', 'full_wine_list.csv']);
      expect(res.bouteilles, hasLength(1));
      expect(res.envies, hasLength(1));
      expect(res.degustations, hasLength(1));
      expect(res.degustations.first.noteSur10, 10.0);
      expect(res.degustations.first.commentaire, 'Top sur agneau');
      // Les 2 scans Montrose sont dédoublonnés en 1 seul scan non noté (date la plus récente), décoché par défaut
      expect(res.scansNonNotes, hasLength(1));
      expect(res.scansNonNotes.first.selectionne, isFalse);
      expect(res.scansNonNotes.first.dateDegustation?.day, 24);
      // Total présélectionné par défaut = 1 cave + 1 dégustation notée + 1 envie = 3 (jamais les scans non notés)
      expect(res.totalElementsSelectionnes, 3);
    });

    test('cumule les lignes identiques de Vivino cellar export.csv (1 ligne = 1 bouteille) et parse 0.75l / 0.5l / 1.5l', () {
      const csv =
          'Winery,Wine name,Vintage,Country,Wine type,Link to wine,Bottle size,Cellar note,Bin number,Cellar Location,Tag,Purchase Price,Purchase Price Currency,Purchase Date,Purchase Location,Cellar Date\n'
          'Xavier Vignon,Lirac,2015,France,Red Wine,https://www.vivino.com/wines/155175712,0.75l,,,Ma cave,,,EUR,,,20-12-2026\n'
          'Xavier Vignon,Lirac,2015,France,Red Wine,https://www.vivino.com/wines/155175712,0.75l,,,Ma cave,,,EUR,,,20-12-2026\n'
          'Xavier Vignon,Lirac,2015,France,Red Wine,https://www.vivino.com/wines/155175712,0.75l,,,Ma cave,,,EUR,,,20-12-2026\n'
          'Royal Tokaji,Aszú 5 Puttonyos,2017,Hungary,Dessert Wine,https://www.vivino.com/wines/1,0.5l,Garde,A2,Ma cave,,38,EUR,,,20-12-2026\n';
      final res = VivinoImportParser.analyser(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        fileName: 'Vivino cellar export.csv',
      );
      expect(res.bouteilles, hasLength(2));
      final lirac = res.bouteilles.firstWhere((b) => b.nom == 'Lirac');
      expect(lirac.quantite, 3);
      expect(lirac.formatBouteille, '75cl');
      final tokaji = res.bouteilles.firstWhere((b) => b.nom == 'Aszú 5 Puttonyos');
      expect(tokaji.quantite, 1);
      expect(tokaji.formatBouteille, '50cl');
      expect(tokaji.type, 'sweet');
      expect(tokaji.casier, 'A2');
      expect(tokaji.prixAchat, 38.0);
    });

    test('infère fidèlement la couleur depuis le style, cépage ou appellation', () {
      expect(VivinoImportParser.infererCouleur(styleRegional: 'Northern Rhône Condrieu'), 'white');
      expect(VivinoImportParser.infererCouleur(styleRegional: 'Provence Rosé'), 'rose');
      expect(VivinoImportParser.infererCouleur(styleRegional: 'Portuguese Douro Port'), 'fortified');
      expect(VivinoImportParser.infererCouleur(styleRegional: 'Italian Franciacorta'), 'sparkling');
      expect(VivinoImportParser.infererCouleur(styleRegional: 'Hungarian Tokaji'), 'sweet');
      expect(VivinoImportParser.infererCouleur(styleRegional: 'Piedmont Barolo'), 'red');
    });
  });

  testWidgets('VivinoImportScreen affiche le guide en 3 étapes et le bouton de sélection', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: VivinoImportScreen(cellarId: 'c1')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Importer depuis Vivino'), findsOneWidget);
    expect(find.byKey(const Key('vivino_choisir_fichier')), findsOneWidget);
  });
}
