import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:path_provider/path_provider.dart';

import '../data/ocr_ar_service.dart';
import 'detecteur_contours_bouteilles.dart';
import 'rayon_scanne.dart';
import 'tracker_ar_rayon.dart';

/// Assemble l'archive `.zip` V3 dans une fonction top-level pure (compatible `Isolate.run`)
/// afin de ne jamais figer le thread UI lors de la compression deflate de `grids.bin`.
Uint8List _construireZipBoiteNoire({
  required Uint8List telemetryJsonBytes,
  required Uint8List gyroBytes,
  required Uint8List accelBytes,
  required List<Uint8List> grilles,
  required List<({String nom, Uint8List bytes})> images,
  required List<({String nom, Uint8List bytes})> scans,
}) {
  final archive = Archive();
  archive.addFile(ArchiveFile('telemetry.json', telemetryJsonBytes.length, telemetryJsonBytes));
  if (gyroBytes.isNotEmpty) {
    archive.addFile(ArchiveFile('gyro.bin', gyroBytes.length, gyroBytes));
  }
  if (accelBytes.isNotEmpty) {
    archive.addFile(ArchiveFile('accel.bin', accelBytes.length, accelBytes));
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

/// Enregistreur « Boîte noire AR » V3 (réservé admin / testeurs `boite_noire_ar`, `+0 ko` DEX).
///
/// Format V3 rétrocompatible V1/V2 conçu pour le **rejeu déterministe complet** (capteurs + OCR + neural + SLAM) :
/// - `telemetry.json` : méta-données (version, cache local, détecteur neural, ancres, zoom, FOV),
///   événements `frame`, `ncc` (avec `blq`, `lum`, `ev`, `slam_k`), `ocr_local` (lignes + `boites_neurales`),
///   `zoom`, `reset`, `reloc_slam`, `eviction_ancre`, `cache_hit`, `vin_flux`, `scan_ia` (`modele`, `nb_db_hits`, `nb_non_resolus`) ;
/// - `gyro.bin` : flux gyroscope 50 Hz compact (`[int32 t_ms, float32 wx, wy, wz]` LE, 16 o/échantillon) ;
/// - `accel.bin` : flux accéléromètre (`[int32 t_ms, float32 ax, ay, az]` LE, 16 o/échantillon, cap 2000) ;
/// - `grids.bin` : grilles luminance `120×160` sans perte (~15 Hz) pour rejouer NCC/contours/templates/SLAM ;
/// - `frames/fNNN.jpg` : aperçus couleur `360 px` toutes les `450 ms` (max 90) pour le lecteur comparatif ;
/// - `scans/sNN.jpg` : images exactes envoyées à l'IA (max 15).
class BoiteNoireAr {
  static const int formatVersion = 3;
  static const int maxImages = 90;
  static const int maxScansIa = 15;
  static const int maxEvenements = 5000;
  static const int maxSamplesGyro = 4500;
  static const int maxSamplesAccel = 2000;
  static const int maxGrillesOptiques = 340;
  static const int intervalleGrilleMs = 100;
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

  final BytesBuilder _accelBytes = BytesBuilder(copy: false);
  int _nbSamplesAccel = 0;

  final List<Uint8List> _grilles = [];
  final List<int> _grillesTMs = [];
  int _grilleW = TrackerArRayon.grilleW;
  int _grilleH = TrackerArRayon.grilleH;

  bool get estActive => _active;
  int get nbImages => _images.length;
  int get nbSamplesGyro => _nbSamplesGyro;
  int get nbSamplesAccel => _nbSamplesAccel;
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
    String? appVersion,
    int? tailleCacheLocal,
    bool? detecteurNeuralDispo,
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
      if (appVersion != null && appVersion.isNotEmpty) 'app_version': appVersion,
      if (tailleCacheLocal != null) 'cache_local_taille': tailleCacheLocal,
      if (detecteurNeuralDispo != null) 'detecteur_neural_dispo': detecteurNeuralDispo,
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

  void noterAccelerometre({
    required double ax,
    required double ay,
    required double az,
    int? tMs,
  }) {
    if (!_active || _nbSamplesAccel >= maxSamplesAccel) return;
    final bd = ByteData(16);
    bd.setInt32(0, tMs ?? _tMs(), Endian.little);
    bd.setFloat32(4, ax, Endian.little);
    bd.setFloat32(8, ay, Endian.little);
    bd.setFloat32(12, az, Endian.little);
    _accelBytes.add(bd.buffer.asUint8List());
    _nbSamplesAccel++;
  }

  void noterGrilleOptique(
    Uint8List grille, {
    int? tMs,
    int largeur = TrackerArRayon.grilleW,
    int hauteur = TrackerArRayon.grilleH,
    bool? respecterCadence,
  }) {
    if (!_active || _grilles.length >= maxGrillesOptiques) return;
    if (grille.length != largeur * hauteur) return;
    final t = tMs ?? _tMs();
    final appliquerCadence = respecterCadence ?? (tMs == null);
    if (appliquerCadence && _grillesTMs.isNotEmpty && (t - _grillesTMs.last) < intervalleGrilleMs) {
      return;
    }
    _grilleW = largeur;
    _grilleH = hauteur;
    _grilles.add(Uint8List.fromList(grille));
    _grillesTMs.add(t);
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

  /// Journalise l'éviction d'une ancre et sa raison (`template_perdu`, `sans_contour`, `balayage_obsolete`, `hors_champ`).
  void noterEvictionAncre({
    required String nom,
    required String raison,
    int? echecs,
    int? tMs,
  }) {
    if (!_active) return;
    _log({
      't_ms': tMs ?? _tMs(),
      'type': 'eviction_ancre',
      'nom': nom.length > 60 ? nom.substring(0, 60) : nom,
      'raison': raison,
      if (echecs != null) 'echecs': echecs,
    });
  }

  /// Enregistre le résultat complet d'une passe OCR native + détecteur neuronal pour rejeu hors-ligne V3.
  void noterOcrLocal({
    required int nbLignes,
    required int dureeMs,
    required int nbMatchs,
    int? nbNeuraux,
    List<String> extraits = const [],
    List<LigneOcrAr> lignes = const [],
    List<ContourBouteilleDetecte> boitesNeurales = const [],
    int? tMs,
  }) {
    if (!_active) return;
    final courts = [
      for (final s in extraits.take(8))
        if (s.trim().isNotEmpty) (s.trim().length > 40 ? s.trim().substring(0, 40) : s.trim()),
    ];
    final lignesSer = [
      for (final l in lignes.take(40))
        {
          't': l.texte.length > 64 ? l.texte.substring(0, 64) : l.texte,
          'bb': [_r(l.ymin, 3), _r(l.xmin, 3), _r(l.ymax, 3), _r(l.xmax, 3)],
        },
    ];
    final boitesSer = [
      for (final b in boitesNeurales.take(24))
        [_r(b.ymin, 3), _r(b.xmin, 3), _r(b.ymax, 3), _r(b.xmax, 3), _r(b.confiance, 2)],
    ];
    _log({
      't_ms': tMs ?? _tMs(),
      'type': 'ocr_local',
      'nb_lignes': nbLignes,
      'duree_ms': dureeMs,
      'nb_matchs': nbMatchs,
      if (nbNeuraux != null) 'nb_neuraux': nbNeuraux,
      if (courts.isNotEmpty) 'extraits': courts,
      if (lignesSer.isNotEmpty) 'lignes': lignesSer,
      if (boitesSer.isNotEmpty) 'boites_neurales': boitesSer,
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
    String? bloqueurScan,
    double? luminance,
    double? ev,
    int? nbSlamCles,
    int? tMs,
  }) {
    if (!_active) return;
    final now = DateTime.now();
    if (tMs == null && now.difference(_dernierSample).inMilliseconds < 250) return;
    _dernierSample = now;
    _log({
      't_ms': tMs ?? _tMs(),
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
      if (bloqueurScan != null) 'blq': bloqueurScan,
      if (luminance != null) 'lum': _r(luminance, 1),
      if (ev != null) 'ev': _r(ev, 2),
      if (nbSlamCles != null) 'slam_k': nbSlamCles,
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
    String? modele,
    int? nbDbHits,
    int? nbNonResolus,
    List<Map<String, dynamic>>? vinsBruts,
    List<BoiteBouteille>? masques,
    Uint8List? jpegEnvoye,
    ({double y0, double y1})? bande,
    bool rayonLarge = false,
    double? zoom,
    int? tMs,
  }) {
    if (!_active) return;
    String? scanFile;
    if (jpegEnvoye != null && jpegEnvoye.isNotEmpty && _scans.length < maxScansIa) {
      final idx = _scans.length + 1;
      scanFile = 'scans/s${idx.toString().padLeft(2, '0')}.jpg';
      _scans.add((nom: scanFile, bytes: jpegEnvoye));
    }
    _log({
      't_ms': tMs ?? _tMs(),
      'type': 'scan_ia',
      'capture_id': captureId,
      'phase': phase,
      if (dureeMs != null) 'duree_ms': dureeMs,
      if (nbVins != null) 'nb_vins': nbVins,
      if (bytesEnvoyes != null) 'bytes_envoyes': bytesEnvoyes,
      if (erreur != null) 'erreur': erreur,
      if (voie != null) 'voie': voie,
      if (modele != null && modele.isNotEmpty) 'modele': modele,
      if (nbDbHits != null) 'nb_db_hits': nbDbHits,
      if (nbNonResolus != null) 'nb_non_resolus': nbNonResolus,
      if (vinsBruts != null) 'vins': vinsBruts,
      if (masques != null && masques.isNotEmpty)
        'masques': [
          for (final m in masques) [_r(m.ymin, 3), _r(m.xmin, 3), _r(m.ymax, 3), _r(m.xmax, 3)],
        ],
      if (scanFile != null) 'scan_file': scanFile,
      if (bande != null) 'bande': [_r(bande.y0, 3), _r(bande.y1, 3)],
      if (rayonLarge) 'rayon_large': true,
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
      'nb_samples_accel': _nbSamplesAccel,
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

  /// Encode l'archive `.zip` V3 en mémoire (utile pour les tests unitaires sans `path_provider`).
  @visibleForTesting
  Uint8List encoderArchiveBytes() => _construireZipBoiteNoire(
        telemetryJsonBytes: _encoderTelemetryJson(),
        gyroBytes: _gyroBytes.toBytes(),
        accelBytes: _accelBytes.toBytes(),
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
    final accelBytes = _accelBytes.takeBytes();
    final grilles = List<Uint8List>.from(_grilles);
    final images = List<({String nom, Uint8List bytes})>.from(_images);
    final scans = List<({String nom, Uint8List bytes})>.from(_scans);
    _libererBuffers();

    final zipBytes = kIsWeb
        ? _construireZipBoiteNoire(
            telemetryJsonBytes: telemetryJsonBytes,
            gyroBytes: gyroBytes,
            accelBytes: accelBytes,
            grilles: grilles,
            images: images,
            scans: scans,
          )
        : await Isolate.run(() => _construireZipBoiteNoire(
              telemetryJsonBytes: telemetryJsonBytes,
              gyroBytes: gyroBytes,
              accelBytes: accelBytes,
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
    _accelBytes.clear();
    _nbSamplesAccel = 0;
    _grilles.clear();
    _grillesTMs.clear();
  }

  void annuler() {
    _active = false;
    _libererBuffers();
  }
}
