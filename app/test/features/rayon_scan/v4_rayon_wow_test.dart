import 'dart:async';
import 'dart:typed_data';

import 'package:chatmelier/features/auth/data/carte_des_gouts_providers.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/carte_des_gouts.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/presentation/widgets/courbes_de_gout.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart' show palaisDesAmisProvider;
import 'package:chatmelier/features/menu_scan/data/cellar_context_provider.dart';
import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/empreinte_etiquette.dart';
import 'package:chatmelier/features/rayon_scan/domain/encodeur_trame_camera.dart';
import 'package:chatmelier/features/rayon_scan/domain/enrichisseur_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/presentation/duel_rayon_sheet.dart';
import 'package:chatmelier/features/rayon_scan/presentation/fiche_bouteille_rayon_sheet.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_augmente_screen.dart';
import 'package:chatmelier/features/rayon_scan/presentation/scanner_ean_rayon_sheet.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _jpegSynthetique(int w, int h) {
  final image = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      image.setPixelRgb(x, y, (x * 2) % 255, (y * 3) % 255, 80);
    }
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 80));
}

TasteProfile _palaisTest({
  required String id,
  required String nom,
  bool primaire = false,
  required double tannin,
  required double body,
  required double oak,
  required double acidity,
}) =>
    TasteProfile(
      id: id,
      name: nom,
      isPrimary: primaire,
      avgTanninPreference: tannin,
      avgBodyPreference: body,
      avgOakPreference: oak,
      avgAcidityPreference: acidity,
      avgRipeFruitPreference: 0.65,
      questionnairesCompleted: 12,
      palais: {
        'rouge': {
          'tannin': tannin,
          'body': body,
          'oak': oak,
          'acidity': acidity,
          'ripeFruit': 0.65,
        },
      },
      observationsPalais: const {
        'rouge': {'tannin': 10, 'body': 10, 'oak': 10, 'acidity': 10},
      },
    );

BouteilleEnRayon _bouteille({
  required String id,
  required String nom,
  String producteur = 'Domaine V4',
  int? millesime = 2021,
  double? prix = 15.0,
  double? prixConstateMedian,
  int? nbObservationsComm,
  bool mdd = false,
  double tannins = 7,
  double body = 7,
  double oak = 5,
  double acidity = 6,
  BoiteBouteille? boite,
  double? score,
}) =>
    BouteilleEnRayon(
      vin: MenuWine(
        id: id,
        name: nom,
        producer: producteur,
        vintage: millesime,
        wineType: 'red',
        appellation: 'Bandol',
        region: 'Provence',
        country: 'France',
        bottlePrice: prix,
        devise: 'EUR',
        userMatchScore: score,
        metrics: MenuWineRadarMetrics(
          tannins: tannins,
          body: body,
          oak: oak,
          acidity: acidity,
          fruit: 7,
        ),
        foodPairings: const ['Agneau', 'Côte de bœuf'],
      ),
      boite: boite ?? const BoiteBouteille(ymin: 0.15, xmin: 0.15, ymax: 0.45, xmax: 0.35),
      estMarqueDistributeur: mdd,
      prixConstateMedian: prixConstateMedian,
      nbObservationsComm: nbObservationsComm,
    );

