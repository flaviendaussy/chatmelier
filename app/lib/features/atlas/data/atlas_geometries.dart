import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';

import '../../../shared/utils/sans_accents.dart';
import '../domain/atlas_models.dart';
import '../domain/atlas_projection.dart';

/// Géométries vectorielles pré-projetées en Equal Earth, chargées une fois par session
/// depuis les assets locaux (100 % hors-ligne, CC0 / CC BY 4.0).
class AtlasGeometries {
  final List<AtlasPaysGeom> pays;
  final Map<String, AtlasPaysGeom> paysParCode;
  final List<AtlasAopGeom> aopEu;
  final Map<String, AtlasAopGeom> aopParId;
  final Map<String, List<Offset>> polygonesRegions;

  const AtlasGeometries({
    required this.pays,
    required this.paysParCode,
    required this.aopEu,
    required this.aopParId,
    required this.polygonesRegions,
  });

  static AtlasGeometries? _cache;

  static Future<AtlasGeometries> charger({AssetBundle? bundle}) async {
    if (_cache != null && bundle == null) return _cache!;
    final b = bundle ?? rootBundle;

    final mondeBrut = await b.loadString('assets/data/atlas_monde.json');
    final mondeJson = jsonDecode(mondeBrut) as Map<String, dynamic>;
    final paysList = <AtlasPaysGeom>[];
    for (final raw in (mondeJson['countries'] as List<dynamic>)) {
      final m = raw as Map<String, dynamic>;
      final rings = <List<Offset>>[];
      for (final flat in (m['r'] as List<dynamic>)) {
        final nums = flat as List<dynamic>;
        final pts = <Offset>[];
        for (var i = 0; i + 1 < nums.length; i += 2) {
          pts.add(AtlasProjection.project((nums[i] as num) / 100.0, (nums[i + 1] as num) / 100.0));
        }
        if (pts.length >= 3) rings.add(pts);
      }
      if (rings.isEmpty) continue;
      final lon = (m['cx'] as num).toDouble();
      final lat = (m['cy'] as num).toDouble();
      paysList.add(
        AtlasPaysGeom(
          code: m['c'] as String,
          continent: m['k'] as String,
          nomFr: m['fr'] as String,
          nomEn: m['en'] as String,
          lon: lon,
          lat: lat,
          centre: AtlasProjection.project(lon, lat),
          anneaux: rings,
        ),
      );
    }

    // Décompression pure Dart (compatible Web, Android et iOS).
    final aopList = <AtlasAopGeom>[];
    try {
      final gzData = await b.load('assets/data/atlas_aop_eu.json.gz');
      final decompressed = const GZipDecoder().decodeBytes(gzData.buffer.asUint8List());
      final aopJson = jsonDecode(utf8.decode(decompressed)) as Map<String, dynamic>;
      for (final raw in (aopJson['pdos'] as List<dynamic>)) {
        final m = raw as Map<String, dynamic>;
        final rings = <List<Offset>>[];
        for (final flat in (m['r'] as List<dynamic>)) {
          final nums = flat as List<dynamic>;
          final pts = <Offset>[];
          for (var i = 0; i + 1 < nums.length; i += 2) {
            pts.add(AtlasProjection.project((nums[i] as num) / 1000.0, (nums[i + 1] as num) / 1000.0));
          }
          if (pts.length >= 3) rings.add(pts);
        }
        if (rings.isEmpty) continue;
        final lon = (m['cx'] as num) / 1000.0;
        final lat = (m['cy'] as num) / 1000.0;
        final bb = m['bb'] as List<dynamic>;
        final nom = m['n'] as String;
        aopList.add(
          AtlasAopGeom(
            id: m['id'] as String,
            nom: nom,
            nomNorm: sansAccents(nom).replaceAll(RegExp(r'[\s\-]+'), ' ').trim(),
            codePays: m['cc'] as String,
            lon: lon,
            lat: lat,
            centre: AtlasProjection.project(lon, lat),
            minLon: (bb[0] as num) / 1000.0,
            minLat: (bb[1] as num) / 1000.0,
            maxLon: (bb[2] as num) / 1000.0,
            maxLat: (bb[3] as num) / 1000.0,
            anneaux: rings,
          ),
        );
      }
    } catch (_) {
      // Dégradation gracieuse si l'asset AOP est absent dans un test isolé.
    }

    final polygonesRegions = {
      for (final r in AtlasRegions.toutes) r.id: r.polygoneNormalise(),
    };

    final geom = AtlasGeometries(
      pays: paysList,
      paysParCode: {for (final p in paysList) p.code: p},
      aopEu: aopList,
      aopParId: {for (final a in aopList) a.id: a},
      polygonesRegions: polygonesRegions,
    );
    if (bundle == null) _cache = geom;
    return geom;
  }
}
