import 'dart:typed_data';

import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/cache_collectif_rayon.dart';
import 'package:chatmelier/features/rayon_scan/data/detecteur_bouteilles_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/detecteur_contours_bouteilles.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/suiveur_boites_bouteilles_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SuiveurBoitesBouteillesAr (ByteTrack 2 passes)', () {
    test('associe haute puis basse confiance sans clignotement et vieillit proprement', () {
      final suiveur = SuiveurBoitesBouteillesAr();
      const detHaute = ContourBouteilleDetecte(
        xmin: 0.20,
        ymin: 0.25,
        xmax: 0.34,
        ymax: 0.72,
        labelYmin: 0.38,
        labelYmax: 0.62,
        confiance: 0.78,
        estNeural: true,
      );
      suiveur.fusionnerDetections([detHaute], sourceNeurale: true);
      expect(suiveur.pistes.length, 1);
      final idInitial = suiveur.pistes.first.id;
      expect(suiveur.contoursConfirmes.length, 1);

      // Passe 2 : détection de confiance moyenne (0.31) légèrement décalée → même piste conservée.
      const detMoyenne = ContourBouteilleDetecte(
        xmin: 0.21,
        ymin: 0.26,
        xmax: 0.35,
        ymax: 0.73,
        labelYmin: 0.39,
        labelYmax: 0.63,
        confiance: 0.31,
        estNeural: true,
      );
      suiveur.fusionnerDetections([detMoyenne], sourceNeurale: true);
      expect(suiveur.pistes.length, 1);
      expect(suiveur.pistes.first.id, idInitial);
      expect(suiveur.pistes.first.hits, 2);
      expect(suiveur.pistes.first.framesManquees, 0);

      // Prédiction mouvement caméra vers la droite (+0.10).
      final avantX = suiveur.pistes.first.xmin;
      suiveur.predireMouvement(0.10, 0.0);
      expect(suiveur.pistes.first.xmin, closeTo(avantX + 0.10, 0.001));

      // 6 trames manquées consécutives → éviction propre de la piste neurale.
      for (var i = 0; i < 6; i++) {
        suiveur.fusionnerDetections(const [], sourceNeurale: true);
      }
      expect(suiveur.pistes, isEmpty);
      expect(suiveur.contoursConfirmes, isEmpty);
    });

    test('une détection heuristique isolée attend hits >= 2 avant confirmation', () {
      final suiveur = SuiveurBoitesBouteillesAr();
      const det = ContourBouteilleDetecte(
        xmin: 0.40,
        ymin: 0.20,
        xmax: 0.52,
        ymax: 0.68,
        labelYmin: 0.35,
        labelYmax: 0.58,
        confiance: 0.65,
      );
      suiveur.fusionnerDetections([det], sourceNeurale: false);
      expect(suiveur.pistes.length, 1);
      expect(suiveur.contoursConfirmes, isEmpty);

      suiveur.fusionnerDetections([det], sourceNeurale: false);
      expect(suiveur.contoursConfirmes.length, 1);
      expect(suiveur.contoursConfirmes.first.estNeural, isFalse);
    });
  });

  group('TrackerArRayon.injecterContoursNeuraux', () {
    test('prend la priorité sur heuristique et recale doucement une ancre existante', () {
      final tracker = TrackerArRayon();
      final t0 = DateTime(2026, 12, 30, 12, 0, 0);
      // Place une ancre légèrement décalée à gauche de la boîte neurale réelle.
      const ancreInit = BouteilleEnRayon(
        vin: MenuWine(
          id: 'v1',
          name: 'Château Pibarnon',
          producer: 'Pibarnon',
          vintage: 2019,
          wineType: 'red',
        ),
        boite: BoiteBouteille(ymin: 0.22, xmin: 0.20, ymax: 0.72, xmax: 0.34),
      );
      final cap = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(cap, const [ancreInit]);
      final cxAvant = tracker.ancres.first.centre.dx;

      // Injecte une boîte neurale centrée à +0.04 à droite → recalage doux (~25 %).
      const detNeurale = ContourBouteilleDetecte(
        xmin: 0.24,
        ymin: 0.22,
        xmax: 0.38,
        ymax: 0.72,
        labelYmin: 0.35,
        labelYmax: 0.60,
        confiance: 0.85,
        estNeural: true,
      );
      tracker.injecterContoursNeuraux(const [detNeurale], t0);
      final cxApres = tracker.ancres.first.centre.dx;
      expect(cxApres, greaterThan(cxAvant));
      expect(cxApres, lessThan(detNeurale.centre.dx));

      // Une trame optique uniforme < 1200 ms après ne doit pas écraser la piste neurale.
      final grilleVide = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH);
      final etat = tracker.traiterTrameOptique(grilleVide, t0.add(const Duration(milliseconds: 200)));
      expect(etat.contoursDetectes.length, 1);
      expect(etat.contoursDetectes.first.estNeural, isTrue);

      // Si le détecteur neural renvoie vide, les faux contours heuristiques ne sont pas créés.
      for (var i = 0; i < 6; i++) {
        tracker.injecterContoursNeuraux(const [], t0.add(Duration(milliseconds: 300 + i * 50)));
      }
      expect(tracker.derniersContours, isEmpty);
    });
  });

  group('MoteurReconnaissanceLocaleAr trigrammes + anti-bruit', () {
    test('tolère les fautes OCR et rejette les produits hors-vin / appellations génériques', () {
      expect(
        MoteurReconnaissanceLocaleAr.similariteTrigrammes('Chatean Pibarnon', 'Chateau Pibarnon'),
        greaterThan(0.56),
      );
      final cache = [
        const EntreeCacheVisuelRayon(
          cleVin: 'pibarnon|chateau de pibarnon|2019|red',
          nom: 'Château de Pibarnon',
          producteur: 'Domaine de Pibarnon',
          millesime: 2019,
          typeVin: 'red',
          empreinte: <double>[], // text-only v3 !
        ),
        const EntreeCacheVisuelRayon(
          cleVin: 'tour du bon|bandol|2020|red',
          nom: 'Bandol Rouge',
          producteur: 'Domaine de la Tour du Bon',
          millesime: 2020,
          typeVin: 'red',
          empreinte: <double>[],
        ),
      ];

      final hitsPib = MoteurReconnaissanceLocaleAr.reconnaitreBouteilles(
        lignes: const [
          LigneOcrAr(texte: 'Chatean de Pibarnon', ymin: 0.35, xmin: 0.25, ymax: 0.42, xmax: 0.45),
        ],
        contours: const [],
        ancresExistantes: const [],
        contexteCave: const ContexteDeCave(),
        entreesCache: cache,
      );
      expect(hitsPib.length, 1);
      expect(hitsPib.first.vin.producer, contains('Pibarnon'));

      final hitsBruit = MoteurReconnaissanceLocaleAr.reconnaitreBouteilles(
        lignes: const [
          LigneOcrAr(texte: 'Chips Sel de Mer', ymin: 0.35, xmin: 0.25, ymax: 0.42, xmax: 0.45),
          LigneOcrAr(texte: 'Barolo', ymin: 0.35, xmin: 0.60, ymax: 0.42, xmax: 0.72),
        ],
        contours: const [],
        ancresExistantes: const [],
        contexteCave: const ContexteDeCave(),
        entreesCache: cache,
      );
      expect(hitsBruit, isEmpty);
    });
  });

  group('CacheCollectifRayon v3 (2 500 entrées text-only + visuel)', () {
    test('accepte 2 500 entrées max et isole les entrées text-only hors matrice visuelle', () async {
      SharedPreferences.setMockInitialValues({});
      expect(CacheCollectifRayon.maxEntrees, 2500);

      final cache = CacheCollectifRayon();
      final emp = List<double>.filled(48, 0.0)..[0] = 1.0;
      cache.chargerEntreesEnMemoire([
        const EntreeCacheVisuelRayon(
          cleVin: 'texte|chateau miraval|2023|rose',
          nom: 'Miraval',
          producteur: 'Château Miraval',
          millesime: 2023,
          typeVin: 'rose',
          empreinte: <double>[],
        ),
        EntreeCacheVisuelRayon(
          cleVin: 'visuel|domaine tempier|2021|red',
          nom: 'Bandol Rouge',
          producteur: 'Domaine Tempier',
          millesime: 2021,
          typeVin: 'red',
          empreinte: emp,
        ),
      ]);

      expect(cache.taille, 2);
      final matchVis = cache.rechercherStrict(emp);
      expect(matchVis, isNotNull);
      expect(matchVis!.entree.producteur, 'Domaine Tempier');

      // Vérifie la sérialisation JSON sans champ `e` pour les entrées text-only.
      final jsonTextOnly = cache.entreesFiables
          .firstWhere((e) => e.cleVin.startsWith('texte|'))
          .toJson();
      expect(jsonTextOnly.containsKey('e'), isFalse);
      final relu = EntreeCacheVisuelRayon.fromJson(jsonTextOnly);
      expect(relu, isNotNull);
      expect(relu!.empreinte, isEmpty);
    });
  });

  group('DetecteurBouteillesArService', () {
    test('retourne une liste vide proprement hors plateforme native', () async {
      final service = DetecteurBouteillesArService();
      expect(await service.detecterBouteilles(Uint8List(0)), isEmpty);
      expect(await service.detecterBouteilles(Uint8List.fromList([1, 2, 3])), isEmpty);
    });
  });
}
