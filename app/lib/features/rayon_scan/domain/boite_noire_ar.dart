import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:path_provider/path_provider.dart';

import 'rayon_scanne.dart';
import 'tracker_ar_rayon.dart';

/// Assemble l'archive `.zip` V2 dans une fonction top-level pure (compatible `Isolate.run`)
/// afin de ne jamais figer le thread UI lors de la compression deflate de `grids.bin`.
Uint8List _construireZipBoiteNoire({
  required Uint8List telemetryJsonBytes,
  required Uint8List gyroBytes,
  required List<Uint8List> grilles,
  required List<({String nom, Uint8List bytes})> images,
  required List<({String nom, Uint8List bytes})> scans,
}) {
  final archive = Archive();
  archive.addFile(ArchiveFile('telemetry.json', telemetryJsonBytes.length, telemetryJsonBytes));
  if (gyroBytes.isNotEmpty) {
    archive.addFile(ArchiveFile('gyro.bin', gyroBytes.length, gyroBytes));
  }
  if (grilles.isNotEmpty) {
    final total = grilles.fold<int>(0, (acc, g) => acc + g.length);
    final contig = Uint8List(total);
    var offset = 0;
    for (final g in grilles) {
      contig.setRange(offset, offset + g.length, g);
      offset += g.length;
    }
    archive.addFile(ArchiveFile('grids.bin', contig.length, contig));
  }
  for (final im in images) {
    archive.addFile(ArchiveFile(im.nom, im.bytes.length, im.bytes));
  }
  for (final sc in scans) {
    archive.addFile(ArchiveFile(sc.nom, sc.bytes.length, sc.bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Enregistreur « Boîte noire AR » V2 (réservé admin / testeurs `boite_noire_ar`, `+0 ko` DEX).
///
/// Format V2 conçu pour le **rejeu déterministe bit-exact** dans le banc d'essai hors-ligne :
/// - `telemetry.json` : méta-données initiales (ancres, zoom, FOV), événements `frame`, `ncc`,
///   `zoom`, `reset`, `cache_hit`, `vin_flux`, `scan_ia` (avec `masques` et métadonnées vins) ;
/// - `gyro.bin` : flux gyroscope 50 Hz compact (`[int32 t_ms, float32 wx, wy, wz]` LE, 16 o/échantillon) ;
/// - `grids.bin` : grilles luminance `120×160` sans perte (~15 Hz) pour rejouer NCC/contours/templates ;
/// - `frames/fNNN.jpg` : aperçus couleur `360 px` toutes les `450 ms` (max 90) pour le lecteur comparatif ;
/// - `scans/sNN.jpg` : images exactes envoyées à l'IA (max 15).
class BoiteNoireAr {
  static const int formatVersion = 2;
  static const int maxImages = 90;
  static const int maxScansIa = 15;
  static const int maxEvenements = 3000;
  static const int maxSamplesGyro = 4500;
  static const int maxGrillesOptiques = 680;
  static const int intervalleSnapshotMs = 450;

  bool _active = false;
  DateTime? _debut;
  DateTime _dernierSnapshot = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _dernierSample = DateTime.fromMillisecondsSinceEpoch(0);
  Map<String, dynamic> _meta = {};
  final List<Map<String, dynamic>> _evenements = [];
  final List<({String nom, Uint8List bytes})> _images = [];
  final List<({String nom, Uint8List bytes})> _scans = [];

  final BytesBuilder _gyroBytes = BytesBuilder(copy: false);
  int _nbSamplesGyro = 0;

  final List<Uint8List> _grilles = [];
  final List<int> _grillesTMs = [];
  int _grilleW = TrackerArRayon.grilleW;
  int _grilleH = TrackerArRayon.grilleH;

  bool get estActive => _active;
  int get nbImages => _images.length;
  int get nbSamplesGyro => _nbSamplesGyro;
  int get nbGrillesOptiques => _grilles.length;
  int get dureeSecondes => _debut == null ? 0 : DateTime.now().difference(_debut!).inSeconds;

  void demarrer({
    required double screenW,
    required double screenH,
    double? previewW,
    double? previewH,
    int sensorOrientation = 0,
    double? ratioPreview,
    String? plateforme,
    List<AncreBouteilleAr> ancresInitiales = const [],
    double? zoomInitial,
    double? fovHInitial,
    double? fovVInitial,
  }) {
    _libererBuffers();
    _active = true;
    _debut = DateTime.now();
    _dernierSnapshot = DateTime.fromMillisecondsSinceEpoch(0);
    _dernierSample = DateTime.fromMillisecondsSinceEpoch(0);
    _grilleW = TrackerArRayon.grilleW;
    _grilleH = TrackerArRayon.grilleH;
    _meta = {
      'format': formatVersion,
      'demarre_le': _debut!.toIso8601String(),
      'screen': {'w': screenW.round(), 'h': screenH.round()},
      'preview': {'w': previewW?.round(), 'h': previewH?.round()},
      'sensor_orientation': sensorOrientation,
      'ratio_preview': ratioPreview,
      'plateforme': plateforme ?? (kIsWeb ? 'web' : Platform.operatingSystem),
      if (zoomInitial != null) 'zoom_initial': double.parse(zoomInitial.toStringAsFixed(3)),
      if (fovHInitial != null) 'fov_h_initial': double.parse(fovHInitial.toStringAsFixed(4)),
      if (fovVInitial != null) 'fov_v_initial': double.parse(fovVInitial.toStringAsFixed(4)),
      if (ancresInitiales.isNotEmpty)
        'ancres_initiales': [for (final a in ancresInitiales) _serialiserAncre(a)],
    };
  }

  int _tMs() => _debut == null ? 0 : DateTime.now().difference(_debut!).inMilliseconds;

  static double _r(double v, [int dec = 4]) => double.parse(v.toStringAsFixed(dec));

  static Map<String, dynamic> _serialiserBouteille(BouteilleEnRayon b) {
    final v = b.vin;
    return {
      'n': v.name,
      if (v.producer.isNotEmpty) 'p': v.producer,
      if (v.wineType.isNotEmpty) 'ty': v.wineType,
      if (v.vintage != null) 'm': v.vintage,
      if ((v.appellation ?? '').isNotEmpty) 'ap': v.appellation,
      if (v.bottlePrice != null) 'pr': v.bottlePrice,
      if ((v.devise ?? '').isNotEmpty) 'cu': v.devise,
      if (v.userMatchScore != null) 'sc': _r(v.userMatchScore!, 1),
      if (b.boite != null)
        'bb': [
          _r(b.boite!.ymin, 3),
          _r(b.boite!.xmin, 3),
          _r(b.boite!.ymax, 3),
          _r(b.boite!.xmax, 3),
        ],
    };
  }

  static Map<String, dynamic> _serialiserAncre(AncreBouteilleAr a) {
    final v = a.bouteille.vin;
    return {
      'n': v.name,
      if (v.producer.isNotEmpty) 'p': v.producer,
      if (v.wineType.isNotEmpty) 'ty': v.wineType,
      if (v.vintage != null) 'm': v.vintage,
      if (v.bottlePrice != null) 'pr': v.bottlePrice,
      if ((v.devise ?? '').isNotEmpty) 'cu': v.devise,
      'bb': [_r(a.ymin, 3), _r(a.xmin, 3), _r(a.ymax, 3), _r(a.xmax, 3)],
      'z': a.zoneId,
      if (a.depuisCache) 'c': true,
      if (a.echecsTemplate > 0) 'ec': a.echecsTemplate,
    };
  }

  bool doitPrendreSnapshot(DateTime maintenant) =>
      _active &&
      _images.length < maxImages &&
      maintenant.difference(_dernierSnapshot).inMilliseconds >= intervalleSnapshotMs;

  void noterGyroscope({
    required double omegaX,
    required double omegaY,
    required double omegaZ,
    int? tMs,
  }) {
    if (!_active || _nbSamplesGyro >= maxSamplesGyro) return;
    final bd = ByteData(16);
    bd.setInt32(0, tMs ?? _tMs(), Endian.little);
    bd.setFloat32(4, omegaX, Endian.little);
    bd.setFloat32(8, omegaY, Endian.little);
    bd.setFloat32(12, omegaZ, Endian.little);
    _gyroBytes.add(bd.buffer.asUint8List());
    _nbSamplesGyro++;
  }

  void noterGrilleOptique(
    Uint8List grille, {
    int? tMs,
    int largeur = TrackerArRayon.grilleW,
    int hauteur = TrackerArRayon.grilleH,
  }) {
    if (!_active || _grilles.length >= maxGrillesOptiques) return;
    if (grille.length != largeur * hauteur) return;
    _grilleW = largeur;
    _grilleH = hauteur;
    _grilles.add(Uint8List.fromList(grille));
    _grillesTMs.add(tMs ?? _tMs());
  }

  void noterZoom({required double ratio, required double zoomCourant, int? tMs}) {
    if (!_active) return;
    _log({
      't_ms': tMs ?? _tMs(),
      'type': 'zoom',
      'ratio': _r(ratio, 4),
      'zoom': _r(zoomCourant, 3),
    });
  }

  void noterReset({String? raison, int? tMs}) {
    if (!_active) return;
    _log({
      't_ms': tMs ?? _tMs(),
      'type': 'reset',
      if (raison != null) 'raison': raison,
    });
  }

  /// Journalise une fermeture de boucle Visual SLAM réussie (re-verrouillage instantané d'une zone).
  void noterRelocSlam({required int nbAncres, int? tMs}) {
    if (!_active) return;
    _log({
      't_ms': tMs ?? _tMs(),
      'type': 'reloc_slam',
      'nb_ancres': nbAncres,
    });
  }

  /// Enregistre le résultat compact d'une passe OCR native (ML Kit / Vision) et du détecteur neuronal.
  void noterOcrLocal({
    required int nbLignes,
    required int dureeMs,
    required int nbMatchs,
    int? nbNeuraux,
    List<String> extraits = const [],
    int? tMs,
  }) {
    if (!_active) return;
    final courts = [
      for (final s in extraits.take(8))
        if (s.trim().isNotEmpty) (s.trim().length > 40 ? s.trim().substring(0, 40) : s.trim()),
    ];
    _log({
      't_ms': tMs ?? _tMs(),
      'type': 'ocr_local',
      'nb_lignes': nbLignes,
      'duree_ms': dureeMs,
      'nb_matchs': nbMatchs,
      if (nbNeuraux != null) 'nb_neuraux': nbNeuraux,
      if (courts.isNotEmpty) 'extraits': courts,
    });
  }

  void noterVinFlux({
    required int captureId,
    required BouteilleEnRayon bouteille,
    required int dureeMs,
    int? tMs,
  }) {
    if (!_active) return;
    _log({
      't_ms': tMs ?? _tMs(),
      'type': 'vin_flux',
      'capture_id': captureId,
      'duree_ms': dureeMs,
      'vin': _serialiserBouteille(bouteille),
    });
  }

  void ajouterImage(Uint8List jpegBytes, {List<AncreBouteilleAr> ancres = const []}) {
    if (!_active || _images.length >= maxImages) return;
    _dernierSnapshot = DateTime.now();
    final idx = _images.length + 1;
    final nom = 'frames/f${idx.toString().padLeft(3, '0')}.jpg';
    _images.add((nom: nom, bytes: jpegBytes));
    _log({
      't_ms': _tMs(),
      'type': 'frame',
      'file': nom,
      'bytes': jpegBytes.length,
      'ancres': [for (final a in ancres) _serialiserAncre(a)],
    });
  }

  void noterOptique({
    required double dx,
    required double dy,
    required int inliers,
    required double nettete,
    required bool stable,
    required bool couverte,
    required int nbAncres,
    double? fovH,
    int? nbContours,
    double? zoom,
  }) {
    if (!_active) return;
    final now = DateTime.now();
    if (now.difference(_dernierSample).inMilliseconds < 250) return;
    _dernierSample = now;
    _log({
      't_ms': _tMs(),
      'type': 'ncc',
      'dx': _r(dx, 4),
      'dy': _r(dy, 4),
      'inliers': inliers,
      'nettete': _r(nettete, 1),
      'stable': stable,
      'couverte': couverte,
      'ancres': nbAncres,
      if (fovH != null) 'fov_h': _r(fovH, 3),
      if (nbContours != null) 'nb_contours': nbContours,
      if (zoom != null) 'zoom': _r(zoom, 2),
    });
  }

  void noterCacheHit({
    required int nbHits,
    List<String> noms = const [],
    List<BouteilleEnRayon>? bouteilles,
  }) {
    if (!_active || nbHits <= 0) return;
    _log({
      't_ms': _tMs(),
      'type': 'cache_hit',
      'nb_hits': nbHits,
      if (noms.isNotEmpty) 'noms': noms.take(8).toList(),
      if (bouteilles != null && bouteilles.isNotEmpty)
        'bouteilles': [for (final b in bouteilles) _serialiserBouteille(b)],
    });
  }

  void noterScanIa({
    required int captureId,
    required String phase,
    int? dureeMs,
    int? nbVins,
    int? bytesEnvoyes,
    String? erreur,
    String? voie,
    List<Map<String, dynamic>>? vinsBruts,
    List<BoiteBouteille>? masques,
    Uint8List? jpegEnvoye,
    ({double y0, double y1})? bande,
    double? zoom,
  }) {
    if (!_active) return;
    String? scanFile;
    if (jpegEnvoye != null && jpegEnvoye.isNotEmpty && _scans.length < maxScansIa) {
      final idx = _scans.length + 1;
      scanFile = 'scans/s${idx.toString().padLeft(2, '0')}.jpg';
      _scans.add((nom: scanFile, bytes: jpegEnvoye));
    }
    _log({
      't_ms': _tMs(),
      'type': 'scan_ia',
      'capture_id': captureId,
      'phase': phase,
      if (dureeMs != null) 'duree_ms': dureeMs,
      if (nbVins != null) 'nb_vins': nbVins,
      if (bytesEnvoyes != null) 'bytes_envoyes': bytesEnvoyes,
      if (erreur != null) 'erreur': erreur,
      if (voie != null) 'voie': voie,
      if (vinsBruts != null) 'vins': vinsBruts,
      if (masques != null && masques.isNotEmpty)
        'masques': [
          for (final m in masques) [_r(m.ymin, 3), _r(m.xmin, 3), _r(m.ymax, 3), _r(m.xmax, 3)],
        ],
      if (scanFile != null) 'scan_file': scanFile,
      if (bande != null) 'bande': [_r(bande.y0, 3), _r(bande.y1, 3)],
      if (zoom != null) 'zoom': _r(zoom, 2),
    });
  }

  void _log(Map<String, dynamic> evt) {
    if (_evenements.length < maxEvenements) {
      _evenements.add(evt);
    }
  }

  Uint8List _encoderTelemetryJson() {
    final map = <String, dynamic>{
      'format': formatVersion,
      'meta': _meta,
      'duree_ms': _tMs(),
      'nb_images': _images.length,
      'nb_grilles': _grilles.length,
      'nb_samples_gyro': _nbSamplesGyro,
      if (_grilles.isNotEmpty)
        'grids_meta': {
          'w': _grilleW,
          'h': _grilleH,
          't_ms': List<int>.from(_grillesTMs),
        },
      'evenements': _evenements,
    };
    return Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(map)));
  }

  /// Encode l'archive `.zip` V2 en mémoire (utile pour les tests unitaires sans `path_provider`).
  @visibleForTesting
  Uint8List encoderArchiveBytes() => _construireZipBoiteNoire(
        telemetryJsonBytes: _encoderTelemetryJson(),
        gyroBytes: _gyroBytes.toBytes(),
        grilles: List<Uint8List>.from(_grilles),
        images: List<({String nom, Uint8List bytes})>.from(_images),
        scans: List<({String nom, Uint8List bytes})>.from(_scans),
      );

  /// Arrête l'enregistrement et génère une archive `.zip` auto-portante prête au partage.
  /// La compression deflate s'exécute dans un isolat afin de ne pas bloquer l'interface.
  Future<File?> arreterEtExporterZip() async {
    if (!_active) return null;
    _active = false;

    final telemetryJsonBytes = _encoderTelemetryJson();
    final gyroBytes = _gyroBytes.takeBytes();
    final grilles = List<Uint8List>.from(_grilles);
    final images = List<({String nom, Uint8List bytes})>.from(_images);
    final scans = List<({String nom, Uint8List bytes})>.from(_scans);
    _libererBuffers();

    final zipBytes = kIsWeb
        ? _construireZipBoiteNoire(
            telemetryJsonBytes: telemetryJsonBytes,
            gyroBytes: gyroBytes,
            grilles: grilles,
            images: images,
            scans: scans,
          )
        : await Isolate.run(() => _construireZipBoiteNoire(
              telemetryJsonBytes: telemetryJsonBytes,
              gyroBytes: gyroBytes,
              grilles: grilles,
              images: images,
              scans: scans,
            ));

    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-').substring(0, 19);
    final file = File('${dir.path}/chatmelier_ar_debug_$ts.zip');
    await file.writeAsBytes(zipBytes, flush: true);
    // Copie supplémentaire sur le stockage externe applicatif Android pour récupération directe via `adb pull`.
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final extDirs = await getExternalCacheDirectories();
        if (extDirs != null && extDirs.isNotEmpty) {
          final arDebugDir = Directory('${extDirs.first.path}/ar_debug');
          await arDebugDir.create(recursive: true);
          await File('${arDebugDir.path}/chatmelier_ar_debug_$ts.zip').writeAsBytes(zipBytes, flush: true);
        }
      } catch (_) {}
    }
    return file;
  }

  void _libererBuffers() {
    _evenements.clear();
    _images.clear();
    _scans.clear();
    _gyroBytes.clear();
    _nbSamplesGyro = 0;
    _grilles.clear();
    _grillesTMs.clear();
  }

  void annuler() {
    _active = false;
    _libererBuffers();
  }
}
