import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'tracker_ar_rayon.dart';

/// Enregistreur « Boîte noire AR » (réservé admin / testeurs `boite_noire_ar`, `+0 ko` DEX).
///
/// Enregistre en parallèle dans un `.zip` léger (~400–700 Ko) :
/// - 1 miniature JPEG `360 px` toutes les `750 ms` (max 40 images) ;
/// - la télémétrie synchrone : dimensions écran / `previewSize` / `sensorOrientation`,
///   échantillons gyro + flux optique NCC, requêtes IA, `box_2d` bruts et latences `ms`.
class BoiteNoireAr {
  static const int maxImages = 40;
  static const int maxEvenements = 400;

  bool _active = false;
  DateTime? _debut;
  DateTime _dernierSnapshot = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _dernierSample = DateTime.fromMillisecondsSinceEpoch(0);
  Map<String, dynamic> _meta = {};
  final List<Map<String, dynamic>> _evenements = [];
  final List<({String nom, Uint8List bytes})> _images = [];

  bool get estActive => _active;
  int get nbImages => _images.length;
  int get dureeSecondes => _debut == null ? 0 : DateTime.now().difference(_debut!).inSeconds;

  void demarrer({
    required double screenW,
    required double screenH,
    double? previewW,
    double? previewH,
    int sensorOrientation = 0,
    double? ratioPreview,
    String? plateforme,
  }) {
    _active = true;
    _debut = DateTime.now();
    _dernierSnapshot = DateTime.fromMillisecondsSinceEpoch(0);
    _dernierSample = DateTime.fromMillisecondsSinceEpoch(0);
    _evenements.clear();
    _images.clear();
    _meta = {
      'demarre_le': _debut!.toIso8601String(),
      'screen': {'w': screenW.round(), 'h': screenH.round()},
      'preview': {'w': previewW?.round(), 'h': previewH?.round()},
      'sensor_orientation': sensorOrientation,
      'ratio_preview': ratioPreview,
      'plateforme': plateforme ?? (kIsWeb ? 'web' : Platform.operatingSystem),
    };
  }

  int _tMs() => _debut == null ? 0 : DateTime.now().difference(_debut!).inMilliseconds;

  bool doitPrendreSnapshot(DateTime maintenant) =>
      _active && _images.length < maxImages && maintenant.difference(_dernierSnapshot).inMilliseconds >= 750;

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
      'ancres': [
        for (final a in ancres)
          {
            'n': a.bouteille.vin.name,
            'bb': [
              double.parse(a.ymin.toStringAsFixed(3)),
              double.parse(a.xmin.toStringAsFixed(3)),
              double.parse(a.ymax.toStringAsFixed(3)),
              double.parse(a.xmax.toStringAsFixed(3)),
            ],
          },
      ],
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
  }) {
    if (!_active) return;
    final now = DateTime.now();
    if (now.difference(_dernierSample).inMilliseconds < 250) return;
    _dernierSample = now;
    _log({
      't_ms': _tMs(),
      'type': 'ncc',
      'dx': double.parse(dx.toStringAsFixed(4)),
      'dy': double.parse(dy.toStringAsFixed(4)),
      'inliers': inliers,
      'nettete': double.parse(nettete.toStringAsFixed(1)),
      'stable': stable,
      'couverte': couverte,
      'ancres': nbAncres,
    });
  }

  void noterScanIa({
    required int captureId,
    required String phase,
    int? dureeMs,
    int? nbVins,
    int? bytesEnvoyes,
    String? erreur,
    List<Map<String, dynamic>>? vinsBruts,
  }) {
    if (!_active) return;
    _log({
      't_ms': _tMs(),
      'type': 'scan_ia',
      'capture_id': captureId,
      'phase': phase,
      if (dureeMs != null) 'duree_ms': dureeMs,
      if (nbVins != null) 'nb_vins': nbVins,
      if (bytesEnvoyes != null) 'bytes_envoyes': bytesEnvoyes,
      if (erreur != null) 'erreur': erreur,
      if (vinsBruts != null) 'vins': vinsBruts,
    });
  }

  void _log(Map<String, dynamic> evt) {
    if (_evenements.length < maxEvenements) {
      _evenements.add(evt);
    }
  }

  /// Arrête l'enregistrement et génère une archive `.zip` auto-portante prête au partage.
  Future<File?> arreterEtExporterZip() async {
    if (!_active) return null;
    _active = false;
    final archive = Archive();
    final jsonBytes = utf8.encode(const JsonEncoder.withIndent('  ').convert({
      'meta': _meta,
      'duree_ms': _tMs(),
      'nb_images': _images.length,
      'evenements': _evenements,
    }));
    archive.addFile(ArchiveFile('telemetry.json', jsonBytes.length, jsonBytes));
    for (final im in _images) {
      archive.addFile(ArchiveFile(im.nom, im.bytes.length, im.bytes));
    }
    final zipBytes = ZipEncoder().encode(archive);
    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-').substring(0, 19);
    final file = File('${dir.path}/chatmelier_ar_debug_$ts.zip');
    await file.writeAsBytes(zipBytes, flush: true);
    return file;
  }

  void annuler() {
    _active = false;
    _evenements.clear();
    _images.clear();
  }
}
