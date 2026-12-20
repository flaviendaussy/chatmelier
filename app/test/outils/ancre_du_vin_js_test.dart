import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// Les repères de la base, compilés en JavaScript pour le serveur (11/12). Le fichier porte l'empreinte de
/// ses sources Dart : ce test échoue quand la base (appellations, cuvées, régions, garde) change sans que
/// `python3 tool/reference/compiler_ancre.py` ait été relancé, ou quand elle cesse d'être du Dart pur.
void main() {
  // Le point d'entrée JavaScript, puis la base qu'il importe : l'empreinte couvre les deux.
  const entree = 'tool/ancre_js.dart';
  final import = RegExp(r"^\s*(?:import|export)\s+'([^']+)'", multiLine: true);

  List<String> sources({List<String>? horsDuPur}) {
    final vus = <String>{};
    final pile = [entree];
    while (pile.isNotEmpty) {
      final f = pile.removeLast();
      if (!vus.add(f)) continue;
      for (final m in import.allMatches(File(f).readAsStringSync())) {
        final i = m.group(1)!;
        if (i.startsWith('dart:')) continue;
        if (i.startsWith('package:chatmelier/')) {
          pile.add('lib/${i.substring('package:chatmelier/'.length)}');
        } else if (i.startsWith('package:')) {
          horsDuPur?.add('$f → $i');
        } else {
          pile.add(Uri.parse(f).resolve(i).toString());
        }
      }
    }
    return vus.toList()..sort();
  }

  test('la base reste en Dart pur : aucun paquet, ni Flutter', () {
    final hors = <String>[];
    sources(horsDuPur: hors);
    expect(hors, isEmpty, reason: 'dart compile js ne sait pas compiler Flutter');
  });

  test('le serveur porte la copie compilée à jour', () {
    final fichiers = sources();
    final octets = <int>[];
    for (final f in fichiers) {
      octets
        ..addAll(utf8.encode('$f\n'))
        ..addAll(File(f).readAsBytesSync())
        ..addAll(utf8.encode('\n'));
    }
    final attendue = sha256.convert(octets).toString();
    for (final cible in [
      '../supabase/functions/scan-label/ancre_du_vin.js',
      '../supabase/functions/taches-ia/ancre_du_vin.js',
    ]) {
      final js = File(cible).readAsStringSync();
      final lue = RegExp(r'empreinte des sources : ([0-9a-f]{64})').firstMatch(js)?.group(1);
      expect(lue, attendue, reason: '$cible obsolète — lancer : python3 tool/reference/compiler_ancre.py');
      expect(js.contains('ancreDuVin'), isTrue, reason: cible);
    }
  });
}
