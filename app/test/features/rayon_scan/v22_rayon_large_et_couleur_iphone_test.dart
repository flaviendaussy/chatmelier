import 'dart:math' as math;
import 'dart:typed_data';

import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/detecteur_contours_bouteilles.dart';
import 'package:chatmelier/features/rayon_scan/domain/empreinte_etiquette.dart';
import 'package:chatmelier/features/rayon_scan/domain/encodeur_trame_camera.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

BouteilleEnRayon _vin(
  String nom, {
  String producteur = '',
  double? prix,
  required double x,
  required double y,
  double l = 0.09,
  double h = 0.17,
}) =>
    BouteilleEnRayon(
      vin: MenuWine(
        id: '$nom-$x-$y',
        name: nom,
        producer: producteur,
        wineType: 'red',
        bottlePrice: prix,
        devise: 'GBP',
      ),
      boite: BoiteBouteille(ymin: y, xmin: x, ymax: y + h, xmax: x + l),
    );

/// Une étagère de [n] petites bouteilles dont le haut est à [y].
List<ContourBouteilleDetecte> _etagere(double y, {int n = 7, double h = 0.16}) => [
      for (var i = 0; i < n; i++)
        ContourBouteilleDetecte(
          xmin: 0.08 + i * 0.12,
          ymin: y,
          xmax: 0.17 + i * 0.12,
          ymax: y + h,
          labelYmin: y + h * 0.3,
          labelYmax: y + h * 0.8,
          confiance: 0.8,
          estNeural: true,
        ),
    ];

/// Une scène texturée et lissée comme une vraie photo, sans motif répété : chaque étiquette y est unique.
Uint8List _scene({int graine = 7, int decalageX = 0}) {
  final alea = math.Random(graine);
  const pas = 6;
  const lw = 80;
  final noeuds = List<double>.generate(lw * lw, (_) => 30.0 + alea.nextInt(200));
  final g = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH);
  for (var y = 0; y < TrackerArRayon.grilleH; y++) {
    final iy = y ~/ pas;
    final v = (y % pas) / pas;
    for (var x = 0; x < TrackerArRayon.grilleW; x++) {
      final sx = x - decalageX + 60;
      final ix = sx ~/ pas;
      final u = (sx % pas) / pas;
      final haut = noeuds[iy * lw + ix] * (1 - u) + noeuds[iy * lw + ix + 1] * u;
      final bas = noeuds[(iy + 1) * lw + ix] * (1 - u) + noeuds[(iy + 1) * lw + ix + 1] * u;
      g[y * TrackerArRayon.grilleW + x] = (haut * (1 - v) + bas * v).round();
    }
  }
  return g;
}

