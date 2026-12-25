// Flavien, 24/10 : « tous les établissements autour de moi ». Photon d'abord (tous, triés par
// distance, en 0,3 s), Overpass en secours (52 échecs en deux mois), puis Nominatim.

import 'dart:convert';
import 'dart:io';

import 'package:chatmelier/shared/services/nearby_places_service.dart';
import 'package:chatmelier/shared/utils/app_logger.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/shared/widgets/tous_les_lieux_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _lat = 51.4608, _lon = -0.1668;

Map<String, dynamic> _photon(String nom, double dLat, {int id = 1, String type = 'N', String cle = 'amenity', String valeur = 'restaurant', String? rue}) => {
      'geometry': {'type': 'Point', 'coordinates': [_lon, _lat + dLat]},
      'properties': {'osm_type': type, 'osm_id': id, 'osm_key': cle, 'osm_value': valeur, 'name': nom, if (rue != null) 'street': rue, 'housenumber': '12'},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Langue.code = 'fr';
  });

  final appels = <String>[];
  final parties = <http.Request>[];
  NearbyPlacesService service({Object? photon, int statutPhoton = 200, Object? overpass, Object? nominatim}) {
    appels.clear();
    parties.clear();
    http.Response r(Object? corps, [int s = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(corps)), s, headers: {'content-type': 'application/json; charset=utf-8'});
    return NearbyPlacesService(client: MockClient((req) async {
      appels.add(req.url.host);
      parties.add(req);
      if (req.url.host == 'photon.komoot.io') {
        if (photon is Object? Function(List<String>)) return r(photon(req.url.queryParametersAll['osm_tag']!));
        if (photon is String) return http.Response(photon, statutPhoton);
        return r(photon, statutPhoton);
      }
      if (req.url.host == 'overpass-api.de') return overpass == null ? http.Response('trop de monde', 400) : r(overpass);
      return r(nominatim ?? {'name': 'Dawson House', 'address': {'road': 'Joubert Street'}});
    }));
  }

  Future<List<NearbyPlace>> autour(NearbyPlacesService s, {int max = 50}) => s.getNearbyPlaces(latitude: _lat, longitude: _lon, maxResults: max);

  test('Photon : tous les lieux, du plus proche au plus loin, avec leur identifiant OpenStreetMap', () async {
    final s = service(photon: {
      'features': [
        _photon('Vagabond', 0.0003, id: 7, type: 'W', cle: 'shop', valeur: 'wine', rue: 'Northcote Road'),
        _photon('Ploussard', 0.0001, id: 4),
        _photon('', 0.0002),
        for (var i = 0; i < 25; i++) _photon('Lieu $i', 0.0005 + i * 0.00005, id: 100 + i),
        {'n\'importe': 'quoi'},
      ],
    });
    final lieux = await autour(s);
    expect(appels, ['photon.komoot.io']);
    expect(lieux, hasLength(27));
    expect(lieux.map((l) => l.name).take(2), ['Ploussard', 'Vagabond']);
    expect(lieux[0].osmCle, 'node/4');
    expect(lieux[1].osmCle, 'way/7');
    expect(lieux[1].iconEmoji, '🍷', reason: 'un caviste');
    expect(lieux[1].address, '12 Northcote Road');
    expect(lieux[0].distanceMeters, closeTo(11, 3));
    for (var i = 1; i < lieux.length; i++) {
      expect(lieux[i].distanceMeters! >= lieux[i - 1].distanceMeters!, isTrue);
    }
  });

  test('Photon en panne : Overpass prend le relais, trié lui aussi', () async {
    final s = service(photon: 'erreur', statutPhoton: 503, overpass: {
      'elements': [
        {'type': 'node', 'id': 2, 'lat': _lat + 0.0009, 'lon': _lon, 'tags': {'name': 'Loin', 'amenity': 'bar'}},
        {'type': 'node', 'id': 1, 'lat': _lat + 0.0001, 'lon': _lon, 'tags': {'name': 'Près', 'amenity': 'restaurant'}},
      ],
    });
    final lieux = await autour(s);
    expect(appels, ['photon.komoot.io', 'overpass-api.de']);
    expect(lieux.map((l) => l.name), ['Près', 'Loin']);
  });

  test('une réponse illisible compte comme une panne ; tout en panne : l\'adresse, en suggestion', () async {
    final s = service(photon: '<html>', overpass: null);
    final lieux = await autour(s);
    expect(appels, ['photon.komoot.io', 'overpass-api.de', 'nominatim.openstreetmap.org']);
    expect(lieux.single.name, 'Dawson House');
    expect(lieux.single.distanceMeters, isNull, reason: 'une adresse n\'est pas un lieu sûr');
  });

  test('aucun établissement autour : pas d\'erreur, pas de repli inutile', () async {
    final lieux = await autour(service(photon: {'features': []}));
    expect(lieux, isEmpty);
    expect(appels, ['photon.komoot.io']);
  });

  // La page de confidentialité : « votre position, arrondie à une centaine de mètres » (25/12).
  test('la position exacte ne sort jamais : trois décimales pour Photon, Overpass et Nominatim', () async {
    final s = service(photon: 'erreur', statutPhoton: 503, overpass: null);
    await s.getNearbyPlaces(latitude: 51.4608437, longitude: -0.1668219);
    expect(parties.map((r) => r.url.host).toSet(), {'photon.komoot.io', 'overpass-api.de', 'nominatim.openstreetmap.org'});
    expect(parties.first.url.queryParameters, containsPair('lat', '51.461'));
    expect(parties.first.url.queryParameters, containsPair('lon', '-0.167'));
    for (final r in parties) {
      final parti = Uri.decodeFull('${r.url} ${r.body}').replaceAll('+', ' ');
      expect(parti, contains('51.461'), reason: r.url.host);
      expect(parti, isNot(contains('51.4608')), reason: r.url.host);
      expect(parti, isNot(contains('0.1668')), reason: r.url.host);
    }
  });

  test('les distances partent de la vraie position, et rien ne se montre au-delà de 400 m', () async {
    // Le point envoyé est (51.461, -0.167), à une vingtaine de mètres.
    final lieux = await autour(service(photon: {
      'features': [_photon('Ici', 0), _photon('Juste avant', 0.0035, id: 2), _photon('Trop loin', 0.0037, id: 3)],
    }));
    expect(lieux.map((l) => l.name), ['Ici', 'Juste avant']);
    expect(lieux.first.distanceMeters, closeTo(0, 0.5));
  });

  // Photon rend cinquante lieux au plus, comptés depuis le point arrondi : à Soho, cinq des douze plus proches manquaient.
  test('quartier très dense : une réponse pleine et trop courte se redemande en deux moitiés', () async {
    final foule = [for (var i = 0; i < 50; i++) _photon('Table $i', 0.0002 + i * 0.000005, id: 200 + i)];
    final s = service(photon: (List<String> tags) => {
          'features': tags.length > 6
              ? foule
              : tags.contains('amenity:bar')
                  ? [_photon('Le bar d\'ici', -0.0001, id: 9, valeur: 'bar')]
                  : [_photon('La table d\'ici', -0.0002, id: 8), foule.first],
        });
    final lieux = await autour(s, max: 80);
    expect(appels, List.filled(3, 'photon.komoot.io'));
    expect(lieux.map((l) => l.name).take(2), ['Le bar d\'ici', 'La table d\'ici']);
    expect(lieux, hasLength(52), reason: 'chaque lieu une seule fois');
    // Les deux moitiés redemandent tout ce que la première demandait.
    final demandes = parties.map((r) => r.url.queryParametersAll['osm_tag']!.toSet()).toList();
    expect(demandes[1].union(demandes[2]), demandes[0]);
    expect(demandes[1].intersection(demandes[2]), isEmpty);
  });

  test('une réponse pleine qui va assez loin ne se redemande pas', () async {
    final s = service(photon: {
      'features': [for (var i = 0; i < 50; i++) _photon('Lieu $i', i * 0.00004, id: 300 + i)],
    });
    expect(await autour(s), hasLength(50));
    expect(appels, ['photon.komoot.io']);
  });

  test('le repli sur une adresse : un établissement dit sa vraie distance, pas « 20 m »', () async {
    final lieux = await autour(service(photon: '<html>', nominatim: {
      'name': 'Le Vagabond', 'lat': '${_lat + 0.0009}', 'lon': '$_lon', 'address': {'amenity': 'Le Vagabond'},
    }));
    expect(lieux.single.distanceMeters, closeTo(100, 3), reason: 'au-delà de 80 m, il n\'est plus choisi d\'office');
    expect(lieux.single.latitude, closeTo(_lat + 0.0009, 1e-9));
  });

  test('le journal ne dit ni où l\'on est, ni chez qui', () async {
    AppLogger.clear();
    final s = NearbyPlacesService();
    await s.rememberPlace(name: 'Chez mes parents', latitude: 51.4608437, longitude: -0.1668219);
    await s.rememberPlace(name: 'Chez mes parents', latitude: 51.4608437, longitude: -0.1668219);
    final lignes = AppLogger.logs.where((l) => l.tag == 'NEARBY_PLACES').map((l) => l.message).toList();
    expect(lignes, hasLength(2));
    for (final l in lignes) {
      expect(l, isNot(contains('parents')));
      expect(l, isNot(contains('51.4')));
    }
  });

  test('aucune ligne de journal, nulle part, n\'écrit une position, un lieu, une cave ou un nom de réseau', () {
    final interdit = RegExp(
        r'\$\{?(latitude|longitude|lat|lon|pos|position|currentWifi|wifiSsid|ssid|occasion|lieuCle|lieuNom|cellarName|'
        r'(lieu|place|venue|restaurant|merchant)\.(nom|name|cle|address|city)|(cellar|cave)\.(nom|name))\b',
        caseSensitive: false);
    final fautes = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final t = f.readAsStringSync();
      for (final m in RegExp(r'AppLogger\.\w+\([^;]*;').allMatches(t)) {
        if (interdit.hasMatch(m[0]!)) fautes.add('${f.path} : ${m[0]!.split('\n').first}');
      }
    }
    expect(fautes, isEmpty);
  });

  testWidgets('la feuille : tous les lieux, une recherche sans accents, et un choix', (t) async {
    NearbyPlace? choisi;
    final lieux = [
      const NearbyPlace(id: '1', name: 'Café Boulud', type: 'cafe', distanceMeters: 12, address: '3 rue X'),
      const NearbyPlace(id: '2', name: 'Northcote Records', type: 'bar', distanceMeters: 45),
      for (var i = 0; i < 30; i++) NearbyPlace(id: 'l$i', name: 'Lieu $i', type: 'restaurant', distanceMeters: 100.0 + i),
    ];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(onPressed: () async => choisi = await TousLesLieuxSheet.choisir(c, lieux), child: const Text('tous')),
        ),
      ),
    ));
    await t.tap(find.text('tous'));
    await t.pumpAndSettle();
    expect(find.text('12 m · 3 rue X'), findsOneWidget);
    await t.enterText(find.byKey(const Key('tous_les_lieux_recherche')), 'cafe');
    await t.pump();
    expect(find.text('Northcote Records'), findsNothing);
    await t.tap(find.text('Café Boulud'));
    await t.pumpAndSettle();
    expect(choisi?.id, '1');
  });
}
