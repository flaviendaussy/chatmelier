// Banc de mesure (28/10) — pas un essai : ce que l'app sait vraiment des vins de la
// production, pour les placer sur la carte des goûts.
//   ./tool/feedback.sh --couverture        (exporte les vins, puis lance ce banc)
// ignore_for_file: avoid_print
@Tags(['bench'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:chatmelier/features/cellar/domain/vins_connus/vins_connus.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/sommelier/domain/profil_du_vin_de_cave.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('couverture des vins de la production', () {
    final chemin = Platform.environment['CHATMELIER_VINS_JSON'];
    if (chemin == null || !File(chemin).existsSync()) {
      print('CHATMELIER_VINS_JSON absent : lancer ./tool/feedback.sh --couverture');
      return;
    }
    final donnees = jsonDecode(File(chemin).readAsStringSync()) as Map<String, dynamic>;
    for (final groupe in ['goutes', 'catalogue']) {
      final vins = [for (final j in (donnees[groupe] as List? ?? const [])) Wine.fromJson(Map<String, dynamic>.from(j as Map))];
      if (vins.isEmpty) continue;
      var cepagesFiche = 0, cepagesBase = 0, elevageFiche = 0, elevageConnu = 0, millesime = 0, appellation = 0;
      final sansElevage = <String, int>{};
      for (final w in vins) {
        if (w.grapes.isNotEmpty) {
          cepagesFiche++;
        } else if (VinsConnus.cepagesPour(nom: w.name, producteur: w.producer, appellation: w.appellation, type: w.type, pays: w.country).isNotEmpty) {
          cepagesBase++;
        }
        if (w.elevageType != null || w.barrelAging != null || w.elevageMois != null) elevageFiche++;
        if (ProfilDuVinDeCave.elevageConnu(w)) {
          elevageConnu++;
        } else {
          final cle = (w.appellation ?? w.region).trim().isEmpty ? '(sans lieu)' : (w.appellation ?? w.region);
          sansElevage[cle] = (sansElevage[cle] ?? 0) + 1;
          if ((Platform.environment['CHATMELIER_VINS_DETAIL'] ?? '').isNotEmpty && groupe == 'goutes') {
            print('    ? ${w.name} | ${w.type} | ${w.country} | ${w.region} | ${w.appellation}');
          }
        }
        if ((w.vintage ?? 0) > 0) millesime++;
        if ((w.appellation ?? '').trim().isNotEmpty) appellation++;
      }
      String pct(int k) => '${(100 * k / vins.length).round()} %';
      print('\n${groupe == 'goutes' ? 'VINS GOÛTÉS' : 'CATALOGUE'} — ${vins.length} vins');
      print('  cépages        : fiche ${pct(cepagesFiche)}, base des vins connus ${pct(cepagesBase)}, '
          'aucun ${pct(vins.length - cepagesFiche - cepagesBase)}');
      print('  élevage        : fiche ${pct(elevageFiche)}, connu en tout (fiche, appellation, étiquette) ${pct(elevageConnu)}');
      print('  millésime      : ${pct(millesime)} · appellation : ${pct(appellation)}');
      final pires = (sansElevage.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(8);
      print('  élevage inconnu, surtout : ${pires.map((e) => '${e.key} (${e.value})').join(', ')}');
    }
  });
}
