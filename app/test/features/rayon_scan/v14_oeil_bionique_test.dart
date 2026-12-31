import 'dart:typed_data';

import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/rayon_scan/data/cache_collectif_rayon.dart';
import 'package:chatmelier/features/rayon_scan/data/detecteur_bouteilles_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
    test('accepte 2 500 entrées max et relit une entrée sans empreinte', () async {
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
