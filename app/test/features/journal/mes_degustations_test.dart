// Revue du 30/11 : dans une cave partagée, les notes de l'un entraient dans le palais de l'autre
// (sept notes de Flavien dans le palais de Caro, qui en a treize).

import 'dart:io';

import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Iterable<File> fichiersDeLib() =>
    Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));

TastingEntry d(String id, String? qui, {double? note}) => TastingEntry.fromJson({
      'id': id,
      if (qui != null) 'user_id': qui,
      'wine_id': 'w$id',
      'rating': note,
      'consumed_at': '2026-11-06T20:00:00Z',
      'wines': {'name': 'Vin $id', 'wine_type': 'red'},
    });

void main() {
  final caro = const User(id: 'caro', appMetadata: {}, userMetadata: {}, aud: 'authenticated', createdAt: '2026-09-01T00:00:00Z');

  Future<List<String>> lues(User? moi) async {
    final c = ProviderContainer(overrides: [
      tastingLogProvider.overrideWith((ref) async => [d('1', 'caro', note: 8), d('2', 'flavien', note: 9.5), d('3', null, note: 7)]),
      currentUserProvider.overrideWithValue(moi),
    ]);
    addTearDown(c.dispose);
    return [for (final e in await c.read(mesDegustationsProvider.future)) e.id];
  }

  test('les miennes, et celles que ce téléphone vient d\'écrire ; jamais celles d\'un autre membre', () async {
    expect(await lues(caro), ['1', '3']);
  });

  test('le journal garde l\'auteur, aller et retour', () {
    final e = TastingEntry.fromJson(d('2', 'flavien').toJson());
    expect(e.userId, 'flavien');
    expect(e.estDe('caro'), isFalse);
    expect(e.estDe('flavien'), isTrue);
  });

  test('plus rien de personnel ne lit le journal entier', () async {
    // Les écrans qui montrent le journal, ou l'invalident, sont les seuls à le lire en entier.
    const permis = {'journal_screen.dart'};
    final fautifs = <String>[];
    for (final f in fichiersDeLib()) {
      if (permis.contains(f.path.split('/').last)) continue;
      final texte = f.readAsStringSync();
      if (RegExp(r'(watch|read)\(tastingLogProvider').hasMatch(texte)) fautifs.add(f.path);
    }
    expect(fautifs, isEmpty, reason: 'mesDegustationsProvider, sinon les notes d\'un autre comptent comme les siennes');
  });
}
