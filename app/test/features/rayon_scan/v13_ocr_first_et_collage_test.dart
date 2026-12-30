import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/boite_noire_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/encodeur_trame_camera.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

TrameCameraBrute _trameCouleurDeuxBouteilles(int w, int h) {
  final plan = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      // Gauche : rouge, droite : vert (pour vérifier la juxtaposition correcte des vignettes).
      final r = x < w ~/ 2 ? 200 : 40;
      final g = x < w ~/ 2 ? 50 : 180;
      const b = 60;
      final idx = (y * w + x) * 4;
      plan[idx] = b;
      plan[idx + 1] = g;
      plan[idx + 2] = r;
      plan[idx + 3] = 255;
    }
  }
  return TrameCameraBrute(
    largeur: w,
    hauteur: h,
    estBgra: true,
    plan0: plan,
    bytesPerRow0: w * 4,
  );
}

void main() {
  group('V13 OCR-First & Mini-Crops Collage', () {
    test('preparerColonnesPourOcrCloud filtre les colonnes déjà ancrées, le bruit < 4 lettres, trie centre-first et plafonne à 10', () {
      const ancreExistante = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: 'a0', name: 'Déjà Lu', producer: 'Domaine Test', wineType: 'red'),
        ),
        ymin: 0.25,
        xmin: 0.45,
        ymax: 0.65,
        xmax: 0.55,
        zoneId: 1,
      );

      final cols = <ColonneOcrBouteille>[
        // Bruit (< 4 lettres : prix seul)
        const ColonneOcrBouteille(
          boite: BoiteBouteille(ymin: 0.30, xmin: 0.40, ymax: 0.60, xmax: 0.48),
          lignes: [LigneOcrAr(texte: '£12.50', ymin: 0.40, xmin: 0.40, ymax: 0.45, xmax: 0.48)],
          texte: '£12.50',
        ),
        // Déjà ancrée au centre
        const ColonneOcrBouteille(
          boite: BoiteBouteille(ymin: 0.26, xmin: 0.46, ymax: 0.64, xmax: 0.54),
          lignes: [LigneOcrAr(texte: 'DEJA LU', ymin: 0.40, xmin: 0.46, ymax: 0.45, xmax: 0.54)],
          texte: 'DEJA LU',
        ),
        // 12 colonnes valides réparties à gauche/droite
        for (var i = 0; i < 12; i++)
          ColonneOcrBouteille(
            boite: BoiteBouteille(
              ymin: 0.25,
              xmin: (i * 0.08).clamp(0.0, 0.90),
              ymax: 0.65,
              xmax: (i * 0.08 + 0.07).clamp(0.07, 0.99),
            ),
            lignes: [
              LigneOcrAr(
                texte: 'Domaine Test $i',
                ymin: 0.40,
                xmin: (i * 0.08).clamp(0.0, 0.90),
                ymax: 0.46,
                xmax: (i * 0.08 + 0.07).clamp(0.07, 0.99),
              ),
            ],
            texte: 'Domaine Test $i',
          ),
      ];

      final res = MoteurReconnaissanceLocaleAr.preparerColonnesPourOcrCloud(
        colonnes: cols,
        ancresExistantes: const [ancreExistante],
        maxColonnes: 10,
      );

      expect(res.length, 10);
      // Vérifie que la première colonne est bien la plus proche du centre écran (0.5).
      final dist0 = ((res.first.colonne.boite.xmin + res.first.colonne.boite.xmax) * 0.5 - 0.5).abs();
      final distLast = ((res.last.colonne.boite.xmin + res.last.colonne.boite.xmax) * 0.5 - 0.5).abs();
      expect(dist0, lessThanOrEqualTo(distLast));
      // Aucun index du bruit ni de la bouteille déjà ancrée ne doit figurer.
      expect(res.any((r) => r.colonne.texte == '£12.50'), isFalse);
      expect(res.any((r) => r.colonne.texte == 'DEJA LU'), isFalse);
    });

    test('encoderVignettesCollage juxtapose 2 bouteilles en un JPEG compact avec reprojection exacte', () {
      final trame = _trameCouleurDeuxBouteilles(400, 600);
      const bGauche = BoiteBouteille(ymin: 0.20, xmin: 0.05, ymax: 0.80, xmax: 0.35);
      const bDroite = BoiteBouteille(ymin: 0.25, xmin: 0.60, ymax: 0.85, xmax: 0.90);

      final res = EncodeurTrameCamera.encoderVignettesCollage(trame, const [bGauche, bDroite]);
      expect(res, isNotNull);
      expect(res!.tranches.length, 2);
      expect(res.jpeg.length, lessThan(25000)); // ~3–10 Ko sur image synthétique, ~14–22 Ko en photo

      final dec = img.decodeImage(res.jpeg)!;
      expect(dec.height, lessThanOrEqualTo(440));
      // Gauche = rouge, droite = vert
      final pG = dec.getPixel(dec.width ~/ 4, dec.height ~/ 2);
      final pD = dec.getPixel((dec.width * 3) ~/ 4, dec.height ~/ 2);
      expect(pG.r, greaterThan(pG.g));
      expect(pD.g, greaterThan(pD.r));

      // Tranches contiguës couvrant [0..1]
      expect(res.tranches.first.sx0, closeTo(0.0, 1e-6));
      expect(res.tranches.first.sx1, closeTo(res.tranches.last.sx0, 1e-6));
      expect(res.tranches.last.sx1, closeTo(1.0, 1e-6));
    });

    test('BoiteNoireAr.noterScanIa enregistre la voie (ocr_texte) dans telemetry.json', () {
      final bn = BoiteNoireAr();
      bn.demarrer(screenW: 450, screenH: 1000);
      bn.noterScanIa(
        captureId: 3,
        phase: 'envoi',
        voie: 'ocr_texte',
        bytesEnvoyes: 612,
      );
      final archive = ZipDecoder().decodeBytes(bn.encoderArchiveBytes());
      final telFile = archive.files.firstWhere((f) => f.name == 'telemetry.json');
      final tel = jsonDecode(utf8.decode(telFile.content as List<int>)) as Map<String, dynamic>;
      final evt = (tel['evenements'] as List).cast<Map>().firstWhere((e) => e['type'] == 'scan_ia');
      expect(evt['voie'], 'ocr_texte');
      expect(evt['bytes_envoyes'], 612);
      bn.annuler();
    });

    test('indexation paresseuse MoteurReconnaissanceLocaleAr garde la même précision anti-hallucination', () {
      const box = BoiteBouteille(ymin: 0.20, xmin: 0.30, ymax: 0.70, xmax: 0.52);
      const iaTempier = BouteilleEnRayon(
        vin: MenuWine(
          id: 'ia1',
          name: 'Bandol Rouge',
          producer: 'Domaine Tempier',
          vintage: 2022,
          wineType: 'red',
          bottlePrice: 26.0,
        ),
        boite: box,
      );
      final corr = MoteurReconnaissanceLocaleAr.corrigerHallucinationIa(
        iaTempier,
        const [
          LigneOcrAr(texte: 'CHATEAU LA ROUVIERE', ymin: 0.42, xmin: 0.32, ymax: 0.47, xmax: 0.50),
          LigneOcrAr(texte: 'BANDOL 2024', ymin: 0.50, xmin: 0.34, ymax: 0.54, xmax: 0.48),
        ],
        contexteCave: const ContexteDeCave(),
        entreesCache: const [],
      );
      expect(corr.vin.producer, 'Domaines Bunan');
      expect(corr.vin.vintage, 2024);
      expect(corr.vin.bottlePrice, 26.0);
    });
  });
}
