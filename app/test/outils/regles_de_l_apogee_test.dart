import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Les règles de l'apogée vivent en trois endroits (04/12) : l'app (`apogee.dart`), le bloc des fonctions
/// (`tool/fonctions/bloc_apogee.ts`, recopié dans chat, scan-label et taches-ia) et le script de la base
/// (`tool/recalculer_apogees_base.py`). Ce test vérifie que les copies du bloc sont à jour et que le script
/// passe ses essais.
void main() {
  final bloc = File('../tool/fonctions/bloc_apogee.ts').readAsStringSync().trim();

  for (final nom in ['chat', 'scan-label', 'taches-ia']) {
    test('$nom porte la copie à jour du bloc de l\'apogée', () {
      final code = File('../supabase/functions/$nom/index.ts').readAsStringSync();
      expect(code.contains(bloc), isTrue, reason: 'lancer : python3 tool/fonctions/synchroniser.py');
    });
  }

  test('le bloc serveur passe ses essais (Node : lecture JSON citée « [1] », vin à enjeu, validation)', () async {
    final node = await Process.run('which', ['node']);
    if (node.exitCode != 0) {
      markTestSkipped('node absent');
      return;
    }
    final r = await Process.run('node', ['../tool/fonctions/essais_apogee.mjs']);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect('${r.stdout}', contains('conforme'));
  });

  test('le script de la base passe ses essais, sans rien lire ni écrire', () async {
    final r = await Process.run('python3', ['../tool/recalculer_apogees_base.py', '--essais']);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect('${r.stdout}', contains('conformes'));
  });

  test('le script n\'écrit qu\'avec --apply, et son rapport sort du dépôt', () {
    final script = File('../tool/recalculer_apogees_base.py').readAsStringSync();
    expect(RegExp(r"requete\('PATCH'").allMatches(script).length, 1, reason: 'une seule écriture, dans appliquer()');
    expect(script.contains("Path.home() / 'Documents'"), isTrue);
  });
}
