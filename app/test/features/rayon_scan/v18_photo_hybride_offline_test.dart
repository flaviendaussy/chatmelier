import 'dart:typed_data';

import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/cache_collectif_rayon.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/analyseur_photo_rayon_local.dart';
import 'package:chatmelier/features/rayon_scan/domain/detecteur_contours_bouteilles.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tuileur_photo_rayon.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_augmente_screen.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/services/fonctions_ia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _jpegSynthetique({int w = 640, int h = 480}) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(210, 200, 185));
  return Uint8List.fromList(img.encodeJpg(im, quality: 75));
}

List<EntreeCacheVisuelRayon> _cacheQuatreVins() => const [
      EntreeCacheVisuelRayon(
        cleVin: 'e guigal|cotes du rhone rouge||red',
        nom: 'Côtes du Rhône Rouge',
        producteur: 'E. Guigal',
        typeVin: 'red',
        empreinte: <double>[],
      ),
      EntreeCacheVisuelRayon(
        cleVin: 'baron philippe de rothschild|mouton cadet||red',
        nom: 'Mouton Cadet',
        producteur: 'Baron Philippe de Rothschild',
        typeVin: 'red',
        empreinte: <double>[],
      ),
      EntreeCacheVisuelRayon(
        cleVin: 'campo viejo|rioja reserva||red',
        nom: 'Rioja Reserva',
        producteur: 'Campo Viejo',
        typeVin: 'red',
        empreinte: <double>[],
      ),
      EntreeCacheVisuelRayon(
        cleVin: 'oyster bay|sauvignon blanc||white',
        nom: 'Sauvignon Blanc',
        producteur: 'Oyster Bay',
        typeVin: 'white',
        empreinte: <double>[],
      ),
    ];

