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

import '../../helpers/scene_ar.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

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
  group('V3 Loupe AR — TrackerArRayon (gyroscope, image et compensation de la latence)', () {
    test('compense exactement le mouvement survenu entre t_capture et t_reponse', () {
      final tracker = TrackerArRayon();
      final t0 = DateTime(2026, 12, 26, 10, 0, 0);
      tracker.traiterTrameOptique(sceneAr(), t0);

      // Démarre une capture IA à t0 ; pendant les 3 s de réseau, la scène glisse de -12 px (= -10 % largeur).
      final captureId = tracker.demarrerCaptureZone();
      tracker.traiterTrameOptique(sceneAr(decalageX: -6, decalageY: 0), t0.add(const Duration(milliseconds: 100)));
      tracker.traiterTrameOptique(sceneAr(decalageX: -12, decalageY: 0), t0.add(const Duration(milliseconds: 200)));

      // L'IA répond avec la boîte vue à t0 : xmin=0.40..0.52 -> doit atterrir à 0.30..0.42 !
      tracker.integrerResultatCapture(captureId, [_vinAr('v1', 'Gigondas', 0.40, 0.25, 0.52, 0.55)]);
      expect(tracker.ancres.length, 1);
      expect(tracker.ancres.single.xmin, closeTo(0.30, 0.02));
      expect(tracker.ancres.single.xmax, closeTo(0.42, 0.02));
      expect(tracker.zoneCentraleDejaCouverte(), isTrue);
    });

    test('le gyroscope déplace les bulles entre deux images, et un geste brusque ne perd pas le rayon', () {
      final tracker = TrackerArRayon();
      final t0 = DateTime(2026, 12, 26, 10, 0, 0);
      tracker.traiterTrameOptique(sceneAr(), t0);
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

      // Geste brutal, puis la même image : elle est reconnue, la bulle est toujours sur sa bouteille.
      tracker.integrerGyroscope(
        omegaX: 3.5,
        omegaY: 0,
        maintenant: t0.add(const Duration(milliseconds: 150)),
      );
      final etat = tracker.traiterTrameOptique(sceneAr(), t0.add(const Duration(milliseconds: 200)));
      expect(etat.suiviValide, isTrue);
      expect(tracker.ancres.single.xmin, closeTo(xAvant, 0.01));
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
    testWidgets('LoupeArRayonOverlay affiche INTERNE, bulles, mini-carte et ce qui attend le réseau', (tester) async {
      final ancre = AncreBouteilleAr(
        bouteille: _vinAr('g1', 'Gigondas Roc des Dentelles', 0.25, 0.25, 0.40, 0.58),
        ymin: 0.25,
        xmin: 0.25,
        ymax: 0.58,
        xmax: 0.40,
        zoneId: 1,
      );
      AncreBouteilleAr? cliquee;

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
            filtre: FiltreLoupeAr.tout,
            selection: ancre,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (a) => cliquee = a,
            onOuvrirFiche: (_) {},
            onFermerSelection: () {},
            sansReseau: true,
            nbEnAttente: 3,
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

      expect(find.text('Pas de réseau · étiquettes en attente : 3'), findsOneWidget);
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

    testWidgets('deux étagères à l\'écran : celle du bas garde ses noms, entre le bandeau et les boutons', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<Finder> bulle(double y, {double haut = 0.28}) async {
        final a = AncreBouteilleAr(
          bouteille: _vinAr('bas', 'La Pierrelée', 0.2, y - haut, 0.5, y + 0.15),
          ymin: y - haut,
          xmin: 0.2,
          ymax: y + 0.15,
          xmax: 0.5,
          etiquette: Offset(0.35, y),
          zoneId: 1,
        );
        await tester.pumpWidget(MaterialApp(
          key: UniqueKey(),
          locale: const Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: LoupeArRayonOverlay(
              etat: EtatSuiviAr(
                suiviValide: true,
                inliers: 9,
                zoneCouranteCouverte: true,
                estStable: true,
                progressionStabilite: 1,
                nettete: 25,
                ancres: [a],
              ),
              ancresFiltrees: [a],
              filtre: FiltreLoupeAr.tout,
              selection: null,
              onFermer: () {},
              onChangerFiltre: (_) {},
              onSelectionner: (_) {},
              onOuvrirFiche: (_) {},
              onFermerSelection: () {},
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 300));
        return find.byKey(const Key('ar_bulle_bas'));
      }

      // Le milieu de l'étiquette passe sous les boutons, puis sous le bandeau ; la bouteille, elle, dépasse.
      for (final y in [0.85, 0.93, 0.10]) {
        final b = await bulle(y);
        expect(b, findsOneWidget, reason: 'étiquette à $y');
        expect(tester.getRect(b).top, greaterThanOrEqualTo(114), reason: 'étiquette à $y');
        expect(tester.getRect(b).bottom, lessThanOrEqualTo(915 - 158), reason: 'étiquette à $y');
      }
      // Il n'en dépasse plus de quoi porter un nom.
      expect(await bulle(0.95, haut: 0.1), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('la photo figée couvre la Loupe le temps d\'être lue : rien ne se touche derrière', (tester) async {
      var touches = 0;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Stack(
          children: [
            Positioned.fill(child: GestureDetector(onTap: () => touches++, child: const ColoredBox(color: Colors.black))),
            Positioned.fill(
              child: PhotoFigeeAr(image: MemoryImage(img.encodePng(img.Image(width: 30, height: 40)))),
            ),
          ],
        ),
      ));
      expect(find.text('Un instant, lecture en cours…'), findsOneWidget);
      await tester.tapAt(const Offset(40, 40));
      expect(touches, 0);
      expect(tester.takeException(), isNull);
    });

    test('SolveurBullesRayon sépare 6 bulles très proches sans aucun chevauchement', () {
      final cibles = [
        for (var i = 0; i < 6; i++)
          CibleBulleRayon(
            id: 'b$i',
            ancre: Offset(180.0 + (i % 2) * 14, 160.0 + i * 16.0),
            taille: Size(152, i == 0 ? 46 : 32),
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

    testWidgets('LoupeArRayonOverlay expose le filtre Promos et ne demande de l’immobilité que pendant la photo', (tester) async {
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
            photoEnCours: true,
            filtre: FiltreLoupeAr.promos,
            selection: null,
            onFermer: () {},
            onChangerFiltre: (_) {},
            onSelectionner: (_) {},
            onOuvrirFiche: (_) {},
            onFermerSelection: () {},
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('ar_filtre_promos')), findsOneWidget);
      expect(find.text('Ne bougez plus…'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('la photo prise, l’application dit d’avancer ou de s’approcher selon ce qui se lit', (tester) async {
      AncreMasqueeAr marque(double x, {bool enLecture = false}) =>
          AncreMasqueeAr(ymin: 0.4, xmin: x, ymax: 0.6, xmax: x + 0.08, zoneId: 1, enLecture: enLecture);
      Future<String?> dit({List<String> lus = const [], List<AncreMasqueeAr> marques = const [], bool lit = false}) async {
        final ancres = [
          for (final (i, n) in lus.indexed)
            AncreBouteilleAr(
              bouteille: _vinAr('s$i', n, 0.2 + i * 0.2, 0.25, 0.28 + i * 0.2, 0.58),
              ymin: 0.25,
              xmin: 0.2 + i * 0.2,
              ymax: 0.58,
              xmax: 0.28 + i * 0.2,
              zoneId: 1,
            ),
        ];
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: LoupeArRayonOverlay(
              etat: EtatSuiviAr(
                suiviValide: true,
                inliers: 9,
                zoneCouranteCouverte: true,
                estStable: true,
                progressionStabilite: 1,
                nettete: 25,
                ancres: ancres,
                aLire: marques,
              ),
              ancresFiltrees: ancres,
              lit: lit,
              filtre: FiltreLoupeAr.tout,
              selection: null,
              onFermer: () {},
              onChangerFiltre: (_) {},
              onSelectionner: (_) {},
              onOuvrirFiche: (_) {},
              onFermerSelection: () {},
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 200));
        final f = find.byKey(const Key('ar_suite'));
        return f.evaluate().isEmpty ? null : tester.widget<Text>(f).data;
      }

      expect(await dit(), isNull);
      expect(await dit(lit: true), 'Lecture… vous pouvez avancer →');
      expect(await dit(marques: [marque(0.3, enLecture: true), marque(0.5)]), '→ Avancez pour lire la suite');
      expect(await dit(lus: ['Gigondas']), '→ Avancez pour lire la suite');
      expect(await dit(lus: ['Gigondas'], marques: [marque(0.4), marque(0.6)]), 'Approchez-vous pour lire le reste');
      // Hors de l'écran, une étiquette illisible ne compte pas.
      expect(await dit(lus: ['Gigondas'], marques: [marque(1.2), marque(1.4)]), '→ Avancez pour lire la suite');
    });
  });
}
