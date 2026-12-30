import 'dart:typed_data';

import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/rayon_scan/data/cache_collectif_rayon.dart';
import 'package:chatmelier/features/rayon_scan/data/detecteur_bouteilles_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/shared/services/fonctions_ia.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AR V17 — Prix & promos bandeau d étagère', () {
    test('extrait prix actuel, prix barré, carte fidélité et offre par lot sous la bouteille', () {
      const cache = [
        EntreeCacheVisuelRayon(
          cleVin: 'm&s classics|classics rioja reserva||red',
          nom: 'Classics Rioja Reserva',
          producteur: 'M&S Classics',
          typeVin: 'red',
          empreinte: <double>[],
        ),
      ];

      final reconnues = MoteurReconnaissanceLocaleAr.reconnaitreBouteilles(
        lignes: const [
          LigneOcrAr(texte: 'M&S Classics Rioja Reserva', ymin: 0.28, xmin: 0.22, ymax: 0.36, xmax: 0.44),
          // Bandeau d'étagère à ~0.20 sous la boîte estimée (y = 0.64)
          LigneOcrAr(texte: 'Was £14.00 £10.00 Sparks', ymin: 0.60, xmin: 0.22, ymax: 0.64, xmax: 0.44),
          LigneOcrAr(texte: '2 for £18', ymin: 0.64, xmin: 0.24, ymax: 0.67, xmax: 0.42),
        ],
        contours: const [],
        ancresExistantes: const [],
        contexteCave: const ContexteDeCave(),
        entreesCache: cache,
      );

      expect(reconnues.length, 1);
      final b = reconnues.first;
      expect(b.vin.bottlePrice, 10.0);
      expect(b.prixBarre, 14.0);
      expect(b.mentionPromo, isNotNull);
      expect(b.mentionPromo!.toLowerCase(), contains('sparks'));
      expect(b.promoLot, isNotNull);
      expect(b.promoLot!.toLowerCase(), contains('2 for'));
    });

    test('extrait prix euro + remise -25% et lot 3 pour 2', () {
      const cache = [
        EntreeCacheVisuelRayon(
          cleVin: 'e guigal|cotes du rhone rouge||red',
          nom: 'Côtes du Rhône Rouge',
          producteur: 'E. Guigal',
          typeVin: 'red',
          empreinte: <double>[],
        ),
      ];

      final reconnues = MoteurReconnaissanceLocaleAr.reconnaitreBouteilles(
        lignes: const [
          LigneOcrAr(texte: 'E. Guigal Cotes du Rhone Rouge', ymin: 0.30, xmin: 0.30, ymax: 0.38, xmax: 0.54),
          LigneOcrAr(texte: '8,95 € -25%', ymin: 0.58, xmin: 0.32, ymax: 0.62, xmax: 0.52),
          LigneOcrAr(texte: '3 pour 2', ymin: 0.62, xmin: 0.33, ymax: 0.65, xmax: 0.50),
        ],
        contours: const [],
        ancresExistantes: const [],
        contexteCave: const ContexteDeCave(),
        entreesCache: cache,
      );

      expect(reconnues.length, 1);
      final b = reconnues.first;
      expect(b.vin.bottlePrice, 8.95);
      expect(b.mentionPromo, contains('-25%'));
      expect(b.promoLot, '3 pour 2');
    });
  });

  group('AR V17 — Fusion native analyserTrameAr & pré-chauffage réseau', () {
    test('analyserTrameAr retourne null proprement hors plateforme native', () async {
      final svc = DetecteurBouteillesArService();
      expect(await svc.analyserTrameAr(Uint8List(0)), isNull);
      expect(await svc.analyserTrameAr(Uint8List.fromList([1, 2, 3])), isNull);
    });

    test('prechaufferReseauAr ne lève jamais d exception sans client Supabase', () async {
      final svc = RayonScanService(FonctionsIa.pourEssai((_, __) async => <String, dynamic>{}));
      await svc.prechaufferReseauAr();
    });
  });
}