void main() {
  group('V22 — Un nom générique ne vaut que sur sa rangée', () {
    test('trois étagères de « Malbec » (£8, £10, £8) font trois bulles, une par étagère', () {
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      for (final x in [0.10, 0.20, 0.40, 0.50]) {
        tracker.integrerVinEnFlux(cid, _vin('Malbec', prix: 8, x: x, y: 0.02));
      }
      for (final x in [0.31, 0.40, 0.48, 0.76]) {
        tracker.integrerVinEnFlux(cid, _vin('Malbec', prix: 10, x: x, y: 0.48));
      }
      for (final x in [0.30, 0.38, 0.47, 0.85]) {
        tracker.integrerVinEnFlux(cid, _vin('Malbec', prix: 8, x: x, y: 0.71));
      }
      tracker.finaliserCaptureFlux(cid, nbVinsRecus: 12);

      expect(tracker.ancres, hasLength(3));
      expect([for (final a in tracker.ancres) a.bouteille.vin.bottlePrice], [8, 10, 8]);
      // Une bulle par étagère, sur la bouteille la plus proche du centre de l'écran.
      for (final a in tracker.ancres) {
        expect((a.centre.dx - 0.5).abs(), lessThan(0.10));
      }
    });

    test('deux prix différents sur la même rangée restent deux vins', () {
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(cid, _vin('Rioja', prix: 9, x: 0.2, y: 0.3));
      tracker.integrerVinEnFlux(cid, _vin('Rioja', prix: 14.5, x: 0.6, y: 0.3));
      tracker.integrerVinEnFlux(cid, _vin('Rioja', x: 0.4, y: 0.3)); // prix non lu : un facing de plus
      tracker.finaliserCaptureFlux(cid, nbVinsRecus: 3);
      expect(tracker.ancres, hasLength(2));
    });

    test('une relecture par une autre capture ne vide pas les étagères voisines', () {
      final tracker = TrackerArRayon();
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(c1, _vin('Malbec', prix: 8, x: 0.45, y: 0.10));
      tracker.integrerVinEnFlux(c1, _vin('Malbec', prix: 10, x: 0.45, y: 0.50));
      final c2 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(c2, _vin('Malbec', prix: 10, x: 0.46, y: 0.51));
      expect(tracker.ancres, hasLength(2));
    });

    test('un vin fiable (nom et producteur) garde sa règle large entre deux captures', () {
      final tracker = TrackerArRayon();
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(c1, _vin('Bandol', producteur: 'Domaine Tempier', x: 0.2, y: 0.2));
      final c2 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(c2, _vin('Bandol', producteur: 'Domaine Tempier', x: 0.5, y: 0.45));
      expect(tracker.ancres, hasLength(1));
      expect(tracker.ancres.single.centre.dy, greaterThan(0.45));
    });
  });

  group('V22 — Une bulle que l\'image confirme ne disparaît pas', () {
    late TrackerArRayon tracker;
    late DateTime t;
    late List<String> evictions;

    void trames(int n, Uint8List Function(int) grille) {
      for (var i = 0; i < n; i++) {
        t = t.add(const Duration(milliseconds: 66));
        tracker.traiterTrameOptique(grille(i), t);
      }
    }

    setUp(() {
      tracker = TrackerArRayon();
      t = DateTime.utc(2026);
      evictions = [];
      tracker.onEvictionAncre = (nom, raison, _) => evictions.add('$nom:$raison');
    });

    test('le scan suivant ne la cite pas : elle reste, son étiquette est toujours là', () {
      trames(3, (_) => _scene());
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(c1, _vin('Valpolicella', producteur: 'Bolla', x: 0.30, y: 0.30));
      tracker.finaliserCaptureFlux(c1, nbVinsRecus: 1, maintenant: t);
      trames(4, (_) => _scene());
      expect(tracker.ancres.single.etiquetteVue, isTrue);

      final c2 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(c2, _vin('Juanico', producteur: 'Establecimiento Juanico', x: 0.45, y: 0.30));
      tracker.finaliserCaptureFlux(c2, nbVinsRecus: 1, maintenant: t);
      expect([for (final a in tracker.ancres) a.bouteille.vin.name], containsAll(['Valpolicella', 'Juanico']));
      expect(evictions, isEmpty);
    });

    test('une bouteille au bord de l\'écran n\'est pas une étiquette perdue', () {
      trames(3, (_) => _scene());
      final c = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(c, _vin('Chianti', producteur: 'Ruffino', x: 0.20, y: 0.30));
      tracker.finaliserCaptureFlux(c, nbVinsRecus: 1, maintenant: t);
      // La caméra glisse vers la droite : l'étiquette arrive au bord gauche, coupée par le cadre.
      trames(26, (i) => _scene(decalageX: -(i + 1)));
      trames(30, (_) => _scene(decalageX: -26));
      expect(tracker.ancres.single.centre.dx, closeTo(0.03, 0.02));
      expect(evictions, isEmpty);
      expect(tracker.ancres, hasLength(1));
    });

    test('une étiquette vraiment partie est toujours effacée', () {
      trames(3, (_) => _scene());
      final c = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(c, _vin('Chianti', producteur: 'Ruffino', x: 0.40, y: 0.30));
      tracker.finaliserCaptureFlux(c, nbVinsRecus: 1, maintenant: t);
      trames(3, (_) => _scene());
      trames(30, (_) => _scene(graine: 99));
      expect(evictions, ['Chianti:template_perdu']);
    });
  });

  group('V22 — Amorçage', () {
    int msAvantPret(TrackerArRayon tracker, DateTime depart) {
      for (var ms = 66; ms < 6000; ms += 66) {
        if (tracker.traiterTrameOptique(_scene(), depart.add(Duration(milliseconds: ms))).estStable) return ms;
      }
      return -1;
    }

    test('un premier scan vide se retente en ~1 s, les suivants attendent 2,2 s', () {
      final tracker = TrackerArRayon();
      var t = DateTime.utc(2026);
      tracker.traiterTrameOptique(_scene(), t);
      final delais = <int>[];
      for (var i = 0; i < 3; i++) {
        final cid = tracker.demarrerCaptureZone();
        tracker.finaliserCaptureFlux(cid, nbVinsRecus: 0, maintenant: t);
        delais.add(msAvantPret(tracker, t));
        t = t.add(Duration(milliseconds: delais.last));
      }
      expect(delais[0], inInclusiveRange(1000, 1200));
      expect(delais[1], greaterThan(2300));
      expect(delais[2], greaterThan(2300));
    });

    test('une collerette « SAVE 20% » ne part pas à l\'IA, une étiquette oui', () {
      LigneOcrAr ligne(String texte, double x) =>
          LigneOcrAr(texte: texte, ymin: 0.40, xmin: x, ymax: 0.44, xmax: x + 0.08);
      List<String> envoyees(List<LigneOcrAr> lignes) => [
            for (final c in MoteurReconnaissanceLocaleAr.preparerColonnesPourOcrCloud(
              colonnes: MoteurReconnaissanceLocaleAr.regrouperLignesParBouteille(lignes, const []),
              ancresExistantes: const [],
            ))
              c.colonne.texte,
          ];
      expect(envoyees([ligne('SAVE', 0.2), ligne('20%', 0.21)]), isEmpty);
      expect(envoyees([ligne('SAVER.', 0.2), ligne('SAVEN', 0.21), ligne('20%', 0.22)]), isEmpty);
      expect(envoyees([ligne('SAVE 20%', 0.2), ligne('Duque de Miralta', 0.6)]), ['Duque de Miralta']);
      expect(envoyees([ligne('SAVE 20% Susana Balbo', 0.2)]), ['SAVE 20% Susana Balbo']);
    });
  });

  group('V22 — Rayon large : deux étagères à la fois', () {
    final rayon = [..._etagere(0.02), ..._etagere(0.27), ..._etagere(0.51), ..._etagere(0.75)];

    test('reconnaît un rayon de magasin, pas six bouteilles sur un plan de travail', () {
      expect(DetecteurContoursBouteilles.estRayonLarge(rayon), isTrue);
      expect(DetecteurContoursBouteilles.estRayonLarge(_etagere(0.3, n: 7)), isFalse);
      // Le carrelage de la cuisine : beaucoup de contours, mais grands, et sur deux rangées seulement.
      final cuisine = [..._etagere(0.10, n: 8, h: 0.36), ..._etagere(0.42, n: 8, h: 0.36)];
      expect(cuisine.length, greaterThanOrEqualTo(14));
      expect(DetecteurContoursBouteilles.estRayonLarge(cuisine), isFalse);
    });

    test('prend les deux étagères du centre, prix compris', () {
      final b = DetecteurContoursBouteilles.choisirEtageres(rayon, aLire: (_) => true).bande!;
      expect(b.y0, closeTo(0.25, 0.001));
      expect(b.y1, closeTo(0.73, 0.001));
    });

    test('après la bande du centre, lit les autres étagères, puis s\'arrête', () {
      final tracker = TrackerArRayon();
      final t = DateTime.utc(2026);
      tracker.injecterContoursNeuraux(rayon, t);
      tracker.injecterContoursNeuraux(rayon, t);
      expect(tracker.rayonLarge, isTrue);

      final bandes = <({double y0, double y1})>[];
      while (!tracker.zoneCentraleDejaCouverte() && bandes.length < 6) {
        final bande = tracker.bandeRayonLargeALire();
        final cid = tracker.demarrerCaptureZone();
        final y = ((bande?.y0 ?? 0.4) + 0.03);
        tracker.integrerVinEnFlux(cid, _vin('Vin ${bandes.length}', producteur: 'Domaine ${bandes.length}', x: 0.45, y: y));
        tracker.finaliserCaptureFlux(cid, nbVinsRecus: 1, bande: bande, maintenant: t);
        bandes.add(bande ?? (y0: 0, y1: 1));
      }
      expect(bandes.first.y0, closeTo(0.25, 0.001));
      expect(bandes, hasLength(inInclusiveRange(2, 3)), reason: 'chaque scan compte dans la limite du jour');
      expect(bandes.last.y1, greaterThan(0.9), reason: 'l\'étagère du bas a été lue aussi');
      expect(tracker.zoneCentraleDejaCouverte(), isTrue);
    });

    test('la même vue ne repart pas en photo ; un vrai déplacement, si', () {
      final tracker = TrackerArRayon();
      final t = DateTime.utc(2026);
      void voir(List<ContourBouteilleDetecte> contours) {
        tracker.injecterContoursNeuraux(contours, t);
        tracker.injecterContoursNeuraux(contours, t);
      }

      voir(rayon);
      final vues = <double>[];
      while (tracker.bandeRayonLargeALire() != null && vues.length < 6) {
        final bande = tracker.bandeRayonLargeALire()!;
        vues.add(bande.y0);
        tracker.finaliserCaptureFlux(tracker.demarrerCaptureZone(), nbVinsRecus: 1, bande: bande, maintenant: t);
      }
      expect(vues.toSet(), hasLength(vues.length), reason: 'jamais deux fois les mêmes étagères');
      expect(vues.length, lessThanOrEqualTo(3));
      expect(tracker.zoneCentraleDejaCouverte(), isTrue);

      // Une seule bouteille par étagère entre par le bord : on attend. La moitié du cadre : on relit.
      final decale = TrackerArRayon();
      decale.injecterContoursNeuraux(rayon, t);
      decale.injecterContoursNeuraux(rayon, t);
      final bande = decale.bandeRayonLargeALire()!;
      final centrales = [for (final c in rayon) if (c.centre.dy > bande.y0 && c.centre.dy < bande.y1) c];
      bool lue(ContourBouteilleDetecte c, double depuis) => c.centre.dx < depuis;
      expect(
        DetecteurContoursBouteilles.choisirEtageres(centrales, aLire: (c) => !lue(c, 0.80)).bande,
        isNull,
      );
      expect(
        DetecteurContoursBouteilles.choisirEtageres(centrales, aLire: (c) => !lue(c, 0.50)).bande,
        isNotNull,
      );
    });

    test('après un scan vide, change de cadrage : le cadre entier', () {
      final tracker = TrackerArRayon();
      final t = DateTime.utc(2026);
      tracker.injecterContoursNeuraux(rayon, t);
      tracker.injecterContoursNeuraux(rayon, t);
      expect(tracker.bandeRayonLargeALire(), isNotNull);
      tracker.finaliserCaptureFlux(tracker.demarrerCaptureZone(), nbVinsRecus: 0, maintenant: t);
      expect(tracker.bandeRayonLargeALire(), isNull);
    });

    test('la voie texte ne déclare pas tout le rayon lu pour une étiquette déchiffrée', () {
      final tracker = TrackerArRayon();
      final t = DateTime.utc(2026);
      tracker.injecterContoursNeuraux(rayon, t);
      tracker.injecterContoursNeuraux(rayon, t);
      final cid = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(cid, _vin('Rioja', producteur: 'Duque de Miralta', x: 0.44, y: 0.27));
      tracker.finaliserCaptureFlux(cid, nbVinsRecus: 1, lectureParTexte: true, maintenant: t);
      expect(tracker.ancres, hasLength(1));
      expect(tracker.zoneCentraleDejaCouverte(), isFalse);

      // … et le scan suivant est une photo, qui couvre sa zone : la même étiquette ne tourne pas en boucle.
      expect(tracker.prochainScanEnPhoto, isTrue);
      final photo = tracker.demarrerCaptureZone();
      tracker.finaliserCaptureFlux(photo, nbVinsRecus: 1, maintenant: t);
      expect(tracker.prochainScanEnPhoto, isFalse);
      expect(tracker.zoneCentraleDejaCouverte(), isTrue);
    });
  });

  group('V22 — Les photos de l\'iPhone en couleur', () {
    // L'iPhone livre deux plans : Y, puis Cb et Cr entrelacés (NV12, plage vidéo 16..235).
    const w = 64;
    const h = 96;
    TrameCameraBrute iphone(int y, int cb, int cr) => TrameCameraBrute.depuisPlans(
          largeur: w,
          hauteur: h,
          estBgra: false,
          plans: [
            (octets: Uint8List(w * h)..fillRange(0, w * h, y), octetsParLigne: w, octetsParPixel: null),
            (
              octets: Uint8List.fromList([for (var i = 0; i < w * h ~/ 4; i++) ...[cb, cr]]),
              octetsParLigne: w,
              octetsParPixel: null,
            ),
          ],
          qualiteJpeg: 90,
        );

    img.Pixel pixel(TrameCameraBrute t) =>
        img.decodeJpg(EncodeurTrameCamera.encoderJpegSynchrone(t)!)!.getPixel(30, 40);

    test('un rouge reste rouge, un vert reste vert, un blanc est vraiment blanc', () {
      final rouge = pixel(iphone(63, 102, 240)); // rouge pur en BT.709, plage vidéo
      expect(rouge.r, greaterThan(230));
      expect(rouge.g, lessThan(25));
      expect(rouge.b, lessThan(25));
      final vert = pixel(iphone(173, 42, 26));
      expect(vert.g, greaterThan(230));
      expect(vert.r, lessThan(25));
      final blanc = pixel(iphone(235, 128, 128));
      expect(blanc.r, greaterThan(250));
      final noir = pixel(iphone(16, 128, 128));
      expect(noir.r, lessThan(6));
    });

    test('la vignette des bouteilles ambiguës garde aussi la couleur', () {
      final collage = EncodeurTrameCamera.encoderVignettesCollage(
        iphone(63, 102, 240),
        const [BoiteBouteille(ymin: 0.1, xmin: 0.1, ymax: 0.8, xmax: 0.6)],
      )!;
      final p = img.decodeJpg(collage.jpeg)!.getPixel(40, 60);
      expect(p.r, greaterThan(200));
      expect(p.g, lessThan(50));
    });

    test('l\'empreinte d\'une étiquette distingue un blanc d\'un rosé de même luminance', () {
      const boite = BoiteBouteille(ymin: 0.1, xmin: 0.1, ymax: 0.9, xmax: 0.9);
      final a = EmpreinteEtiquette.extraireDepuisTrameCamera(iphone(150, 110, 128), boite)!;
      final b = EmpreinteEtiquette.extraireDepuisTrameCamera(iphone(150, 120, 170), boite)!;
      expect(EmpreinteEtiquette.similariteCosinus(a, b), lessThan(0.9));
    });

    test('Android (trois plans) est inchangé', () {
      final t = TrameCameraBrute.depuisPlans(
        largeur: w,
        hauteur: h,
        estBgra: false,
        plans: [
          (octets: Uint8List(w * h)..fillRange(0, w * h, 140), octetsParLigne: w, octetsParPixel: 1),
          (octets: Uint8List(w * h ~/ 4)..fillRange(0, w * h ~/ 4, 110), octetsParLigne: w ~/ 2, octetsParPixel: 1),
          (octets: Uint8List(w * h ~/ 4)..fillRange(0, w * h ~/ 4, 160), octetsParLigne: w ~/ 2, octetsParPixel: 1),
        ],
      );
      expect(t.plageVideo, isFalse);
      final c = t.rgbCapteur(10, 10);
      expect(c >> 16, 140 + ((1436 * 32) >> 10));
      expect(c & 0xFF, 140 + ((1814 * -18) >> 10));
    });
  });

  test('V22 — une réduction moyenne les points au lieu d\'en garder un sur deux', () {
    // Des lignes noires et blanches d'un pixel : la réduction par deux doit donner du gris partout.
    const w = 600;
    const h = 800;
    final y = Uint8List(w * h);
    for (var i = 0; i < y.length; i++) {
      y[i] = (i ~/ w).isEven ? 255 : 0;
    }
    final jpg = EncodeurTrameCamera.encoderJpegSynchrone(TrameCameraBrute(
      largeur: w,
      hauteur: h,
      estBgra: false,
      plan0: y,
      bytesPerRow0: w,
      dimensionMax: 400,
      qualiteJpeg: 90,
    ))!;
    final im = img.decodeJpg(jpg)!;
    expect((im.width, im.height), (300, 400));
    for (final (px, py) in [(10, 10), (150, 201), (290, 390)]) {
      expect(im.getPixel(px, py).r, closeTo(127, 6));
    }
  });

  test('V22 — les quatre orientations du capteur donnent la même image debout', () {
    // Portrait attendu : quatre quarts de luminance différente (haut-gauche 40, haut-droit 100, bas 160 / 220).
    const pw = 80;
    const ph = 120;
    int attendu(int px, int py) => (py < ph ~/ 2 ? 40 : 160) + (px < pw ~/ 2 ? 0 : 60);
    for (final rot in [0, 90, 180, 270]) {
      final permute = rot == 90 || rot == 270;
      final w = permute ? ph : pw;
      final h = permute ? pw : ph;
      final y = Uint8List(w * h);
      for (var py = 0; py < ph; py++) {
        for (var px = 0; px < pw; px++) {
          final (sx, sy) = switch (rot) {
            90 => (py, h - 1 - px),
            180 => (w - 1 - px, h - 1 - py),
            270 => (w - 1 - py, px),
            _ => (px, py),
          };
          y[sy * w + sx] = attendu(px, py);
        }
      }
      final t = TrameCameraBrute(
        largeur: w,
        hauteur: h,
        estBgra: false,
        rotationDegres: rot,
        plan0: y,
        bytesPerRow0: w,
        qualiteJpeg: 90,
      );
      final im = img.decodeJpg(EncodeurTrameCamera.encoderJpegSynchrone(t)!)!;
      expect((im.width, im.height), (pw, ph));
      for (final (px, py) in [(10, 10), (70, 10), (10, 110), (70, 110)]) {
        expect(im.getPixel(px, py).r, closeTo(attendu(px, py), 4), reason: 'rotation $rot, ($px, $py)');
        expect(t.rgbPortrait(px, py) >> 16, attendu(px, py), reason: 'rotation $rot, ($px, $py)');
      }
    }
  });
}
