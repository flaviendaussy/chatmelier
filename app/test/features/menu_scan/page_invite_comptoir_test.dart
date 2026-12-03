// La page invité au comptoir (Flavien, 03/12, P0) : au sondage des 6 s, le raccourci « seuls les convives ont
// changé » redessinait le bandeau et « À table », mais pas le comptoir — les notes des autres et « Qui a aimé
// quoi » restaient figées. Le raccourci ne vaut plus au comptoir.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('au comptoir, un sondage redessine les notes des autres', () {
    final source = File('web/table/table.js').readAsStringSync();
    final ligne = source.split('\n').firstWhere((l) => l.contains('const seulementLesConvives ='));
    expect(ligne, contains('!estUnComptoir()'));
  });
}
