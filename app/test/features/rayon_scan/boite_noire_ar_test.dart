import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/domain/boite_noire_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:flutter_test/flutter_test.dart';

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
    expect(fichiers[evPhoto['image']], photo.readAsBytesSync());
    expect(fichiers[evenements(telemetrie, 'demande').single['image']], [0xFF, 0xD8, 1, 2]);
    expect(evenements(telemetrie, 'vin').single['par'], 'ia');
    expect((evenements(telemetrie, 'frame').single['ancres'] as List).single['n'], 'Rouvière');
    expect(evenements(telemetrie, 'eviction_ancre').single['echecs'], 9);
    expect(evenements(telemetrie, 'zoom').single['ratio'], 1.5);
    expect(evenements(telemetrie, 'reset').single['raison'], 'manuel');
    expect(b.estActive, isFalse);
    expect((b.nbGrillesOptiques, b.nbImages, b.nbSamplesGyro), (0, 0, 0));
  });

  test('les photos s\'arrêtent avant que la séance soit trop lourde pour être envoyée', () async {
    final b = BoiteNoireAr()..demarrer(screenW: 400, screenH: 800);
    final photo = File('${dossier.path}/lourde.jpg')..writeAsBytesSync(Uint8List(BoiteNoireAr.maxOctetsPhotos ~/ 3));
    for (var i = 0; i < 5; i++) {
      b.noterLecture('photo', {'id': i}, fichier: photo.path);
    }
    b.noterLecture('photo', {'id': 9}, fichier: '${dossier.path}/effacée.jpg');
    final (:telemetrie, :fichiers, zip: _) = await ouvrir(b);
    expect(fichiers.keys.where((n) => n.startsWith('photos/')), hasLength(3));
    expect(evenements(telemetrie, 'photo'), hasLength(6), reason: 'l\'événement reste, même sans sa photo');
  });

  test('ses plafonds tiennent, et le viseur est filmé cinq fois par seconde', () {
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

    b.annuler();
    expect(b.estActive, isFalse);
    b.noterTrame(g, heure: debut, etat: _etat());
    b.noterLecture('vin', {});
    expect(b.nbGrillesOptiques, 0);
  });
}
