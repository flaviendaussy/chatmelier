import 'dart:convert';
import 'dart:typed_data';

import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/cache_collectif_rayon.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/detecteur_contours_bouteilles.dart';
import 'package:chatmelier/features/rayon_scan/domain/empreinte_etiquette.dart';
import 'package:chatmelier/features/rayon_scan/domain/encodeur_trame_camera.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

TrameCameraBrute _trameEtiquetteCreme({
  required int w,
  required int h,
  required BoiteBouteille boite,
  required bool motifHorizontal,
}) {
  final plan = Uint8List(w * h * 4);
  final x0 = (boite.xmin * w).round();
  final x1 = (boite.xmax * w).round();
  final y0 = (boite.ymin * h).round();
  final y1 = (boite.ymax * h).round();
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var r = 35, g = 45, b = 35;
      if (x >= x0 && x <= x1 && y >= y0 && y <= y1) {
        // Même fond crème pour les deux étiquettes
        r = 235;
        g = 228;
        b = 205;
        final relX = (x - x0) / ((x1 - x0).clamp(1, w));
        final relY = (y - y0) / ((y1 - y0).clamp(1, h));
        if (relY >= 0.36 && relY <= 0.88 && relX >= 0.12 && relX <= 0.88) {
          if (motifHorizontal) {
            // Fines rayures horizontales dans la moitié basse
            if ((y ~/ 3).isEven) {
              r = 40;
              g = 36;
              b = 32;
            }
          } else {
            // Colonnes verticales contrastées
            if ((x ~/ 3).isEven) {
              r = 40;
              g = 36;
              b = 32;
            }
          }
        }
      }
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
  group('V11 Hygiène stricte du cache collectif', () {
    test('estIdentiteFiable rejette les noms tronqués ou génériques sans producteur fiable', () {
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: 'Chateau'), isFalse);
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: 'Château', producteur: 'Chateau'), isFalse);
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: 'White Wine'), isFalse);
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: 'Bandol'), isFalse);
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: 'Bandol Rouge', producteur: ''), isFalse);
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: '1234'), isFalse);
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: 'AB', producteur: 'Domaines Bunan'), isFalse);

      // Fiables
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: 'Bandol Rouge', producteur: 'Domaines Bunan'), isTrue);
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: 'Château La Rouvière', producteur: 'Domaines Bunan'), isTrue);
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: "Perles d'Or", producteur: ''), isTrue);
      expect(EmpreinteEtiquette.estIdentiteFiable(nom: 'Pur Ju', producteur: ''), isTrue);
    });

    test('CacheCollectifRayon purge automatiquement les entrées polluées au chargement', () async {
      final emp = List<double>.filled(EmpreinteEtiquette.dimension, 1.0 / 7.0);
      SharedPreferences.setMockInitialValues({
        'chatmelier_cache_visuel_rayons_v2': jsonEncode([
          {'c': 'chateau|chateau||white', 'n': 'Chateau', 'p': 'Chateau', 't': 'white', 'e': emp, 'obs': 3},
          {'c': 'white wine||', 'n': 'White Wine', 't': 'white', 'e': emp, 'obs': 1},
          {
            'c': 'domaines bunan|chateau la rouviere|2024|white',
            'n': 'Château La Rouvière',
            'p': 'Domaines Bunan',
            'y': 2024,
            't': 'white',
            'e': emp,
            'obs': 2,
          },
        ]),
      });

      final cache = CacheCollectifRayon();
      await cache.precharger();
      expect(cache.taille, 1);
      expect(cache.entreesFiables.first.nom, 'Château La Rouvière');

      // Vérifie que memoriserLocalement refuse aussi un nom générique.
      cache.memoriserLocalement(
        const BouteilleEnRayon(
          vin: MenuWine(id: 'bad', name: 'Chateau', producer: 'Chateau', wineType: 'white'),
        ),
        emp,
      );
      expect(cache.taille, 1);
    });
  });

  test('un vin lu une fois est reconnu seul la fois suivante, même après avoir fermé l’application', () async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    final cache = CacheCollectifRayon();
    cache.memoriserLecture([
      const BouteilleEnRayon(
        vin: MenuWine(
          id: 'ia',
          name: 'La Tourtine',
          producer: 'Domaine Tempier',
          vintage: 2020,
          wineType: 'red',
          appellation: 'Bandol',
          bottlePrice: 46,
        ),
      ),
      // Personne ne sait de qui il est : il ne servira jamais de réponse.
      const BouteilleEnRayon(vin: MenuWine(id: 'x', name: 'Malbec', producer: '', wineType: 'red')),
    ]);
    expect(cache.taille, 1);

    ColonneOcrBouteille etiquette(List<String> lignes) => MoteurReconnaissanceLocaleAr.colonneDepuisEtiquette(
          boite: const BoiteBouteille(ymin: 0.3, xmin: 0.38, ymax: 0.6, xmax: 0.62),
          lignesPrix: const [],
          lignes: [
            for (final (i, l) in lignes.indexed)
              LigneOcrAr(texte: l, ymin: 0.4 + i * 0.03, ymax: 0.42 + i * 0.03, xmin: 0.4, xmax: 0.6),
          ],
        );
    BouteilleEnRayon? lue(CacheCollectifRayon c, List<String> l) => MoteurReconnaissanceLocaleAr.reconnaitreColonne(
          etiquette(l),
          contexteCave: const ContexteDeCave(),
          entreesCache: c.entreesFiables,
        );
    expect(lue(cache, ['DOMAINE TEMPIER', 'LA TOURTINE', 'BANDOL', '2021'])?.vin.producer, 'Domaine Tempier');
    expect(lue(cache, ['DOMAINE TEMPIER', 'LA MIGOUA', 'BANDOL', '2021']), isNull, reason: 'une autre cuvée');
    expect(lue(cache, ['TRIVENTO', 'MALBEC', 'MENDOZA', '2023']), isNull);

    await Future<void>.delayed(const Duration(milliseconds: 2300));
    final demain = CacheCollectifRayon();
    await demain.chargerDisqueSiBesoin();
    expect(lue(demain, ['DOMAINE TEMPIER', 'LA TOURTINE', 'BANDOL', '2021'])?.vin.name, 'La Tourtine');
  });

  group('V11 Empreinte visuelle v3 — Texture/Gradients 64 floats', () {
    test('extraireTextureDepuisImage correspond à extraireTextureDepuisTrameCamera et sépare 2 étiquettes crème', () {
      const box = BoiteBouteille(ymin: 0.15, xmin: 0.25, ymax: 0.85, xmax: 0.65);
      final trameHoriz = _trameEtiquetteCreme(w: 160, h: 220, boite: box, motifHorizontal: true);
      final trameVert = _trameEtiquetteCreme(w: 160, h: 220, boite: box, motifHorizontal: false);

      final texTrameH = EmpreinteEtiquette.extraireTextureDepuisTrameCamera(trameHoriz, box);
      final texTrameV = EmpreinteEtiquette.extraireTextureDepuisTrameCamera(trameVert, box);
      expect(texTrameH, isNotNull);
      expect(texTrameV, isNotNull);
      expect(texTrameH!.length, EmpreinteEtiquette.dimensionTexture);

      final jpgH = EncodeurTrameCamera.encoderJpegSynchrone(trameHoriz)!;
      final decH = img.decodeImage(jpgH)!;
      final texImgH = EmpreinteEtiquette.extraireTextureDepuisImage(decH, box)!;

      // Cohérence Image ↔ Trame RAM
      expect(EmpreinteEtiquette.similariteCosinusGenerique(texTrameH, texImgH), greaterThan(0.90));
      // Les deux étiquettes partagent le même fond crème mais ont une texture très différente !
      expect(EmpreinteEtiquette.similariteCosinusGenerique(texTrameH, texTrameV!), lessThan(0.75));
    });
  });

  group('V11 MoteurReconnaissanceLocaleAr — OCR local + 3 bases + anti-hallucination', () {
    test('reconnaît Cave/Journal (N1), Cache collectif (N2) et Domaine embarqué Bandol (N3), mais jamais BANDOL seul', () {
      const contour = ContourBouteilleDetecte(
        xmin: 0.30,
        ymin: 0.20,
        xmax: 0.52,
        ymax: 0.72,
        labelYmin: 0.40,
        labelYmax: 0.64,
        confiance: 0.85,
      );
      const cave = ContexteDeCave(
        cave: [
          VinDeMaCave(
            nom: "Perles d'Or",
            producteur: 'Domaine Thevenot Le Brun',
            millesime: 2023,
            prixAchat: 16.5,
            deviseAchat: 'EUR',
            couleur: 'white',
          ),
        ],
        journal: [
          VinDejaGoute(
            nom: 'Menuda',
            producteur: 'Clos de la Bérangère',
            millesime: 2021,
            note: 8.5,
            couleur: 'red',
          ),
        ],
      );
      final emp = List<double>.filled(EmpreinteEtiquette.dimension, 1.0 / 7.0);
      final cacheEntries = [
        EntreeCacheVisuelRayon(
          cleVin: 'quintas de melgaco|qm alvarinho|2024|white',
          nom: 'QM Alvarinho',
          producteur: 'Quintas de Melgaço',
          millesime: 2024,
          typeVin: 'white',
          prixMedian: 13.9,
          devise: 'GBP',
          empreinte: emp,
        ),
      ];

      // Niveau 1 : Cave + extraction prix & millésime
      final resCave = MoteurReconnaissanceLocaleAr.reconnaitreBouteilles(
        lignes: const [
          LigneOcrAr(texte: 'THEVENOT LE BRUN', ymin: 0.42, xmin: 0.33, ymax: 0.46, xmax: 0.49),
          LigneOcrAr(texte: "Perles d'Or 2023", ymin: 0.48, xmin: 0.34, ymax: 0.52, xmax: 0.48),
          LigneOcrAr(texte: '£18.50', ymin: 0.76, xmin: 0.36, ymax: 0.80, xmax: 0.46),
        ],
        contours: const [contour],
        ancresExistantes: const [],
        contexteCave: cave,
        entreesCache: cacheEntries,
      );
      expect(resCave.length, 1);
      expect(resCave.first.vin.producer, 'Domaine Thevenot Le Brun');
      expect(resCave.first.vin.vintage, 2023);
      expect(resCave.first.vin.bottlePrice, 18.50);

      // Niveau 2 : Cache collectif
      final resCache = MoteurReconnaissanceLocaleAr.reconnaitreBouteilles(
        lignes: const [
          LigneOcrAr(texte: 'QUINTAS DE MELGACO', ymin: 0.42, xmin: 0.33, ymax: 0.46, xmax: 0.49),
          LigneOcrAr(texte: 'QM ALVARINHO 2024', ymin: 0.48, xmin: 0.34, ymax: 0.52, xmax: 0.48),
        ],
        contours: const [contour],
        ancresExistantes: const [],
        contexteCave: const ContexteDeCave(),
        entreesCache: cacheEntries,
      );
      expect(resCache.length, 1);
      expect(resCache.first.vin.name, 'QM Alvarinho');
      expect(resCache.first.vin.vintage, 2024);

      // Niveau 3 : Domaine embarqué vérifié (Château Pradeaux Bandol), quand l'IA ne peut pas répondre.
      final colonne = MoteurReconnaissanceLocaleAr.regrouperLignesParBouteille(
        const [
          LigneOcrAr(texte: 'CHATEAU PRADEAUX', ymin: 0.42, xmin: 0.33, ymax: 0.46, xmax: 0.49),
          LigneOcrAr(texte: 'BANDOL ROUGE 2020', ymin: 0.48, xmin: 0.34, ymax: 0.52, xmax: 0.48),
        ],
        const [contour],
      ).single;
      final resDom = MoteurReconnaissanceLocaleAr.reconnaitreSansReseau(colonne);
      expect(resDom?.vin.producer, 'Château Pradeaux');
      expect(resDom?.vin.wineType, 'red');
      expect(resDom?.vin.vintage, 2020);

      // Garde anti-faux-positif : "BANDOL" seul ne doit jamais matcher un domaine !
      final resVide = MoteurReconnaissanceLocaleAr.reconnaitreBouteilles(
        lignes: const [
          LigneOcrAr(texte: 'BANDOL', ymin: 0.45, xmin: 0.35, ymax: 0.50, xmax: 0.47),
          LigneOcrAr(texte: '2022', ymin: 0.52, xmin: 0.37, ymax: 0.56, xmax: 0.45),
        ],
        contours: const [contour],
        ancresExistantes: const [],
        contexteCave: const ContexteDeCave(),
        entreesCache: const [],
      );
      expect(resVide, isEmpty);
    });

    test('corrigerHallucinationIa remplace Tempier par Château La Rouvière et Thevenet par Thevenot Le Brun + millésime OCR', () {
      const box = BoiteBouteille(ymin: 0.20, xmin: 0.30, ymax: 0.70, xmax: 0.52);

      // Cas 1 : Gemini hallucine Domaine Tempier sur une étiquette lue CHATEAU LA ROUVIERE BANDOL 2024
      const iaTempier = BouteilleEnRayon(
        vin: MenuWine(
          id: 'ia1',
          name: 'Bandol Rouge',
          producer: 'Domaine Tempier',
          vintage: 2022,
          wineType: 'red',
          bottlePrice: 28.0,
          devise: 'GBP',
        ),
        boite: box,
      );
      final corrigee1 = MoteurReconnaissanceLocaleAr.corrigerHallucinationIa(
        iaTempier,
        const [
          LigneOcrAr(texte: 'CHATEAU LA ROUVIERE', ymin: 0.42, xmin: 0.32, ymax: 0.47, xmax: 0.50),
          LigneOcrAr(texte: 'BANDOL 2024', ymin: 0.50, xmin: 0.34, ymax: 0.54, xmax: 0.48),
        ],
        contexteCave: const ContexteDeCave(),
        entreesCache: const [],
      );
      expect(corrigee1.vin.producer, 'Domaines Bunan');
      expect(corrigee1.vin.vintage, 2024);
      expect(corrigee1.vin.bottlePrice, 28.0); // prix Gemini conservé !

      // Cas 2 : Gemini renvoie Domaine Thevenet + 1961 sur une étiquette THEVENOT LE BRUN 2023
      const iaThevenet = BouteilleEnRayon(
        vin: MenuWine(
          id: 'ia2',
          name: "Perles d'Or",
          producer: 'Domaine Thevenet',
          vintage: 1961,
          wineType: 'white',
        ),
        boite: box,
      );
      final corrigee2 = MoteurReconnaissanceLocaleAr.corrigerHallucinationIa(
        iaThevenet,
        const [
          LigneOcrAr(texte: 'DOMAINE THEVENOT LE BRUN', ymin: 0.40, xmin: 0.31, ymax: 0.45, xmax: 0.51),
          LigneOcrAr(texte: "Perles d'Or 2023", ymin: 0.48, xmin: 0.33, ymax: 0.53, xmax: 0.49),
        ],
        contexteCave: const ContexteDeCave(
          cave: [
            VinDeMaCave(
              nom: "Perles d'Or",
              producteur: 'Domaine Thevenot Le Brun',
              millesime: 2023,
              couleur: 'white',
            ),
          ],
        ),
        entreesCache: const [],
      );
      expect(corrigee2.vin.producer, 'Domaine Thevenot Le Brun');
      expect(corrigee2.vin.vintage, 2023);
    });
  });

  group('V11 TrackerArRayon — non-dégradation d’une ancre fiable', () {
    test('un rescan renvoyant « Chateau » ne dégrade pas une ancre fiable « Château La Rouvière »', () {
      final tracker = TrackerArRayon();
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, const [
        BouteilleEnRayon(
          vin: MenuWine(
            id: 'r1',
            name: 'Château La Rouvière',
            producer: 'Domaines Bunan',
            vintage: 2024,
            wineType: 'white',
          ),
          boite: BoiteBouteille(ymin: 0.25, xmin: 0.35, ymax: 0.65, xmax: 0.53),
        ),
      ]);
      final c2 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c2, const [
        BouteilleEnRayon(
          vin: MenuWine(
            id: 'r2',
            name: 'Chateau',
            producer: 'Chateau',
            wineType: 'white',
            bottlePrice: 24.0,
            devise: 'GBP',
          ),
          boite: BoiteBouteille(ymin: 0.26, xmin: 0.36, ymax: 0.64, xmax: 0.52),
        ),
      ]);
      expect(tracker.ancres.length, 1);
      expect(tracker.ancres.first.bouteille.vin.name, 'Château La Rouvière');
      expect(tracker.ancres.first.bouteille.vin.producer, 'Domaines Bunan');
      expect(tracker.ancres.first.bouteille.vin.bottlePrice, 24.0);
    });
  });

  group('V12 Correctif M&S — élagage hors-champ, éviction sans template, télémétrie OCR et résolution adaptative', () {
    test('une bouteille sortie du champ reste sur la carte, sans être dessinée', () {
      final tracker = TrackerArRayon();
      tracker.restaurerEtatInitialPourRejeu(
        ancres: const [
          AncreBouteilleAr(
            bouteille: BouteilleEnRayon(
              vin: MenuWine(id: 'off', name: 'Fantôme', producer: 'Domaine Test', wineType: 'red'),
            ),
            ymin: -0.80,
            xmin: 0.25,
            ymax: -0.45,
            xmax: 0.42,
            zoneId: 0,
          ),
        ],
      );
      expect(tracker.ancres.length, 1);
      final grille = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH);
      tracker.traiterTrameOptique(grille, DateTime(2026, 12, 29, 14, 35, 0));
      expect(tracker.ancres.single.estVisible, isFalse);
    });

    test('une bulle posée sur une zone vide est retirée', () {
      final tracker = TrackerArRayon();
      tracker.restaurerEtatInitialPourRejeu(
        ancres: const [
          AncreBouteilleAr(
            bouteille: BouteilleEnRayon(
              vin: MenuWine(id: 'notpl', name: 'Fantôme Sans Template', producer: 'Domaine Test', wineType: 'red'),
            ),
            ymin: 0.25,
            xmin: 0.43,
            ymax: 0.65,
            xmax: 0.58,
            zoneId: 0,
          ),
        ],
      );
      // Scène nette avec texture non périodique sur les deux colonnes latérales (col 32 et col 88 → 6 inliers NCC)
      // et zone centrale totalement vide (x = 44..74 = 0.37..0.62) autour de la bulle.
      final g = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH)..fillRange(0, TrackerArRayon.grilleW * TrackerArRayon.grilleH, 120);
      for (var y = 10; y < TrackerArRayon.grilleH - 10; y++) {
        for (var x = 6; x < TrackerArRayon.grilleW - 6; x++) {
          if (x >= 44 && x <= 74) continue;
          g[y * TrackerArRayon.grilleW + x] = ((x * 17 + y * 31 + (x * y) ~/ 5) % 256);
        }
      }
      final t0 = DateTime(2026, 12, 29, 14, 36, 0);
      tracker.traiterTrameOptique(g, t0);
      expect(tracker.ancres.length, 1);
      for (var i = 1; i <= 40; i++) {
        tracker.traiterTrameOptique(g, t0.add(Duration(milliseconds: i * 100)));
      }
      expect(tracker.ancres, isEmpty);
    });

  });
}
