import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('V13 OCR-First & Mini-Crops Collage', () {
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