void main() {
  group('V4 Rayon WOW — EncodeurTrameCamera (AR zéro coupure)', () {
    test('encode une trame YUV420 en JPEG orienté <= 1024 px sans takePicture', () {
      const w = 1280;
      const h = 720;
      final y = Uint8List.fromList(List<int>.filled(w * h, 140));
      final u = Uint8List.fromList(List<int>.filled((w ~/ 2) * (h ~/ 2), 110));
      final v = Uint8List.fromList(List<int>.filled((w ~/ 2) * (h ~/ 2), 160));
      final trame = TrameCameraBrute(
        largeur: w,
        hauteur: h,
        estBgra: false,
        rotationDegres: 90,
        plan0: y,
        bytesPerRow0: w,
        plan1: u,
        bytesPerRow1: w ~/ 2,
        pixelStride1: 1,
        plan2: v,
        bytesPerRow2: w ~/ 2,
        pixelStride2: 1,
      );
      final jpeg = EncodeurTrameCamera.encoderJpegSynchrone(trame);
      expect(jpeg, isNotNull);
      final dec = img.decodeJpg(jpeg!);
      expect(dec, isNotNull);
      expect(dec!.height, greaterThan(dec.width), reason: 'rotation 90° en portrait');
      expect(dec.height, lessThanOrEqualTo(EncodeurTrameCamera.dimensionMaxAr));
    });

    test('encode une trame BGRA8888 (iOS) en JPEG valide', () {
      const w = 320;
      const h = 480;
      final bgra = Uint8List(w * h * 4);
      for (var i = 0; i < bgra.length; i += 4) {
        bgra[i] = 40; // B
        bgra[i + 1] = 20; // G
        bgra[i + 2] = 150; // R
        bgra[i + 3] = 255; // A
      }
      final trame = TrameCameraBrute(
        largeur: w,
        hauteur: h,
        estBgra: true,
        plan0: bgra,
        bytesPerRow0: w * 4,
      );
      final jpeg = EncodeurTrameCamera.encoderJpegSynchrone(trame);
      expect(jpeg, isNotNull);
      final dec = img.decodeJpg(jpeg!);
      expect(dec!.width, 320);
      expect(dec.height, 480);
    });
  });

  group('V4 Rayon WOW — EmpreinteEtiquette (« Shazam d\'étiquettes » 48 floats)', () {
    test('produit 48 flottants normalisés, invariants à un décalage de luminosité magasin', () {
      final claire = img.Image(width: 200, height: 300);
      final sombre = img.Image(width: 200, height: 300);
      final autre = img.Image(width: 200, height: 300);
      for (var y = 0; y < 300; y++) {
        for (var x = 0; x < 200; x++) {
          final bande = y < 150 ? 180 : 60;
          final teinte = x < 100 ? 150 : 50;
          claire.setPixelRgb(x, y, bande, teinte, 90);
          // Même étiquette sous éclairage magasin plus faible (-35 sur tous canaux)
          sombre.setPixelRgb(x, y, bande - 35, teinte - 35, 55);
          // Étiquette opposée (inversée)
          autre.setPixelRgb(x, y, 240 - bande, 220 - teinte, 200);
        }
      }
      const box = BoiteBouteille(ymin: 0.1, xmin: 0.1, ymax: 0.9, xmax: 0.9);
      final eClaire = EmpreinteEtiquette.extraireDepuisImage(claire, box);
      final eSombre = EmpreinteEtiquette.extraireDepuisImage(sombre, box);
      final eAutre = EmpreinteEtiquette.extraireDepuisImage(autre, box);

      expect(eClaire, isNotNull);
      expect(eClaire!.length, EmpreinteEtiquette.dimension);
      expect(EmpreinteEtiquette.similariteCosinus(eClaire, eSombre!), greaterThan(0.98));
      expect(EmpreinteEtiquette.similariteCosinus(eClaire, eAutre!), lessThan(0.2));

      final match = EmpreinteEtiquette.meilleureCorrespondance(
        eSombre,
        [(cle: 'autre', empreinte: eAutre), (cle: 'bandol', empreinte: eClaire)],
      );
      expect(match?.cle, 'bandol');
    });

    test('cleVin est canonique et normalise accents et casse', () {
      final a = EmpreinteEtiquette.cleVin(
        nom: 'Château Tempier',
        producteur: 'Domaine Tempier',
        millesime: 2021,
        typeVin: 'red',
      );
      final b = EmpreinteEtiquette.cleVin(
        nom: 'chateau tempier',
        producteur: 'domaine   tempier',
        millesime: 2021,
        typeVin: 'RED',
      );
      expect(a, b);
    });
  });

  group('V4 Rayon WOW — Consensus multi-palais, Sans MDD, Prix constaté & EAN', () {
    test('consensus multi-palais pénalise un vin qui déplaît à un convive et remplit scoresConvives', () {
      final moi = _palaisTest(id: 'moi', nom: 'Moi', primaire: true, tannin: 0.9, body: 0.9, oak: 0.8, acidity: 0.5);
      final marie = _palaisTest(id: 'marie', nom: 'Marie', tannin: 0.15, body: 0.25, oak: 0.1, acidity: 0.8);

      final tresTannique = _bouteille(id: 't1', nom: 'Grand Tannin', tannins: 9.5, body: 9.5, oak: 9.0, acidity: 4.5);
      final equilibre = _bouteille(id: 't2', nom: 'Cuvée Équilibre', tannins: 5.2, body: 5.5, oak: 4.0, acidity: 6.5);

      final rayon = RayonScanne(
        id: 'r1',
        scanneLe: DateTime.now(),
        devise: 'EUR',
        photos: const [],
        bouteilles: [tresTannique, equilibre],
      );

      final solo = EnrichisseurRayon.enrichir(rayon, palais: moi);
      final groupe = EnrichisseurRayon.enrichir(rayon, palais: moi, convives: [marie]);

      expect(groupe.bouteilles.first.scoresConvives.keys, containsAll(['Vous', 'Marie']));
      expect(
        groupe.bouteilles.first.vin.userMatchScore!,
        lessThan(solo.bouteilles.first.vin.userMatchScore!),
        reason: 'le vin très tannique/boisé baisse fortement en consensus avec Marie',
      );
    });

    test('masquerMdd filtre les marques distributeurs et estSousPrixConstate entre dans Promos', () {
      final mdd = _bouteille(id: 'm1', nom: 'Sélection Magasin', mdd: true, prix: 9.0);
      final domainePromoComm = _bouteille(
        id: 'd1',
        nom: 'Domaine Indépendant',
        mdd: false,
        prix: 14.0,
        prixConstateMedian: 18.0,
        nbObservationsComm: 5,
      );

      expect(domainePromoComm.ecartPrixConstatePct, 22);
      expect(domainePromoComm.estSousPrixConstate, isTrue);

      final sansMdd = EnrichisseurRayon.filtrerEtTrier([mdd, domainePromoComm], masquerMdd: true);
      expect(sansMdd.map((b) => b.vin.id), ['d1']);

      final promos = EnrichisseurRayon.filtrerEtTrier([mdd, domainePromoComm], filtre: FiltreRayon.promos);
      expect(promos.map((b) => b.vin.id), ['d1']);
    });

    test('normaliserCodeBarresVin et bouteilleDepuisCatalogue parsent un EAN-13 et le catalogue', () {
      expect(normaliserCodeBarresVin('3264580-012345'), '3264580012345');
      expect(normaliserCodeBarresVin('12345'), isNull);

      final b = RayonScanService.bouteilleDepuisCatalogue({
        'cle_vin': 'domaine x|cuvee y|2021|red',
        'nom': 'Cuvée Y',
        'producteur': 'Domaine X',
        'millesime': 2021,
        'type_vin': 'red',
        'appellation': 'Bandol',
        'prix_median': 22.5,
        'prix_min': 19.9,
        'devise': 'EUR',
        'nb_observations': 7,
      });
      expect(b.vin.name, 'Cuvée Y');
      expect(b.prixConstateMedian, 22.5);
      expect(b.nbObservationsComm, 7);
    });
  });

  group('V4 Rayon WOW — Duel 2 bouteilles & UI RayonAugmenteScreen en flux SSE', () {
    test('DuelRayonVerdict identifie le gagnant clair (palais + prix)', () {
      final a = _bouteille(id: 'a', nom: 'Tempier', prix: 18.0, score: 92);
      final b = _bouteille(id: 'b', nom: 'Classique', prix: 22.0, score: 78);
      final v = DuelRayonVerdict.comparer(a, b);
      expect(v.gagnant, GagnantDuel.gauche);
      expect(v.phrase, contains('Tempier'));
    });

    testWidgets('RayonAugmenteScreen reçoit le flux SSE en direct, active Thermique, Sans MDD et Duel', (tester) async {
      SharedPreferences.setMockInitialValues({});
      const cleMem = 'mem://v4test/0';
      RayonScanService.enregistrerApercuPourTest(cleMem, _jpegSynthetique(300, 400));

      final b1 = _bouteille(
        id: 'b1',
        nom: 'Domaine de la Tour du Bon',
        prix: 16.0,
        prixConstateMedian: 21.0,
        nbObservationsComm: 4,
        boite: const BoiteBouteille(ymin: 0.12, xmin: 0.10, ymax: 0.40, xmax: 0.30),
      );
      final b2 = _bouteille(
        id: 'b2',
        nom: 'Sélection Distributeur',
        mdd: true,
        prix: 9.5,
        boite: const BoiteBouteille(ymin: 0.12, xmin: 0.55, ymax: 0.40, xmax: 0.75),
      );

      final initial = RayonScanne(
        id: 'v4test',
        scanneLe: DateTime.now(),
        devise: 'EUR',
        photos: const [PhotoDuRayon(index: 0, cheminLocal: cleMem, largeur: 300, hauteur: 400)],
        bouteilles: [b1],
      );
      final flux = StreamController<EvenementFluxRayon>();

      final moi = _palaisTest(id: 'moi', nom: 'Moi', primaire: true, tannin: 0.7, body: 0.7, oak: 0.5, acidity: 0.6);
      final ami = _palaisTest(id: 'ami1', nom: 'Caro', tannin: 0.4, body: 0.5, oak: 0.3, acidity: 0.7);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tasteProfilesListProvider.overrideWith((_) async => [moi]),
            palaisDesAmisProvider.overrideWith((_) async => [ami]),
            cellarContextProvider.overrideWith((_) async => const ContexteDeCave()),
            enviesProvider.overrideWith((_) async => const <EnvieVin>[]),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: kAppLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: RayonAugmenteScreen(rayon: initial, fluxEnCours: flux.stream),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Bandeau de streaming live visible tant que le flux n'est pas terminé
      expect(find.byKey(const Key('rayon_bandeau_flux_live')), findsOneWidget);

      // Arrivée de la 2e zone SSE (pop-in live)
      flux.add(EvenementFluxRayon(
        rayonPartiel: initial.copyWith(bouteilles: [b1, b2]),
        bandesLues: 2,
        bandesTotales: 2,
        termine: true,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('rayon_bandeau_flux_live')), findsNothing);

      // Activation de la Carte thermique Palais (Rayons X)
      await tester.tap(find.byKey(const Key('rayon_mode_thermique')));
      await tester.pump();
      expect(find.byKey(const Key('rayon_carte_thermique_canvas')), findsOneWidget);

      // Activation du filtre Sans MDD
      await tester.tap(find.byKey(const Key('filtre_sans_mdd')));
      await tester.pump();

      // Ouverture du sélecteur « Avec qui ? » (Consensus multi-palais)
      await tester.tap(find.byKey(const Key('filtre_convives')));
      await tester.pumpAndSettle();
      expect(find.text('Caro'), findsOneWidget);
      await tester.tap(find.byKey(const Key('convive_chip_ami1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('convives_appliquer')));
      await tester.pumpAndSettle();
      expect(find.textContaining('+1'), findsOneWidget);

      await flux.close();
    });

    testWidgets('DuelRayonSheet et FicheBouteilleRayonSheet affichent prix constaté et verdict', (tester) async {
      final a = _bouteille(
        id: 'a',
        nom: 'Bandol Tempier',
        prix: 16.0,
        prixConstateMedian: 21.0,
        nbObservationsComm: 6,
        score: 91,
      );
      final b = _bouteille(id: 'b', nom: 'Côtes du Rhône', prix: 19.0, score: 78);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tasteProfilesListProvider.overrideWith((_) async => const <TasteProfile>[]),
            enviesProvider.overrideWith((_) async => const <EnvieVin>[]),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: kAppLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(child: DuelRayonSheet(gauche: a, droite: b)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('duel_verdict')), findsOneWidget);
      expect(find.textContaining('Bandol Tempier'), findsWidgets);

      // Fiche bouteille avec bandeau prix constaté
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tasteProfilesListProvider.overrideWith((_) async => const <TasteProfile>[]),
            enviesProvider.overrideWith((_) async => const <EnvieVin>[]),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: kAppLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: FicheBouteilleRayonSheet(bouteille: a)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rayon_bandeau_prix_constate')), findsOneWidget);
      expect(find.byKey(const Key('rayon_lier_ean')), findsOneWidget);
    });

    testWidgets('DuelRayonSheet affiche les deux vins sur les courbes de goût quand un palais existe', (tester) async {
      final a = _bouteille(id: 'a', nom: 'Bandol Tempier', prix: 24.0, score: 91);
      final b = _bouteille(id: 'b', nom: 'Côtes du Rhône', prix: 14.0, score: 78);
      const palais = TasteProfile(id: 'me', name: 'Moi', isPrimary: true);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tasteProfilesListProvider.overrideWith((_) async => [palais]),
            maCarteDesGoutsProvider.overrideWith((ref, famille) => const <String, AxeDeLaCarte>{}),
            enviesProvider.overrideWith((_) async => const <EnvieVin>[]),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: kAppLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(child: DuelRayonSheet(gauche: a, droite: b)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('duel_courbes_de_gout')), findsOneWidget);
      final courbes = tester.widget<CourbesDeGout>(find.byType(CourbesDeGout));
      expect(courbes.vins, isNotNull);
      expect(courbes.vins!.length, 2);
    });
  });
}
