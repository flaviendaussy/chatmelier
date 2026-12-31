import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'tracker_ar_rayon.dart';

/// Écrit l'archive dans un isolat : trente mégaoctets de photos y passent du disque au disque.
void _ecrireZip(
  ({
    String chemin,
    List<({String nom, Uint8List octets})> contenus,
    List<({String nom, String chemin})> fichiers,
  }) a,
) {
  final zip = ZipFileEncoder()..create(a.chemin);
  for (final c in a.contenus) {
    zip.addArchiveFile(
      c.nom.endsWith('.jpg') ? ArchiveFile.noCompress(c.nom, c.octets.length, c.octets) : ArchiveFile.bytes(c.nom, c.octets),
    );
  }
  for (final f in a.fichiers) {
    if (File(f.chemin).existsSync()) zip.addFileSync(File(f.chemin), f.nom, ZipFileEncoder.store);
  }
  zip.closeSync();
}

/// L'enregistreur de séance de la Loupe, pour les testeurs (`boite_noire_ar`) : tout ce qu'il faut pour rejouer la
/// séance à l'identique sur un ordinateur, et pour juger ce que l'écran affichait.
///
/// Le format 3 gardait une petite image du suivi sur deux et des aperçus flous : on ne pouvait ni rejouer exactement,
/// ni savoir ce qu'une vraie photo aurait donné. Le format 4 garde :
/// - `telemetry.json` : la séance (téléphone, retards, champ de la caméra) et ses événements, dont, pour chaque image
///   suivie, où étaient les bulles et ce que le calcul a coûté ; chaque photo (quand, placée où), son texte ligne à
///   ligne, chaque demande à l'IA, chaque réponse, chaque vin posé et par qui ;
/// - `grids.bin` : toutes les images du suivi (`120×160`), sans perte ;
/// - `gyro.bin`, `accel.bin` : `[int32 t_ms, float32 x, y, z]`, à l'heure exacte donnée au suivi ;
/// - `frames/` : le viseur en couleur (`270×480`), cinq fois par seconde ;
/// - `photos/` : les vraies photos, telles que l'appareil les a prises ;
/// - `scans/` : les images envoyées à l'IA.
class BoiteNoireAr {
  static const int formatVersion = 4;
  static const int maxImages = 230;
  static const int maxScansIa = 24;
  static const int maxEvenements = 6000;
  static const int maxSamplesGyro = 6000;
  static const int maxSamplesAccel = 2000;
  static const int maxGrillesOptiques = 750;
  static const int intervalleSnapshotMs = 200;

  /// Une séance doit pouvoir partir du magasin : cinquante mégaoctets au plus, photos comprises.
  static const int maxOctetsPhotos = 32 * 1024 * 1024;

  bool _active = false;
  DateTime? _debut;
  DateTime? _dernierSnapshot;
  Map<String, dynamic> _meta = {};
  final List<Map<String, dynamic>> _evenements = [];
  final List<({String nom, Uint8List octets})> _images = [];
  final List<({String nom, Uint8List octets})> _scans = [];
  final List<({String nom, String chemin})> _photos = [];
  final List<Future<void>> _copies = [];
  int _octetsPhotos = 0;

  final BytesBuilder _gyroBytes = BytesBuilder(copy: false);
  int _nbSamplesGyro = 0;
  final BytesBuilder _accelBytes = BytesBuilder(copy: false);
  int _nbSamplesAccel = 0;
  final List<Uint8List> _grilles = [];
  final List<int> _grillesTMs = [];

