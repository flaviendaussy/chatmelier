import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../utils/app_logger.dart';
import '../utils/langue.dart';
import 'cellar_location_service.dart';

/// A location place (restaurant, bar, or user's custom location like "Chez Dimitri").
class NearbyPlace {
  final String id;
  final String name;
  final String type; // 'restaurant', 'bar', 'bistro', 'pub', 'cafe', 'wine_bar', 'caviste', 'custom', 'friend', 'home'
  final double? distanceMeters;
  final bool isCustom;
  final double? latitude;
  final double? longitude;
  final String? address;

  /// L'identifiant OpenStreetMap (« node/123 », « way/456 ») d'un lieu trouvé par
  /// Overpass : stable d'une personne à l'autre, il sert de clé à la carte du lieu (K6).
  final String? osmCle;

  const NearbyPlace({
    required this.id,
    required this.name,
    required this.type,
    this.distanceMeters,
    this.isCustom = false,
    this.latitude,
    this.longitude,
    this.address,
    this.osmCle,
  });

  String get iconEmoji {
    if (isCustom) return '⭐';
    switch (type.toLowerCase()) {
      case 'bar':
      case 'pub':
        return '🍺';
      case 'wine_bar':
      case 'caviste':
        return '🍷';
      case 'cafe':
        return '☕';
      case 'bistro':
      case 'restaurant':
      default:
        return '🍽️';
    }
  }

  String get displayLabel {
    if (distanceMeters != null) {
      final distStr = distanceMeters! < 1000
          ? '${distanceMeters!.round()} m'
          : '${aUneDecimale(distanceMeters! / 1000)} km';
      return '$iconEmoji $name ($distStr)';
    }
    return '$iconEmoji $name';
  }
}

/// A custom place memorized by the user (e.g. "Chez Dimitri", "Chez mes parents").
class CustomPlace {
  final String id;
  final String name;
  final double latitude;
  final double longitude;
  final double radiusMeters;
  final int visitCount;
  final DateTime createdAt;
  final DateTime lastVisitedAt;

  const CustomPlace({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.radiusMeters = 250.0,
    this.visitCount = 1,
    required this.createdAt,
    required this.lastVisitedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'latitude': latitude,
        'longitude': longitude,
        'radiusMeters': radiusMeters,
        'visitCount': visitCount,
        'createdAt': createdAt.toIso8601String(),
        'lastVisitedAt': lastVisitedAt.toIso8601String(),
      };

  factory CustomPlace.fromJson(Map<String, dynamic> json) => CustomPlace(
        id: json['id'] as String,
        name: json['name'] as String,
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
        radiusMeters: (json['radiusMeters'] as num?)?.toDouble() ?? 250.0,
        visitCount: (json['visitCount'] as int?) ?? 1,
        createdAt: DateTime.parse(json['createdAt'] as String),
        lastVisitedAt: DateTime.parse(json['lastVisitedAt'] as String),
      );

  CustomPlace copyWith({
    String? name,
    int? visitCount,
    DateTime? lastVisitedAt,
    double? radiusMeters,
  }) =>
      CustomPlace(
        id: id,
        name: name ?? this.name,
        latitude: latitude,
        longitude: longitude,
        radiusMeters: radiusMeters ?? this.radiusMeters,
        visitCount: visitCount ?? this.visitCount,
        createdAt: createdAt,
        lastVisitedAt: lastVisitedAt ?? this.lastVisitedAt,
      );
}

final nearbyPlacesServiceProvider = Provider<NearbyPlacesService>((ref) {
  return NearbyPlacesService();
});

class NearbyPlacesService {
  static const String _customPlacesKey = 'chatmelier_custom_places_v1';
  static const String _userAgent = 'ChatmelierApp/1.16 (+https://chatmelier.github.io)';

  final http.Client _http;

  NearbyPlacesService({http.Client? client}) : _http = client ?? http.Client();

  // =========================================================================
  // 1. CUSTOM PLACES MANAGEMENT (Chez Dimitri, etc.)
  // =========================================================================

