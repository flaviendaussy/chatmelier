// ignore_for_file: avoid_print
@Tags(['bench'])
library;

import 'dart:io';

import 'package:chatmelier/features/cellar/domain/colonnes_de_liste.dart';
import 'package:chatmelier/features/cellar/domain/lecteur_de_classeur.dart';
import 'package:chatmelier/features/cellar/domain/liste_de_cave.dart';
import 'package:chatmelier/features/cellar/domain/vin_importe.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rejoue une liste importée avec le code du dépôt (25/12) : ce que l'app y lit, ligne par ligne.
///
/// Se lance par `tool/feedback.sh --rejouer`, sur l'extrait d'une liste reçue ou sur un fichier entier. Rien n'est affirmé
/// ici : une lecture fausse se voit, puis devient un essai de `test/features/cellar/import/`, avec des vins inventés.
void main() {
  test('rejouer un import', () {
    final chemin = Platform.environment['CHATMELIER_IMPORT'] ?? '';
    if (chemin.isEmpty) return markTestSkipped('CHATMELIER_IMPORT : le fichier à relire');
    final List<FeuilleComprise> feuilles;
    try {
      feuilles = ListeDeCave.comprendre(LecteurDeClasseur.lire(
        File(chemin).readAsBytesSync(),
        nomDuFichier: Platform.environment['CHATMELIER_IMPORT_NOM'] ?? File(chemin).uri.pathSegments.last,
      ));
    } on FichierRefuse catch (raison) {
      return print('Fichier refusé : ${raison.name}');
    }

    String vin(ImportedWineCandidate v) => [
          '${v.quantity}× ${v.name}${v.vintage == null ? '' : ' ${v.vintage}'}',
          v.type,
          if (v.bottleSize != '75cl') v.bottleSize,
          v.producer,
          v.cuvee,
          v.appellation,
          v.region,
          v.country,
          if (v.purchasePrice case final p?) '$p ${v.currency}',
          if ([v.rack, v.shelf, v.position].nonNulls.join(' ') case final place when place.isNotEmpty) 'rangé $place',
          if (v.notes case final n?) '« $n »',
          if (!v.isSelected) 'décoché',
          if (v.doutes.isNotEmpty) '⚠ ${[for (final d in v.doutes) d.name].join(', ')}',
        ].nonNulls.join(' · ');

    for (final f in feuilles) {
      final sansVin = {for (final l in f.nonLues) l.ligne}, parLigne = <int?, List<ImportedWineCandidate>>{};
      for (final v in f.vins) {
        (parLigne[v.ligne] ??= []).add(v);
      }
      print('\n━━ ${f.nom} : ${f.feuille.lignes.length} lignes, ${f.vins.length} vins, ${sansVin.length} sans vin'
          '${f.aPart == null ? '' : ', à part (${f.aPart!.name})'}');
      for (final c in f.colonnes) {
        if (c.role != RoleDeColonne.ignoree || c.titre.isNotEmpty) print('   colonne ${c.index + 1} « ${c.titre} » : ${c.role.name}');
      }
      for (final l in f.feuille.lignes) {
        print('${'${l.numero}'.padLeft(5)} │ ${l.cases.join(' │ ')}');
        // Sur un plan de cave, une même ligne porte plusieurs cases : ses vins se disent une fois.
        for (final v in parLigne.remove(l.numero) ?? const <ImportedWineCandidate>[]) {
          print('      → ${vin(v)}');
        }
        if (sansVin.contains(l.numero)) print('      ✗ sans vin');
      }
    }
  });
}
