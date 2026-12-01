// Axel, 29/11 : inscrit par le code de son e-mail, son compte est né sans profil ; créer une cave
// échouait à chaque fois (23503). L'app répare désormais le compte et rejoue le geste.

import 'dart:convert';

import 'package:chatmelier/features/auth/data/compte_complet.dart';
import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _moi = '33333333-3333-4333-8333-333333333333';

/// Un faux Supabase, avec ou sans la migration 082, et un compte avec ou sans profil.
class _Serveur {
  _Serveur({this.avecLe082 = true, this.profil = false, this.anonyme = false});

  final bool avecLe082;
  bool profil;
  final bool anonyme;
  final appels = <String>[];

  http.Response _json(Object? corps, [int statut = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(corps)), statut, headers: {'content-type': 'application/json'}, request: http.Request('GET', Uri.parse('https://x')));

  Future<http.Response> repondre(http.Request r) async {
    final chemin = r.url.path;
    appels.add('${r.method} ${chemin.split('/').last}');
    if (chemin.endsWith('/rpc/assurer_mon_compte')) {
      if (!avecLe082) return _json({'code': 'PGRST202', 'message': 'Could not find the function public.assurer_mon_compte'}, 404);
      final cree = !profil;
      profil = true;
      return _json({'profil': cree, 'cave': cree ? 'c1' : null});
    }
    if (chemin.endsWith('/profiles')) {
      if (r.method == 'POST') {
        profil = true;
        return _json([], 201);
      }
      return _json(profil ? [{'id': _moi}] : []);
    }
    if (chemin.endsWith('/cellars') && r.method == 'POST') {
      if (!profil) {
        return _json({
          'code': '23503',
          'message': 'insert or update on table "cellars" violates foreign key constraint "cellars_owner_id_fkey"',
          'details': 'Key is not present in table "profiles".',
        }, 409);
      }
      return _json({'id': 'c2', 'name': 'Ma cave', 'owner_id': _moi, 'created_at': '2026-11-29T15:00:00Z'}, 201);
    }
    return _json([]);
  }

  Future<SupabaseClient> client() async {
    final c = SupabaseClient('https://test.supabase.co', 'cle',
        httpClient: MockClient(repondre), authOptions: const AuthClientOptions(autoRefreshToken: false));
    String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final exp = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
    final jeton = '${b64({'alg': 'none'})}.${b64({'sub': _moi, 'exp': exp})}.x';
    await c.auth.recoverSession(jsonEncode({
      'access_token': jeton, 'token_type': 'bearer', 'refresh_token': 'r', 'expires_in': 3600, 'expires_at': exp,
      'user': {
        'id': _moi, 'aud': 'authenticated', 'role': 'authenticated', 'email': 'axel@exemple.fr', 'is_anonymous': anonyme,
        'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-11-29T15:05:00Z',
      },
    }));
    return c;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(CompteComplet.oublier);

  test('la cave d\'Axel : refusée, le compte réparé, puis créée', () async {
    final s = _Serveur();
    final cave = await CellarRepository(await s.client()).createCellar(name: 'Ma cave');
    expect(cave.id, 'c2');
    expect(s.appels.where((a) => a == 'POST cellars'), hasLength(2), reason: 'un refus, puis une réussite');
    expect(s.appels, contains('POST assurer_mon_compte'));
  });

  test('sans la migration 082, l\'app écrit elle-même le profil', () async {
    final s = _Serveur(avecLe082: false);
    final cave = await CellarRepository(await s.client()).createCellar(name: 'Ma cave');
    expect(cave.id, 'c2');
    expect(s.appels, contains('POST profiles'));
  });

  test('un compte sain n\'est vérifié qu\'une fois', () async {
    final s = _Serveur(profil: true);
    final c = await s.client();
    expect((await CompteComplet.assurer(c)).enEtat, isTrue);
    expect((await CompteComplet.assurer(c)).enEtat, isTrue);
    expect(s.appels.where((a) => a.contains('assurer_mon_compte')), hasLength(1));
  });

  test('une session anonyme n\'est pas un compte : rien n\'est créé', () async {
    final s = _Serveur(anonyme: true);
    expect((await CompteComplet.assurer(await s.client())).enEtat, isFalse);
    expect(s.appels, isEmpty);
  });

  test('un refus d\'une autre nature n\'est pas rejoué', () async {
    final s = _Serveur(profil: true);
    final c = SupabaseClient('https://test.supabase.co', 'cle', httpClient: MockClient((r) async {
      s.appels.add('${r.method} ${r.url.path.split('/').last}');
      return http.Response(jsonEncode({'code': '42501', 'message': 'new row violates row-level security policy'}), 403,
          headers: {'content-type': 'application/json'}, request: r);
    }), authOptions: const AuthClientOptions(autoRefreshToken: false));
    await expectLater(CellarRepository(c).createCellar(name: 'x'), throwsA(isA<PostgrestException>()));
    expect(s.appels.where((a) => a == 'POST cellars'), hasLength(1));
  });

  test('le nom de départ : jamais un morceau d\'adresse', () {
    User u(Map<String, dynamic> m) => User(id: 'x', appMetadata: const {}, userMetadata: m, aud: 'a', createdAt: '2026-11-29T15:00:00Z', email: 'prenom.nom@hotmail.com');
    expect(CompteComplet.nomDeDepart(u({})), 'Amateur de Vin');
    expect(CompteComplet.nomDeDepart(u({'name': 'Marie Curie'})), 'Marie');
    expect(CompteComplet.nomDeDepart(u({'display_name': ' Paul '})), 'Paul');
  });
}
