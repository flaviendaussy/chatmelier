// Revue du 30/11 : chaque appareil renvoyait son palais au serveur à chaque lancement, même
// périmé. Le 29/10, l'émulateur a remplacé pendant trois heures le palais de Flavien.

import 'dart:convert';

import 'package:chatmelier/features/auth/data/palais_distant.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _moi = '11111111-1111-4111-8111-111111111111';

String profils(int n) => jsonEncode([
      {'id': 'p', 'is_primary': true, 'questionnaires_completed': n, 'axis_observations': <String, int>{}},
    ]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, dynamic>? auServeur;
  var envois = 0;

  Future<void> brancher() async {
    final client = SupabaseClient('https://t.supabase.co', 'c',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((req) async {
          http.Response r(Object? corps, [int code = 200]) =>
              http.Response(jsonEncode(corps), code, headers: {'content-type': 'application/json; charset=utf-8'}, request: req);
          if (!req.url.path.endsWith('/palais_utilisateur')) return r([]);
          if (req.method == 'GET') return r(auServeur == null ? [] : [auServeur]);
          final corps = jsonDecode(req.body);
          auServeur = Map<String, dynamic>.from((corps is List ? corps.first : corps) as Map);
          envois++;
          return r(null, 201);
        }));
    await client.auth.setInitialSession(jsonEncode({
      'access_token': 'jeton', 'token_type': 'bearer',
      'user': {'id': _moi, 'aud': 'authenticated', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-09-01T00:00:00Z'},
    }));
    PalaisDistant.clientDEssai = client;
  }

  Future<SharedPreferences> telephone(Map<String, Object> contenu) async {
    SharedPreferences.setMockInitialValues(contenu);
    return SharedPreferences.getInstance();
  }

  setUp(() {
    auServeur = null;
    envois = 0;
  });
  tearDown(() => PalaisDistant.clientDEssai = null);

  test('au lancement, un palais déjà au serveur n\'y retourne pas', () async {
    await brancher();
    auServeur = {'user_id': _moi, 'maj_le': '2026-11-30T20:00:00+00:00', 'profils': jsonDecode(profils(35))};
    // L'émulateur, resté sur un vieux palais (la 88 ne gardait pas d'empreinte).
    await telephone({'chatmelier_taste_profiles_v2': profils(20), PalaisDistant.cleProprietaire: _moi});
    expect(await PalaisDistant.envoyerAuLancement(), isFalse);
    expect(await PalaisDistant.envoyerAuLancement(), isTrue, reason: 'déjà au serveur : rien à faire');
    expect(envois, 0);
    expect(PalaisDistant.richesse(jsonEncode(auServeur!['profils'])), 35);
  });

  test('un palais qui a changé part, une seule fois', () async {
    await brancher();
    final prefs = await telephone({'chatmelier_taste_profiles_v2': profils(3)});
    expect(await PalaisDistant.envoyer(), isTrue);
    expect(await PalaisDistant.envoyer(), isTrue);
    expect(envois, 1);
    await prefs.setString('chatmelier_taste_profiles_v2', profils(4));
    expect(await PalaisDistant.envoyer(), isTrue);
    expect(envois, 2);
  });

  test('un vieux palais modifié n\'écrase pas un palais plus riche écrit depuis : il le reprend', () async {
    await brancher();
    auServeur = {'user_id': _moi, 'maj_le': '2026-11-30T20:00:00+00:00', 'profils': jsonDecode(profils(35))};
    final prefs = await telephone({
      'chatmelier_taste_profiles_v2': profils(20),
      PalaisDistant.cleProprietaire: _moi,
      PalaisDistant.cleEmpreinte: 'une-autre',
      PalaisDistant.cleMajLe: DateTime.utc(2026, 9, 30).millisecondsSinceEpoch,
    });
    expect(await PalaisDistant.envoyer(), isFalse);
    expect(envois, 0);
    expect(PalaisDistant.richesse(prefs.getString('chatmelier_taste_profiles_v2')), 35);
    expect(prefs.getString(PalaisDistant.cleSauvegarde), contains('questionnaires_completed'), reason: 'l\'ancien est gardé de côté');
  });

  test('le plus riche, lui, remplace le serveur même si un autre appareil y a écrit', () async {
    await brancher();
    auServeur = {'user_id': _moi, 'maj_le': '2026-11-30T20:00:00+00:00', 'profils': jsonDecode(profils(20))};
    await telephone({
      'chatmelier_taste_profiles_v2': profils(36),
      PalaisDistant.cleProprietaire: _moi,
      PalaisDistant.cleEmpreinte: 'une-autre',
      PalaisDistant.cleMajLe: DateTime.utc(2026, 9, 30).millisecondsSinceEpoch,
    });
    expect(await PalaisDistant.envoyer(), isTrue);
    expect(PalaisDistant.richesse(jsonEncode(auServeur!['profils'])), 36);
  });

  test('le palais d\'un autre compte ne part jamais', () async {
    await brancher();
    await telephone({'chatmelier_taste_profiles_v2': profils(9), PalaisDistant.cleProprietaire: 'un-autre'});
    expect(await PalaisDistant.envoyer(), isFalse);
    expect(await PalaisDistant.envoyerAuLancement(), isFalse);
    expect(envois, 0);
  });
}
