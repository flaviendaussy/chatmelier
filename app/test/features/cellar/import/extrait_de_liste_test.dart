import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/cellar/domain/extrait_de_liste.dart';
import 'package:chatmelier/features/cellar/domain/lecteur_de_classeur.dart';
import 'package:flutter_test/flutter_test.dart';

import 'classeur_d_essai.dart';

/// L'extrait doit se lire comme le fichier d'où il vient : c'est ce qui permet de rejouer une lecture ratée (25/12).
void main() {
  /// Tout ce qu'un extrait contient, archive comprise.
  String contenu(ExtraitDeListe e) => e.octets[0] == 0x50
      ? [for (final f in ZipDecoder().decodeBytes(e.octets).files) '${f.name}\n${utf8.decode(f.content, allowMalformed: true)}'].join('\n')
      : utf8.decode(e.octets, allowMalformed: true);

  group('Ses lignes se lisent comme dans le fichier entier, sous le même numéro', () {
    for (final f in Directory('test/fixtures/import').listSync().whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path))) {
      final nom = f.uri.pathSegments.last;
      test(nom, () {
        final tout = f.readAsBytesSync();
        final entier = {for (final g in LecteurDeClasseur.lire(tout, nomDuFichier: nom)) g.nom: g};
        for (var graine = 0; graine < 8; graine++) {
          final extrait = ExtraitDeListe.tirer(tout, hasard: Random(graine))!;
          expect(extrait.lignes, lessThanOrEqualTo(ExtraitDeListe.lignesAuPlus));
          expect(extrait.texte.length, lessThanOrEqualTo(18000));
          final lu = LecteurDeClasseur.lire(extrait.octets, nomDuFichier: nom);
          expect([for (final g in lu) g.nom], entier.keys);
          for (final g in lu) {
            final parNumero = {for (final l in entier[g.nom]!.lignes) l.numero: l};
            for (final l in g.lignes) {
              expect((l.cases.toString(), l.barree), (parNumero[l.numero]!.cases.toString(), parNumero[l.numero]!.barree), reason: '${g.nom}, ligne ${l.numero}');
            }
          }
          if (entier.length == 1 && entier.values.single.lignes.length > 60) {
            final numeros = [for (final l in entier.values.single.lignes) l.numero], gardes = {for (final l in lu.single.lignes) l.numero};
            expect(gardes, containsAll(numeros.take(10)), reason: 'les premières');
            expect(gardes, containsAll(numeros.skip(numeros.length - 5)), reason: 'les dernières');
            expect(gardes.length, greaterThanOrEqualTo(25), reason: 'et d\'autres au hasard');
          }
        }
      });
    }
  });

  test('les lignes où l\'app hésite en font partie', () {
    final lignes = [for (var i = 1; i <= 400; i++) 'Vin $i;2010;1'].join('\n');
    final extrait = ExtraitDeListe.tirer(utf8.encode(lignes), aVoir: {'cave': {123, 222, 333}})!;
    expect([for (final l in LecteurDeClasseur.lire(extrait.octets, nomDuFichier: 'cave.csv').single.lignes) l.numero], containsAll([123, 222, 333]));
  });

  test('la panne du 24/12 se rejoue sur l\'extrait', () {
    // L'ancien lecteur ne voyait la nature d'une case que juste après sa place : il gardait le numéro d'un texte pour le texte.
    final ancien = RegExp(r'<c\s+r="([A-Z]+)(\d+)"(?:\s+t="([^"]*)")?(?:\s+[^>]*)?>([\s\S]*?)</c>');
    Iterable<String?> natures(Uint8List octets) =>
        ancien.allMatches(utf8.decode(ZipDecoder().decodeBytes(octets).files.firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml').content)).map((m) => m[3]);
    final tout = fichierDEssai('cave_de_500_vins.xlsx'), extrait = ExtraitDeListe.tirer(tout)!.octets;
    expect(natures(tout).toSet(), {null}, reason: 'aucun texte reconnu');
    expect(natures(extrait).toSet(), {null});
    expect(natures(extrait), isNotEmpty);
  });

  test('ni auteur, ni commentaire, ni chemin, ni feuille masquée, ni ligne ôtée', () {
    String rangee(int n) => '<row r="$n"><c r="A$n" s="1" t="s"><v>$n</v></c><c r="B$n"><f>[Secrets.xlsx]F!A1</f><v>2005</v></c></row>';
    final base = ZipDecoder().decodeBytes(classeur(
      {
        'Cave': '<sheetData>${[for (var n = 1; n <= 300; n++) rangee(n)].join()}</sheetData><hyperlinks><hyperlink ref="A1" display="lien"/></hyperlinks>'
            '<headerFooter><oddHeader>Cave de Jean Dupont</oddHeader></headerFooter>',
        'Brouillon': '<sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>Code du coffre</t></is></c></row></sheetData>',
      },
      textes: [for (var i = 0; i <= 300; i++) i.isEven ? '<si><t>Vin_$i.</t></si>' : '<si><r><t>Vin_</t></r><r><rPr><b/></rPr><t>$i.</t></r></si>'].join(),
      proprietes: '<fileSharing userName="Jean Dupont"/><workbookPr date1904="1"/>'
          '<mc:AlternateContent><x15ac:absPath url="C:\\Users\\Jean Dupont\\Documents\\"/></mc:AlternateContent>',
      masquees: {'Brouillon'},
    ));
    for (final (nom, texte) in [
      ('docProps/core.xml', '<dc:creator>Jean Dupont</dc:creator>'),
      ('xl/comments1.xml', '<comment>offert par Jean Dupont</comment>'),
      ('xl/media/image1.png', 'Jean Dupont'),
    ]) {
      base.addFile(ArchiveFile.bytes(nom, utf8.encode(texte)));
    }
    final extrait = ExtraitDeListe.tirer(ZipEncoder().encodeBytes(base), hasard: Random(3))!;
    final tout = contenu(extrait);
    for (final secret in ['Dupont', 'Secrets', 'coffre', 'hyperlink', 'Users']) {
      expect(tout, isNot(contains(secret)));
    }
    final feuille = LecteurDeClasseur.lire(extrait.octets, nomDuFichier: 'cave.xlsx').single;
    final gardes = {for (final l in feuille.lignes) l.numero};
    expect(gardes, hasLength(25));
    expect(feuille.lignes.first.cases, ['Vin_1.', '2005']);
    // Un texte en deux morceaux garde ses deux morceaux, vides : son rang ne bouge pas.
    for (var n = 1; n <= 300; n++) {
      if (!gardes.contains(n)) expect(RegExp('(Vin_|>)$n\\.').hasMatch(tout), isFalse, reason: 'ligne $n');
    }
    expect(tout, contains('date1904="1"'));
  });

  test('LibreOffice, Excel 2003, page web : pareil', () {
    const annotation = '<office:annotation><dc:creator>Jean Dupont</dc:creator><text:p>offert</text:p></office:annotation>';
    String ligne(int n) => '<table:table-row><table:table-cell office:value-type="string" table:formula="of:=[Secrets]">$annotation<text:p>Vin_$n.</text:p></table:table-cell></table:table-row>';
    final ods = '<office:document-content xmlns:office="o" xmlns:table="t" xmlns:text="x" xmlns:style="s" xmlns:dc="d"><office:automatic-styles>'
        '<style:style style:name="ta2" style:family="table"><style:table-properties table:display="false"/></style:style></office:automatic-styles>'
        '<office:master-styles><style:header><text:p>Cave de Jean Dupont</text:p></style:header></office:master-styles><office:body><office:spreadsheet>'
        '<table:table table:name="Cave">${[for (var n = 1; n <= 200; n++) ligne(n)].join()}<table:table-row table:number-rows-repeated="1048000"><table:table-cell/></table:table-row></table:table>'
        '<table:table table:name="Brouillon" table:style-name="ta2">${ligne(999)}</table:table></office:spreadsheet></office:body></office:document-content>';
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('content.xml', utf8.encode(ods)))
      ..addFile(ArchiveFile.bytes('meta.xml', utf8.encode('<dc:creator>Jean Dupont</dc:creator>')));
    // Le même, « à plat » : un seul fichier, qui dit aussi son auteur.
    final aPlat = ods
        .replaceAll('office:document-content', 'office:document')
        .replaceFirst('<office:automatic-styles>', '<office:meta><meta:initial-creator>Jean Dupont</meta:initial-creator></office:meta><office:automatic-styles>');
    final web = '<html><head><meta charset="utf-8"><title>Cave de Jean Dupont</title></head><body><h1>Jean Dupont</h1><table title="Dupont">'
        '${[for (var n = 1; n <= 200; n++) '<tr id=Dupont$n><td><a href="https://exemple.fr/Dupont?cle=Secrets">Vin_$n.</a><!-- Secrets --></td></tr>'].join('\n')}</table><p>Jean Dupont</p></body></html>';
    final vieux = '<?xml version="1.0"?><Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet" xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">'
        '<DocumentProperties><Author>Jean Dupont</Author></DocumentProperties><CustomDocumentProperties><Cave>Jean Dupont</Cave></CustomDocumentProperties>'
        '<Worksheet ss:Name="Cave"><Table>'
        '${[for (var n = 1; n <= 200; n++) '<Row><Cell ss:Formula="=Secrets!A1"><Data ss:Type="String">Vin_$n.</Data><Comment ss:Author="Jean Dupont"><Data>offert</Data></Comment></Cell></Row>'].join()}'
        '</Table></Worksheet></Workbook>';
    for (final (genre, octets) in [
      ('ods', ZipEncoder().encodeBytes(archive)),
      ('à plat', utf8.encode(aPlat)),
      ('web', utf8.encode(web)),
      ('web en UTF-16', [0xFF, 0xFE, for (final c in web.codeUnits) ...[c & 0xFF, c >> 8]]),
      ('2003', utf8.encode(vieux)),
    ]) {
      final extrait = ExtraitDeListe.tirer(Uint8List.fromList(octets), hasard: Random(1))!;
      final tout = contenu(extrait).replaceAll('\u0000', ''), gardes = LecteurDeClasseur.lire(extrait.octets, nomDuFichier: 'cave.xls').single.lignes;
      for (final secret in ['Dupont', 'Secrets', 'offert', '999']) {
        expect(tout, isNot(contains(secret)), reason: genre);
      }
      expect(gardes, hasLength(25), reason: genre);
      for (final l in gardes) {
        expect(l.cases, ['Vin_${l.numero}.'], reason: genre);
      }
      expect(RegExp(r'Vin_\d+').allMatches(tout), hasLength(25), reason: genre);
    }
  });

  test('une page de plusieurs tableaux : chacun garde ses numéros, et celui des adresses reste chez la personne', () {
    String tableau(String quoi, int n) => '<TABLE border=1>${[for (var i = 1; i <= n; i++) '<TR><TD>$quoi $i<TD>${2000 + i % 20}'].join('\n')}</TABLE>';
    final page = utf8.encode('<html><body>${tableau('Rouge', 120)}<p>puis</p>${tableau('Dupont, rue', 6)}${tableau('Blanc', 90)}</body></html>');
    final tout = LecteurDeClasseur.lire(page, nomDuFichier: 'cave.xls');
    expect(tout.map((f) => (f.nom, f.lignes.length)), [('cave 1', 120), ('cave 2', 6), ('cave 3', 90)]);

    final extrait = ExtraitDeListe.tirer(page, nom: 'cave.xls', aTaire: {'cave 2'}, aVoir: {'cave 3': {47}}, hasard: Random(2))!;
    expect(contenu(extrait), isNot(contains('Dupont')));
    final [rouges, blancs] = LecteurDeClasseur.lire(extrait.octets, nomDuFichier: 'cave.xls');
    for (final (f, quoi) in [(rouges, 'Rouge'), (blancs, 'Blanc')]) {
      expect(f.lignes.length, inInclusiveRange(12, 17));
      for (final l in f.lignes) {
        expect(l.cases, ['$quoi ${l.numero}', '${2000 + l.numero % 20}']);
      }
    }
    expect(blancs.lignes.map((l) => l.numero), contains(47));
  });

  test('une feuille à taire ne laisse ni ses lignes, ni son nom', () {
    for (final nom in ['cave_melangee.xlsx', 'cave_melangee.ods']) {
      final tout = fichierDEssai(nom), noms = [for (final f in LecteurDeClasseur.lire(tout, nomDuFichier: nom)) f.nom];
      final aTaire = noms.last;
      final extrait = ExtraitDeListe.tirer(tout, aTaire: {aTaire})!;
      expect(LecteurDeClasseur.lire(extrait.octets, nomDuFichier: nom).map((f) => f.nom), noms.take(noms.length - 1), reason: nom);
      expect(contenu(extrait), isNot(contains('name="$aTaire"')), reason: nom);
    }
    const vieux = 'cave_par_sections_2003.xls';
    final noms = [for (final f in LecteurDeClasseur.lire(fichierDEssai(vieux), nomDuFichier: vieux)) f.nom];
    final extrait = ExtraitDeListe.tirer(fichierDEssai(vieux), aTaire: {noms.first})!;
    expect(LecteurDeClasseur.lire(extrait.octets, nomDuFichier: vieux).map((f) => f.nom), noms.skip(1));
  });

  test('un titre et une case fusionnée viennent avec les lignes qui en dépendent', () {
    final lignes = [for (var i = 1; i <= 400; i++) i % 50 == 1 ? 'RÉGION $i' : 'Vin $i;2010;1'];
    final extrait = ExtraitDeListe.tirer(utf8.encode(lignes.join('\n')), hasard: Random(5))!;
    final gardes = [for (final l in LecteurDeClasseur.lire(extrait.octets, nomDuFichier: 'cave.csv').single.lignes) l.numero];
    for (final n in gardes) {
      expect(gardes, contains((n - 1) ~/ 50 * 50 + 1), reason: 'ligne $n');
    }

    final fusionne = classeur({
      'F': '<sheetData>${[for (var n = 1; n <= 400; n++) '<row r="$n">${n % 40 == 1 ? '<c r="A$n" t="inlineStr"><is><t>Lieu $n</t></is></c>' : ''}<c r="B$n"><v>$n</v></c></row>'].join()}</sheetData>'
          '<mergeCells>${[for (var n = 1; n <= 400; n += 40) '<mergeCell ref="A$n:A${n + 39}"/>'].join()}</mergeCells>',
    });
    final petit = ExtraitDeListe.tirer(fusionne, hasard: Random(5))!;
    for (final l in LecteurDeClasseur.lire(petit.octets, nomDuFichier: 'cave.xlsx').single.lignes) {
      expect(l.cases, ['Lieu ${(l.numero - 1) ~/ 40 * 40 + 1}', '${l.numero}']);
    }
  });

  group('Un texte garde ses octets', () {
    const phrase = 'Vin;Année\r\nChâteau Pétrus;1998\r\n"Côte-Rôtie\r\nLa Mouline";2010\r\nTalbot 6" ;2005';
    for (final (nom, octets) in [
      ('UTF-8 avec sa marque', [0xEF, 0xBB, 0xBF, ...utf8.encode(phrase)]),
      ('Windows', latin1.encode(phrase)),
      ('« Unicode » d\'Excel', [0xFF, 0xFE, for (final c in phrase.codeUnits) ...[c & 0xFF, c >> 8]]),
    ]) {
      test(nom, () {
        final extrait = ExtraitDeListe.tirer(Uint8List.fromList(octets))!;
        expect(extrait.lignes, 4);
        expect(extrait.octets, octets);
      });
    }

    test('même quand une ligne ôtée finit par « à », ou qu\'une ligne trop longue est coupée', () {
      final long = '"Pâté${'é' * 3000}', tout = [for (var i = 1; i <= 400; i++) 'Vin $i;élevé à'].join('\r\n');
      for (final (texte, lignes) in [(tout, 25), ('Vin;Note\n$long', 2)]) {
        final extrait = ExtraitDeListe.tirer(utf8.encode(texte), hasard: Random(4))!;
        expect(extrait.lignes, lignes);
        expect(() => utf8.decode(extrait.octets), returnsNormally, reason: 'un octet orphelin, et tous les accents sont perdus');
      }
    });

    test('et un guillemet jamais refermé n\'emporte pas tout le fichier', () {
      final extrait = ExtraitDeListe.tirer(utf8.encode('Vin;Note\n"Talbot;${'x' * 60}\n${[for (var i = 0; i < 400; i++) 'Vin_$i;12'].join('\n')}'))!;
      expect(extrait.octets.length, lessThan(2200));
    });
  });

  test('trente feuilles : cinquante lignes au plus, et chaque feuille gardée se relit', () {
    final fichier = classeur({
      for (var f = 1; f <= 30; f++)
        'Casier $f': '<sheetData>${[for (var n = 1; n <= 40; n++) '<row r="$n"><c r="A$n" t="inlineStr"><is><t>Vin $f-$n</t></is></c><c r="B$n"><v>$n</v></c></row>'].join()}</sheetData>',
    });
    final extrait = ExtraitDeListe.tirer(fichier, hasard: Random(6))!;
    expect(extrait.lignes, inInclusiveRange(30, 50));
    final lues = LecteurDeClasseur.lire(extrait.octets, nomDuFichier: 'cave.xlsx');
    expect(lues.fold(0, (s, f) => s + f.lignes.length), extrait.lignes);
    for (final f in lues) {
      for (final l in f.lignes) {
        expect(l.cases, ['Vin ${f.nom.split(' ').last}-${l.numero}', '${l.numero}']);
      }
    }
  });

  test('rien à garder d\'un fichier sans lignes', () {
    for (final octets in [
      utf8.encode('%PDF-1.7\n1 0 obj'),
      [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, ...List.filled(64, 0)],
      <int>[],
      utf8.encode('\n\n  \n'),
      ZipEncoder().encodeBytes(Archive()..addFile(ArchiveFile.bytes('word/document.xml', utf8.encode('<w:document/>')))),
      ZipEncoder().encodeBytes(Archive()..addFile(ArchiveFile.bytes('full_wine_list.csv', utf8.encode('Winery,Wine name')))),
    ]) {
      expect(ExtraitDeListe.tirer(Uint8List.fromList(octets)), isNull);
    }
  });
}
