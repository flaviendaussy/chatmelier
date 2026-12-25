import 'dart:typed_data';

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/menu_scan/data/cellar_context_provider.dart';
import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/detecteur_balayage_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_augmente_screen.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_capture_screen.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/services/fonctions_ia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

/// Fabrique une grille 96×128 à motif vertical de bouteilles décalé de [decalagePx] colonnes.
Uint8List _grilleBouteilles(int decalagePx) {
  const w = DetecteurBalayageRayon.grilleW;
  const h = DetecteurBalayageRayon.grilleH;
  final out = Uint8List(w * h);
  for (var r = 0; r < h; r++) {
    for (var c = 0; c < w; c++) {
      final x = (c + decalagePx + 1000) % w;
      // Motif apériodique réaliste de cols et d'étiquettes contrastées.
      final val = ((x * 37 + (x ~/ 7) * 89) % 256);
      out[r * w + c] = (r % 25 < 4) ? 230 : val;
    }
  }
  return out;
}

Uint8List _jpegTest() {
  final im = img.Image(width: 240, height: 320);
  img.fill(im, color: img.ColorRgb8(55, 22, 34));
  return Uint8List.fromList(img.encodeJpg(im, quality: 75));
}

void main() {
  group('V2 Balayage — DetecteurBalayageRayon (100 % Dart pur)', () {
    test('mesure fidèlement la netteté et le déplacement horizontal 1D', () {
      final floue = Uint8List(DetecteurBalayageRayon.grilleW * DetecteurBalayageRayon.grilleH)..fillRange(0, 96 * 128, 128);
      final nette = _grilleBouteilles(0);
      expect(DetecteurBalayageRayon.calculerNettete(nette), greaterThan(25.0));
      expect(DetecteurBalayageRayon.calculerNettete(floue), 0.0);

      final decalee = _grilleBouteilles(12);
      final dx = DetecteurBalayageRayon.estimerDeplacementHorizontal(nette, decalee);
      expect(dx.abs(), closeTo(12 / DetecteurBalayageRayon.grilleW, 0.03));
    });

    test('déclenche Section 1 puis Section 2 au bon déplacement cumulé et détecte la pause V3 AR', () {
      final det = DetecteurBalayageRayon();
      var t = DateTime(2026, 12, 25, 18, 0, 0);

      // Pause initiale nette (0.6 s) -> doit déclencher la Section 1 et signaler la stabilité AR.
      det.analyserTrame(_grilleBouteilles(0), t);
      t = t.add(const Duration(milliseconds: 300));
      det.analyserTrame(_grilleBouteilles(0), t);
      t = t.add(const Duration(milliseconds: 300));
      final d1 = det.analyserTrame(_grilleBouteilles(0), t);
      expect(d1.declencherCapture, isTrue);
      expect(d1.estStablePourAr, isTrue);
      det.marquerCaptureEffectuee(t);

      // Avance douce de 10 px toutes les 250 ms (~42 % largeur/s -> vitesse idéale).
      t = t.add(const Duration(milliseconds: 800)); // fin du cooldown
      var declencheSection2 = false;
      var vitesseIdealeVue = false;
      var decalage = 0;
      for (var step = 0; step < 10; step++) {
        decalage += 10;
        t = t.add(const Duration(milliseconds: 250));
        final d = det.analyserTrame(_grilleBouteilles(decalage), t);
        if (d.vitesse == VitesseBalayage.ideale) vitesseIdealeVue = true;
        if (d.declencherCapture) {
          declencheSection2 = true;
          break;
        }
      }
      expect(vitesseIdealeVue, isTrue);
      expect(declencheSection2, isTrue);
    });

    test('signale tropVite lors d\'un balayage rapide (> 68 % largeur/s)', () {
      final det = DetecteurBalayageRayon();
      final t0 = DateTime(2026, 12, 25, 18, 0, 0);
      det.analyserTrame(_grilleBouteilles(0), t0);
      // 20 px en 200 ms = 104 % largeur/s -> trop vite
      final d = det.analyserTrame(_grilleBouteilles(20), t0.add(const Duration(milliseconds: 200)));
      expect(d.vitesse, VitesseBalayage.tropVite);
    });
  });

  group('V2 Balayage — Modèle repères d\'étagère & 5 sections en 1 appel', () {
    test('hauteurEtagere et repereDansLeRayon situent Haut / Milieu / Bas par section', () {
      BouteilleEnRayon b(int photo, double y) => BouteilleEnRayon(
            vin: const MenuWine(id: '1', name: 'Gigondas', producer: 'Domaine', wineType: 'red'),
            photoIndex: photo,
            boite: BoiteBouteille(ymin: y - 0.05, xmin: 0.2, ymax: y + 0.05, xmax: 0.3),
          );
      expect(b(0, 0.20).repereDansLeRayon(nbSections: 4), 'Section 1 · Haut');
      expect(b(1, 0.50).repereDansLeRayon(nbSections: 4), 'Section 2 · Milieu');
      expect(b(3, 0.82).repereDansLeRayon(nbSections: 4), 'Section 4 · Bas');
      expect(b(0, 0.50).repereDansLeRayon(nbSections: 1), 'Milieu');
    });

    test('analyserPhotos accepte 5 sections en mode balayage sur 1 seul appel scan-menu', () async {
      SharedPreferences.setMockInitialValues({'accord_ia_v1:appareil': true});
      var appels = 0;
      int nbImagesEnvoyees = 0;
      final ia = FonctionsIa.pourEssai((fonction, corps) async {
        appels++;
        nbImagesEnvoyees = (corps['imagesBase64'] as List).length;
        return {
          'currency': 'EUR',
          'wines': [
            for (var s = 0; s < 5; s++)
              {
                'name': 'Cuvée Section ${s + 1}',
                'producer': 'Domaine ${s + 1}',
                'vintage': 2021,
                'wine_type': 'red',
                'bottle_price': 12.0 + s,
                'photo_index': s,
                'box_2d': {'ymin': 0.3, 'xmin': 0.2, 'ymax': 0.6, 'xmax': 0.35},
              },
          ],
        };
      });

      final service = RayonScanService(ia);
      final jpg = _jpegTest();
      final rayon = await service.analyserPhotos(
        sources: [for (var i = 0; i < 5; i++) SourcePhotoRayon(octets: jpg)],
        estBalayage: true,
      );

      expect(appels, 1, reason: '1 seul appel serveur = 1 seul quota IA pour 5 sections');
      expect(nbImagesEnvoyees, 5);
      expect(rayon.estBalayage, isTrue);
      expect(rayon.photos.length, 5);
      expect(rayon.bouteilles.length, 5);
    });
  });

  group('V2 Balayage — Widgets Capture & Ruban Top 5', () {
    testWidgets('RayonCaptureScreen bascule entre Photo (1–3) et Balayage sans débordement', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
          locale: Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RayonCaptureScreen(),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rayon_toggle_photo')), findsOneWidget);
      expect(find.byKey(const Key('rayon_toggle_balayage')), findsOneWidget);

      await tester.tap(find.byKey(const Key('rayon_toggle_balayage')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rayon_balayage_toggle')), findsOneWidget);
      expect(find.text('Démarrer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('RayonAugmenteScreen affiche le ruban S1/S2 et le tiroir Top 5 de l\'allée', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final jpg = _jpegTest();
      RayonScanService.enregistrerApercuPourTest('mem://test_v2/0', jpg);
      RayonScanService.enregistrerApercuPourTest('mem://test_v2/1', jpg);
      final rayon = RayonScanne(
        id: 'test_v2',
        nomMagasin: 'Waitrose',
        scanneLe: DateTime(2026, 12, 25),
        devise: 'EUR',
        estBalayage: true,
        photos: const [
          PhotoDuRayon(index: 0, cheminLocal: 'mem://test_v2/0', largeur: 240, hauteur: 320),
          PhotoDuRayon(index: 1, cheminLocal: 'mem://test_v2/1', largeur: 240, hauteur: 320),
        ],
        bouteilles: [
          const BouteilleEnRayon(
            vin: MenuWine(
              id: 'w1',
              name: 'Gigondas Roc des Dentelles',
              producer: 'Domaine Test',
              vintage: 2022,
              wineType: 'red',
              appellation: 'Gigondas',
              bottlePrice: 14.30,
              devise: 'EUR',
            ),
            photoIndex: 1,
            boite: BoiteBouteille(ymin: 0.40, xmin: 0.30, ymax: 0.62, xmax: 0.45),
          ),
          const BouteilleEnRayon(
            vin: MenuWine(
              id: 'w2',
              name: 'Lirac Mont-Redon',
              producer: 'Château Mont-Redon',
              vintage: 2021,
              wineType: 'red',
              appellation: 'Lirac',
              bottlePrice: 11.90,
              devise: 'EUR',
            ),
            photoIndex: 0,
            boite: BoiteBouteille(ymin: 0.70, xmin: 0.20, ymax: 0.90, xmax: 0.35),
          ),
        ],
      );

      await tester.pumpWidget(ProviderScope(
        overrides: [
          tasteProfilesListProvider.overrideWith((ref) async => const <TasteProfile>[]),
          cellarContextProvider.overrideWith((ref) async => const ContexteDeCave()),
          enviesProvider.overrideWith((ref) async => const <EnvieVin>[]),
        ],
        child: MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RayonAugmenteScreen(rayon: rayon),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rayon_ruban_sections')), findsOneWidget);
      expect(find.byKey(const Key('rayon_section_1')), findsOneWidget);
      expect(find.byKey(const Key('rayon_section_2')), findsOneWidget);
      expect(find.textContaining('Top 5 de l\'allée'), findsOneWidget);
      expect(find.textContaining('Section 2 · Milieu'), findsOneWidget);

      await tester.tap(find.byKey(const Key('rayon_section_2')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
