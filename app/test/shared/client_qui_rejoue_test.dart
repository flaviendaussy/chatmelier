// « JWT issued at future » (PGRST303) : 48 refus depuis septembre, et des listes vides à ces moments.

import 'dart:convert';

import 'package:chatmelier/shared/services/client_qui_rejoue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final recues = <(String, String, String)>[];
  ClientQuiRejoue client(List<(int, Object)> reponses) {
    recues.clear();
    var i = 0;
    return ClientQuiRejoue(
      attente: Duration.zero,
      interne: MockClient((req) async {
        recues.add((req.method, req.url.path, req.body));
        final (statut, corps) = reponses[i < reponses.length - 1 ? i++ : i];
        return http.Response(jsonEncode(corps), statut);
      }),
    );
  }

  const futur = (401, {'code': 'PGRST303', 'message': 'JWT issued at future'});
  final amis = Uri.parse('https://t.supabase.co/rest/v1/friendships');

  test('la requête est rejouée une fois, telle quelle', () async {
    final c = client([futur, (200, ['ok'])]);
    final r = await c.post(amis, headers: {'Content-Type': 'application/json'}, body: '{"a":1}');
    expect(r.statusCode, 200);
    expect(recues, [('POST', '/rest/v1/friendships', '{"a":1}'), ('POST', '/rest/v1/friendships', '{"a":1}')]);
  });

  test('une seule fois : un second refus se dit', () async {
    final c = client([futur, futur]);
    expect((await c.get(amis)).statusCode, 401);
    expect(recues, hasLength(2));
  });

  test('un autre refus ne se rejoue pas, et garde son message', () async {
    final c = client([(401, {'code': 'PGRST301', 'message': 'JWT expired'})]);
    final r = await c.get(amis);
    expect(r.statusCode, 401);
    expect(r.body, contains('JWT expired'));
    expect(recues, hasLength(1));
  });

  test('ni la connexion ni les fonctions d\'IA ne se rejouent : une analyse se paie', () async {
    for (final chemin in ['/auth/v1/token', '/functions/v1/scan-menu', '/storage/v1/object/labels/x']) {
      final c = client([futur]);
      await c.post(Uri.parse('https://t.supabase.co$chemin'), body: 'x');
      expect(recues, hasLength(1), reason: chemin);
    }
  });

  test('une réponse normale passe sans être touchée', () async {
    final c = client([(200, ['vin'])]);
    expect(jsonDecode((await c.get(amis)).body), ['vin']);
    expect(recues, hasLength(1));
  });
}