  /// Un numéro court par vin, pour noter où est sa bulle à chaque image.
  final Map<String, int> _numeros = {};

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
    List<AncreBouteilleAr> ancresInitiales = const [],
    double? zoomInitial,
    double? fovHInitial,
    double? fovVInitial,
    num? retardImageMs,
    num? retardApercuMs,
    DateTime? maintenant,
  }) {
    _liberer();
    _active = true;
    _debut = maintenant ?? DateTime.now();
    _meta = {
      'format': formatVersion,
      'demarre_le': _debut!.toIso8601String(),
      'screen': {'w': screenW.round(), 'h': screenH.round()},
      'preview': {'w': previewW?.round(), 'h': previewH?.round()},
      'sensor_orientation': sensorOrientation,
      'ratio_preview': ratioPreview,
      'plateforme': plateforme ?? (kIsWeb ? 'web' : Platform.operatingSystem),
      if (!kIsWeb) 'systeme': Platform.operatingSystemVersion,
      if (appVersion != null && appVersion.isNotEmpty) 'app_version': appVersion,
      if (tailleCacheLocal != null) 'cache_local_taille': tailleCacheLocal,
      if (zoomInitial != null) 'zoom_initial': _r(zoomInitial, 3),
      if (fovHInitial != null) 'fov_h_initial': _r(fovHInitial),
      if (fovVInitial != null) 'fov_v_initial': _r(fovVInitial),
      if (retardImageMs != null) 'retard_image_ms': retardImageMs,
      if (retardApercuMs != null) 'retard_apercu_ms': retardApercuMs,
      if (ancresInitiales.isNotEmpty) 'ancres_initiales': [for (final a in ancresInitiales) _ancre(a)],
    };
  }

  int _t(DateTime? heure) => (heure ?? DateTime.now()).difference(_debut!).inMilliseconds;

  static double _r(double v, [int dec = 4]) => v.isFinite ? double.parse(v.toStringAsFixed(dec)) : 0;

  static Map<String, dynamic> _ancre(AncreBouteilleAr a) {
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
    };
  }

  /// L'échantillon à l'heure même où le suivi l'a reçu : le rejeu le lui rendra à l'identique.
  void noterGyroscope({required double omegaX, required double omegaY, required double omegaZ, DateTime? heure}) {
    if (!_active || _nbSamplesGyro >= maxSamplesGyro) return;
    _gyroBytes.add(_echantillon(_t(heure), omegaX, omegaY, omegaZ));
    _nbSamplesGyro++;
  }

  void noterAccelerometre({required double ax, required double ay, required double az, DateTime? heure}) {
    if (!_active || _nbSamplesAccel >= maxSamplesAccel) return;
    _accelBytes.add(_echantillon(_t(heure), ax, ay, az));
    _nbSamplesAccel++;
  }

  static Uint8List _echantillon(int t, double x, double y, double z) => (ByteData(16)
        ..setInt32(0, t, Endian.little)
        ..setFloat32(4, x, Endian.little)
        ..setFloat32(8, y, Endian.little)
        ..setFloat32(12, z, Endian.little))
      .buffer
      .asUint8List();

  /// Une image suivie : la grille elle-même, l'état du suivi, et où il a mis chaque bulle.
  void noterTrame(
    Uint8List grille, {
    required DateTime heure,
    required EtatSuiviAr etat,
    double dx = 0,
    double dy = 0,
    double? fovH,
    num? retardImageMs,
    double? zoom,
    double? ev,
    int? nbSlamCles,
    int? calculUs,
    String? bloqueur,
  }) {
    if (!_active || _grilles.length >= maxGrillesOptiques) return;
    if (grille.length != TrackerArRayon.grilleW * TrackerArRayon.grilleH) return;
    final t = _t(heure);
    _grilles.add(Uint8List.fromList(grille));
    _grillesTMs.add(t);
    _log({
      't_ms': t,
      'type': 'ncc',
      'dx': _r(dx),
      'dy': _r(dy),
      'inliers': etat.inliers,
      'nettete': _r(etat.nettete, 1),
      'stable': etat.estStable,
      'couverte': etat.zoneCouranteCouverte,
      'ancres': etat.ancres.length,
      if (etat.perdu) 'perdu': true,
      if (fovH != null) 'fov_h': _r(fovH, 3),
      if (retardImageMs != null) 'ret': retardImageMs,
      if (zoom != null) 'zoom': _r(zoom, 2),
      if (ev != null) 'ev': _r(ev, 2),
      'lum': _r(TrackerArRayon.calculerLuminanceMoyenne(grille), 1),
      if (nbSlamCles != null) 'slam_k': nbSlamCles,
      if (calculUs != null) 'us': calculUs,
      if (bloqueur != null) 'blq': bloqueur,
      if (etat.ancres.isNotEmpty)
        'bulles': [
          for (final a in etat.ancres)
            if (!a.horsCarte) [_numero(a), _r(a.centreEtiquette.dx), _r(a.centreEtiquette.dy)],
        ],
      if (etat.aLire.isNotEmpty)
        'marques': [
          for (final m in etat.aLire)
            if (!m.horsCarte) [_r(m.centre.dx), _r(m.centre.dy), m.enLecture ? 1 : 0],
        ],
    });
  }

  int _numero(AncreBouteilleAr a) => _numeros.putIfAbsent(a.bouteille.vin.id, () {
        final i = _numeros.length + 1;
        _log({'t_ms': _grillesTMs.last, 'type': 'bulle', 'i': i, ..._ancre(a)});
        return i;
      });

  /// Le viseur en couleur, pour regarder la séance.
  bool doitPrendreSnapshot(DateTime maintenant) =>
      _active &&
      _images.length < maxImages &&
      (_dernierSnapshot == null || maintenant.difference(_dernierSnapshot!).inMilliseconds >= intervalleSnapshotMs);

  void ajouterImage(Uint8List jpeg, {DateTime? heure, List<AncreBouteilleAr> ancres = const []}) {
    if (!_active || _images.length >= maxImages) return;
    _dernierSnapshot = heure ?? DateTime.now();
    final nom = 'frames/f${(_images.length + 1).toString().padLeft(3, '0')}.jpg';
    _images.add((nom: nom, octets: jpeg));
    _log({
      't_ms': _t(heure),
      'type': 'frame',
      'file': nom,
      'bytes': jpeg.length,
      'ancres': [
        for (final a in ancres)
          if (!a.horsCarte) _ancre(a),
      ],
    });
  }

  /// Ce que fait le lecteur : photo, texte, demande, réponse, vin posé. [jpeg] : l'image envoyée à l'IA ; [fichier] :
  /// la photo elle-même, copiée tout de suite.
  void noterLecture(String quoi, Map<String, Object?> details, {Uint8List? jpeg, String? fichier}) {
    if (!_active) return;
    final d = {...details};
    for (final k in ['depuis', 'jusqua']) {
      if (d[k] case final int epoch) d[k] = epoch - _debut!.millisecondsSinceEpoch;
    }
    if (jpeg != null && _scans.length < maxScansIa) {
      final nom = 'scans/s${(_scans.length + 1).toString().padLeft(2, '0')}.jpg';
      _scans.add((nom: nom, octets: jpeg));
      d['image'] = nom;
    }
    if (fichier != null) {
      try {
        final taille = File(fichier).lengthSync();
        if (_octetsPhotos + taille <= maxOctetsPhotos) {
          _octetsPhotos += taille;
          final nom = 'photos/p${(_photos.length + 1).toString().padLeft(2, '0')}.jpg';
          final copie = '${_dossierPhotos.path}/${nom.split('/').last}';
          _photos.add((nom: nom, chemin: copie));
          _copies.add(() async {
            await _dossierPhotos.create(recursive: true);
            await File(fichier).copy(copie);
          }()
              .catchError((_) {}));
          d['image'] = nom;
        }
      } catch (_) {
        // La photo vient d'être effacée : la séance s'en passe.
      }
    }
    _log({'t_ms': _t(null), 'type': quoi, ...d});
  }

  Directory get _dossierPhotos => Directory('${Directory.systemTemp.path}/chatmelier_rec');

  void noterZoom({required double ratio, required double zoomCourant, DateTime? heure}) {
    if (!_active) return;
    _log({'t_ms': _t(heure), 'type': 'zoom', 'ratio': _r(ratio), 'zoom': _r(zoomCourant, 3)});
  }

  void noterReset({String? raison, DateTime? heure}) {
    if (!_active) return;
    _log({'t_ms': _t(heure), 'type': 'reset', if (raison != null) 'raison': raison});
  }

  /// Le téléphone s'est retrouvé sur la carte après l'avoir perdue.
  void noterRelocSlam({required int nbAncres, DateTime? heure}) {
    if (!_active) return;
    _log({'t_ms': _t(heure), 'type': 'reloc_slam', 'nb_ancres': nbAncres});
  }

  /// Une bulle retirée, et pourquoi.
  void noterEvictionAncre({required String nom, required String raison, int? echecs, DateTime? heure}) {
    if (!_active) return;
    _log({
      't_ms': _t(heure),
      'type': 'eviction_ancre',
      'nom': nom.length > 60 ? nom.substring(0, 60) : nom,
      'raison': raison,
      if (echecs != null) 'echecs': echecs,
    });
  }

  void _log(Map<String, dynamic> evt) {
    if (_evenements.length < maxEvenements) _evenements.add(evt);
  }

  Uint8List _telemetrie() => utf8.encode(jsonEncode({
        'format': formatVersion,
        'meta': _meta,
        'duree_ms': _t(null),
        'nb_images': _images.length,
        'nb_photos': _photos.length,
        'nb_grilles': _grilles.length,
        'nb_samples_gyro': _nbSamplesGyro,
        'nb_samples_accel': _nbSamplesAccel,
        if (_grilles.isNotEmpty)
          'grids_meta': {'w': TrackerArRayon.grilleW, 'h': TrackerArRayon.grilleH, 't_ms': List<int>.of(_grillesTMs)},
        'evenements': _evenements,
      }));

  /// Arrête l'enregistrement et écrit la séance dans un fichier `.zip`.
  Future<File?> arreterEtExporterZip({Directory? dossier}) async {
    if (!_active) return null;
    _active = false;
    await Future.wait(_copies);
    final grilles = BytesBuilder(copy: false);
    _grilles.forEach(grilles.add);
    final contenus = [
      (nom: 'telemetry.json', octets: _telemetrie()),
      if (_nbSamplesGyro > 0) (nom: 'gyro.bin', octets: _gyroBytes.takeBytes()),
      if (_nbSamplesAccel > 0) (nom: 'accel.bin', octets: _accelBytes.takeBytes()),
      if (_grilles.isNotEmpty) (nom: 'grids.bin', octets: grilles.takeBytes()),
      ..._images,
      ..._scans,
    ];
    final dir = dossier ?? await getTemporaryDirectory();
    await _jeterAnciennes(dir);
    final ts = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-').substring(0, 19);
    final zip = File('${dir.path}/chatmelier_ar_debug_$ts.zip');
    final travail = (chemin: zip.path, contenus: contenus, fichiers: [..._photos]);
    _liberer(garderPhotos: true);
    await Isolate.run(() => _ecrireZip(travail));
    await _effacerPhotos();
    // Une copie que l'on peut reprendre par câble, sans passer par le réseau.
    if (dossier == null && Platform.isAndroid) {
      try {
        final ext = await getExternalCacheDirectories();
        if (ext != null && ext.isNotEmpty) {
          final d = await Directory('${ext.first.path}/ar_debug').create(recursive: true);
          await _jeterAnciennes(d);
          await zip.copy('${d.path}/${zip.uri.pathSegments.last}');
        }
      } catch (_) {
        // Pas de mémoire externe : le fichier principal suffit.
      }
    }
    return zip;
  }

  /// Une séance pèse jusqu'à cinquante mégaoctets : le téléphone n'en garde que deux d'avance.
  static Future<void> _jeterAnciennes(Directory d) async {
    try {
      final zips = [
        await for (final f in d.list())
          if (f is File && f.path.contains('chatmelier_ar_debug_')) f,
      ]..sort((a, b) => b.path.compareTo(a.path));
      for (final f in zips.skip(1)) {
        await f.delete();
      }
    } catch (_) {
      // Rien à jeter.
    }
  }

  Future<void> _effacerPhotos() async {
    try {
      if (await _dossierPhotos.exists()) await _dossierPhotos.delete(recursive: true);
    } catch (_) {
      // Le système videra ce dossier temporaire lui-même.
    }
  }

  void _liberer({bool garderPhotos = false}) {
    if (!garderPhotos && _photos.isNotEmpty) unawaited(_effacerPhotos());
    _evenements.clear();
    _images.clear();
    _scans.clear();
    _photos.clear();
    _copies.clear();
    _octetsPhotos = 0;
    _numeros.clear();
    _dernierSnapshot = null;
    _gyroBytes.clear();
    _nbSamplesGyro = 0;
    _accelBytes.clear();
    _nbSamplesAccel = 0;
    _grilles.clear();
    _grillesTMs.clear();
  }

  void annuler() {
    _active = false;
    _liberer();
  }
}
