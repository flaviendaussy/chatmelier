import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../utils/app_logger.dart';

/// Le client de l'app vers Supabase, qui rejoue une fois une requête refusée parce que le jeton est
/// « émis dans le futur » (PGRST303).
///
/// L'horloge qui signe le jeton avance parfois d'une seconde sur celle qui le lit. Quarante-huit
/// refus depuis septembre : à ces moments-là, la liste d'amis et la cloche étaient vides, sans un mot.
/// Une seconde et demie plus tard, la même requête passe.
class ClientQuiRejoue extends http.BaseClient {
  final http.Client _interne;
  final Duration attente;

  ClientQuiRejoue({http.Client? interne, this.attente = const Duration(milliseconds: 1500)}) : _interne = interne ?? http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Seules les requêtes simples se rejouent (une photo envoyée en flux, non).
    final copie = request is http.Request && request.url.path.startsWith('/rest/v1/') ? _copier(request) : null;
    final reponse = await _interne.send(request);
    if (copie == null || reponse.statusCode != 401) return reponse;

    final octets = await reponse.stream.toBytes();
    if (!utf8.decode(octets, allowMalformed: true).contains('PGRST303')) {
      return http.StreamedResponse(Stream.value(octets), reponse.statusCode,
          contentLength: octets.length, request: reponse.request, headers: reponse.headers, isRedirect: reponse.isRedirect,
          persistentConnection: reponse.persistentConnection, reasonPhrase: reponse.reasonPhrase);
    }
    AppLogger.info('RESEAU', 'Jeton « émis dans le futur » : la requête est rejouée');
    await Future<void>.delayed(attente);
    return _interne.send(copie);
  }

  static http.Request _copier(http.Request r) => http.Request(r.method, r.url)
    ..headers.addAll(r.headers)
    ..bodyBytes = r.bodyBytes
    ..followRedirects = r.followRedirects
    ..maxRedirects = r.maxRedirects
    ..persistentConnection = r.persistentConnection;

  @override
  void close() => _interne.close();
}
