import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// PostgREST en mémoire, pour les essais hors ligne : clés primaires, clés étrangères, filtres
/// `eq`, mille lignes au plus par demande, et les pannes qu'un vrai réseau fait subir.
class FauxServeur {
  final tables = <String, Map<String, Map<String, dynamic>>>{};

  /// Rien ne passe.
  bool coupe = false;

  /// L'écriture aboutit, mais sa réponse se perd (une fois par table citée).
  final reponsesPerdues = <String>[];

  /// Ces tables refusent toute écriture (un refus du serveur, pas une coupure).
  final refusees = <String>{};

  /// Appelé à chaque écriture, avant qu'elle n'aboutisse : pour agir « pendant » l'envoi.
  Future<void> Function(String methode, String table)? pendant;

  int ecritures = 0;
  int lectures = 0;

  /// Le `max_rows` du projet : au-delà, le serveur coupe sans le dire.
  static const lignesAuPlus = 1000;

  Map<String, Map<String, dynamic>> table(String nom) => tables.putIfAbsent(nom, () => {});

  static const _liens = {
    'bottles': {'cellar_id': 'cellars', 'wine_id': 'wines'},
    'tasting_log': {'wine_id': 'wines'},
  };

  Future<http.Response> repondre(http.Request req) async {
    final nom = req.url.path.replaceFirst('/rest/v1/', '');
    if (coupe) throw http.ClientException('Failed host lookup: test.supabase.co', req.url);
    if (req.method != 'GET' && pendant != null) await pendant!(req.method, nom);
    final r = _repondre(req, nom);
    if (req.method != 'GET' && r.statusCode < 300 && reponsesPerdues.remove(nom)) {
      throw http.ClientException('Connection closed before full header was received', req.url);
    }
    return http.Response.bytes(r.bodyBytes, r.statusCode, headers: r.headers, request: req);
  }

  http.Response _json(Object? corps, int statut) =>
      http.Response(jsonEncode(corps), statut, headers: {'content-type': 'application/json; charset=utf-8'});

  http.Response _refus(String code, String message, int statut) =>
      _json({'code': code, 'message': message, 'details': null, 'hint': null}, statut);

  Iterable<Map<String, dynamic>> _filtrer(http.Request req, String nom) {
    final eq = {
      for (final p in req.url.queryParameters.entries)
        if (p.value.startsWith('eq.')) p.key: p.value.substring(3),
    };
    return table(nom).values.where((l) => eq.entries.every((f) => '${l[f.key]}' == f.value));
  }

  Map<String, dynamic> _avecVin(String nom, Map<String, dynamic> l) =>
      nom == 'bottles' || nom == 'tasting_log' ? {...l, 'wines': table('wines')[l['wine_id']]} : l;

  http.Response _repondre(http.Request req, String nom) {
    final objet = (req.headers['accept'] ?? '').contains('vnd.pgrst.object');
    http.Response lignes(List<Map<String, dynamic>> l, int statut) {
      if (!objet) return _json(l, statut);
      return l.length == 1 ? _json(l.single, statut) : _refus('PGRST116', '${l.length} rows', 406);
    }

    if (req.method == 'GET') {
      lectures++;
      final de = int.parse(req.url.queryParameters['offset'] ?? '0');
      final combien = int.parse(req.url.queryParameters['limit'] ?? '$lignesAuPlus');
      return lignes([
        for (final l in _filtrer(req, nom).skip(de).take(combien < lignesAuPlus ? combien : lignesAuPlus)) _avecVin(nom, l),
      ], 200);
    }
    ecritures++;
    if (refusees.contains(nom)) return _refus('42501', 'new row violates row-level security policy', 403);
    if (nom.startsWith('rpc/')) return _refus('PGRST202', 'Could not find the function', 404);
    if (req.method == 'DELETE') {
      for (final l in _filtrer(req, nom).toList()) {
        table(nom).remove(l['id']);
      }
      return http.Response('', 204);
    }
    final corps = jsonDecode(req.body);
    if (req.method == 'PATCH') {
      final touchees = _filtrer(req, nom).toList();
      for (final l in touchees) {
        l.addAll(Map<String, dynamic>.from(corps as Map));
      }
      return http.Response('', 204);
    }
    final ligne = Map<String, dynamic>.from((corps is List ? corps.first : corps) as Map);
    for (final lien in (_liens[nom] ?? const <String, String>{}).entries) {
      if (!table(lien.value).containsKey(ligne[lien.key])) {
        return _refus('23503', 'insert or update on table "$nom" violates foreign key constraint "${nom}_${lien.key}_fkey"', 409);
      }
    }
    ligne['id'] ??= const Uuid().v4();
    final id = ligne['id'] as String;
    if (table(nom).containsKey(id)) return _refus('23505', 'duplicate key value violates unique constraint "${nom}_pkey"', 409);
    ligne['created_at'] ??= '2026-12-01T10:00:00Z';
    table(nom)[id] = ligne;
    return lignes([_avecVin(nom, ligne)], 201);
  }

  static const moi = '11111111-1111-4111-8111-111111111111';

  Future<SupabaseClient> client() async {
    final c = SupabaseClient('https://test.supabase.co', 'cle-publique-de-test',
        httpClient: MockClient(repondre), authOptions: const AuthClientOptions(autoRefreshToken: false));
    await c.auth.setInitialSession(jsonEncode({
      'access_token': 'jeton-de-test',
      'token_type': 'bearer',
      'user': {
        'id': moi,
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-09-01T00:00:00Z',
      },
    }));
    return c;
  }
}
