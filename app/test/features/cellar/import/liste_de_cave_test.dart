import 'dart:convert';

import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/colonnes_de_liste.dart';
import 'package:chatmelier/features/cellar/domain/lecteur_de_classeur.dart';
import 'package:chatmelier/features/cellar/domain/liste_de_cave.dart';
import 'package:chatmelier/features/cellar/domain/vin_importe.dart';
import 'package:chatmelier/features/cellar/domain/vins_connus/vins_connus.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'classeur_d_essai.dart';

/// Ce que l'app comprend d'une liste de cave : chaque vin d'abord, puis ce qu'elle ajoute sans se tromper, et ce
/// qu'elle préfère demander.
void main() {
  List<FeuilleComprise> comprendre(String fichier) => ListeDeCave.comprendre(lireLEssai(fichier), cetteAnnee: 2026);
  List<FeuilleComprise> coller(String texte) =>
      ListeDeCave.comprendre(LecteurDeClasseur.lire(utf8.encode(texte), nomDuFichier: 'liste.csv'), cetteAnnee: 2026);

  /// « 3× Château Latour 2005 red · Château Latour · Pauillac · Bordeaux »
  String dire(ImportedWineCandidate v) => '${v.quantity}× ${v.name}${v.vintage == null ? '' : ' ${v.vintage}'} ${v.type}'
      ' · ${v.producer ?? '?'} · ${v.appellation ?? '?'} · ${v.region ?? '?'}${v.bottleSize == '75cl' ? '' : ' · ${v.bottleSize}'}';

  group('Une liste soignée', () {
    late final feuille = comprendre('cave_soignee.xlsx').single;

    test('chaque vin est là, avec son domaine, son appellation et sa couleur', () {
      expect([for (final v in feuille.vins) dire(v)], [
        '3× Château Latour 2005 red · Château Latour · Pauillac · Bordeaux',
        '2× Gevrey-Chambertin 1er Cru Les Cazetiers 2015 red · Domaine Bruno Clair · Gevrey-Chambertin · Bourgogne',
        '6× Meursault Les Luchets 2017 white · Domaine Roulot · Meursault · Bourgogne',
        '1× Bandol La Migoua 2016 rosé · Domaine Tempier · Bandol · Vallée du Rhône',
        '2× Grande Cuvée sparkling · Krug · Champagne · Champagne',
        '1× Vouvray Le Haut-Lieu Moelleux 1990 dessert · Domaine Huet · Vouvray · Vallée de la Loire',
        '2× Château Climens 2001 dessert · Château Climens · Barsac · Bordeaux',
        '1× Barolo Monfortino 2010 red · Giacomo Conterno · Barolo · Piémont',
      ]);
      expect(feuille.nonLues, isEmpty, reason: 'le titre et le total ne sont pas des vins');
      expect(feuille.vins.expand((v) => v.doutes), isEmpty);
    });

    test('le prix, la date, le casier et les notes suivent', () {
      final latour = feuille.vins.first, cazetiers = feuille.vins[1];
      expect((latour.purchasePrice, latour.currency, latour.purchaseDate, latour.rack), (450.0, 'EUR', '2008-11-02', '3'));
      expect(latour.notes, 'Offert par papa\nAccords : Agneau');
      expect((cazetiers.purchasePrice, cazetiers.rack), (95.5, 'B12'));
    });

    test('un vin à zéro reste dans la liste, décoché', () {
      final barolo = feuille.vins.last;
      expect((barolo.epuise, barolo.isSelected), (true, false));
      expect(feuille.vins.where((v) => v.isSelected), hasLength(7));
    });
  });

  group('Une liste en sections', () {
    late final feuilles = comprendre('cave_par_sections.xlsx');

    test('les titres disent la couleur, la case du dessus dit le domaine', () {
      expect([for (final v in feuilles.first.vins) dire(v)], [
        '6× Château Lynch-Bages 2009 red · Château Lynch-Bages · Pauillac · Bordeaux',
        '3× Château Pontet-Canet 2010 red · Château Pontet-Canet · Pauillac · Bordeaux',
        '1× Château Batailley 2005 red · Château Batailley · Pauillac · Bordeaux',
        '2× Château Figeac 1998 red · Château Figeac · Saint-Émilion Grand Cru · Bordeaux',
        '1× Gevrey-Chambertin 2012 red · Domaine Armand Rousseau · Gevrey-Chambertin · Bourgogne',
        '2× Gevrey-Chambertin 2014 red · Domaine Armand Rousseau · Gevrey-Chambertin · Bourgogne',
        '1× Gevrey-Chambertin 2015 red · Domaine Armand Rousseau · Gevrey-Chambertin · Bourgogne',
        '3× Pommard 2010 red · Domaine de Courcel · Pommard · Bourgogne',
        '4× Chablis Grand Cru Les Clos 2014 white · Domaine William Fèvre · Chablis Grand Cru Les Clos · Bourgogne',
        '6× Sancerre 2019 white · Domaine Vacheron · Sancerre · Vallée de la Loire',
        '2× Condrieu 2018 white · Georges Vernay · Condrieu · Vallée du Rhône Nord',
      ]);
    });

    test('la garde écrite est reprise ; à moitié écrite, elle reste une note', () {
      final [lynch, pontet, _, figeac, ...] = feuilles.first.vins;
      expect((lynch.drinkStart, lynch.drinkEnd), (2020, 2040));
      expect((pontet.drinkStart, pontet.drinkEnd), (2022, 2045));
      expect((figeac.drinkStart, figeac.notes), (null, 'A boire : avant 2030'));
    });

    test('la feuille des bouteilles bues attend qu\'on la choisisse', () {
      expect(feuilles.map((f) => (f.nom, f.aPart)), [('Feuille1', null), ('Bues', FeuilleAPart.bues)]);
    });
  });

  group('Ce qui accompagne une cave n\'entre pas en cave', () {
    FeuilleLue feuille(String nom, List<List<String>> lignes) =>
        FeuilleLue(nom, [for (final (i, l) in lignes.indexed) LigneLue(i + 1, l)]);
    final cave = feuille('Cave', [
      ['Vin', 'Millésime', 'Quantité'],
      ['Château Talbot', '2010', '3'],
      ['Domaine Tempier Bandol', '2019', '6'],
      ['Chablis Fèvre', '2021', '2'],
    ]);
    final blancs = feuille('Autres', [['Chablis'], ['Meursault'], ['Sancerre'], ['Condrieu']]);
    final autour = [
      feuille('Achats', [
        ['Nom', 'Téléphone', 'Adresse', 'E-mail'],
        ['Cave Dupont', '01 02 03 04 05', '12 rue de la Paix, Lyon', 'jean@exemple.fr'],
        ['Vinothèque des Halles', '04 05 06 07 08', '3 place du Marché', 'halles@exemple.fr'],
        ['Jean Martin', '06 11 22 33 44', 'Impasse du Moulin', 'jm@exemple.fr'],
      ]),
      feuille('À lire', [
        ['Mode d\'emploi'],
        ['Remplissez une ligne par vin.'],
        ['Les colonnes grises se calculent toutes seules.'],
        ['Contact : jean@exemple.fr'],
      ]),
      // Des domaines, mais ce sont leurs adresses.
      feuille('Vignerons', [
        ['Domaine', 'Village', 'Téléphone'],
        ['Domaine Tempier', 'Le Castellet', '04 94 00 00 00'],
        ['Domaine Huet', 'Vouvray', '02 47 00 00 00'],
        ['Domaine Raveneau', 'Chablis', '03 86 00 00 00'],
      ]),
    ];

    test('des adresses, un mode d\'emploi, un carnet de vignerons attendent qu\'on les choisisse', () {
      final lues = {for (final f in ListeDeCave.comprendre([cave, blancs, ...autour])) f.nom: f.aPart};
      expect(lues, {
        'Cave': null,
        'Autres': null,
        for (final f in autour) f.nom: FeuilleAPart.pasDesVins,
      });
    });

    test('seule, une liste où l\'app ne reconnaît rien est montrée quand même', () {
      for (final f in autour) {
        expect(ListeDeCave.comprendre([f]).single.aPart, isNull, reason: f.nom);
      }
    });
  });

  group('Un classeur comme à la maison', () {
    late final feuilles = {for (final f in comprendre('cave_melangee.xlsx')) f.nom: f};

    test('deux tableaux côte à côte sont deux listes', () {
      expect([for (final v in feuilles['Cave · 2']!.vins) dire(v)], [
        '1× Domaine Raveneau 2014 white · Domaine Raveneau · Chablis · Bourgogne',
        '6× Domaine Huet 2015 white · Domaine Huet · Vouvray · Vallée de la Loire',
        '3× Château Carbonnieux 2018 white · Château Carbonnieux · Pessac-Léognan · Bordeaux',
      ]);
      expect(feuilles['Cave · 1']!.vins.map((v) => v.type).toSet(), {'red'});
    });

    test('un plan de cave : une bouteille par case, à sa place', () {
      final plan = feuilles['Plan']!.vins;
      expect(plan.fold(0, (s, v) => s + v.quantity), 15);
      expect({for (final v in plan) v.name: v.position}, containsPair('Château Talbot', 'A1, A2, A3'));
      expect(plan.map((v) => v.name), isNot(anyOf(contains('libre'), contains('vide'))));
    });

    test('une ligne barrée est décochée', () {
      expect([for (final v in feuilles['Barrés']!.vins) (v.name, v.isSelected)],
          [('Château Talbot', true), ('Château Meyney', false), ('Domaine Tempier', true), ('Clos des Papes', false), ('Domaine Huet', true)]);
    });

    test('les mêmes vins dans deux feuilles n\'entrent qu\'une fois', () {
      expect(feuilles['Cave · 1']!.aPart, FeuilleAPart.dejaDansUneAutre);
      expect(feuilles['Résumé']!.aPart, FeuilleAPart.dejaDansUneAutre);
      expect(feuilles['Barrés']!.aPart, isNull);
    });

    test('un titre seul en haut vaut pour toute la feuille', () {
      expect(feuilles['Pessac']!.vins.map((v) => v.type), everyElement('white'));
    });
  });

  test('un export de CellarTracker, une liste sans titres, une ligne par bouteille', () {
    final f = {for (final f in comprendre('cave_autres_formes.xlsx')) f.nom: f};
    expect([for (final v in f['Export']!.vins) (dire(v), v.vintage)], [
      ('3× Clos Marie Pic Saint-Loup L\'Olivette 2015 red · Clos Marie · Pic Saint-Loup · Languedoc', 2015),
      // « 1001 » : c'est ainsi que CellarTracker écrit « sans millésime ».
      ('1× Egly-Ouriet Champagne Grand Cru Brut Tradition sparkling · Egly-Ouriet · Champagne · Champagne · 1.5L', null),
      ('2× Château Doisy-Daëne 2009 dessert · Château Doisy-Daëne · Barsac · Bordeaux · 37.5cl', 2009),
    ]);
    expect([for (final v in f['Casiers']!.vins) (v.name, v.producer, v.rack)], [
      ('Château Meyney', 'Château Meyney', '1'),
      ('Château Phélan Ségur', 'Château Phélan Ségur', '1'),
      ('Crozes-Hermitage', 'Domaine Alain Graillot', '2'),
      ('Côte-Rôtie', 'Domaine Jamet', '2'),
      ('Château Rayas', 'Château Rayas', '2'),
    ]);
    expect([for (final v in f['Par bouteille']!.vins) dire(v)], [
      '3× Chablis La Forest 2017 white · Domaine Vincent Dauvissat · Chablis · Bourgogne',
      '1× Chablis La Forest 2017 white · Domaine Vincent Dauvissat · Chablis · Bourgogne · 1.5L',
      '2× Morgon Côte du Py 2019 red · Jean Foillard · Morgon · Beaujolais',
    ]);
    expect(f['Stats']!.sansVin, isTrue, reason: '« Bordeaux, 120 » est un total, pas un vin');
  });

  test('une cave d\'amateur, pleine de vins que l\'app ne connaît pas : aucun ne manque, aucun n\'est transformé', () {
    final lue = lireLEssai('cave_d_amateur.xlsx').single, vins = comprendre('cave_d_amateur.xlsx').single.vins;
    expect(vins, hasLength(lue.lignes.length - 1));
    for (final v in vins) {
      final ecrit = VinsConnus.normaliser(lue.lignes.firstWhere((l) => l.numero == v.ligne).cases.join(' '));
      for (final mot in VinsConnus.normaliser('${v.producer ?? ''} ${v.name}').split(' ')) {
        expect(ecrit.contains(mot) || const {'chateau', 'domaine'}.contains(mot), isTrue, reason: '« $mot » n\'est pas dans la ligne : $ecrit');
      }
    }
  });

  group('Des centaines de vins', () {
    /// Chaque ligne du tableur, comparée au vin qu'elle a donné : le nom, l'année et le nombre sont ceux de la case.
    void toutYEst(String fichier, {required int vins, required int bouteilles}) {
      final lue = lireLEssai(fichier).single, f = comprendre(fichier).single;
      int colonne(RoleDeColonne r) => f.colonnes.firstWhere((c) => c.role == r).index;
      final nom = colonne(RoleDeColonne.vin), annee = colonne(RoleDeColonne.millesime), nombre = colonne(RoleDeColonne.quantite);
      expect((f.vins.length, f.vins.fold(0, (s, v) => s + v.quantity), f.nonLues.length), (vins, bouteilles, 0));
      final parLigne = {for (final v in f.vins) v.ligne: v};
      for (final l in lue.lignes.skip(1)) {
        final v = parLigne[l.numero]!;
        final mots = VinsConnus.normaliser('${v.producer ?? ''} ${v.name}').split(' ').toSet();
        // « Dom. » et « Ch. » s'écrivent en toutes lettres.
        expect(VinsConnus.normaliser(l[nom]).split(' ').toSet().difference({...mots, 'dom', 'ch'}), isEmpty, reason: l.cases.join(' | '));
        expect('${v.vintage ?? ''}', RegExp(r'^\d{4}$').hasMatch(l[annee]) ? l[annee] : '', reason: l.cases.join(' | '));
        expect('${v.quantity}', l[nombre], reason: l.cases.join(' | '));
      }
    }

    test('cinq cents, avec leur couleur : rien ne manque, et c\'est rapide', () {
      final chrono = Stopwatch()..start();
      toutYEst('cave_de_500_vins.xlsx', vins: 500, bouteilles: 2325);
      expect(chrono.elapsed, lessThan(const Duration(seconds: 20)));
      expect(comprendre('cave_de_500_vins.xlsx').single.vins.expand((v) => v.doutes), isEmpty);
    });

    test('deux cents, sans leur couleur : l\'app la sait, ou la demande', () {
      toutYEst('cave_triee.xlsx', vins: 203, bouteilles: 686);
      final vins = comprendre('cave_triee.xlsx').single.vins;
      final aVerifier = vins.where((v) => v.doutes.isNotEmpty).toList();
      expect(aVerifier.length, lessThan(25), reason: 'une question sur dix vins au plus');
      expect(aVerifier.map((v) => v.doutes.single).toSet(), {DouteDImport.couleur});
      for (final v in aVerifier) {
        expect(v.couleursPossibles.first, v.type, reason: 'la réponse la plus probable est déjà choisie');
        expect(v.couleursPossibles.length, greaterThan(1));
      }
      expect(vins.map((v) => v.name).where(ListeDeCave.sansNom), isEmpty);
    });

    test('la lecture en douceur, celle de l\'écran, donne les mêmes vins', () async {
      final etapes = <double>[];
      final douce = await ListeDeCave.comprendreEnDouceur(lireLEssai('cave_triee.xlsx'), cetteAnnee: 2026, progres: etapes.add);
      expect([for (final v in douce.single.vins) dire(v)], [for (final v in comprendre('cave_triee.xlsx').single.vins) dire(v)]);
      expect(etapes, everyElement(inInclusiveRange(0, 1)));
    });
  });

  group('Un texte au fil de la plume', () {
    test('une note de téléphone : le nombre, l\'année et le format se lisent où qu\'ils soient', () {
      final vins = coller('6 x Domaine Tempier Bandol La Migoua 2016\nChâteau Talbot 2005 (3 bt)\n- 2010 Ch. Troplong Mondot (2 bt)\n'
              'Marcel Lapierre, Morgon, 2019, 1 magnum\nKrug Grande Cuvée x2')
          .single
          .vins;
      expect([for (final v in vins) (v.quantity, v.vintage, v.bottleSize)], [(6, 2016, '75cl'), (3, 2005, '75cl'), (2, 2010, '75cl'), (1, 2019, '1.5L'), (2, null, '75cl')]);
      expect(vins.map((v) => v.name).join(' '), allOf(contains('Migoua'), contains('Talbot'), contains('Troplong Mondot'), contains('Krug')));
      expect(vins.map((v) => '${v.name} ${v.producer}').join(' '), isNot(contains('2016')));
    });

    test('l\'exemple montré se lit dans les quatre langues', () {
      for (final bouteilles in ['6 bouteilles', '6 bottles', '6 botellas', '6 bottiglie']) {
        final vin = coller('Domaine Tempier, Bandol 2019, $bouteilles').single.vins.single;
        expect((vin.producer, vin.appellation, vin.vintage, vin.quantity), ('Domaine Tempier', 'Bandol', 2019, 6), reason: bouteilles);
        expect('${vin.name} ${vin.notes ?? ''}', isNot(contains('6')), reason: bouteilles);
      }
    });

    /// « 6× Château Talbot 2005 », avec son format et son prix quand la ligne les dit.
    List<String> lus(String texte) => [
          for (final v in coller(texte).single.vins)
            '${v.quantity}× ${v.name}${v.vintage == null ? '' : ' ${v.vintage}'}${v.bottleSize == '75cl' ? '' : ' ${v.bottleSize}'}'
                '${v.purchasePrice == null ? '' : ' à ${v.purchasePrice}'}',
        ];

    test('le nombre de bouteilles, devant, derrière ou entre parenthèses', () {
      expect(lus('Château Talbot 2005 (6)\nChâteau Meyney 2010 : 3\nKrug Grande Cuvée (2)'), ['6× Château Talbot 2005', '3× Château Meyney 2010', '2× Krug Grande Cuvée']);
      expect(lus('6 Bandol Tempier 2019\n3 Meursault Roulot 2017\n1 Sassicaia 2016'), ['6× Bandol Tempier 2019', '3× Meursault Roulot 2017', '1× Sassicaia 2016']);
      expect(lus('3 bouteilles de Talbot 2005\n2 magnums de Tempier 2019\n6 x D\'Arenberg The Dead Arm 2016'),
          ['3× Château Talbot 2005', '2× Tempier 2019 1.5L', '6× D\'Arenberg The Dead Arm 2016']);
      expect(lus('Domaine Tempier, Bandol, 2019, 2 magnums\nChâteau Talbot, Saint-Julien, 2005, 3 bouteilles\nChâteau Meyney, Saint-Estèphe, 2010, 1 magnum'),
          ['2× Bandol 2019 1.5L', '3× Château Talbot 2005', '1× Château Meyney 2010 1.5L']);
    });

    test('un nombre qui n\'en est pas un : un numéro de ligne, un nom, une note, un prix, un degré', () {
      expect(lus('1 Talbot 2005\n2 Meyney 2010\n3 Latour 1990'), ['1× Château Talbot 2005', '1× Château Meyney 2010', '1× Château Latour 1990']);
      expect(lus('1. Talbot 2005 (3 bt)\n2. Meyney 2010 (6 bt)'), ['3× Château Talbot 2005', '6× Château Meyney 2010']);
      expect(lus('19 Crimes Shiraz 2020\nPenfolds Bin 28 2018\nJacquesson Cuvée 744\nChâteau Phénix 12'),
          ['1× 19 Crimes Shiraz 2020', '1× Penfolds Bin 28 2018', '1× Jacquesson Cuvée 744', '1× Château Phénix 12']);
      expect(lus('Château Latour 2010 96\nChâteau Talbot 2005, 13,5%, 45,50 € la bouteille, 3 bt\nChâteau Latour 1990 à 1 200 €'),
          ['1× Château Latour 96 2010', '3× Château Talbot 2005 à 45.5', '1× Château Latour 1990 à 1200.0']);
    });

    test('l\'année en deux chiffres, quand toute la liste les écrit ainsi', () {
      expect(lus('Talbot 05\nMeyney 10\nLatour 96\nTempier 17'), ['1× Château Talbot 2005', '1× Château Meyney 2010', '1× Château Latour 1996', '1× Tempier 2017']);
      expect(lus('Talbot \'05\nMeyney 2010\nCuvée Lot 17'), ['1× Château Talbot 2005', '1× Château Meyney 2010', '1× Cuvée Lot 17']);
    });

    test('l\'année écrite dans la case de l\'appellation', () {
      for (final v in coller('Domaine Tempier;Bandol 2019;6 bouteilles\nDomaine Huet;Vouvray 2015;3 bouteilles').single.vins) {
        expect((v.appellation, v.vintage, v.quantity), v.appellation == 'Bandol' ? ('Bandol', 2019, 6) : ('Vouvray', 2015, 3));
      }
    });

    test('cinq cents lignes écrites de vingt façons', () {
      final f = comprendre('cave_en_texte.txt').single;
      expect(f.vins.length, greaterThanOrEqualTo(499));
      expect(f.nonLues, isEmpty);
    });
  });

  group('Ce que l\'app affirme est vrai, ou elle se tait', () {
    ImportedWineCandidate vin(String nom, {String colonnes = 'Vin;Année;Nb', String suite = ';2015;1'}) => coller('$colonnes\n$nom$suite\nChâteau Talbot;2005;3').single.vins.first;

    test('une entrée de la base rassemble plusieurs appellations : celle du domaine, pas celle du groupe', () {
      for (final (nom, attendue) in [
        ('Domaine Pignier', 'Côtes du Jura'), ('Domaine de Montbourgeau', 'L\'Etoile'), ('Mas Amiel', 'Maury'), //
        ('Château Pesquié', 'Ventoux'), ('Château La Canorgue', 'Luberon'), ('Château d\'Aiguilhe', 'Castillon Côtes de Bordeaux'),
        ('Clos de Tart', 'Clos de Tart'), ('Domaine Raveneau Montée de Tonnerre', 'Chablis'), ('Domaine Tempier', 'Bandol'),
      ]) {
        expect(vin(nom).appellation, attendue, reason: nom);
      }
    });

    test('un vigneron en fait plusieurs : la liste ne dit pas laquelle, l\'app non plus', () {
      for (final nom in ['Yves Cuilleron Les Pierres Sèches', 'Julien Sunier', 'Domaine Berthet-Bondet', 'Domaine Gourt de Mautens', 'Domaine Jamet', 'Domaine Leroy']) {
        expect(vin(nom).appellation, isNull, reason: nom);
        expect(vin(nom).region, isNotNull, reason: nom);
      }
    });

    test('un nom qui ressemble à un lieu ou à une couleur', () {
      expect(vin('Vega Sicilia Unico'), isA<ImportedWineCandidate>().having((v) => v.country, 'pays', 'Espagne').having((v) => v.region, 'région', 'Castille-et-León'));
      expect(vin('Château Cheval Blanc').type, 'red');
      expect((vin('Mas Blanc Banyuls').producer, vin('Mas Blanc Banyuls').name), ('Mas Blanc', 'Banyuls'));
      expect(vin('Chartreuse VEP').type, 'spirit');
      expect(vin('Bollinger Rosé').type, 'sparkling');
      expect(vin('Gevrey-Chambertin Domaine Trapet').appellation, 'Gevrey-Chambertin');
      expect(vin('Clos de Vougeot Méo-Camuzet').producer, isNull, reason: 'le clos est l\'appellation, pas le domaine');
    });

    test('le même domaine en rouge et en blanc : l\'app demande', () {
      expect(vin('Mas de Daumas Gassac').doutes, contains(DouteDImport.couleur));
      expect(vin('Mas de Daumas Gassac').couleursPossibles, containsAll(['red', 'white']));
    });

    test('sans quantité ou sans année lisible, elle demande aussi', () {
      final vins = coller('Vin;Année;Nb\nChâteau Talbot;2005;3\nChâteau Meyney;illisible;6\nChâteau Gazin;1998;plein\nKrug Grande Cuvée;NM;2').single.vins;
      expect([for (final v in vins) v.doutes], [
        <DouteDImport>{},
        {DouteDImport.millesime},
        {DouteDImport.quantite},
        <DouteDImport>{},
      ]);
    });
  });

  test('ce qui n\'a pas de nom ne devient jamais un vin', () {
    // Les noms que l'ancien import avait laissés dans une cave.
    final f = coller('Vin;Année;Nb\nUnknown Wine ID 38-263;2010;1\nUnknown;2011;2\n263;2012;1\nChâteau Talbot;2005;3\nChâteau Meyney;2010;1').single;
    expect(f.vins.map((v) => v.name), ['Château Talbot', 'Château Meyney']);
    expect(f.nonLues.map((l) => l.ligne), [2, 3, 4]);
    expect(coller('Semaine;Heures\n1;12\n2;14\n3;9\n4;8').expand((f) => f.vins), isEmpty);
  });

  test('une colonne corrigée par la personne change la lecture', () {
    // Deux colonnes de texte sans titre : l'app a pu les prendre l'une pour l'autre.
    const texte = 'Machin;Truc;Année;Nb\nAlpha Beta;Gamma Delta;2010;1\nEpsilon Zeta;Eta Theta;2011;2\nIota Kappa;Lambda Mu;2012;3';
    final lues = LecteurDeClasseur.lire(utf8.encode(texte), nomDuFichier: 'liste.csv');
    final corrigee = ListeDeCave.comprendre(lues, corrections: {
      'liste': {0: RoleDeColonne.domaine, 1: RoleDeColonne.vin},
    }, cetteAnnee: 2026).single;
    expect([for (final v in corrigee.vins) (v.producer, v.name)], [('Alpha Beta', 'Gamma Delta'), ('Epsilon Zeta', 'Eta Theta'), ('Iota Kappa', 'Lambda Mu')]);
  });

  test('les vins déjà en cave sont décochés : importer deux fois ne double rien', () {
    final vins = comprendre('cave_soignee.xlsx').single.vins;
    ListeDeCave.marquerDejaEnCave(vins, [
      for (final (nom, annee, type) in [('Latour', 2005, 'red'), ('Château Latour', 2006, 'red'), ('Climens', 2001, 'dessert')])
        Bottle(
          id: '$nom$annee', cellarId: 'c', wineId: 'w', addedBy: 'u', ownerId: 'u', createdAt: DateTime(2026), //
          wine: Wine(id: 'w', name: nom, type: type, country: 'France', region: 'Bordeaux', vintage: annee),
        ),
    ]);
    expect([for (final v in vins) if (v.dejaEnCave) v.name], ['Château Latour', 'Château Climens']);
    expect(vins.first.isSelected, isFalse);
  });
}