void main() {
  group('V18 — AnalyseurPhotoRayonLocal', () {
    test('projeterBoite projette correctement les coordonnées bande vers photo complète', () {
      final bande = BandePhotoRayon(
        photoIndex: 0,
        bandeIndex: 1,
        y0: 0.33,
        y1: 0.67,
        jpegBytes: Uint8List(0),
        largeur: 1000,
        hauteur: 500,
      );
      const locale = BoiteBouteille(ymin: 0.25, xmin: 0.10, ymax: 0.75, xmax: 0.30);
      final proj = AnalyseurPhotoRayonLocal.projeterBoite(locale, bande);
      expect(proj.ymin, closeTo(0.33 + 0.25 * 0.34, 1e-4));
      expect(proj.ymax, closeTo(0.33 + 0.75 * 0.34, 1e-4));
      expect(proj.xmin, closeTo(0.10, 1e-4));
      expect(proj.xmax, closeTo(0.30, 1e-4));
    });

    test('marque une bande complètement couverte quand 4 bouteilles connues et 0 inconnue', () async {
      final bande = BandePhotoRayon(
        photoIndex: 0,
        bandeIndex: 0,
        y0: 0.0,
        y1: 1.0,
        jpegBytes: _jpegSynthetique(w: 400, h: 300),
        largeur: 400,
        hauteur: 300,
      );
      final res = await AnalyseurPhotoRayonLocal.analyserBandes(
        bandes: [bande],
        contexteCave: const ContexteDeCave(),
        entreesCache: _cacheQuatreVins(),
        extraireEmpreintes: false,
        analyseurNatif: (_) async => (
          boites: const [
            ContourBouteilleDetecte(xmin: 0.05, ymin: 0.2, xmax: 0.20, ymax: 0.8, labelYmin: 0.35, labelYmax: 0.65, confiance: 0.9),
            ContourBouteilleDetecte(xmin: 0.28, ymin: 0.2, xmax: 0.43, ymax: 0.8, labelYmin: 0.35, labelYmax: 0.65, confiance: 0.9),
            ContourBouteilleDetecte(xmin: 0.52, ymin: 0.2, xmax: 0.67, ymax: 0.8, labelYmin: 0.35, labelYmax: 0.65, confiance: 0.9),
            ContourBouteilleDetecte(xmin: 0.76, ymin: 0.2, xmax: 0.91, ymax: 0.8, labelYmin: 0.35, labelYmax: 0.65, confiance: 0.9),
          ],
          lignes: const [
            LigneOcrAr(texte: 'E. Guigal Cotes du Rhone Rouge', ymin: 0.40, xmin: 0.06, ymax: 0.52, xmax: 0.19),
            LigneOcrAr(texte: 'Baron Philippe de Rothschild Mouton Cadet', ymin: 0.40, xmin: 0.29, ymax: 0.52, xmax: 0.42),
            LigneOcrAr(texte: 'Campo Viejo Rioja Reserva', ymin: 0.40, xmin: 0.53, ymax: 0.52, xmax: 0.66),
            LigneOcrAr(texte: 'Oyster Bay Sauvignon Blanc', ymin: 0.40, xmin: 0.77, ymax: 0.52, xmax: 0.90),
          ],
        ),
      );

      expect(res.bouteilles.length, 4);
      expect(res.colonnesInconnues, isEmpty);
      expect(res.bilansBandes.single.completementCouverte, isTrue);
      expect(
        AnalyseurPhotoRayonLocal.filtrerBandesPourGemini(
          bandesEnvoyees: [bande],
          bilansBandes: res.bilansBandes,
        ),
        isEmpty,
      );
    });

    test('conserve la bande pour Gemini si une bouteille inconnue reste', () async {
      final bande = BandePhotoRayon(
        photoIndex: 0,
        bandeIndex: 0,
        y0: 0.20,
        y1: 0.80,
        jpegBytes: _jpegSynthetique(w: 400, h: 300),
        largeur: 400,
        hauteur: 300,
      );
      final res = await AnalyseurPhotoRayonLocal.analyserBandes(
        bandes: [bande],
        contexteCave: const ContexteDeCave(),
        entreesCache: _cacheQuatreVins(),
        extraireEmpreintes: false,
        analyseurNatif: (_) async => (
          boites: const [
            ContourBouteilleDetecte(xmin: 0.10, ymin: 0.2, xmax: 0.26, ymax: 0.8, labelYmin: 0.35, labelYmax: 0.65, confiance: 0.9),
            ContourBouteilleDetecte(xmin: 0.45, ymin: 0.2, xmax: 0.61, ymax: 0.8, labelYmin: 0.35, labelYmax: 0.65, confiance: 0.9),
          ],
          lignes: const [
            LigneOcrAr(texte: 'E. Guigal Cotes du Rhone Rouge', ymin: 0.40, xmin: 0.11, ymax: 0.52, xmax: 0.25),
            LigneOcrAr(texte: 'Cuvee Mystere Inconnue 2022', ymin: 0.40, xmin: 0.46, ymax: 0.52, xmax: 0.60),
          ],
        ),
      );

      expect(res.bouteilles.length, 1);
      expect(res.colonnesInconnues.length, 1);
      // Boîte projetée sur la photo complète ([0.20..0.80])
      expect(res.colonnesInconnues.first.colonne.boite.ymin, greaterThan(0.20));
      expect(res.colonnesInconnues.first.colonne.boite.ymax, lessThan(0.80));
      expect(res.bilansBandes.single.completementCouverte, isFalse);
      expect(
        AnalyseurPhotoRayonLocal.filtrerBandesPourGemini(
          bandesEnvoyees: [bande],
          bilansBandes: res.bilansBandes,
        ).length,
        1,
      );
    });
  });

  group('V18 — Flux hybride & bandeau hors-ligne', () {
    test('analyserPhotosEnFlux retourne immédiatement les vins locaux avec horsLigne=true sans client Supabase', () async {
      SharedPreferences.setMockInitialValues({'accord_ia_v1:appareil': true});
      final service = RayonScanService(
        FonctionsIa.pourEssai((_, __) async => throw Exception('offline')),
      );
      final events = await service
          .analyserPhotosEnFlux(
            sources: [SourcePhotoRayon(octets: _jpegSynthetique(w: 640, h: 480))],
            contexteCave: const ContexteDeCave(
              cave: [
                VinDeMaCave(
                  nom: 'Cuvée du Soleil',
                  producteur: 'Domaine Test',
                  couleur: 'red',
                ),
              ],
            ),
            analyseurTrameLocal: (_) async => (
              boites: const [
                ContourBouteilleDetecte(xmin: 0.20, ymin: 0.20, xmax: 0.36, ymax: 0.80, labelYmin: 0.35, labelYmax: 0.65, confiance: 0.9),
              ],
              lignes: const [
                LigneOcrAr(texte: 'Domaine Test Cuvee du Soleil', ymin: 0.40, xmin: 0.21, ymax: 0.52, xmax: 0.35),
              ],
            ),
          )
          .toList();

      expect(events, isNotEmpty);
      final dernier = events.last;
      expect(dernier.termine, isTrue);
      expect(dernier.horsLigne, isTrue);
      expect(dernier.nbReconnuesLocalement, 1);
      expect(dernier.rayonPartiel.bouteilles.length, 1);
      expect(dernier.rayonPartiel.bouteilles.first.vin.name, 'Cuvée du Soleil');
    });

    testWidgets('RayonAugmenteScreen affiche le bandeau hors-ligne quand initialHorsLigne=true', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final rayon = RayonScanne(
        id: 'r-offline',
        scanneLe: DateTime(2026, 12, 30),
        photos: const [],
        bouteilles: const [
          BouteilleEnRayon(
            vin: MenuWine(
              id: 'b1',
              name: 'Côtes du Rhône',
              producer: 'E. Guigal',
              wineType: 'red',
              bottlePrice: 12.0,
              metrics: MenuWineRadarMetrics(),
            ),
          ),
        ],
      );
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RayonAugmenteScreen(rayon: rayon, initialHorsLigne: true),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rayon_bandeau_hors_ligne')), findsOneWidget);
      expect(find.textContaining('Mode hors-ligne'), findsOneWidget);
    });
  });
}
