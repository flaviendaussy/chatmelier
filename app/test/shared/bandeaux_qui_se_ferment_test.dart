import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// « je dois pouvoir enlever cette vue » (24/12) : un bandeau qui porte un bouton reste affiché sans fin, sauf à dire
/// `persist`. Chacun le dit, et celui qui reste a une croix.
void main() {
  test('chaque bandeau à bouton dit s\'il reste, et celui qui reste se ferme', () {
    final oublis = <String>[];
    var vus = 0;
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final code = f.readAsStringSync();
      for (final m in RegExp(r'\bSnackBar\(').allMatches(code)) {
        var fin = m.end, ouvertes = 1;
        while (ouvertes > 0 && fin < code.length) {
          if (code[fin] == '(') ouvertes++;
          if (code[fin] == ')') ouvertes--;
          fin++;
        }
        final bandeau = code.substring(m.start, fin);
        if (!bandeau.contains('SnackBarAction(')) continue;
        vus++;
        final reste = RegExp(r'persist: (?!false)').hasMatch(bandeau);
        if (!bandeau.contains('persist:') || (reste && !bandeau.contains('showCloseIcon: true'))) {
          oublis.add('${f.path}:${'\n'.allMatches(code.substring(0, m.start)).length + 1}');
        }
      }
    }
    expect(vus, greaterThan(5));
    expect(oublis, isEmpty);
  });
}
