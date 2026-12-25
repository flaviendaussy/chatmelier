import 'dart:convert';

import 'package:chatmelier/shared/utils/app_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Les journaux de diagnostic (T3, revue du 20/10) : chaque ligne arrivait deux ou trois
/// fois en production — un lot « expiré » au bout de 5 s était souvent arrivé quand même,
/// restait en file et repartait. Chaque ligne porte désormais son identifiant ; le serveur
/// refuse un doublon (clé primaire, 23505) et l'app le tient pour rangé.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Le serveur : la table, sa clé primaire, et ce qu'il répond.
  late Map<String, Map<String, dynamic>> table;
  late int appels;
  late bool rangeMaisRepondUneErreur;
  late bool coupure;

  http.Response repondre(http.Request req) {
    appels++;
    if (coupure) throw http.ClientException('Connection refused');
    final lignes = [for (final l in jsonDecode(req.body) as List) Map<String, dynamic>.from(l as Map)];
    for (final (tag, statut, code) in const [('REFUSE', 403, '42501'), ('EXPIRE', 401, 'PGRST303')]) {
      if (!lignes.any((l) => l['tag'] == tag)) continue;
      return http.Response(jsonEncode({'code': code, 'message': 'refus'}), statut, headers: {'content-type': 'application/json'}, request: req);
    }
    if (lignes.any((l) => table.containsKey(l['id']))) {
      // PostgREST : une violation d'unicité annule tout l'insert et répond 409.
      return http.Response(
        jsonEncode({'code': '23505', 'message': 'duplicate key value violates unique constraint "app_diagnostic_logs_pkey"'}),
        409,
        headers: {'content-type': 'application/json'},
        request: req,
      );
    }
    for (final l in lignes) {
      table[l['id'] as String] = l;
    }
    // L'envoi est arrivé, mais l'app ne l'a pas su (délai dépassé, réponse perdue).
    if (rangeMaisRepondUneErreur) return http.Response('', 504, request: req);
    return http.Response('', 201, request: req);
  }

  setUp(() {
    table = {};
    appels = 0;
    rangeMaisRepondUneErreur = false;
    coupure = false;
    AppLogger.clear();
    AppLogger.init(SupabaseClient(
      'https://test.supabase.co',
      'cle-publique-de-test',
      httpClient: MockClient((req) async => repondre(req)),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    ));
  });

  test('chaque ligne part avec son identifiant et la version du build', () async {
    AppLogger.info('ESSAI', 'un');
    AppLogger.info('ESSAI', 'deux');
    expect(await AppLogger.flushToServer(), 2);
    expect(table, hasLength(2));
    expect(table.keys.toSet(), AppLogger.logs.map((e) => e.id).toSet());
    expect(table.values.map((l) => l['app_version']).toSet(), {'dev-debug'},
        reason: 'un essai hors release ne se fait pas passer pour la version publiée');
    expect(AppLogger.pendingCount, 0);
  });

  test('une ligne porte ses données ; trop lourdes pour la base, elle part sans elles', () async {
    AppLogger.info('ESSAI', 'légère', donnees: {'extrait': 'x' * 18000});
    AppLogger.info('ESSAI', 'lourde', donnees: {'extrait': 'x' * 20000});
    AppLogger.info('ESSAI', 'sans');
    expect(await AppLogger.flushToServer(), 3);
    final parMessage = {for (final l in table.values) l['message']: l['metadata'] as Map};
    expect(parMessage['légère'], allOf(contains('utc_offset_min'), containsPair('extrait', 'x' * 18000)));
    expect(jsonEncode(parMessage['légère']).length, lessThan(20000), reason: 'au-delà, la base refuse la ligne, et toute la file avec elle');
    expect(parMessage['lourde']!.keys, ['utc_offset_min']);
    expect(parMessage['sans']!.keys, ['utc_offset_min']);
  });

  test('une ligne trop longue est coupée, un emoji coupé en deux ne la fait pas refuser', () async {
    AppLogger.error('ESSAI', 'x' * 9000, 'e' * 30000, StackTrace.fromString('pile'));
    AppLogger.info('ESSAI', '« ${'🍷'.substring(0, 1)} »\u0000');
    expect(await AppLogger.flushToServer(), 2);
    final [erreur, emoji] = table.values.toList();
    expect((erreur['message'] as String).length, 8000);
    expect((erreur['error_details'] as String).length, 20000, reason: 'la base refuse la ligne au-delà (074)');
    expect(emoji['message'], '« \uFFFD »');
  });

  test('une ligne que la base refuse ne retient pas les autres', () async {
    AppLogger.info('ESSAI', 'un');
    AppLogger.info('REFUSE', 'deux');
    AppLogger.info('ESSAI', 'trois');
    expect(await AppLogger.flushToServer(), 2);
    expect(table.values.map((l) => l['message']), ['un', 'trois']);
    expect(AppLogger.pendingCount, 0, reason: 'gardée, elle ferait refuser chaque lot jusqu\'à la fin de la séance');

    // Une session expirée n'est pas la faute de la ligne : tout attend.
    AppLogger.info('EXPIRE', 'quatre');
    expect(await AppLogger.flushToServer(), 0);
    expect(AppLogger.pendingCount, 1);
  });

  test('une déconnexion pendant l\'envoi ne perd aucune ligne', () async {
    String partie(Map<String, dynamic> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
    final fin = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
    late final SupabaseClient client;
    client = SupabaseClient(
      'https://test.supabase.co',
      'cle-publique-de-test',
      httpClient: MockClient((req) async {
        if (req.url.path.contains('/auth/')) return http.Response('', 204, request: req);
        // La personne se déconnecte pendant que le lot voyage : il porte un compte que le serveur ne reconnaît plus.
        if (client.auth.currentUser == null) return repondre(req);
        await client.auth.signOut(scope: SignOutScope.local);
        return http.Response(jsonEncode({'code': '42501', 'message': 'refus'}), 403, headers: {'content-type': 'application/json'}, request: req);
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await client.auth.recoverSession(jsonEncode({
      'access_token': '${partie({'alg': 'HS256', 'typ': 'JWT'})}.${partie({'sub': 'u1', 'exp': fin})}.signature',
      'refresh_token': 'essai',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': fin,
      'user': {'id': 'u1', 'aud': 'authenticated', 'created_at': '2026-12-25T00:00:00Z', 'app_metadata': <String, dynamic>{}, 'user_metadata': <String, dynamic>{}},
    }));
    expect(client.auth.currentUser?.id, 'u1');
    AppLogger.init(client);

    AppLogger.info('ESSAI', 'un');
    AppLogger.info('ESSAI', 'deux');
    expect(await AppLogger.flushToServer(), 2);
    expect(table.values.map((l) => (l['message'], l['user_id'])), [('un', null), ('deux', null)]);
    expect(AppLogger.pendingCount, 0);
  });

  test('un lot arrivé sans que l\'app le sache n\'est pas enregistré une seconde fois', () async {
    AppLogger.info('ESSAI', 'un');
    AppLogger.info('ESSAI', 'deux');
    rangeMaisRepondUneErreur = true;
    expect(await AppLogger.flushToServer(), 0);
    expect(AppLogger.pendingCount, 2, reason: 'l\'app croit l\'envoi perdu et garde les lignes');
    expect(table, hasLength(2), reason: 'elles sont pourtant arrivées');

    rangeMaisRepondUneErreur = false;
    AppLogger.info('ESSAI', 'trois');
    expect(await AppLogger.flushToServer(), 3);
    expect(table, hasLength(3), reason: 'trois lignes, aucune en double');
    expect(table.values.map((l) => l['message']), unorderedEquals(['un', 'deux', 'trois']));
    expect(AppLogger.pendingCount, 0, reason: 'les doublons refusés sont tenus pour rangés');
  });

  test('une coupure de réseau garde toute la file', () async {
    AppLogger.info('ESSAI', 'un');
    coupure = true;
    expect(await AppLogger.flushToServer(), 0);
    expect(AppLogger.pendingCount, 1);
    coupure = false;
    expect(await AppLogger.flushToServer(), 1);
    expect(table, hasLength(1));
  });

  test('le niveau debug reste sur l\'appareil', () async {
    AppLogger.debug('ESSAI', 'détail');
    expect(AppLogger.pendingCount, 0);
    expect(await AppLogger.flushToServer(), 0);
    expect(appels, 0);
  });
}
