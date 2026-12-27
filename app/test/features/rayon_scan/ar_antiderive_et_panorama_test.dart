import 'dart:convert';
import 'dart:typed_data';

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:chatmelier/features/menu_scan/data/cellar_context_provider.dart';
import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_augmente_screen.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

BouteilleEnRayon _vin({
  required String id,
  required String nom,
  String producteur = '',
  String type = 'red',
  int photoIndex = 0,
  double ymin = 0.25,
  double xmin = 0.20,
  double ymax = 0.65,
  double xmax = 0.40,
}) =>
    BouteilleEnRayon(
      vin: MenuWine(
        id: id,
        name: nom,
        producer: producteur,
        wineType: type,
        bottlePrice: 15.0,
        devise: 'EUR',
      ),
      photoIndex: photoIndex,
      boite: BoiteBouteille(ymin: ymin, xmin: xmin, ymax: ymax, xmax: xmax),
    );

Uint8List _grilleTexturee({int seed = 1}) {
  final g = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH);
  for (var y = 0; y < TrackerArRayon.grilleH; y++) {
    for (var x = 0; x < TrackerArRayon.grilleW; x++) {
      // Motif riche non périodique selon `seed`
      g[y * TrackerArRayon.grilleW + x] = ((x * (17 + seed * 3) + y * (31 + seed * 5) + (x * y) ~/ (5 + seed)) % 256);
    }
  }
  return g;
}

Uint8List _jpegSynthetique(int w, int h) {
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      im.setPixelRgb(x, y, (x * 4) % 255, (y * 5) % 255, 90);
    }
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 75));
}

