import 'dart:typed_data';

import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/enrichisseur_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:chatmelier/features/rayon_scan/presentation/loupe_ar_rayon_overlay.dart';
import 'package:chatmelier/features/rayon_scan/presentation/placement_bulles_rayon.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_capture_screen.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/services/fonctions_ia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

/// Fabrique une grille texturée 120×160 décalée de `(dx, dy)` pixels (scène rayon riche).
Uint8List _grilleTexturee(int dx, int dy) {
  const w = TrackerArRayon.grilleW;
  const h = TrackerArRayon.grilleH;
  final out = Uint8List(w * h);
  for (var r = 0; r < h; r++) {
    for (var c = 0; c < w; c++) {
      final sx = c - dx;
      final sy = r - dy;
      final val = ((sx * 29 + sy * 17) ^ ((sx ~/ 5) * 67 + (sy ~/ 7) * 53)) & 0xFF;
      out[r * w + c] = val;
    }
  }
  return out;
}

BouteilleEnRayon _vinAr(String id, String nom, double xmin, double ymin, double xmax, double ymax) =>
    BouteilleEnRayon(
      vin: MenuWine(
        id: id,
        name: nom,
        producer: 'Domaine Test',
        vintage: 2022,
        wineType: 'red',
        appellation: 'Gigondas',
        bottlePrice: 14.30,
        devise: 'EUR',
        userMatchScore: 92,
      ),
      boite: BoiteBouteille(ymin: ymin, xmin: xmin, ymax: ymax, xmax: xmax),
    );

