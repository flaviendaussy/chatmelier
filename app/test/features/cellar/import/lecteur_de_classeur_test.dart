import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/cellar/domain/lecteur_de_classeur.dart';
import 'package:flutter_test/flutter_test.dart';

import 'classeur_d_essai.dart';

/// Le 24/12, une cave de deux cents vins est entrée sous le nom de « Unknown Wine ID 38-263 » : le lecteur ne
/// reconnaissait une case de texte que dans un fichier sans aucune mise en forme.
void main() {
  List<List<String>> lire(Uint8List octets, [String nom = 'cave.xlsx']) => cases(LecteurDeClasseur.lire(octets, nomDuFichier: nom).single);
  Matcher refuse(FichierRefuse raison) => throwsA(raison);

  group('Une case de texte se lit, quel que soit le logiciel qui l\'a écrite', () {
    const textes = '<si><t>Vin</t></si><si><t>Année</t></si><si><t>Château Latour</t></si>';
    const attendu = [
      ['Vin', 'Année'],
      ['Château Latour', '2005'],
    ];

    test('Excel et LibreOffice : le style entre la place et la nature', () {
      expect(
          lire(classeur({
            'Feuil1': '<sheetData><row r="1" spans="1:2"><c r="A1" s="1" t="s"><v>0</v></c><c r="B1" s="1" t="s"><v>1</v></c></row>'
                '<row r="2" spans="1:2"><c r="A2" s="2" t="s"><v>2</v></c><c r="B2" s="2"><v>2005</v></c></row></sheetData>',
          }, textes: textes)),
          attendu);
    });

    test('Google Sheets : les nombres ont une décimale', () {
      expect(
          lire(classeur({
            'Feuille 1': '<sheetData><row r="1"><c r="A1" s="1" t="s"><v>0</v></c><c r="B1" s="1" t="s"><v>1</v></c></row>'
                '<row r="2"><c r="A2" s="1" t="s"><v>2</v></c><c r="B2" s="2"><v>2005.0</v></c></row></sheetData>',
          }, textes: textes)),
          attendu);
    });

    test('Numbers : la nature avant le style', () {
      expect(
          lire(classeur({
            'Table 1': '<sheetData><row r="1"><c r="A1" t="s" s="2"><v>0</v></c><c r="B1" t="s" s="2"><v>1</v></c></row>'
                '<row r="2"><c r="A2" t="s" s="3"><v>2</v></c><c r="B2" s="3"><v>2005</v></c></row></sheetData>',
          }, textes: textes)),
          attendu);
    });

    test('Un convertisseur en ligne : le texte dans la case, sans places écrites', () {
      expect(
          lire(classeur({
            'Sheet1': '<sheetData><row><c t="inlineStr"><is><t>Vin</t></is></c><c t="inlineStr"><is><t>Année</t></is></c></row>'
                '<row><c t="inlineStr"><is><r><t>Château </t></r><r><t>Latour</t></r></is></c><c><v>2005</v></c></row></sheetData>',
          })),
          attendu);
    });

    test('Une formule : son résultat', () {
      expect(
          lire(classeur({
            'Feuil1': '<sheetData><row r="1"><c r="A1" t="str"><f>CONCAT("Vi","n")</f><v>Vin</v></c><c r="B1" t="s"><v>1</v></c></row>'
                '<row r="2"><c r="A2" t="s"><v>2</v></c><c r="B2"><f>2000+5</f><v>2005</v></c><c r="C2" t="e"><f>1/0</f><v>#DIV/0!</v></c></row></sheetData>',
          }, textes: textes)),
          attendu);
    });
  });

  group('Chaque case reste dans sa colonne', () {
    test('une case vide mais mise en forme n\'avale pas la suivante', () {
      expect(
          lire(classeur({
            'F': '<sheetData><row r="3"><c r="A3" t="s"><v>0</v></c><c r="B3" s="4"/><c r="D3"><v>6</v></c></row></sheetData>',
          }, textes: '<si><t>Latour</t></si>')),
          [
            ['Latour', '', '', '6'],
          ]);
    });

    test('un texte en deux polices ne compte que pour un', () {
      expect(
          lire(classeur({
            'F': '<sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c></row></sheetData>',
          }, textes: '<si><r><rPr><b/></rPr><t xml:space="preserve">Château </t></r><r><t>Latour</t></r></si><si/><si><t>Pauillac</t><rPh sb="0" eb="1"><t>po-iak</t></rPh></si>')),
          [
            ['Château Latour', '', 'Pauillac'],
          ]);
    });

    test('une région fusionnée sur trois lignes vaut pour les trois', () {
      expect(
          lire(classeur({
            'F': '<sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1"><v>1</v></c></row><row r="2"><c r="A2"/><c r="B2"><v>2</v></c></row>'
                '<row r="3"><c r="B3"><v>3</v></c></row></sheetData><mergeCells count="1"><mergeCell ref="A1:A3"/></mergeCells>',
          }, textes: '<si><t>Bourgogne</t></si>')),
          [
            ['Bourgogne', '1'],
            ['Bourgogne', '2'],
            ['Bourgogne', '3'],
          ]);
    });
  });

  test('le style dit ce qu\'est un nombre : une date, un prix, une bouteille barrée', () {
    final f = LecteurDeClasseur.lire(
        classeur({
          'F': '<sheetData><row r="1"><c r="A1" s="1"><v>39754</v></c><c r="B1" s="2"><v>45.900000000000006</v></c><c r="C1" s="3"><v>12</v></c><c r="D1" t="b"><v>1</v></c></row>'
              '<row r="2"><c r="A2" s="4" t="s"><v>0</v></c><c r="B2" s="4"><v>2</v></c></row></sheetData>',
        },
            textes: '<si><t>Meyney</t></si>',
            styles: '<numFmts count="2"><numFmt numFmtId="164" formatCode="#,##0.00\\ [\$€-40C]"/><numFmt numFmtId="165" formatCode="[\$CHF-807] 0"/></numFmts>'
                '<fonts count="2"><font><sz val="11"/></font><font><strike/><sz val="11"/></font></fonts>'
                '<cellXfs count="5"><xf numFmtId="0" fontId="0"/><xf numFmtId="14" fontId="0"/><xf numFmtId="164" fontId="0"/><xf numFmtId="165" fontId="0"/><xf numFmtId="0" fontId="1"/></cellXfs>'),
        nomDuFichier: 'cave.xlsx');
    expect(f.single.lignes.first.cases, ['2008-11-02', '45.9 €', '12 CHF', 'oui']);
    expect(f.single.lignes.first.barree, isFalse);
    expect(f.single.lignes.last.barree, isTrue);
  });

  test('toutes les feuilles, dans leur ordre, sauf celles que la personne a masquées', () {
    String une(String mot) => '<sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>$mot</t></is></c></row></sheetData>';
    final lues = LecteurDeClasseur.lire(classeur({'Rouges': une('a'), 'Brouillon': une('b'), 'Blancs': une('c'), 'Vide': '<sheetData/>'}, masquees: {'Brouillon'}),
        nomDuFichier: 'cave.xlsx');
    expect([for (final f in lues) f.nom], ['Rouges', 'Blancs']);
  });

  test('LibreOffice : le même classeur en .xlsx et en .ods donne les mêmes cases', () {
    for (final nom in ['cave_soignee', 'cave_par_sections', 'cave_melangee']) {
      final xlsx = lireLEssai('$nom.xlsx'), ods = lireLEssai('$nom.ods');
      expect([for (final f in ods) f.nom], [for (final f in xlsx) f.nom], reason: nom);
      for (final (i, f) in xlsx.indexed) {
        expect(cases(ods[i]), cases(f), reason: '$nom, ${f.nom}');
        expect([for (final l in ods[i].lignes) l.numero], [for (final l in f.lignes) l.numero], reason: '$nom, ${f.nom}');
        expect([for (final l in ods[i].lignes) l.barree], [for (final l in f.lignes) l.barree], reason: '$nom, ${f.nom}');
      }
    }
  });

  group('Ce qui n\'est pas une liste dit pourquoi', () {
    Uint8List archive(Map<String, String> fichiers) {
      final a = Archive();
      fichiers.forEach((n, c) => a.addFile(ArchiveFile(n, c.length, utf8.encode(c))));
      return Uint8List.fromList(ZipEncoder().encode(a));
    }

    const enveloppe = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1];
    final chiffre = [for (final c in 'EncryptedPackage'.codeUnits) ...[c, 0]];
    for (final (nom, octets, raison) in [
      ('rien', <int>[], FichierRefuse.vide),
      ('des lignes vides', utf8.encode('\n\n ; ; \n'), FichierRefuse.vide),
      ('un PDF', utf8.encode('%PDF-1.7\n1 0 obj'), FichierRefuse.pdf),
      ('une photo', [0xFF, 0xD8, 0xFF, 0xE0, 0, 16], FichierRefuse.inconnu),
      ('l\'ancien Excel', [...enveloppe, ...List.filled(64, 0)], FichierRefuse.ancienExcel),
      ('un classeur chiffré', [...enveloppe, ...List.filled(64, 0), ...chiffre], FichierRefuse.motDePasse),
      ('un document Numbers', archive({'Index/Document.iwa': 'x', 'preview.jpg': 'x'}), FichierRefuse.numbers),
      ('l\'archive de Vivino', archive({'full_wine_list.csv': 'Winery,Wine name'}), FichierRefuse.archive),
      ('un document Word', archive({'word/document.xml': '<w:document/>'}), FichierRefuse.inconnu),
      ('un programme', [0x7F, 0x45, 0x4C, 0x46, 0, 0, 0, 1], FichierRefuse.inconnu),
    ]) {
      test(nom, () => expect(() => LecteurDeClasseur.lire(Uint8List.fromList(octets), nomDuFichier: 'cave'), refuse(raison)));
    }
  });

  group('Un fichier texte', () {
    const phrase = 'Vin;Année\nChâteau Pétrus;1998\nCôte-Rôtie « La Mouline »;2010';
    const attendu = [
      ['Vin', 'Année'],
      ['Château Pétrus', '1998'],
      ['Côte-Rôtie « La Mouline »', '2010'],
    ];
    test('garde ses accents, qu\'il vienne de Windows, d\'un Mac ou d\'Excel', () {
      const mac = {'â': 0x89, 'é': 0x8E, 'ô': 0x99, '«': 0xC7, '»': 0xC8};
      for (final (nom, octets) in [
        ('UTF-8', utf8.encode(phrase)),
        ('UTF-8 avec sa marque', [0xEF, 0xBB, 0xBF, ...utf8.encode(phrase)]),
        ('Windows', latin1.encode(phrase)),
        ('Mac', [for (final c in phrase.split('')) mac[c] ?? c.codeUnitAt(0)]),
        ('« Unicode » d\'Excel', [0xFF, 0xFE, for (final c in phrase.codeUnits) ...[c & 0xFF, c >> 8]]),
      ]) {
        expect(lire(Uint8List.fromList(octets), 'cave.csv'), attendu, reason: nom);
      }
    });

    test('garde ses colonnes : virgule, tabulation, barre, prix à virgule, guillemets', () {
      List<List<String>> csv(String t) => lire(utf8.encode(t), 'cave.csv');
      expect(csv('Vin,Prix\n"Latour, Pauillac",450.5\n"Le ""Clos""",12'), [
        ['Vin', 'Prix'],
        ['Latour, Pauillac', '450.5'],
        ['Le "Clos"', '12'],
      ]);
      expect(csv('Vin;Prix\nLatour;450,00\nTalbot;62,50'), [
        ['Vin', 'Prix'],
        ['Latour', '450,00'],
        ['Talbot', '62,50'],
      ]);
      expect(csv('Vin\tPrix\r\nLatour\t450\r\n').last, ['Latour', '450']);
      expect(csv('Vin|Prix\nLatour|450').last, ['Latour', '450']);
      expect(csv('sep=;\nVin;Note\nLatour;"deux\nlignes"').last, ['Latour', 'deux lignes']);
    });
  });
}
