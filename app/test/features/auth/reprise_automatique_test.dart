// Lot 1.1 (audit, 01/12) : un invité qui se crée un compte retrouve sa soirée. Google, Apple et le
// formulaire ouvraient un compte à côté de son compte anonyme, et tout y restait.

import 'dart:convert';

import 'package:chatmelier/features/auth/data/auth_repository.dart';
import 'package:chatmelier/features/auth/data/reprise_automatique.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<(String, Map<String, dynamic>)> appels;
  Object? reponseDeReprise;
  var emailPris = false;

  Future<SupabaseClient> client({required String id, required bool anonyme}) async {
    final c = SupabaseClient('https://test.supabase.co', 'cle', authOptions: const AuthClientOptions(autoRefreshToken: false, authFlowType: AuthFlowType.implicit),
        httpClient: MockClient((r) async {
      final chemin = r.url.path.replaceFirst('/rest/v1/', '').replaceFirst('/auth/v1/', 'auth/');
      final lu = r.body.isEmpty ? null : jsonDecode(r.body);
      final corps = lu is Map ? Map<String, dynamic>.from(lu) : <String, dynamic>{};
      appels.add((chemin, corps));
      http.Response j(Object? o, [int s = 200]) => http.Response.bytes(utf8.encode(jsonEncode(o)), s,
          headers: {'content-type': 'application/json'}, request: r);
      if (chemin == 'rpc/creer_code_de_reprise') return j('ABCD-2345');
      if (chemin == 'rpc/reprendre_avec_code') return j(reponseDeReprise);
      if (chemin == 'auth/user' && emailPris) return j({'code': 422, 'error_code': 'email_exists', 'msg': 'déjà prise'}, 422);
      return j({'id': id, 'aud': 'authenticated', 'created_at': '2026-12-01T00:00:00Z', 'app_metadata': {}, 'user_metadata': {}});
    }));
    await c.auth.setInitialSession(jsonEncode({
      'access_token': 'jeton',
      'token_type': 'bearer',
      'user': {
        'id': id, 'aud': 'authenticated', 'is_anonymous': anonyme,
        'app_metadata': <String, dynamic>{}, 'user_metadata': <String, dynamic>{}, 'created_at': '2026-12-01T00:00:00Z',
      },
    }));
    appels.clear();
    return c;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appels = [];
    emailPris = false;
    reponseDeReprise = {'degustations': 2, 'messages': 0, 'tables': 1, 'palais': false};
  });

  Iterable<String> chemins() => appels.map((a) => a.$1);

  test('la soirée suit le compte qu\'il ouvre, une seule fois', () async {
    await RepriseAutomatique.preparer(await client(id: 'invite', anonyme: true));
    final compte = await client(id: 'compte', anonyme: false);
    expect(await RepriseAutomatique.finir(compte), isTrue);
    expect(appels.single.$1, 'rpc/reprendre_avec_code');
    expect(appels.single.$2['p_code'], 'ABCD-2345');
    expect(await RepriseAutomatique.finir(compte), isFalse);
    expect(appels, hasLength(1));
  });

  test('un compte nommé ne demande pas de code', () async {
    await RepriseAutomatique.preparer(await client(id: 'compte', anonyme: false));
    expect(appels, isEmpty);
  });

  test('converti sur place (même identifiant) : rien à reprendre', () async {
    await RepriseAutomatique.preparer(await client(id: 'invite', anonyme: true));
    expect(await RepriseAutomatique.finir(await client(id: 'invite', anonyme: false)), isFalse);
    expect(appels, isEmpty);
  });

  test('encore invité : on attend', () async {
    final invite = await client(id: 'invite', anonyme: true);
    await RepriseAutomatique.preparer(invite);
    expect(await RepriseAutomatique.finir(invite), isFalse);
    expect(await RepriseAutomatique.finir(await client(id: 'compte', anonyme: false)), isTrue);
  });

  test('le compte a déjà son histoire : le serveur refuse, on n\'insiste pas', () async {
    reponseDeReprise = {'erreur': 'compte_deja_utilise'};
    await RepriseAutomatique.preparer(await client(id: 'invite', anonyme: true));
    final compte = await client(id: 'compte', anonyme: false);
    expect(await RepriseAutomatique.finir(compte), isFalse);
    expect(await RepriseAutomatique.finir(compte), isFalse);
    expect(appels, hasLength(1));
  });

  test('l\'e-mail : l\'invité garde son compte ; adresse déjà prise, connexion ordinaire et soirée qui suit', () async {
    await AuthRepository(await client(id: 'invite', anonyme: true)).envoyerLeLien('caro@x.fr');
    expect(chemins(), ['auth/user']);

    emailPris = true;
    await AuthRepository(await client(id: 'invite', anonyme: true)).envoyerLeLien('caro@x.fr');
    expect(chemins(), ['auth/user', 'rpc/creer_code_de_reprise', 'auth/otp']);

    await AuthRepository(await client(id: 'compte', anonyme: false)).envoyerLeLien('caro@x.fr');
    expect(chemins(), ['auth/otp']);
  });

  test('le formulaire d\'inscription prépare aussi la reprise', () async {
    try {
      await AuthRepository(await client(id: 'invite', anonyme: true)).signUp('caro@x.fr', 'un-long-mot', 'Caro');
    } catch (_) {}
    expect(chemins().first, 'rpc/creer_code_de_reprise');
    expect(chemins(), contains('auth/signup'));
  });
}
