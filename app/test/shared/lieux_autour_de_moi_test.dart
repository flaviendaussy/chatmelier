// Flavien, 24/10 : « tous les établissements autour de moi ». Photon d'abord (tous, triés par
// distance, en 0,3 s), Overpass en secours (52 échecs en deux mois), puis Nominatim.

import 'dart:convert';

import 'package:chatmelier/shared/services/nearby_places_service.dart';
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
  NearbyPlacesService service({Object? photon, int statutPhoton = 200, Object? overpass}) {
    appels.clear();
    http.Response r(Object? corps, [int s = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(corps)), s, headers: {'content-type': 'application/json; charset=utf-8'});
    return NearbyPlacesService(client: MockClient((req) async {
      appels.add(req.url.host);
      if (req.url.host == 'photon.komoot.io') {
        if (photon is String) return http.Response(photon, statutPhoton);
        return r(photon, statutPhoton);
      }
      if (req.url.host == 'overpass-api.de') return overpass == null ? http.Response('trop de monde', 400) : r(overpass);
      return r({'name': 'Dawson House', 'address': {'road': 'Joubert Street'}});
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
