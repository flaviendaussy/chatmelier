import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/detecteur_bouteilles_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/boite_noire_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/detecteur_contours_bouteilles.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _grilleTexturee() {
  const w = TrackerArRayon.grilleW;
  const h = TrackerArRayon.grilleH;
  final g = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final v1 = math.sin(x * 0.14) * 55.0;
      final v2 = math.cos(y * 0.11) * 45.0;
      final v3 = (x > 22 && x < 38 && y > 36 && y < 110) ? 75.0 : 0.0;
      final v4 = (x > 68 && x < 84 && y > 48 && y < 126) ? -65.0 : 0.0;
      g[y * w + x] = (128.0 + v1 + v2 + v3 + v4).clamp(0.0, 255.0).round();
    }
  }
  return g;
}

void main() {
  group('BoiteNoireAr V3', () {
    test('sérialise accel.bin, ocr_local complet, ncc diagnostique, scan_ia et eviction_ancre', () {
      final bn = BoiteNoireAr();
      bn.demarrer(
        screenW: 412,
        screenH: 915,
        previewW: 720,
        previewH: 1280,
        sensorOrientation: 90,
        plateforme: 'android',
        appVersion: '1.39.1+126',
        tailleCacheLocal: 142,
        detecteurNeuralDispo: true,
      );
      bn.noterGyroscope(omegaX: 0.1, omegaY: -0.2, omegaZ: 0.0, tMs: 10);
      bn.noterAccelerometre(ax: 0.2, ay: 9.75, az: 0.5, tMs: 12);
      bn.noterOcrLocal(
        nbLignes: 2,
        dureeMs: 28,
        nbMatchs: 1,
        nbNeuraux: 1,
        extraits: const ['Château Tempier', 'Bandol 2020'],
        lignes: const [
          LigneOcrAr(texte: 'Château Tempier', ymin: 0.35, xmin: 0.22, ymax: 0.42, xmax: 0.38),
          LigneOcrAr(texte: 'Bandol 2020', ymin: 0.44, xmin: 0.23, ymax: 0.49, xmax: 0.37),
        ],
        boitesNeurales: const [
          ContourBouteilleDetecte(
            xmin: 0.20,
            ymin: 0.22,
            xmax: 0.40,
            ymax: 0.72,
            labelYmin: 0.35,
            labelYmax: 0.62,
            confiance: 0.87,
            estNeural: true,
          ),
        ],
        tMs: 50,
      );
      bn.noterOptique(
        dx: 0.01,
        dy: -0.005,
        inliers: 7,
        nettete: 12.4,
        stable: false,
        couverte: false,
        nbAncres: 1,
        fovH: 0.84,
        nbContours: 3,
        zoom: 1.0,
        bloqueurScan: 'instable',
        luminance: 118.2,
        ev: -0.7,
        nbSlamCles: 2,
        tMs: 100,
      );
      bn.noterScanIa(
        captureId: 1,
        phase: 'fin',
        voie: 'ocr_texte',
        dureeMs: 420,
        nbVins: 2,
        modele: 'pg_trgm_vector',
        nbDbHits: 2,
        nbNonResolus: 0,
        tMs: 520,
      );
      bn.noterEvictionAncre(
        nom: 'Bandol Tempier',
        raison: 'template_perdu',
        echecs: 5,
        tMs: 900,
      );

      final zipBytes = bn.encoderArchiveBytes();
      final archive = ZipDecoder().decodeBytes(zipBytes);
      final noms = {for (final f in archive.files) f.name};

      expect(noms, contains('telemetry.json'));
      expect(noms, contains('gyro.bin'));
      expect(noms, contains('accel.bin'));

      final telFile = archive.files.firstWhere((f) => f.name == 'telemetry.json');
      final tel = jsonDecode(utf8.decode(telFile.content as List<int>)) as Map<String, dynamic>;
      expect(tel['format'], 3);
      expect(tel['nb_samples_accel'], 1);
      final meta = tel['meta'] as Map<String, dynamic>;
      expect(meta['app_version'], '1.39.1+126');
      expect(meta['cache_local_taille'], 142);
      expect(meta['detecteur_neural_dispo'], isTrue);

      final evs = (tel['evenements'] as List).cast<Map<String, dynamic>>();
      final ocrEv = evs.firstWhere((e) => e['type'] == 'ocr_local');
      expect((ocrEv['lignes'] as List).length, 2);
      expect((ocrEv['boites_neurales'] as List).length, 1);

      final nccEv = evs.firstWhere((e) => e['type'] == 'ncc');
      expect(nccEv['blq'], 'instable');
      expect(nccEv['lum'], 118.2);
      expect(nccEv['ev'], -0.7);
      expect(nccEv['slam_k'], 2);

      final scanEv = evs.firstWhere((e) => e['type'] == 'scan_ia');
      expect(scanEv['modele'], 'pg_trgm_vector');
      expect(scanEv['nb_db_hits'], 2);
      expect(scanEv['nb_non_resolus'], 0);

      final evictEv = evs.firstWhere((e) => e['type'] == 'eviction_ancre');
      expect(evictEv['raison'], 'template_perdu');
      expect(evictEv['echecs'], 5);
    });
  });

  group('DetecteurBouteillesArService.detecterBouteillesAvecStatut', () {
    test('retourne actif: false hors plateforme native', () async {
      final svc = DetecteurBouteillesArService();
      final res = await svc.detecterBouteillesAvecStatut(Uint8List.fromList([1, 2, 3]));
      expect(res.actif, isFalse);
      expect(res.contours, isEmpty);
    });
  });

  group('TrackerArRayon — sortie du champ', () {
    test('un grand déplacement cache la bulle sans l’oublier', () {
      final tracker = TrackerArRayon();
      final evictions = <(String, String)>[];
      tracker.onEvictionAncre = (nom, raison, _) => evictions.add((nom, raison));

      final gRef = _grilleTexturee();
      final t0 = DateTime(2026, 12, 30, 12, 0, 0);
      tracker.traiterTrameOptique(gRef, t0);

      final cap = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cap, const [
        BouteilleEnRayon(
          vin: MenuWine(id: 'v1', name: 'Pibarnon', producer: 'Pibarnon', wineType: 'red'),
          boite: BoiteBouteille(ymin: 0.25, xmin: 0.20, ymax: 0.72, xmax: 0.35),
        ),
      ]);

      // On tourne le dos au rayon, images floues : rien à dessiner, mais le vin reste connu.
      final gFlou = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH)
        ..fillRange(0, TrackerArRayon.grilleW * TrackerArRayon.grilleH, 120);
      tracker.integrerGyroscope(omegaX: 0, omegaY: 0, omegaZ: 0, maintenant: t0.add(const Duration(milliseconds: 20)));
      for (var i = 1; i <= 30; i++) {
        tracker.integrerGyroscope(
          omegaX: 0,
          omegaY: -2.0,
          omegaZ: 0,
          maintenant: t0.add(Duration(milliseconds: 20 + i * 50)),
        );
        tracker.traiterTrameOptique(gFlou, t0.add(Duration(milliseconds: 25 + i * 50)));
      }
      expect(evictions, isEmpty);
      expect(tracker.ancres.single.bouteille.vin.name, 'Pibarnon');
      expect(tracker.traiterTrameOptique(gFlou, t0.add(const Duration(seconds: 2))).ancresVisibles, isEmpty);
    });
  });
}