void main() {
  group('V3 Loupe AR — TrackerArRayon (Gyro + NCC + compensation latence)', () {
    test('estimerDecalageNcc retrouve un décalage 2D exact avec forte majorité d\'inliers', () {
      final g1 = _grilleTexturee(0, 0);
      final g2 = _grilleTexturee(-8, 4);
      final m = TrackerArRayon.estimerDecalageNcc(g1, g2);
      expect(m.inliers, greaterThanOrEqualTo(7));
      expect(m.dxPx, closeTo(-8.0, 1.0));
      expect(m.dyPx, closeTo(4.0, 1.0));
    });

    test('compense exactement le mouvement survenu entre t_capture et t_reponse', () {
      final tracker = TrackerArRayon();
      final t0 = DateTime(2026, 12, 26, 10, 0, 0);
      tracker.traiterTrameOptique(_grilleTexturee(0, 0), t0);

      // Démarre une capture IA à t0 ; pendant les 3 s de réseau, la scène glisse de -12 px (= -10 % largeur).
      final captureId = tracker.demarrerCaptureZone();
      tracker.traiterTrameOptique(_grilleTexturee(-6, 0), t0.add(const Duration(milliseconds: 100)));
      tracker.traiterTrameOptique(_grilleTexturee(-12, 0), t0.add(const Duration(milliseconds: 200)));

      // L'IA répond avec la boîte vue à t0 : xmin=0.40..0.52 -> doit atterrir à 0.30..0.42 !
      tracker.integrerResultatCapture(captureId, [_vinAr('v1', 'Gigondas', 0.40, 0.25, 0.52, 0.55)]);
      expect(tracker.ancres.length, 1);
      expect(tracker.ancres.single.xmin, closeTo(0.30, 0.02));
      expect(tracker.ancres.single.xmax, closeTo(0.42, 0.02));
      expect(tracker.zoneCentraleDejaCouverte(), isTrue);
    });

    test('gyroscope 50 Hz déplace les ancres et détecte les mouvements brusques', () {
      final tracker = TrackerArRayon();
      final t0 = DateTime(2026, 12, 26, 10, 0, 0);
      final id = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(id, [_vinAr('v1', 'Gigondas', 0.45, 0.30, 0.55, 0.60)]);
      final xAvant = tracker.ancres.single.xmin;

      tracker.integrerGyroscope(omegaX: 0, omegaY: 0, maintenant: t0);
      final bouge = tracker.integrerGyroscope(
        omegaX: 0,
        omegaY: -0.5,
        maintenant: t0.add(const Duration(milliseconds: 100)),
      );
      expect(bouge, isTrue);
      expect(tracker.ancres.single.xmin, lessThan(xAvant));

      // Mouvement brutal (> 2.6 rad/s) -> invalidation propre du suivi
      tracker.integrerGyroscope(
        omegaX: 3.5,
        omegaY: 0,
        maintenant: t0.add(const Duration(milliseconds: 150)),
      );
      final etat = tracker.traiterTrameOptique(_grilleTexturee(0, 0), t0.add(const Duration(milliseconds: 200)));
      expect(etat.suiviValide, isFalse);
    });

    test('sans plafond par défaut ; avec un plafond, il coupe au bon scan', () {
      final libre = TrackerArRayon();
      for (var i = 0; i < 40; i++) {
        libre.integrerResultatCapture(libre.demarrerCaptureZone(), [_vinAr('v$i', 'Vin $i', 0.2, 0.2, 0.3, 0.5)]);
      }
      expect(libre.zonesAnalysees, 40);
      expect(libre.plafondAtteint, isFalse);

      final tracker = TrackerArRayon(maxZonesParSession: 12);
      for (var i = 0; i < 12; i++) {
        expect(tracker.plafondAtteint, isFalse);
        final cid = tracker.demarrerCaptureZone();
        tracker.integrerResultatCapture(cid, [_vinAr('v$i', 'Vin $i', 0.2, 0.2, 0.3, 0.5)]);
      }
      expect(tracker.plafondAtteint, isTrue);
    });
  });

  group('V3 Loupe AR — Service rayon_ar', () {
    test('analyserZoneAr envoie 1 photo en mode rayon_ar et retourne dureeMs', () async {
      SharedPreferences.setMockInitialValues({'accord_ia_v1:appareil': true});
      Map<String, dynamic>? corpsEnvoye;
      final ia = FonctionsIa.pourEssai((fonction, corps) async {
        expect(fonction, 'scan-menu');
        corpsEnvoye = corps;
        return {
          'currency': 'EUR',
          'wines': [
            {
              'name': 'Gigondas Roc des Dentelles',
              'producer': 'Domaine Test',
              'vintage': 2022,
              'wine_type': 'red',
              'bottle_price': 14.30,
              'box_2d': {'ymin': 0.2, 'xmin': 0.3, 'ymax': 0.5, 'xmax': 0.42},
            },
          ],
        };
      });

      final im = img.Image(width: 400, height: 500);
      img.fill(im, color: img.ColorRgb8(50, 20, 30));
      final jpg = Uint8List.fromList(img.encodeJpg(im, quality: 75));

      final res = await RayonScanService(ia).analyserZoneAr(rawBytes: jpg);
      expect(corpsEnvoye?['mode'], 'rayon_ar');
      expect((corpsEnvoye?['imagesBase64'] as List).length, 1);
      expect(res.bouteilles.length, 1);
      expect(res.dureeMs, greaterThanOrEqualTo(0));
    });
  });

  group('V3 Loupe AR — Widgets Overlay & Capture', () {
    testWidgets('LoupeArRayonOverlay affiche INTERNE, bulles, mini-carte et bascule réseau lent', (tester) async {
      final ancre = AncreBouteilleAr(
        bouteille: _vinAr('g1', 'Gigondas Roc des Dentelles', 0.25, 0.25, 0.40, 0.58),
        ymin: 0.25,
        xmin: 0.25,
        ymax: 0.58,
        xmax: 0.40,
        zoneId: 1,
      );
      AncreBouteilleAr? cliquee;
      var basculePhoto = false;

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          backgroundColor: Colors.black,
          body: LoupeArRayonOverlay(
            etat: EtatSuiviAr(
              suiviValide: true,
              inliers: 9,
              zoneCouranteCouverte: true,
              estStable: false,
              progressionStabilite: 0,
              nettete: 30,
              ancres: [ancre],
            ),
            ancresFiltrees: [ancre],
            analyseEnCours: false,
            plafondAtteint: false,
            reseauLent: true,
            zonesAnalysees: 1,
            filtre: FiltreLoupeAr.tout,
            selection: ancre,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (a) => cliquee = a,
            onOuvrirFiche: (_) {},
            onFermerSelection: () {},
            onBasculerPhoto: () => basculePhoto = true,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('INTERNE'), findsOneWidget);
      // Lorsque la carte détaillée est ouverte (`selection: ancre`), la petite bulle redondante est masquée
      // au profit du cadre doré + de la pastille ronde cliquable + de la carte complète.
      expect(find.byKey(const Key('ar_bulle_g1')), findsNothing);
      expect(find.byKey(const Key('ar_pastille_g1')), findsOneWidget);
      expect(find.byKey(const Key('ar_mini_carte')), findsOneWidget);
      expect(find.byKey(const Key('ar_ouvrir_fiche')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ar_pastille_g1')));
      expect(cliquee, ancre);

      await tester.tap(find.byKey(const Key('ar_bascule_photo')));
      expect(basculePhoto, isTrue);
    });

    testWidgets('RayonCaptureScreen bascule sur Loupe AR et affiche Lire ici / Figer l\'écran', (tester) async {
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

      await tester.tap(find.byKey(const Key('rayon_toggle_ar')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ar_forcer_scan')), findsOneWidget);
      expect(find.byKey(const Key('ar_figer_ecran')), findsOneWidget);
      expect(find.text('INTERNE'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('SolveurBullesRayon sépare 6 bulles très proches sans aucun chevauchement', () {
      final cibles = [
        for (var i = 0; i < 6; i++)
          CibleBulleRayon(
            id: 'b$i',
            ancre: Offset(180.0 + (i % 2) * 14, 160.0 + i * 16.0),
            deuxLignes: i == 0,
            miseEnAvant: i == 0,
          ),
      ];
      final res = SolveurBullesRayon.resoudre(
        cibles: cibles,
        largeur: 390,
        hauteur: 780,
        margeHaut: 90,
        margeBas: 120,
      );
      expect(res.length, 6);
      for (var i = 0; i < res.length; i++) {
        expect(res[i].rect.left, greaterThanOrEqualTo(0));
        expect(res[i].rect.right, lessThanOrEqualTo(390));
        for (var j = i + 1; j < res.length; j++) {
          expect(res[i].rect.overlaps(res[j].rect), isFalse,
              reason: 'Les bulles $i et $j ne doivent pas se chevaucher');
        }
      }
    });

    test('EnrichisseurRayon synthétise des accords mets-vins locaux quand la réponse rapide omet fp', () {
      final rayon = RayonScanne(
        id: 'ar-fast',
        scanneLe: DateTime(2026, 12, 26),
        photos: const [],
        bouteilles: [_vinAr('v1', 'Gigondas', 0.2, 0.2, 0.35, 0.55)],
      );
      expect(rayon.bouteilles.single.vin.foodPairings, isEmpty);
      final enrichi = EnrichisseurRayon.enrichir(rayon, isFr: true);
      expect(enrichi.bouteilles.single.vin.foodPairings, isNotEmpty);
    });

    testWidgets('LoupeArRayonOverlay expose le filtre Promos et le cadre radar en cours de lecture', (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          backgroundColor: Colors.black,
          body: LoupeArRayonOverlay(
            etat: const EtatSuiviAr(
              suiviValide: true,
              inliers: 9,
              zoneCouranteCouverte: false,
              estStable: false,
              progressionStabilite: 0.5,
              nettete: 25,
              ancres: [],
            ),
            ancresFiltrees: const [],
            analyseEnCours: true,
            plafondAtteint: false,
            reseauLent: false,
            zonesAnalysees: 0,
            filtre: FiltreLoupeAr.promos,
            selection: null,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (_) {},
            onOuvrirFiche: (_) {},
            onFermerSelection: () {},
            onBasculerPhoto: () {},
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('ar_filtre_promos')), findsOneWidget);
      expect(find.textContaining('Lecture en direct'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
