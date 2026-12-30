import 'dart:io';

import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// L'accès « Sans limite par jour » n'agit que côté serveur : si le code de la console et celui de la
/// migration divergeaient, l'interrupteur s'allumerait sans rien changer.
void main() {
  test('l\'interrupteur de la console porte le code que le serveur dispense', () {
    final codes = [for (final f in FonctionnaliteBeta.toutes) f.code];
    expect(codes, contains(FonctionnaliteBeta.sansLimite));
    expect(codes.toSet().length, codes.length);
    for (final c in codes) {
      expect(RegExp(r'^[a-z0-9_]{2,40}$').hasMatch(c), isTrue, reason: 'refusé par la base : $c');
    }

    // La dernière migration qui définit la fonction est celle qui fait foi en production.
    final definitions = Directory('../supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql') && f.readAsStringSync().contains('FUNCTION public.consommer_quota_ia('))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(definitions, isNotEmpty);
    final sql = definitions.last.readAsStringSync();
    expect(sql, contains("a.fonctionnalite = '${FonctionnaliteBeta.sansLimite}'"));
    expect(sql, contains('NOT v_anonyme AND EXISTS'), reason: 'une session anonyme garde ses limites');
  });
}