  Future<List<CustomPlace>> getCustomPlaces() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customPlacesKey);
      if (raw != null && raw.isNotEmpty) {
        final List<dynamic> list = jsonDecode(raw);
        return list.map((e) => CustomPlace.fromJson(e as Map<String, dynamic>)).toList();
      }
    } catch (e) {
      AppLogger.warning('NEARBY_PLACES', 'Error loading custom places: $e');
    }
    return [];
  }

  Future<void> saveCustomPlaces(List<CustomPlace> places) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = jsonEncode(places.map((p) => p.toJson()).toList());
      await prefs.setString(_customPlacesKey, jsonStr);
    } catch (e) {
      AppLogger.error('NEARBY_PLACES', 'Error saving custom places', e);
    }
  }

  /// Save or update a custom place associated with GPS coordinates.
  Future<CustomPlace> rememberPlace({
    required String name,
    required double latitude,
    required double longitude,
    double radiusMeters = 250.0,
  }) async {
    final places = await getCustomPlaces();
    final cleanName = name.trim();

    // Check if an existing place matches nearby (within radius) or has the exact same name
    final existingIdx = places.indexWhere((p) {
      final dist = CellarLocationService.calculateDistanceMeters(
        latitude,
        longitude,
        p.latitude,
        p.longitude,
      );
      return dist <= radiusMeters || p.name.toLowerCase() == cleanName.toLowerCase();
    });

    final now = DateTime.now();
    if (existingIdx != -1) {
      final existing = places[existingIdx];
      final updated = existing.copyWith(
        name: cleanName,
        visitCount: existing.visitCount + 1,
        lastVisitedAt: now,
      );
      places[existingIdx] = updated;
      await saveCustomPlaces(places);
      // Ni le nom ni la position : « Chez mes parents » n'a rien à faire dans le journal (25/12).
      AppLogger.info('NEARBY_PLACES', 'Lieu personnel revu (${updated.visitCount} visites)');
      return updated;
    } else {
      final newPlace = CustomPlace(
        id: const Uuid().v4(),
        name: cleanName,
        latitude: latitude,
        longitude: longitude,
        radiusMeters: radiusMeters,
        visitCount: 1,
        createdAt: now,
        lastVisitedAt: now,
      );
      places.add(newPlace);
      await saveCustomPlaces(places);
      AppLogger.info('NEARBY_PLACES', 'Lieu personnel mémorisé');
      return newPlace;
    }
  }

  // =========================================================================
  // 2. NEARBY PLACES DISCOVERY (Custom Places + Overpass API + Nominatim)
  // =========================================================================

  /// Search for nearby places (Custom places first, then restaurants/bars around the user).
  Future<List<NearbyPlace>> getNearbyPlaces({
    double? latitude,
    double? longitude,
    int maxResults = 12,
  }) async {
    double? lat = latitude;
    double? lon = longitude;

    if (lat == null || lon == null) {
      final pos = await CellarLocationService.getCurrentPosition();
      if (pos != null) {
        lat = pos.latitude;
        lon = pos.longitude;
      }
    }

    if (lat == null || lon == null) {
      // Fallback: return any frequently visited custom places
      final customPlaces = await getCustomPlaces();
      customPlaces.sort((a, b) => b.visitCount.compareTo(a.visitCount));
      return customPlaces
          .take(5)
          .map((c) => NearbyPlace(
                id: c.id,
                name: c.name,
                type: 'custom',
                isCustom: true,
                latitude: c.latitude,
                longitude: c.longitude,
              ))
          .toList();
    }

    final List<NearbyPlace> results = [];
    final Set<String> seenNames = {};

    // A. Check Custom Saved Places matching proximity
    final customPlaces = await getCustomPlaces();
    for (final c in customPlaces) {
      final dist = CellarLocationService.calculateDistanceMeters(lat, lon, c.latitude, c.longitude);
      if (dist <= c.radiusMeters * 1.5) {
        seenNames.add(c.name.toLowerCase());
        results.add(NearbyPlace(
          id: c.id,
          name: c.name,
          type: 'custom',
          isCustom: true,
          distanceMeters: dist,
          latitude: c.latitude,
          longitude: c.longitude,
        ));
      }
    }

    // Sort custom places by distance
    results.sort((a, b) => (a.distanceMeters ?? 0).compareTo(b.distanceMeters ?? 0));

    // B. Les restaurants, bars et cavistes d'alentour (OpenStreetMap). Photon d'abord : mesuré le
    // 30/11 à Northcote Road, il rend en 0,3 s tous les lieux, triés par distance ; Overpass, lui,
    // a échoué 52 fois en deux mois, et n'en rend que vingt, dans le désordre (Flavien, 24/10 :
    // « tous les établissements autour de moi »). Il reste en secours, puis Nominatim.
    try {
      List<NearbyPlace> osmPlaces;
      try {
        osmPlaces = await _fetchPhotonNearby(lat, lon);
      } catch (e) {
        AppLogger.info('NEARBY_PLACES', 'Photon indisponible ($e), Overpass en secours');
        osmPlaces = await _fetchOsmNearby(lat, lon);
      }
      osmPlaces.sort((a, b) => (a.distanceMeters ?? 9999).compareTo(b.distanceMeters ?? 9999));
      for (final place in osmPlaces) {
        if ((place.distanceMeters ?? 0) > _rayon) continue;
        if (!seenNames.contains(place.name.toLowerCase())) {
          seenNames.add(place.name.toLowerCase());
          results.add(place);
        }
      }
    } catch (e) {
      AppLogger.info('NEARBY_PLACES', 'Overpass indisponible, repli Nominatim : $e');
      try {
        final fallbackPlaces = await _fetchNominatimNearby(lat, lon);
        for (final place in fallbackPlaces) {
          if (!seenNames.contains(place.name.toLowerCase())) {
            seenNames.add(place.name.toLowerCase());
            results.add(place);
          }
        }
      } catch (e2) {
        AppLogger.warning('NEARBY_PLACES', 'Nominatim fallback also failed: $e2');
      }
    }

    // Sort POIs (custom first, then by ascending distance)
    results.sort((a, b) {
      if (a.isCustom && !b.isCustom) return -1;
      if (!a.isCustom && b.isCustom) return 1;
      return (a.distanceMeters ?? 9999).compareTo(b.distanceMeters ?? 9999);
    });

    return results.take(maxResults).toList();
  }

  /// Ce qui part chez Photon ou OpenStreetMap : la position arrondie à trois décimales, une centaine de mètres. La page de
  /// confidentialité le dit (25/12). Les distances se calculent ensuite ici, depuis la vraie position.
  static String positionEnvoyee(double degres) => degres.toStringAsFixed(3);

  /// On montre les lieux à moins de 400 m de la personne ; on en demande 480 autour du point arrondi, qui peut être 80 m
  /// plus loin.
  static const _rayon = 400.0;
  static const _rayonDemande = 480;

  /// Ce qui peut servir du vin, dans les étiquettes d'OpenStreetMap.
  static const _tables = [
    'amenity:restaurant', 'amenity:cafe', 'amenity:bistro', 'amenity:fast_food', 'amenity:food_court',
  ];
  static const _bars = [
    'amenity:bar', 'amenity:pub', 'amenity:biergarten', 'amenity:nightclub', 'shop:wine', 'shop:alcohol',
  ];

  /// Photon rend cinquante lieux au plus, comptés depuis le point arrondi. Dans un quartier très dense, les plus proches de
  /// la personne pouvaient manquer (Soho, mesuré le 25/12 : cinq des douze premiers) : quand on n'est pas sûr de les avoir
  /// tous à soixante mètres d'elle, on redemande en deux moitiés.
  Future<List<NearbyPlace>> _fetchPhotonNearby(double lat, double lon) async {
    final tout = await _demanderAPhoton(lat, lon, [..._tables, ..._bars]);
    final decalage = CellarLocationService.calculateDistanceMeters(
        lat, lon, double.parse(positionEnvoyee(lat)), double.parse(positionEnvoyee(lon)));
    if (tout.jusquOu == null || tout.jusquOu! - decalage >= 60) return tout.lieux;
    try {
      final moities = await Future.wait([_demanderAPhoton(lat, lon, _tables), _demanderAPhoton(lat, lon, _bars)]);
      final vus = <String>{};
      return [
        for (final l in [...tout.lieux, for (final m in moities) ...m.lieux])
          if (vus.add(l.osmCle ?? l.id)) l,
      ];
    } catch (_) {
      return tout.lieux;
    }
  }

  static const _maxPhoton = 50;

  /// Une demande à Photon (komoot), un index d'OpenStreetMap. `jusquOu` : la réponse est pleine, et n'est complète que
  /// jusqu'à cette distance du point arrondi ; nul quand tout y est.
  Future<({List<NearbyPlace> lieux, double? jusquOu})> _demanderAPhoton(double lat, double lon, List<String> etiquettes) async {
    final uri = Uri.https('photon.komoot.io', '/reverse', {
      'lat': positionEnvoyee(lat),
      'lon': positionEnvoyee(lon),
      'radius': '${_rayonDemande / 1000}',
      'limit': '$_maxPhoton',
      'distance_sort': 'true',
      'osm_tag': etiquettes,
    });
    final response = await _http.get(uri, headers: {'User-Agent': _userAgent}).timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) throw Exception('Photon : ${response.statusCode}');
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    final lieux = data is Map ? data['features'] : null;
    if (lieux is! List) throw Exception('Photon : réponse illisible');

    const types = {'N': 'node', 'W': 'way', 'R': 'relation'};
    final list = <NearbyPlace>[];
    double? leDernier;
    for (final f in lieux) {
      final p = f is Map ? f['properties'] : null;
      final nom = p is Map ? '${p['name'] ?? ''}'.trim() : '';
      if (p is! Map || nom.isEmpty) continue;
      final xy = f['geometry'] is Map ? f['geometry']['coordinates'] : null;
      final x = xy is List && xy.length >= 2 && xy[0] is num && xy[1] is num
          ? (lat: (xy[1] as num).toDouble(), lon: (xy[0] as num).toDouble())
          : null;
      if (x != null) {
        leDernier = CellarLocationService.calculateDistanceMeters(
            double.parse(positionEnvoyee(lat)), double.parse(positionEnvoyee(lon)), x.lat, x.lon);
      }
      final rue = p['street']?.toString();
      final numero = p['housenumber']?.toString();
      final type = types[p['osm_type']];
      list.add(NearbyPlace(
        id: '${p['osm_id'] ?? const Uuid().v4()}',
        name: nom,
        // Un magasin (caviste, rayon alcools) n'est pas un bar à vin : la consultation le propose (07/12).
        type: p['osm_key'] == 'shop' ? 'caviste' : '${p['osm_value'] ?? 'restaurant'}',
        distanceMeters: x == null ? null : CellarLocationService.calculateDistanceMeters(lat, lon, x.lat, x.lon),
        latitude: x?.lat,
        longitude: x?.lon,
        address: rue != null && numero != null ? '$numero $rue' : rue,
        osmCle: type != null && p['osm_id'] != null ? '$type/${p['osm_id']}' : null,
      ));
    }
    return (lieux: list, jusquOu: lieux.length >= _maxPhoton ? leDernier : null);
  }

  /// Les restaurants et les bars d'alentour, par Overpass (OpenStreetMap). Il les rend dans le désordre : on en demande
  /// assez pour que les plus proches y soient.
  Future<List<NearbyPlace>> _fetchOsmNearby(double lat, double lon) async {
    final autour = '(around:$_rayonDemande,${positionEnvoyee(lat)},${positionEnvoyee(lon)})';
    const quoi = '["amenity"~"restaurant|bar|pub|bistro|cafe"]';
    final query = '[out:json][timeout:7];(node$quoi$autour;way$quoi$autour;);out center 200;';

    // Le serveur public répond souvent en 5 à 8 s, ou 504 quand il est chargé (mesuré le
    // 08/10) : à 4 s, la plupart des recherches tombaient sur le repli, qui ne trouve qu'une
    // adresse. Un second essai, une seconde plus tard, sur 429 ou 504.
    final uri = Uri.parse('https://overpass-api.de/api/interpreter');
    Future<http.Response> demander() => _http
        .post(
          uri,
          headers: {'User-Agent': _userAgent, 'Content-Type': 'application/x-www-form-urlencoded'},
          body: {'data': query},
        )
        .timeout(const Duration(seconds: 8));
    var response = await demander();
    if (response.statusCode == 429 || response.statusCode == 504) {
      await Future<void>.delayed(const Duration(seconds: 1));
      response = await demander();
    }

    if (response.statusCode != 200) {
      throw Exception('Overpass API returned status ${response.statusCode}');
    }

    final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final elements = data['elements'] as List<dynamic>? ?? [];

    final List<NearbyPlace> list = [];
    for (final elem in elements) {
      final tags = elem['tags'] as Map<String, dynamic>? ?? {};
      final name = tags['name'] as String?;
      if (name == null || name.trim().isEmpty) continue;

      double? elemLat = (elem['lat'] as num?)?.toDouble();
      double? elemLon = (elem['lon'] as num?)?.toDouble();

      if (elemLat == null || elemLon == null) {
        final center = elem['center'] as Map<String, dynamic>?;
        if (center != null) {
          elemLat = (center['lat'] as num?)?.toDouble();
          elemLon = (center['lon'] as num?)?.toDouble();
        }
      }

      double? dist;
      if (elemLat != null && elemLon != null) {
        dist = CellarLocationService.calculateDistanceMeters(lat, lon, elemLat, elemLon);
      }

      final amenity = tags['amenity']?.toString() ?? 'restaurant';
      final street = tags['addr:street']?.toString();
      final housenumber = tags['addr:housenumber']?.toString();
      final address = (housenumber != null && street != null) ? '$housenumber $street' : street;

      list.add(NearbyPlace(
        id: elem['id']?.toString() ?? const Uuid().v4(),
        name: name.trim(),
        type: amenity,
        distanceMeters: dist,
        isCustom: false,
        latitude: elemLat,
        longitude: elemLon,
        address: address,
        osmCle: elem['type'] != null && elem['id'] != null ? '${elem['type']}/${elem['id']}' : null,
      ));
    }

    return list;
  }

  /// Fallback reverse geocoding via Nominatim
  Future<List<NearbyPlace>> _fetchNominatimNearby(double lat, double lon) async {
    final uri = Uri.parse(
      'https://nominatim.openstreetmap.org/reverse?format=json&lat=${positionEnvoyee(lat)}&lon=${positionEnvoyee(lon)}&zoom=18&addressdetails=1',
    );

    final response = await _http.get(
      uri,
      headers: {'User-Agent': _userAgent},
    ).timeout(const Duration(seconds: 4));

    if (response.statusCode != 200) return [];

    final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final name = data['name'] as String?;
    final address = data['address'] as Map<String, dynamic>? ?? {};
    final amenity = address['amenity'] as String? ?? address['restaurant'] as String? ?? address['bar'] as String?;

    final placeName = name ?? amenity ?? address['road'] as String?;
    if (placeName != null && placeName.isNotEmpty) {
      // Sans établissement, c'est le nom du bâtiment ou de la rue : une suggestion, pas un
      // lieu sûr. Présélectionné puis mémorisé, il donnait « Dawson House » à tous les verres
      // du Vagabond (22/10). Un établissement, lui, dit sa vraie distance : la recherche part
      // d'un point arrondi, il n'est plus forcément sous nos pieds.
      final la = double.tryParse('${data['lat']}'), lo = double.tryParse('${data['lon']}');
      final trouve = amenity != null && la != null && lo != null;
      return [
        NearbyPlace(
          id: const Uuid().v4(),
          name: placeName,
          type: amenity != null ? 'restaurant' : 'adresse',
          distanceMeters: trouve ? CellarLocationService.calculateDistanceMeters(lat, lon, la, lo) : null,
          isCustom: false,
          latitude: trouve ? la : lat,
          longitude: trouve ? lo : lon,
        ),
      ];
    }

    return [];
  }
}
