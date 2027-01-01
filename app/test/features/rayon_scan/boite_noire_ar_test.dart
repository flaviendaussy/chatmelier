import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/envoi_seances_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/boite_noire_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_capture_screen.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/scene_ar.dart';

AncreBouteilleAr _bulle(String nom, {double x = 0.4, bool horsCarte = false}) => AncreBouteilleAr(
      bouteille: BouteilleEnRayon(
        vin: MenuWine(id: nom, name: nom, producer: 'Domaine $nom', vintage: 2022, wineType: 'red', bottlePrice: 12),
      ),
      ymin: 0.2,
      xmin: x,
      ymax: 0.6,
      xmax: x + 0.1,
      zoneId: 7,
      horsCarte: horsCarte,
    );

EtatSuiviAr _etat({List<AncreBouteilleAr> ancres = const [], List<AncreMasqueeAr> aLire = const []}) => EtatSuiviAr(
      suiviValide: true,
      inliers: 8,
      zoneCouranteCouverte: false,
      estStable: true,
      progressionStabilite: 1,
      nettete: 12.34,
      ancres: ancres,
      aLire: aLire,
    );

void main() {
  late Directory dossier;
  setUp(() => dossier = Directory.systemTemp.createTempSync('boite_noire_'));
  tearDown(() => dossier.deleteSync(recursive: true));

  Future<({Map<String, dynamic> telemetrie, Map<String, Uint8List> fichiers, File zip})> ouvrir(BoiteNoireAr b) async {
    final zip = (await b.arreterEtExporterZip(dossier: dossier))!;
    final fichiers = {
      for (final f in ZipDecoder().decodeBytes(zip.readAsBytesSync()).files) f.name: f.readBytes()!,
    };
    return (
      telemetrie: jsonDecode(utf8.decode(fichiers['telemetry.json']!)) as Map<String, dynamic>,
      fichiers: fichiers,
      zip: zip,
    );
  }

  List<Map<String, dynamic>> evenements(Map<String, dynamic> t, String type) => [
        for (final e in (t['evenements'] as List).cast<Map<String, dynamic>>())
          if (e['type'] == type) e,
      ];

  test('une séance se rejoue à l\'identique : images du suivi, gyroscope, bulles affichées, photos', () async {
    final debut = DateTime(2026, 12, 31, 18);
    DateTime a(int ms) => debut.add(Duration(milliseconds: ms));
    final b = BoiteNoireAr()
      ..demarrer(
        screenW: 412,
        screenH: 915,
        previewW: 720,
        previewH: 1280,
        sensorOrientation: 90,
        plateforme: 'android',
        appVersion: '1.42.0+136',
        ancresInitiales: [_bulle('Déjà là')],
        zoomInitial: 1,
        fovHInitial: 0.82,
        retardImageMs: 95,
        maintenant: debut,
      );
    b.noterGyroscope(omegaX: 0.125, omegaY: -0.25, omegaZ: 0.5, heure: a(10));
    b.noterAccelerometre(ax: 0.2, ay: 9.75, az: 0.5, heure: a(12));
    final g1 = sceneAr(graine: 2), g2 = sceneAr(graine: 5);
    const marque = AncreMasqueeAr(ymin: 0.4, xmin: 0.6, ymax: 0.5, xmax: 0.7, zoneId: 7, enLecture: true);
    b.noterTrame(g1, heure: a(15), etat: _etat(), bloqueur: 'pret', zoom: 1, ev: -0.7, calculUs: 2800);
    b.noterTrame(
      g2,
      heure: a(80),
      etat: _etat(ancres: [_bulle('Rouvière'), _bulle('Loin', horsCarte: true)], aLire: [marque]),
    );
    b.noterTrame(g1, heure: a(145), etat: _etat(ancres: [_bulle('Rouvière', x: 0.45)]));

    final photo = File('${dossier.path}/photo.jpg')..writeAsBytesSync(List.generate(5000, (i) => i % 251));
    b.noterLecture(
      'photo',
      {'id': 7, 'hd': true, 'depuis': a(20).millisecondsSinceEpoch, 'jusqua': a(60).millisecondsSinceEpoch},
      fichier: photo.path,
    );
    // La Loupe ne sait pas la placer : elle l'efface aussitôt.
    final octetsPhoto = photo.readAsBytesSync();
    photo.deleteSync();
    b.noterLecture('demande', {'voie': 'image', 'n': 3}, jpeg: Uint8List.fromList([0xFF, 0xD8, 1, 2]));
    b.noterLecture('vin', {'id': 7, 'n': 'Rouvière', 'par': 'ia'});
    b.ajouterImage(Uint8List.fromList([0xFF, 0xD8, 3]), heure: a(150), ancres: [_bulle('Rouvière')]);
    b.noterZoom(ratio: 1.5, zoomCourant: 1.5, heure: a(160));
    b.noterEvictionAncre(nom: 'Rouvière', raison: 'etiquette_partie', echecs: 9, heure: a(170));
    b.noterReset(raison: 'manuel', heure: a(180));

    final (:telemetrie, :fichiers, :zip) = await ouvrir(b);
    expect(zip.path, contains('chatmelier_ar_debug_'));
    expect(telemetrie['format'], 4);
    final meta = telemetrie['meta'] as Map<String, dynamic>;
    expect(meta['retard_image_ms'], 95);
    expect((meta['ancres_initiales'] as List).single['n'], 'Déjà là');

    // Les images du suivi, octet pour octet, à leur heure.
    const taille = TrackerArRayon.grilleW * TrackerArRayon.grilleH;
    expect((telemetrie['grids_meta'] as Map)['t_ms'], [15, 80, 145]);
    expect(Uint8List.sublistView(fichiers['grids.bin']!, taille, 2 * taille), g2);
    final gyro = ByteData.sublistView(fichiers['gyro.bin']!);
    expect((gyro.getInt32(0, Endian.little), gyro.getFloat32(8, Endian.little)), (10, -0.25));
    expect(ByteData.sublistView(fichiers['accel.bin']!).getInt32(0, Endian.little), 12);

    // Où étaient les bulles, à chaque image : jamais celles d'un autre morceau de rayon.
    final trames = evenements(telemetrie, 'ncc');
    expect(trames, hasLength(3));
    expect((trames[0]['blq'], trames[0]['us'], trames[0]['ev']), ('pret', 2800, -0.7));
    expect(trames[1]['bulles'], [
      [1, 0.45, 0.424]
    ]);
    expect(trames[1]['marques'], [
      [0.65, 0.45, 1]
    ]);
    expect((trames[2]['bulles'] as List).single[0], 1, reason: 'le même vin garde son numéro');
    expect(evenements(telemetrie, 'bulle').single['n'], 'Rouvière');

    // La vraie photo, et l'image envoyée à l'IA.
    final evPhoto = evenements(telemetrie, 'photo').single;
    expect((evPhoto['depuis'], evPhoto['jusqua']), (20, 60));
    expect(fichiers[evPhoto['image']], octetsPhoto);
    expect(fichiers[evenements(telemetrie, 'demande').single['image']], [0xFF, 0xD8, 1, 2]);
    expect(evenements(telemetrie, 'vin').single['par'], 'ia');
    expect((evenements(telemetrie, 'frame').single['ancres'] as List).single['n'], 'Rouvière');
    expect(evenements(telemetrie, 'eviction_ancre').single['echecs'], 9);
    expect(evenements(telemetrie, 'zoom').single['ratio'], 1.5);
    expect(evenements(telemetrie, 'reset').single['raison'], 'manuel');
    expect(b.estActive, isFalse);
    expect((b.nbGrillesOptiques, b.nbImages, b.nbSamplesGyro), (0, 0, 0));
  });

  test('une séance reste assez légère pour partir, et ses photos couvrent toute la marche', () async {
    const mo = 1024 * 1024;
    final photo = File('${dossier.path}/photo.jpg')..writeAsBytesSync(Uint8List(4 * mo));
    final b = BoiteNoireAr()..demarrer(screenW: 400, screenH: 800);
    b.ajouterImage(Uint8List(8 * mo));
    for (var i = 0; i < 20; i++) {
      b.noterLecture('photo', {'id': i}, fichier: photo.path);
    }
    b.noterLecture('photo', {'id': 20}, fichier: '${dossier.path}/effacée.jpg');
    final (:telemetrie, :fichiers, :zip) = await ouvrir(b);

    expect(zip.lengthSync(), lessThan(50 * mo));
    final photos = evenements(telemetrie, 'photo');
    expect(photos, hasLength(21), reason: 'l\'événement reste, même sans sa photo');
    final gardees = [for (final p in photos) if (p['image'] != null) p];
    expect([for (final p in gardees) p['id']], [0, 2, 4, 6, 8, 10, 12, 14, 16, 18]);
    expect(telemetrie['nb_photos'], 10);
    for (final p in gardees) {
      expect(fichiers[p['image']], hasLength(4 * mo));
    }
    expect(fichiers.keys.where((n) => n.startsWith('photos/')), hasLength(10));
  });

  test('une autre séance peut commencer pendant que la première s\'écrit : chacune garde ses photos', () async {
    final photo = File('${dossier.path}/photo.jpg')..writeAsBytesSync(List.filled(1000, 1));
    final b = BoiteNoireAr()
      ..demarrer(screenW: 400, screenH: 800)
      ..noterLecture('photo', {'id': 1}, fichier: photo.path);
    final premiere = ouvrir(b);
    expect(b.estActive, isFalse);
    await File('${dossier.path}/autre.jpg').writeAsBytes(List.filled(1000, 2));
    b
      ..demarrer(screenW: 400, screenH: 800)
      ..noterLecture('photo', {'id': 2}, fichier: '${dossier.path}/autre.jpg');
    for (final (seance, n) in [(await premiere, 1), (await ouvrir(b), 2)]) {
      expect(evenements(seance.telemetrie, 'photo').single['id'], n);
      expect(seance.fichiers['photos/p01.jpg'], everyElement(n));
    }
  });

  test('ses plafonds tiennent, et le viseur est filmé cinq fois par seconde', () async {
    final debut = DateTime(2026);
    final b = BoiteNoireAr()..demarrer(screenW: 400, screenH: 800, maintenant: debut);
    final g = sceneAr();
    for (var i = 0; i < BoiteNoireAr.maxGrillesOptiques + 20; i++) {
      b.noterTrame(g, heure: debut.add(Duration(milliseconds: 66 * i)), etat: _etat());
    }
    expect(b.nbGrillesOptiques, BoiteNoireAr.maxGrillesOptiques);
    expect(b.doitPrendreSnapshot(debut), isTrue);
    b.ajouterImage(Uint8List(3), heure: debut);
    expect(b.doitPrendreSnapshot(debut.add(const Duration(milliseconds: 199))), isFalse);
    expect(b.doitPrendreSnapshot(debut.add(const Duration(milliseconds: 200))), isTrue);

    await b.arreterEtExporterZip(dossier: dossier);
    expect(b.estActive, isFalse);
    b.noterTrame(g, heure: debut, etat: _etat());
    b.noterLecture('vin', {});
    expect(b.nbGrillesOptiques, 0);
  });

  group('Les séances attendent qu\'on quitte la Loupe', () {
    setUp(() => TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (appel) async => appel.method == 'getTemporaryDirectory' ? dossier.path : null,
        ));

    File seance(String jour) => File('${dossier.path}/chatmelier_ar_debug_2026-12-${jour}T10-00-00.zip')
      ..writeAsBytesSync(List.filled(1000, 1));
    List<String> restent() => [
          for (final f in dossier.listSync()) f.uri.pathSegments.last,
        ]..sort();

    test('toutes partent, puis quittent le téléphone ; une archive à moitié écrite ne part pas', () async {
      seance('01');
      seance('02');
      final moitie = File('${dossier.path}/chatmelier_ar_debug_2026-12-03T10-00-00.zip.part')..writeAsBytesSync([1]);
      final deposees = <String>[];
      final bilan = await EnvoiSeancesAr.envoyer((f) async {
        deposees.add(f.uri.pathSegments.last.substring(20, 30));
        expect(await EnvoiSeancesAr.envoyer((_) async {}), isNull, reason: 'un seul envoi à la fois');
      });
      expect(deposees, ['2026-12-02', '2026-12-01']);
      expect(bilan!.partis, 2000);
      expect(bilan.restent, isEmpty);
      expect(restent(), [moitie.uri.pathSegments.last]);
      expect(await EnvoiSeancesAr.envoyer((_) async {}), isNull, reason: 'il n\'y a plus rien à envoyer');
    });

    test('sans réseau elles restent, quatre au plus, et partent la fois d\'après', () async {
      for (final j in ['01', '02', '03', '04', '05']) {
        seance(j);
      }
      final b = BoiteNoireAr()..demarrer(screenW: 400, screenH: 800);
      await b.arreterEtExporterZip();
      expect(await BoiteNoireAr.enAttente(), hasLength(4));
      expect(restent().where((n) => n.contains('12-01T') || n.contains('12-02T')), isEmpty, reason: 'les plus vieilles');

      var essais = 0;
      final bilan = await EnvoiSeancesAr.envoyer((_) async {
        essais++;
        throw const SocketException('pas de réseau');
      });
      expect((essais, bilan!.partis, bilan.restent.length), (1, 0, 4));
      expect((await EnvoiSeancesAr.envoyer((_) async {}))!.restent, isEmpty);
    });
  });

  group('« REC » ne se perd pas', () {
    Future<void> enregistrer(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (appel) async => appel.method == 'getTemporaryDirectory' ? dossier.path : null,
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [accesBoiteNoireArProvider.overrideWith((ref) async => true)],
        child: MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => const RayonCaptureScreen())),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('rayon_toggle_ar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ar_rec_boite_noire')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
    }

    /// Laisse le disque et les isolats travailler, jusqu'à ce que [fait] soit vrai.
    Future<void> jusqua(WidgetTester tester, bool Function() fait) async {
      for (var i = 0; i < 500 && !fait(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(fait(), isTrue);
      expect(tester.takeException(), isNull);
    }

    List<FileSystemEntity> archives() => [
          for (final f in dossier.listSync())
            if (f.path.endsWith('.zip')) f,
        ];
    final pasEnvoyee = find.text('Session AR non envoyée, gardée sur le téléphone.');

    testWidgets('arrêté dans la Loupe, l\'enregistrement y attend ; il part quand on la quitte', (tester) async {
      await enregistrer(tester);
      await tester.tap(find.byKey(const Key('ar_rec_boite_noire')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Enregistrement gardé. Il partira quand vous quitterez la Loupe.'), findsOneWidget);
      expect(find.byIcon(Icons.stop_rounded), findsNothing);
      await jusqua(tester, () => archives().length == 1);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(pasEnvoyee, findsNothing, reason: 'rien ne part tant que la Loupe lit');

      await tester.tap(find.byKey(const Key('rayon_toggle_photo')));
      await jusqua(tester, () => pasEnvoyee.evaluate().isNotEmpty);
      expect(find.text('Partager'), findsOneWidget);
      expect(archives(), hasLength(1));
    });

    testWidgets('on change de mode sans l\'arrêter', (tester) async {
      await enregistrer(tester);
      await tester.tap(find.byKey(const Key('rayon_toggle_photo')));
      await jusqua(tester, () => pasEnvoyee.evaluate().isNotEmpty);
      expect(archives(), hasLength(1));
    });

    testWidgets('on revient en arrière sans l\'arrêter', (tester) async {
      await enregistrer(tester);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.byType(RayonCaptureScreen), findsNothing);
      await jusqua(tester, () => pasEnvoyee.evaluate().isNotEmpty);
      expect(archives(), hasLength(1));
    });
  });
}