void main() {
  group('TrackerArRayon — anti-dérive (27/12)', () {
    test('les boîtes ne peuvent ni exploser ni disparaître sous échelles radiales répétées', () {
      const a = AncreBouteilleAr(
        bouteille: BouteilleEnRayon(
          vin: MenuWine(id: '1', name: 'Test', producer: 'Domaine', wineType: 'red'),
          photoIndex: 0,
        ),
        ymin: 0.25,
        xmin: 0.30,
        ymax: 0.65,
        xmax: 0.45,
        zoneId: 1,
      );
      var agrandie = a;
      var retrecie = a;
      for (var i = 0; i < 40; i++) {
        agrandie = agrandie.translater(0, 0, echelle: 1.08);
        retrecie = retrecie.translater(0, 0, echelle: 0.92);
      }
      expect(agrandie.largeur, lessThanOrEqualTo(0.4201));
      expect(agrandie.hauteur, lessThanOrEqualTo(0.7801));
      expect(retrecie.largeur, greaterThanOrEqualTo(0.0299));
      expect(retrecie.hauteur, greaterThanOrEqualTo(0.0599));
    });

    test('déduplication floue : Menuda et Menude fusionnent en une seule ancre', () {
      final tracker = TrackerArRayon();
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        _vin(id: '1', nom: 'Menuda', xmin: 0.10, xmax: 0.28),
      ]);
      final c2 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c2, [
        _vin(id: '2', nom: 'Menude', xmin: 0.45, xmax: 0.63),
      ]);
      expect(tracker.ancres.length, 1);
    });

    test('un nouveau scan balaie les anciennes ancres obsolètes recouvertes ou hors bande', () {
      final tracker = TrackerArRayon();
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        _vin(id: 'old_overlap', nom: 'Ancien Vin', xmin: 0.25, xmax: 0.42, ymin: 0.30, ymax: 0.65),
        _vin(id: 'old_far', nom: 'Autre Etagere', xmin: 0.25, xmax: 0.42, ymin: -0.50, ymax: -0.20),
      ]);
      expect(tracker.ancres.length, 2);
      final c2 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c2, [
        _vin(id: 'fresh', nom: 'Nouveau Vin', xmin: 0.20, xmax: 0.45, ymin: 0.28, ymax: 0.66),
      ]);
      expect(tracker.ancres.map((a) => a.bouteille.vin.id).toList(), ['fresh']);
    });

    test('évince une ancre obsolète après 6 échecs consécutifs de template sur une scène nette différente', () {
      final tracker = TrackerArRayon();
      final g1 = _grilleTexturee(seed: 1);
      final g2 = _grilleTexturee(seed: 19);
      final t0 = DateTime(2026, 12, 27, 23, 40, 0);
      tracker.traiterTrameOptique(g1, t0);
      final c1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(c1, [
        _vin(id: 'stale', nom: 'Bandol', xmin: 0.30, xmax: 0.48, ymin: 0.25, ymax: 0.65),
      ]);
      expect(tracker.ancres.length, 1);
      expect(tracker.ancres.first.templateLabel, isNotNull);

      // Passe la scène à g2 et alimente des trames stables jusqu'à éviction.
      for (var i = 1; i <= 16; i++) {
        tracker.traiterTrameOptique(g2, t0.add(Duration(milliseconds: i * 120)));
      }
      expect(tracker.ancres, isEmpty);
    });
  });

  group('RayonAugmenteScreen — panorama assemblé (Balayage)', () {
    testWidgets('affiche les photos côte à côte dans un panorama scrollable avec pastilles actives', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final j1 = _jpegSynthetique(240, 320);
      final j2 = _jpegSynthetique(240, 320);
      const p1 = 'mem://pano_test_1';
      const p2 = 'mem://pano_test_2';
      RayonScanService.enregistrerApercuMemoire(p1, j1);
      RayonScanService.enregistrerApercuMemoire(p2, j2);
      final rayon = RayonScanne(
        id: 'pano_test',
        scanneLe: DateTime(2026, 12, 27),
        photos: const [
          PhotoDuRayon(index: 0, cheminLocal: p1, largeur: 240, hauteur: 320),
          PhotoDuRayon(index: 1, cheminLocal: p2, largeur: 240, hauteur: 320),
        ],
        bouteilles: [
          _vin(id: 'v1', nom: 'Bandol Gauche', photoIndex: 0, xmin: 0.2, xmax: 0.5),
          _vin(id: 'v2', nom: 'Chablis Droite', photoIndex: 1, xmin: 0.3, xmax: 0.6, type: 'white'),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tasteProfilesListProvider.overrideWith((_) async => const <TasteProfile>[]),
            palaisDesAmisProvider.overrideWith((_) async => const <TasteProfile>[]),
            cellarContextProvider.overrideWith((_) async => const ContexteDeCave()),
            enviesProvider.overrideWith((_) async => const <EnvieVin>[]),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: kAppLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: RayonAugmenteScreen(rayon: rayon),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rayon_panorama_assemble')), findsOneWidget);
      expect(find.byKey(const Key('rayon_panorama_section_1')), findsOneWidget);
      expect(find.byKey(const Key('rayon_panorama_section_2')), findsOneWidget);
      expect(find.byKey(const Key('rayon_pastille_v1')), findsOneWidget);
      expect(find.byKey(const Key('rayon_pastille_v2')), findsOneWidget);
    });
  });

  group('FriendsRepository — cache-first instantané', () {
    test('getCachedFriends retourne les amis enregistrés sans appel réseau', () async {
      final f = Friend(
        id: 'f1',
        friendUserId: 'u1',
        displayName: 'Caro',
        username: 'caro',
        tasteProfile: const TasteProfile(id: 'u1', name: 'Caro'),
        status: 'accepted',
        createdAt: DateTime(2026, 12, 1),
      );
      SharedPreferences.setMockInitialValues({
        'chatmelier_friends_cache_v2': jsonEncode([f.toJson()]),
      });
      final client = SupabaseClient('https://example.supabase.co', 'anon-test-key');
      final repo = FriendsRepository(client);
      final cached = await repo.getCachedFriends();
      expect(cached.length, 1);
      expect(cached.first.displayName, 'Caro');
    });
  });
}
