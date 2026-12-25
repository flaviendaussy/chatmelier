import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/cellar/domain/lecteur_de_classeur.dart';

/// Les listes d'essai : des caves inventées, aux vins publics, enregistrées par un vrai tableur.
///
/// Un import ne s'essaie pas sur un classeur fabriqué à la main par le code qui le relit : c'est ainsi que l'ancien
/// lecteur passait ses essais, et ne lisait aucun fichier de la vraie vie (24/12).
Uint8List fichierDEssai(String nom) => File('test/fixtures/import/$nom').readAsBytesSync();

List<FeuilleLue> lireLEssai(String nom) => LecteurDeClasseur.lire(fichierDEssai(nom), nomDuFichier: nom);

/// Un .xlsx dont on écrit soi-même le XML, à la manière d'Excel, de Google Sheets ou d'un autre.
Uint8List classeur(Map<String, String> feuilles, {String textes = '', String styles = '', String proprietes = '', Set<String> masquees = const {}}) {
  final archive = Archive();
  void ajouter(String chemin, String xml) {
    final octets = utf8.encode('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n$xml');
    archive.addFile(ArchiveFile(chemin, octets.length, octets));
  }

  final noms = feuilles.keys.toList();
  ajouter('xl/workbook.xml',
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '$proprietes<sheets>${[for (final (i, n) in noms.indexed) '<sheet name="$n" sheetId="${i + 1}"${masquees.contains(n) ? ' state="hidden"' : ''} r:id="rId${i + 1}"/>'].join()}</sheets></workbook>');
  ajouter('xl/_rels/workbook.xml.rels',
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${[for (var i = 1; i <= noms.length; i++) '<Relationship Id="rId$i" Target="worksheets/sheet$i.xml"/>'].join()}</Relationships>');
  if (textes.isNotEmpty) ajouter('xl/sharedStrings.xml', '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">$textes</sst>');
  if (styles.isNotEmpty) ajouter('xl/styles.xml', '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">$styles</styleSheet>');
  for (final (i, n) in noms.indexed) {
    ajouter('xl/worksheets/sheet${i + 1}.xml', '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">${feuilles[n]}</worksheet>');
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Les cases d'une feuille, ligne par ligne.
List<List<String>> cases(FeuilleLue f) => [for (final l in f.lignes) l.cases];
