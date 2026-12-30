// ignore_for_file: avoid_print
@Tags(['bench'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/detecteur_contours_bouteilles.dart';
import 'package:chatmelier/features/rayon_scan/domain/empreinte_etiquette.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:chatmelier/shared/utils/sans_accents.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Banc d'essai AR hors-ligne : rejoue de manière déterministe toutes les archives
/// `BoiteNoireAr` (V1 `frames/*.jpg` ou V2 `grids.bin` + `gyro.bin`) à travers le vrai
/// [TrackerArRayon], calcule des KPIs objectifs auto-supervisés et produit les traces
/// JSON destinées à `tool/ar_bench/bench_ar.py`.
///
/// Lancement :
///   CHATMELIER_AR_SESSIONS_DIR=~/Documents/Chatmelier/ar_sessions \
///     flutter test --run-skipped --tags bench test/_bench/banc_ar_replay_test.dart
void main() {
  test('rejouer les sessions AR et générer le scorecard', () {
    final home = Platform.environment['HOME'] ?? '';
    final zipUnique = Platform.environment['CHATMELIER_AR_ZIP'] ?? '';
    final dirPath = Platform.environment['CHATMELIER_AR_SESSIONS_DIR'] ??
        (home.isEmpty ? '' : '$home/Documents/Chatmelier/ar_sessions');
    final outDirPath = Platform.environment['CHATMELIER_AR_OUT_DIR'] ??
        (dirPath.isEmpty ? '' : '$dirPath/_out');

    final fichiers = <File>[];
    if (zipUnique.isNotEmpty) {
      final f = File(zipUnique);
      if (f.existsSync()) fichiers.add(f);
    } else if (dirPath.isNotEmpty) {
      final d = Directory(dirPath);
      if (d.existsSync()) {
        for (final ent in d.listSync()) {
          if (ent is File && ent.path.toLowerCase().endsWith('.zip')) {
            fichiers.add(ent);
          }
        }
        fichiers.sort((a, b) => a.path.compareTo(b.path));
      }
    }

    if (fichiers.isEmpty) {
      return markTestSkipped(
        'Aucune archive .zip trouvée (CHATMELIER_AR_ZIP ou CHATMELIER_AR_SESSIONS_DIR).',
      );
    }

    final outDir = Directory(outDirPath.isNotEmpty ? outDirPath : '${fichiers.first.parent.path}/_out');
    outDir.createSync(recursive: true);

    final resultatsSessions = <Map<String, dynamic>>[];
    for (final zipFile in fichiers) {
      final stem = zipFile.uri.pathSegments.last.replaceAll(RegExp(r'\.zip$', caseSensitive: false), '');
      final replay = _rejouerArchive(zipFile, stem);
      final simules = <Map<String, dynamic>>[];
      _rejouerArchive(zipFile, stem, scansSimules: simules);
      (replay.summary['kpis'] as Map<String, dynamic>)['nb_scans_simules'] = simules.length;
      replay.fullJson['scans_simules'] = simules;
      resultatsSessions.add(replay.summary);

      final outFile = File('${outDir.path}/$stem.replay.json');
      outFile.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(replay.fullJson));

      final k = replay.summary['kpis'] as Map<String, dynamic>;
      print(
        '[$stem] v${replay.summary['format']} · '
        'trames=${k['nb_trames_optiques']} gyro=${k['nb_samples_gyro']} · '
        'rescan_err=${k['re_scan_err_median_pct']}% · '
        'dup=${k['duplicate_frame_rate']}% · '
        'bloated=${k['bloated_box_frames']} · '
        'maxW=${k['max_box_w']} maxH=${k['max_box_h']} · '
        'fovSpan=${k['fov_span']}',
      );
    }

    final scorecard = {
      'genere_le': DateTime.now().toUtc().toIso8601String(),
      'nb_sessions': resultatsSessions.length,
      'agregat': _agreger(resultatsSessions),
      'sessions': resultatsSessions,
    };
    File('${outDir.path}/scorecard.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(scorecard));
    print('Scorecard écrit : ${outDir.path}/scorecard.json');
  });
}

class _EvtTimeline {
  final int tMs;
  final int priorite;
  final String kind;
  final Object payload;

  const _EvtTimeline(this.tMs, this.priorite, this.kind, this.payload);
}

class _ResultatRejeu {
  final Map<String, dynamic> summary;
  final Map<String, dynamic> fullJson;

  const _ResultatRejeu(this.summary, this.fullJson);
}

/// Durée d'une réponse de l'IA dans la simulation : la médiane des scans réels qui ont rendu des vins.
const int _reponseSimuleeMs = 3000;

/// Avec [scansSimules], les scans et les réponses enregistrés sont ignorés : le banc déclenche lui-même,
/// aux conditions de l'écran, et note quand et quelles étagères partiraient. Il suppose que chaque photo
/// rend au moins un vin ; il ne dit rien de ce que l'IA lirait.
_ResultatRejeu _rejouerArchive(File zipFile, String stem, {List<Map<String, dynamic>>? scansSimules}) {
  final archive = ZipDecoder().decodeBytes(zipFile.readAsBytesSync());
  final parNom = <String, ArchiveFile>{
    for (final f in archive.files)
      if (f.isFile) f.name: f,
  };

  final telemetryFile = parNom['telemetry.json'];
  if (telemetryFile == null) {
    throw StateError('telemetry.json manquant dans ${zipFile.path}');
  }
  final telemetry = jsonDecode(utf8.decode(telemetryFile.content as List<int>)) as Map<String, dynamic>;
  final meta = (telemetry['meta'] as Map?)?.cast<String, dynamic>() ?? const {};
  final format = (telemetry['format'] as num?)?.toInt() ?? (meta['format'] as num?)?.toInt() ?? 1;
  final evenements = ((telemetry['evenements'] as List?) ?? const [])
      .whereType<Map>()
      .map((e) => e.cast<String, dynamic>())
      .toList();

  final timeline = <_EvtTimeline>[];
  var nbGrillesV2 = 0;
  var nbSamplesGyro = 0;
  final framesMetaParTMs = <int, Map<String, dynamic>>{};
  final capturesAvecVinFlux = <int>{};

  // 1. Gyroscope 50 Hz (V2 `gyro.bin`)
  final gyroFile = parNom['gyro.bin'];
  if (gyroFile != null) {
    final bytes = Uint8List.fromList(gyroFile.content as List<int>);
    final bd = ByteData.sublistView(bytes);
    final n = bytes.length ~/ 16;
    nbSamplesGyro = n;
    for (var i = 0; i < n; i++) {
      final off = i * 16;
      final tMs = bd.getInt32(off, Endian.little);
      final wx = bd.getFloat32(off + 4, Endian.little);
      final wy = bd.getFloat32(off + 8, Endian.little);
      final wz = bd.getFloat32(off + 12, Endian.little);
      timeline.add(_EvtTimeline(tMs, 0, 'gyro', (wx: wx, wy: wy, wz: wz)));
    }
  }

  // 1b. Accéléromètre (V3 `accel.bin`)
  final accelFile = parNom['accel.bin'];
  if (accelFile != null) {
    final bytes = Uint8List.fromList(accelFile.content as List<int>);
    final bd = ByteData.sublistView(bytes);
    final n = bytes.length ~/ 16;
    for (var i = 0; i < n; i++) {
      final off = i * 16;
      final tMs = bd.getInt32(off, Endian.little);
      final ax = bd.getFloat32(off + 4, Endian.little);
      final ay = bd.getFloat32(off + 8, Endian.little);
      final az = bd.getFloat32(off + 12, Endian.little);
      timeline.add(_EvtTimeline(tMs, 0, 'accel', (ax: ax, ay: ay, az: az)));
    }
  }

  // 2. Grilles optiques 15 Hz sans perte (V2 `grids.bin`)
  final gridsFile = parNom['grids.bin'];
  final gridsMeta = (telemetry['grids_meta'] as Map?)?.cast<String, dynamic>();
  final aGrillesV2 = gridsFile != null && gridsMeta != null;
  if (aGrillesV2) {
    final w = (gridsMeta['w'] as num?)?.toInt() ?? TrackerArRayon.grilleW;
    final h = (gridsMeta['h'] as num?)?.toInt() ?? TrackerArRayon.grilleH;
    final taille = w * h;
    final tList = ((gridsMeta['t_ms'] as List?) ?? const []).map((e) => (e as num).toInt()).toList();
    final bytes = Uint8List.fromList(gridsFile.content as List<int>);
    final n = math.min(tList.length, bytes.length ~/ taille);
    nbGrillesV2 = n;
    for (var i = 0; i < n; i++) {
      final grille = Uint8List.sublistView(bytes, i * taille, (i + 1) * taille);
      timeline.add(_EvtTimeline(tList[i], 2, 'grille', (grille: grille, frameFile: null, frameEvt: null)));
    }
  }

  // 2b. L'instant réel de chaque photo. La boîte noire note l'heure d'ENVOI, 0,1 à 1,3 s après la prise de
  // vue (OCR, encodage) ; si le téléphone bouge entre-temps, toutes les bulles rejouées sont décalées.
  final instantsPhoto = <int, int>{};
  if (aGrillesV2) {
    final grilles = [
      for (final ev in timeline)
        if (ev.kind == 'grille')
          (tMs: ev.tMs, grille: (ev.payload as ({Uint8List grille, String? frameFile, Map<String, dynamic>? frameEvt})).grille),
    ];
    for (final e in evenements) {
      if (e['type'] != 'scan_ia' || e['phase'] != 'envoi') continue;
      final cid = (e['capture_id'] as num?)?.toInt() ?? 0;
      final envoi = (e['t_ms'] as num?)?.toInt() ?? 0;
      instantsPhoto.putIfAbsent(cid, () => envoi);
      final photo = parNom[e['scan_file']];
      if (photo == null || e['voie'] == 'vision_collage') continue;
      final instant = _instantDeLaPhoto(Uint8List.fromList(photo.content as List<int>), e['bande'], envoi, grilles);
      if (instant != null) instantsPhoto[cid] = math.min(instantsPhoto[cid]!, instant);
    }
    if (scansSimules == null) {
      for (final MapEntry(key: cid, value: tMs) in instantsPhoto.entries) {
        timeline.add(_EvtTimeline(tMs, 3, 'debut_capture', cid));
      }
    }
  }

  // 3. Événements JSON (frames, zoom, reset, vin_flux, scan_ia)
  for (final e in evenements) {
    final tMs = (e['t_ms'] as num?)?.toInt() ?? 0;
    final type = (e['type'] as String?) ?? '';
    switch (type) {
      case 'frame':
        final file = e['file'] as String?;
        framesMetaParTMs[tMs] = e;
        if (aGrillesV2) {
          timeline.add(_EvtTimeline(tMs, 4, 'frame_snap', e));
        } else if (file != null && parNom.containsKey(file)) {
          final grille = _decoderJpegEnGrille(
            Uint8List.fromList(parNom[file]!.content as List<int>),
            TrackerArRayon.grilleW,
            TrackerArRayon.grilleH,
          );
          if (grille != null) {
            timeline.add(_EvtTimeline(tMs, 2, 'grille', (grille: grille, frameFile: file, frameEvt: e)));
          }
        }
      case 'zoom':
        timeline.add(_EvtTimeline(tMs, 1, 'zoom', e));
      case 'reset':
        timeline.add(_EvtTimeline(tMs, 1, 'reset', e));
      case 'vin_flux':
        if (scansSimules != null) break;
        final cid = (e['capture_id'] as num?)?.toInt();
        if (cid != null) capturesAvecVinFlux.add(cid);
        timeline.add(_EvtTimeline(tMs, 3, 'vin_flux', e));
      case 'scan_ia':
        if (scansSimules != null) break;
        timeline.add(_EvtTimeline(tMs, 3, 'scan_ia', e));
      case 'ocr_local':
        timeline.add(_EvtTimeline(tMs, 2, 'ocr_local', e));
    }
  }

  timeline.sort((a, b) {
    final c = a.tMs.compareTo(b.tMs);
    return c != 0 ? c : a.priorite.compareTo(b.priorite);
  });

  // Initialisation du tracker
  final tracker = TrackerArRayon();
  var nbEvictions = 0;
  final evictionsParRaison = <String, int>{};
  var ocrReplayHits = 0;
  tracker.onEvictionAncre = (_, raison, __) {
    nbEvictions++;
    evictionsParRaison[raison] = (evictionsParRaison[raison] ?? 0) + 1;
  };
  final ancresInitialesRaw = ((meta['ancres_initiales'] as List?) ?? const []).whereType<Map>();
  final ancresInitiales = <AncreBouteilleAr>[];
  var idGen = 1;
  for (final raw in ancresInitialesRaw) {
    final ancre = _ancreDepuisJson(raw.cast<String, dynamic>(), idGen++);
    if (ancre != null) ancresInitiales.add(ancre);
  }
  if (ancresInitiales.isNotEmpty || meta['fov_h_initial'] != null || meta['fov_v_initial'] != null) {
    tracker.restaurerEtatInitialPourRejeu(
      ancres: ancresInitiales,
      fovH: (meta['fov_h_initial'] as num?)?.toDouble(),
      fovV: (meta['fov_v_initial'] as num?)?.toDouble(),
    );
  }

  final origine = DateTime.utc(2026, 1, 1);
  final mapCaptures = <int, int>{};
  final bandesLarges = <int, ({double y0, double y1})>{};

  ({int cid, int finMs, ({double y0, double y1})? bande})? scanSimule;

  // Accumulateurs KPI
  final rescanErrorsPct = <double>[];
  final rescanIous = <double>[];
  // Même mesure, mais sur la seule vraie dérive : une identité fiable (jamais « Malbec » seul, qui
  // peut désigner la bouteille d'à côté) relue par une AUTRE capture que celle qui l'a posée.
  final rescanFiablesPct = <double>[];
  final jitterPct = <double>[];
  final inliersList = <int>[];
  final contoursList = <int>[];
  final fovList = <double>[];

  var nbTramesOptiques = 0;
  var nbTramesSuiviValide = 0;
  var nbTramesStables = 0;
  var nbTramesRayonLarge = 0;
  var nbTramesDup = 0;
  var nbTramesDupRangee = 0;
  var nbAncresVisibles = 0;
  var nbAncresVerifiables = 0;
  var nbAncresCalees = 0;
  int? premierPretMs;
  int? finScanVideMs;
  final delaisApresVideMs = <int>[];
  var nbTramesBloated = 0;
  var nbTramesOffscreen = 0;
  var maxBoxW = 0.0;
  var maxBoxH = 0.0;
  var nbScansIa = 0;
  var nbAncresFinal = 0;

  var liveMaxAncres = 0;
  var liveMaxBoxW = 0.0;
  var liveMaxBoxH = 0.0;
  var liveDupFrames = 0;
  var liveFramesCount = 0;

  Map<String, Offset> prevStableCentres = {};
  EtatSuiviAr? dernierEtat;
  final traceFrames = <Map<String, dynamic>>[];

  void mesurerRescan(BouteilleEnRayon b, int captureCourante) {
    final bb = b.boite;
    if (bb == null) return;
    final idB = _cleIdentite(b);
    if (idB.isEmpty) return;
    final cxB = (bb.xmin + bb.xmax) * 0.5;
    final cyB = (bb.ymin + bb.ymax) * 0.5;
    AncreBouteilleAr? meilleure;
    var bestDist = double.infinity;
    var bestDistFiable = double.infinity;
    final fiable = EmpreinteEtiquette.estIdentiteFiable(nom: b.vin.name, producteur: b.vin.producer);
    for (final a in tracker.ancres) {
      if (_cleIdentite(a.bouteille) != idB) continue;
      final cxA = (a.xmin + a.xmax) * 0.5;
      final cyA = (a.ymin + a.ymax) * 0.5;
      final d = math.sqrt((cxA - cxB) * (cxA - cxB) + (cyA - cyB) * (cyA - cyB));
      if (d < bestDist) {
        bestDist = d;
        meilleure = a;
      }
      if (fiable && a.zoneId != captureCourante && d < bestDistFiable) bestDistFiable = d;
    }
    if (bestDistFiable.isFinite) rescanFiablesPct.add(bestDistFiable * 100.0);
    if (meilleure != null) {
      rescanErrorsPct.add(bestDist * 100.0);
      final boxA = BoiteBouteille(
        ymin: meilleure.ymin,
        xmin: meilleure.xmin,
        ymax: meilleure.ymax,
        xmax: meilleure.xmax,
      );
      rescanIous.add(boxA.iou(bb));
    }
  }

  // Écart horizontal entre la bulle affichée par le téléphone et la même bulle rejouée (noms uniques à
  // l'écran) : mesure la fidélité du rejeu, pas la qualité du suivi.
  final ecartsAuDirectPct = <double>[];
  void mesurerEcartAuDirect(Map<String, dynamic> frameEvt) {
    final direct = <String, List<BoiteBouteille>>{};
    for (final a in ((frameEvt['ancres'] as List?) ?? const []).whereType<Map>()) {
      final bb = _boiteDepuisListe(a['bb']);
      if (bb != null) direct.putIfAbsent((a['n'] ?? '').toString(), () => []).add(bb);
    }
    for (final a in tracker.ancres) {
      final d = direct[a.bouteille.vin.name];
      if (d == null || d.length != 1 || !a.estVisible) continue;
      ecartsAuDirectPct.add((((d.single.xmin + d.single.xmax) - (a.xmin + a.xmax)) * 0.5).abs() * 100.0);
    }
  }

  void analyserLiveFrame(Map<String, dynamic> frameEvt) {
    liveFramesCount++;
    final liveAncres = ((frameEvt['ancres'] as List?) ?? const []).whereType<Map>().toList();
    if (liveAncres.length > liveMaxAncres) liveMaxAncres = liveAncres.length;
    final vus = <String>{};
    var hasDup = false;
    for (final a in liveAncres) {
      final nm = _normCle((a['n'] ?? '').toString());
      if (nm.isNotEmpty && !vus.add(nm)) hasDup = true;
      final bb = a['bb'];
      if (bb is List && bb.length == 4) {
        final y0 = (bb[0] as num).toDouble();
        final x0 = (bb[1] as num).toDouble();
        final y1 = (bb[2] as num).toDouble();
        final x1 = (bb[3] as num).toDouble();
        liveMaxBoxW = math.max(liveMaxBoxW, (x1 - x0).abs());
        liveMaxBoxH = math.max(liveMaxBoxH, (y1 - y0).abs());
      }
    }
    if (hasDup) liveDupFrames++;
  }

  void enregistrerTraceFrame(int tMs, Map<String, dynamic> frameEvt, EtatSuiviAr? etat) {
    final ancresCourantes = tracker.ancres;
    final bandeLarge = tracker.bandeRayonLargeALire();
    traceFrames.add({
      't_ms': tMs,
      'file': frameEvt['file'],
      'live_ancres': ((frameEvt['ancres'] as List?) ?? const []).whereType<Map>().toList(),
      'replay_ancres': [for (final a in ancresCourantes) _serialiserAncreTrace(a)],
      'contours': [
        if (etat != null)
          for (final c in etat.contoursDetectes)
            [
              _r(c.boite.ymin, 3),
              _r(c.boite.xmin, 3),
              _r(c.boite.ymax, 3),
              _r(c.boite.xmax, 3),
            ],
      ],
      'inliers': etat?.inliers ?? 0,
      'nettete': _r(etat?.nettete ?? 0.0, 1),
      'stable': etat?.estStable ?? false,
      'suivi_valide': etat?.suiviValide ?? true,
      'fov_h': _r(tracker.fovHorizontalEstime, 3),
      'nb_ancres': ancresCourantes.length,
      if (tracker.rayonLarge) 'rayon_large': true,
      if (bandeLarge != null) 'bande_large': [_r(bandeLarge.y0, 3), _r(bandeLarge.y1, 3)],
    });
  }

  // Exécution déterministe de la timeline
  for (final ev in timeline) {
    final maintenant = origine.add(Duration(milliseconds: math.max(0, ev.tMs)));
    switch (ev.kind) {
      case 'gyro':
        final g = ev.payload as ({double wx, double wy, double wz});
        tracker.integrerGyroscope(
          omegaX: g.wx,
          omegaY: g.wy,
          omegaZ: g.wz,
          maintenant: maintenant,
        );
      case 'accel':
        final a = ev.payload as ({double ax, double ay, double az});
        tracker.integrerAccelerometre(ax: a.ax, ay: a.ay, az: a.az);
      case 'ocr_local':
        final e = ev.payload as Map<String, dynamic>;
        final boitesRaw = (e['boites_neurales'] as List?) ?? const [];
        final boitesNeurales = <ContourBouteilleDetecte>[];
        for (final br in boitesRaw) {
          if (br is List && br.length >= 4) {
            final y0 = (br[0] as num).toDouble();
            final x0 = (br[1] as num).toDouble();
            final y1 = (br[2] as num).toDouble();
            final x1 = (br[3] as num).toDouble();
            final s = br.length >= 5 ? (br[4] as num).toDouble() : 0.6;
            final h = (y1 - y0).clamp(0.01, 1.0);
            boitesNeurales.add(ContourBouteilleDetecte(
              xmin: x0,
              ymin: y0,
              xmax: x1,
              ymax: y1,
              labelYmin: y0 + h * 0.28,
              labelYmax: y0 + h * 0.80,
              confiance: s,
              estNeural: true,
            ));
          }
        }
        if (e.containsKey('boites_neurales') || boitesNeurales.isNotEmpty) {
          tracker.injecterContoursNeuraux(boitesNeurales, maintenant);
        }
        final lignesRaw = (e['lignes'] as List?) ?? const [];
        if (lignesRaw.isNotEmpty) {
          final lignes = <LigneOcrAr>[];
          for (final lr in lignesRaw) {
            if (lr is! Map) continue;
            final txt = (lr['t'] ?? '').toString();
            final bb = lr['bb'];
            if (txt.isEmpty || bb is! List || bb.length != 4) continue;
            lignes.add(LigneOcrAr(
              texte: txt,
              ymin: (bb[0] as num).toDouble(),
              xmin: (bb[1] as num).toDouble(),
              ymax: (bb[2] as num).toDouble(),
              xmax: (bb[3] as num).toDouble(),
            ));
          }
          if (lignes.isNotEmpty) {
            final hits = MoteurReconnaissanceLocaleAr.reconnaitreBouteilles(
              lignes: lignes,
              contours: tracker.derniersContours,
              ancresExistantes: tracker.ancres,
              contexteCave: const ContexteDeCave(),
              entreesCache: const [],
            );
            ocrReplayHits += hits.length;
          }
        }
      case 'zoom':
        final z = ev.payload as Map<String, dynamic>;
        final ratio = (z['ratio'] as num?)?.toDouble();
        if (ratio != null) tracker.appliquerChangementZoom(ratio);
      case 'reset':
        tracker.reinitialiser();
        mapCaptures.clear();
        prevStableCentres.clear();
      case 'grille':
        final payload = ev.payload as ({Uint8List grille, String? frameFile, Map<String, dynamic>? frameEvt});
        final etat = tracker.traiterTrameOptique(payload.grille, maintenant);
        dernierEtat = etat;
        nbTramesOptiques++;
        if (scansSimules != null) {
          final enVol = scanSimule;
          if (enVol != null && ev.tMs >= enVol.finMs) {
            tracker.finaliserCaptureFlux(enVol.cid, nbVinsRecus: 1, bande: enVol.bande, maintenant: maintenant);
            scanSimule = null;
          } else if (enVol == null &&
              etat.estStable &&
              etat.sceneContientBouteilles &&
              !etat.zoneCouranteCouverte &&
              !tracker.plafondAtteint) {
            final bande = tracker.bandeRayonLargeALire();
            scansSimules.add({
              't_ms': ev.tMs,
              'fin_ms': ev.tMs + _reponseSimuleeMs,
              'rayon_large': tracker.rayonLarge,
              if (bande != null) 'bande': [_r(bande.y0, 3), _r(bande.y1, 3)],
            });
            scanSimule = (cid: tracker.demarrerCaptureZone(), finMs: ev.tMs + _reponseSimuleeMs, bande: bande);
          }
        }
        if (etat.suiviValide) nbTramesSuiviValide++;
        if (etat.estStable) nbTramesStables++;
        if (tracker.rayonLarge) nbTramesRayonLarge++;
        inliersList.add(etat.inliers);
        contoursList.add(etat.contoursDetectes.length);
        fovList.add(tracker.fovHorizontalEstime);

        final vus = <String>{};
        var hasDup = false;
        var hasBloated = false;
        var hasOffscreen = false;
        final curCentres = <String, Offset>{};
        for (final a in etat.ancres) {
          final id = _cleIdentite(a.bouteille);
          if (id.isNotEmpty && !vus.add(id)) hasDup = true;
          final w = (a.xmax - a.xmin).abs();
          final h = (a.ymax - a.ymin).abs();
          if (w > maxBoxW) maxBoxW = w;
          if (h > maxBoxH) maxBoxH = h;
          if (w > 0.44 || h > 0.80) hasBloated = true;
          final c = a.centre;
          if (c.dx < -0.25 || c.dx > 1.25 || c.dy < -0.25 || c.dy > 1.25) {
            hasOffscreen = true;
          }
          if (etat.estStable && id.isNotEmpty) {
            curCentres[id] = c;
            final prev = prevStableCentres[id];
            if (prev != null) {
              final d = math.sqrt((c.dx - prev.dx) * (c.dx - prev.dx) + (c.dy - prev.dy) * (c.dy - prev.dy));
              jitterPct.add(d * 100.0);
            }
          }
        }
        prevStableCentres = etat.estStable ? curCentres : {};
        if (etat.estStable && etat.sceneContientBouteilles) {
          premierPretMs ??= ev.tMs;
          final finVide = finScanVideMs;
          if (finVide != null) {
            delaisApresVideMs.add(ev.tMs - finVide);
            finScanVideMs = null;
          }
        }
        if (_doublonDeRangee(etat.ancres)) nbTramesDupRangee++;
        for (final a in etat.ancres) {
          if (!a.estVisible) continue;
          nbAncresVisibles++;
          final calee = _ancreCalee(payload.grille, a);
          if (calee == null) continue;
          nbAncresVerifiables++;
          if (calee) nbAncresCalees++;
        }
        if (hasDup) nbTramesDup++;
        if (hasBloated) nbTramesBloated++;
        if (hasOffscreen) nbTramesOffscreen++;

        if (payload.frameEvt != null) {
          analyserLiveFrame(payload.frameEvt!);
          enregistrerTraceFrame(ev.tMs, payload.frameEvt!, etat);
        }
      case 'frame_snap':
        final frameEvt = ev.payload as Map<String, dynamic>;
        analyserLiveFrame(frameEvt);
        mesurerEcartAuDirect(frameEvt);
        enregistrerTraceFrame(ev.tMs, frameEvt, dernierEtat);
      case 'debut_capture':
        final cid = ev.payload as int;
        if (!mapCaptures.containsKey(cid)) {
          nbScansIa++;
          mapCaptures[cid] = tracker.demarrerCaptureZone();
        }
      case 'vin_flux':
        final e = ev.payload as Map<String, dynamic>;
        final rawCid = (e['capture_id'] as num?)?.toInt() ?? 0;
        final trackerCid = mapCaptures.putIfAbsent(rawCid, tracker.demarrerCaptureZone);
        final vinMap = (e['vin'] as Map?)?.cast<String, dynamic>();
        if (vinMap != null) {
          final b = _bouteilleDepuisJson(vinMap, idGen++);
          mesurerRescan(b, trackerCid);
          tracker.integrerVinEnFlux(trackerCid, b);
        }
      case 'scan_ia':
        final e = ev.payload as Map<String, dynamic>;
        final phase = (e['phase'] as String?) ?? '';
        final rawCid = (e['capture_id'] as num?)?.toInt() ?? 0;
        if (phase == 'envoi') {
          final bd = e['bande'];
          if (e['rayon_large'] == true && bd is List && bd.length == 2) {
            bandesLarges[rawCid] = (y0: (bd[0] as num).toDouble(), y1: (bd[1] as num).toDouble());
          }
          if (!mapCaptures.containsKey(rawCid)) {
            nbScansIa++;
            mapCaptures[rawCid] = tracker.demarrerCaptureZone();
          }
        } else if (phase == 'fin') {
          if (!mapCaptures.containsKey(rawCid)) nbScansIa++;
          final trackerCid = mapCaptures.putIfAbsent(rawCid, tracker.demarrerCaptureZone);
          final vins = ((e['vins'] as List?) ?? const []).whereType<Map>().toList();
          if (!capturesAvecVinFlux.contains(rawCid)) {
            for (final v in vins) {
              final b = _bouteilleDepuisJson(v.cast<String, dynamic>(), idGen++);
              mesurerRescan(b, trackerCid);
              tracker.integrerVinEnFlux(trackerCid, b);
            }
          }
          final masques = <BoiteBouteille>[];
          for (final m in ((e['masques'] as List?) ?? const [])) {
            final bb = _boiteDepuisListe(m);
            if (bb != null) masques.add(bb);
          }
          tracker.finaliserCaptureFlux(
            trackerCid,
            masques: masques,
            nbVinsRecus: vins.length,
            bande: bandesLarges.remove(rawCid),
            lectureParTexte: e['voie'] == 'ocr_texte',
            maintenant: maintenant,
          );
          if (vins.isEmpty && masques.isEmpty) finScanVideMs ??= ev.tMs;
          mapCaptures.remove(rawCid);
        } else if (phase == 'erreur') {
          final trackerCid = mapCaptures.remove(rawCid);
          if (trackerCid != null) tracker.annulerCaptureZone(trackerCid);
        }
    }
  }

  nbAncresFinal = tracker.ancres.length;
  final fovMin = fovList.isEmpty ? TrackerArRayon.fovHorizontalRad : fovList.reduce(math.min);
  final fovMax = fovList.isEmpty ? TrackerArRayon.fovHorizontalRad : fovList.reduce(math.max);

  final kpis = <String, dynamic>{
    'nb_trames_optiques': nbTramesOptiques,
    'nb_grilles_v2': nbGrillesV2,
    'nb_samples_gyro': nbSamplesGyro,
    'nb_scans_ia': nbScansIa,
    'nb_ancres_final': nbAncresFinal,
    'nb_reloc_slam': tracker.nbRelocSlam,
    'nb_evictions': nbEvictions,
    'evictions_par_raison': evictionsParRaison,
    'ecart_au_direct_pct': ecartsAuDirectPct.isEmpty ? null : _r(_percentile(ecartsAuDirectPct, 0.5), 2),
    'premier_pret_ms': premierPretMs,
    'pret_apres_vide_ms': delaisApresVideMs.isEmpty
        ? null
        : (delaisApresVideMs.reduce((a, b) => a + b) / delaisApresVideMs.length).round(),
    'nb_rescan_fiables': rescanFiablesPct.length,
    're_scan_fiable_median_pct': rescanFiablesPct.isEmpty ? null : _r(_percentile(rescanFiablesPct, 0.5), 2),
    'dup_rangee_rate': _r(_pct(nbTramesDupRangee, nbTramesOptiques), 2),
    'ancres_visibles_moy': _r(nbTramesOptiques == 0 ? 0 : nbAncresVisibles / nbTramesOptiques, 2),
    'ancres_calees_pct': nbAncresVerifiables == 0 ? null : _r(_pct(nbAncresCalees, nbAncresVerifiables), 1),
    'ocr_replay_hits': ocrReplayHits,
    'nb_rescan_obs': rescanErrorsPct.length,
    're_scan_err_median_pct': _r(_percentile(rescanErrorsPct, 0.5), 2),
    're_scan_err_p95_pct': _r(_percentile(rescanErrorsPct, 0.95), 2),
    're_scan_iou_median': _r(_percentile(rescanIous, 0.5), 3),
    'duplicate_frame_rate': _r(_pct(nbTramesDup, nbTramesOptiques), 2),
    'bloated_box_frames': nbTramesBloated,
    'max_box_w': _r(maxBoxW, 3),
    'max_box_h': _r(maxBoxH, 3),
    'offscreen_leak_rate': _r(_pct(nbTramesOffscreen, nbTramesOptiques), 2),
    'anchor_jitter_pct': _r(_percentile(jitterPct, 0.5), 3),
    'inliers_median': _r(_percentile(inliersList.map((e) => e.toDouble()).toList(), 0.5), 1),
    'contours_median': _r(_percentile(contoursList.map((e) => e.toDouble()).toList(), 0.5), 1),
    'suivi_valide_pct': _r(_pct(nbTramesSuiviValide, nbTramesOptiques), 1),
    'stable_pct': _r(_pct(nbTramesStables, nbTramesOptiques), 1),
    'rayon_large_pct': _r(_pct(nbTramesRayonLarge, nbTramesOptiques), 1),
    'fov_min': _r(fovMin, 3),
    'fov_max': _r(fovMax, 3),
    'fov_span': _r(fovMax - fovMin, 3),
  };

  final liveVsReplay = <String, dynamic>{
    'live_frames': liveFramesCount,
    'live_max_ancres': liveMaxAncres,
    'live_max_box_w': _r(liveMaxBoxW, 3),
    'live_max_box_h': _r(liveMaxBoxH, 3),
    'live_duplicate_frame_rate': _r(_pct(liveDupFrames, liveFramesCount), 2),
  };

  final summary = <String, dynamic>{
    'session': stem,
    'format': format,
    'duree_ms': (telemetry['duree_ms'] as num?)?.toInt() ?? 0,
    'plateforme': meta['plateforme'] ?? 'unknown',
    'kpis': kpis,
    'live_vs_replay': liveVsReplay,
  };

  final fullJson = <String, dynamic>{
    ...summary,
    'meta': meta,
    'frames': traceFrames,
  };

  return _ResultatRejeu(summary, fullJson);
}

Map<String, dynamic> _agreger(List<Map<String, dynamic>> sessions) {
  double moy(String key) {
    final vals = [
      for (final s in sessions) ((s['kpis'] as Map)[key] as num?)?.toDouble(),
    ].whereType<double>().toList();
    if (vals.isEmpty) return 0.0;
    return _r(vals.reduce((a, b) => a + b) / vals.length, 3);
  }

  int somme(String key) => sessions.fold<int>(
        0,
        (acc, s) => acc + (((s['kpis'] as Map)[key] as num?)?.toInt() ?? 0),
      );

  double maxVal(String key) {
    final vals = [
      for (final s in sessions) ((s['kpis'] as Map)[key] as num?)?.toDouble(),
    ].whereType<double>().toList();
    return vals.isEmpty ? 0.0 : _r(vals.reduce(math.max), 3);
  }

  return {
    're_scan_err_median_pct': moy('re_scan_err_median_pct'),
    're_scan_err_p95_pct': moy('re_scan_err_p95_pct'),
    're_scan_iou_median': moy('re_scan_iou_median'),
    're_scan_fiable_median_pct': moy('re_scan_fiable_median_pct'),
    'duplicate_frame_rate': moy('duplicate_frame_rate'),
    'dup_rangee_rate': moy('dup_rangee_rate'),
    'ancres_visibles_moy': moy('ancres_visibles_moy'),
    'ecart_au_direct_pct': moy('ecart_au_direct_pct'),
    'ancres_calees_pct': moy('ancres_calees_pct'),
    'nb_evictions': somme('nb_evictions'),
    'nb_reloc_slam': somme('nb_reloc_slam'),
    'premier_pret_ms': moy('premier_pret_ms'),
    'pret_apres_vide_ms': moy('pret_apres_vide_ms'),
    'bloated_box_frames': somme('bloated_box_frames'),
    'max_box_w': maxVal('max_box_w'),
    'max_box_h': maxVal('max_box_h'),
    'offscreen_leak_rate': moy('offscreen_leak_rate'),
    'anchor_jitter_pct': moy('anchor_jitter_pct'),
    'inliers_median': moy('inliers_median'),
    'suivi_valide_pct': moy('suivi_valide_pct'),
    'fov_span_max': maxVal('fov_span'),
  };
}

/// L'heure de la grille optique la plus ressemblante à la photo envoyée, dans la seconde et demie qui
/// précède l'envoi ; `null` si aucune ne lui ressemble vraiment.
int? _instantDeLaPhoto(
  Uint8List jpeg,
  Object? bande,
  int envoiMs,
  List<({int tMs, Uint8List grille})> grilles,
) {
  const w = TrackerArRayon.grilleW;
  const h = TrackerArRayon.grilleH;
  var y0 = 0;
  var y1 = h;
  if (bande is List && bande.length == 2) {
    y0 = ((bande[0] as num) * h).floor().clamp(0, h - 10);
    y1 = ((bande[1] as num) * h).ceil().clamp(y0 + 10, h);
  }
  final photo = _decoderJpegEnGrille(jpeg, w, y1 - y0);
  if (photo == null) return null;
  int? meilleur;
  var note = 0.70;
  for (final g in grilles) {
    if (g.tMs < envoiMs - 1500 || g.tMs > envoiMs) continue;
    final n = _ressemblance(photo, Uint8List.sublistView(g.grille, y0 * w, y1 * w));
    if (n > note) {
      note = n;
      meilleur = g.tMs;
    }
  }
  return meilleur;
}

double _ressemblance(Uint8List a, Uint8List b) {
  var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0;
  var n = 0;
  for (var i = 0; i < a.length && i < b.length; i += 3) {
    final x = a[i].toDouble(), y = b[i].toDouble();
    sa += x;
    sb += y;
    saa += x * x;
    sbb += y * y;
    sab += x * y;
    n++;
  }
  final va = saa - sa * sa / n;
  final vb = sbb - sb * sb / n;
  return va < 1 || vb < 1 ? 0.0 : (sab - sa * sb / n) / math.sqrt(va * vb);
}

Uint8List? _decoderJpegEnGrille(Uint8List jpegBytes, int w, int h) {
  final decoded = img.decodeJpg(jpegBytes);
  if (decoded == null) return null;
  final out = Uint8List(w * h);
  final sx = decoded.width / w;
  final sy = decoded.height / h;
  for (var y = 0; y < h; y++) {
    final py = (y * sy).floor().clamp(0, decoded.height - 1);
    final rowOff = y * w;
    for (var x = 0; x < w; x++) {
      final px = (x * sx).floor().clamp(0, decoded.width - 1);
      final p = decoded.getPixel(px, py);
      out[rowOff + x] = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b).round().clamp(0, 255);
    }
  }
  return out;
}

BoiteBouteille? _boiteDepuisListe(Object? raw) {
  if (raw is List && raw.length == 4) {
    final y0 = (raw[0] as num?)?.toDouble();
    final x0 = (raw[1] as num?)?.toDouble();
    final y1 = (raw[2] as num?)?.toDouble();
    final x1 = (raw[3] as num?)?.toDouble();
    if (y0 == null || x0 == null || y1 == null || x1 == null) return null;
    return BoiteBouteille(
      ymin: math.min(y0, y1),
      xmin: math.min(x0, x1),
      ymax: math.max(y0, y1),
      xmax: math.max(x0, x1),
    );
  }
  return null;
}

BouteilleEnRayon _bouteilleDepuisJson(Map<String, dynamic> j, int idNum) {
  final name = (j['n'] ?? '').toString();
  final producer = (j['p'] ?? '').toString();
  final wineType = (j['ty'] ?? 'red').toString();
  final vintage = (j['m'] as num?)?.toInt();
  final appellation = j['ap']?.toString();
  final price = (j['pr'] as num?)?.toDouble();
  final currency = j['cu']?.toString();
  final score = (j['sc'] as num?)?.toDouble();
  return BouteilleEnRayon(
    vin: MenuWine(
      id: 'replay_$idNum',
      name: name,
      producer: producer,
      vintage: vintage,
      wineType: wineType,
      appellation: appellation,
      bottlePrice: price,
      devise: currency,
      userMatchScore: score,
    ),
    boite: _boiteDepuisListe(j['bb']),
  );
}

AncreBouteilleAr? _ancreDepuisJson(Map<String, dynamic> j, int idNum) {
  final bb = _boiteDepuisListe(j['bb']);
  if (bb == null) return null;
  final b = _bouteilleDepuisJson(j, idNum);
  return AncreBouteilleAr(
    bouteille: b,
    ymin: bb.ymin,
    xmin: bb.xmin,
    ymax: bb.ymax,
    xmax: bb.xmax,
    zoneId: (j['z'] as num?)?.toInt() ?? 0,
    depuisCache: j['c'] == true,
    echecsTemplate: (j['ec'] as num?)?.toInt() ?? 0,
  );
}

Map<String, dynamic> _serialiserAncreTrace(AncreBouteilleAr a) => {
      'n': a.bouteille.vin.name,
      if (a.bouteille.vin.producer.isNotEmpty) 'p': a.bouteille.vin.producer,
      if (a.bouteille.vin.wineType.isNotEmpty) 'ty': a.bouteille.vin.wineType,
      if (a.bouteille.vin.bottlePrice != null) 'pr': a.bouteille.vin.bottlePrice,
      if ((a.bouteille.vin.devise ?? '').isNotEmpty) 'cu': a.bouteille.vin.devise,
      if (a.bouteille.vin.userMatchScore != null) 'sc': _r(a.bouteille.vin.userMatchScore!, 1),
      'bb': [_r(a.ymin, 3), _r(a.xmin, 3), _r(a.ymax, 3), _r(a.xmax, 3)],
      'z': a.zoneId,
      if (a.depuisCache) 'c': true,
      if (a.echecsTemplate > 0) 'ec': a.echecsTemplate,
    };

String _normCle(String s) =>
    sansAccents(s).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

String _cleIdentite(BouteilleEnRayon b) {
  final n = _normCle(b.vin.name);
  final p = _normCle(b.vin.producer);
  if (n.isEmpty && p.isEmpty) return '';
  return p.isEmpty ? n : '$p|$n';
}

/// Un vrai doublon : le même vin, au même prix, deux fois sur la MÊME rangée. Deux « Malbec » sur deux
/// étagères (£8 et £10) sont deux vins : le taux historique (`duplicate_frame_rate`) les confond.
bool _doublonDeRangee(List<AncreBouteilleAr> ancres) {
  for (var i = 0; i < ancres.length; i++) {
    final cle = _cleIdentite(ancres[i].bouteille);
    if (cle.isEmpty) continue;
    for (var j = i + 1; j < ancres.length; j++) {
      if (_cleIdentite(ancres[j].bouteille) != cle) continue;
      if ((ancres[i].centre.dy - ancres[j].centre.dy).abs() > 0.14) continue;
      final pa = ancres[i].bouteille.vin.bottlePrice;
      final pb = ancres[j].bouteille.vin.bottlePrice;
      if (pa == null || pb == null || (pa - pb).abs() < 0.01) return true;
    }
  }
  return false;
}

/// L'ancre est-elle encore sur son étiquette dans [grille] ? `null` quand on ne peut pas le dire.
bool? _ancreCalee(Uint8List grille, AncreBouteilleAr a) {
  final tpl = a.templateLabel;
  if (tpl == null) return null;
  final c = a.centreEtiquette;
  final x = (c.dx * TrackerArRayon.grilleW).round();
  final y = (c.dy * TrackerArRayon.grilleH).round();
  if (x < TrackerArRayon.tplHalfW + 1 ||
      x >= TrackerArRayon.grilleW - TrackerArRayon.tplHalfW - 1 ||
      y < TrackerArRayon.tplHalfH + 1 ||
      y >= TrackerArRayon.grilleH - TrackerArRayon.tplHalfH - 1) {
    return null;
  }
  return TrackerArRayon.chercherTemplateLabel(grille, tpl, predX: x, predY: y, rx: 3, ry: 3).zncc >= 0.72;
}

double _pct(int num, int den) => den <= 0 ? 0.0 : (num * 100.0) / den;

double _percentile(List<double> valeurs, double q) {
  if (valeurs.isEmpty) return 0.0;
  final triees = List<double>.from(valeurs)..sort();
  final idx = (q * (triees.length - 1)).clamp(0.0, (triees.length - 1).toDouble());
  final lo = idx.floor();
  final hi = idx.ceil();
  if (lo == hi) return triees[lo];
  final frac = idx - lo;
  return triees[lo] * (1 - frac) + triees[hi] * frac;
}

double _r(double v, int dec) {
  if (!v.isFinite) return 0.0;
  final factor = math.pow(10, dec).toDouble();
  return (v * factor).round() / factor;
}
