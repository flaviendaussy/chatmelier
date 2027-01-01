// Fait lire par le téléphone lui-même les photos d'un dossier, tuile par tuile, comme la Loupe AR : à côté de chaque
// `photos/x.jpg` du dossier de l'application apparaissent `photos/x@100.json` (pleine finesse, comme la Loupe de près) et
// `photos/x@50.json` (moitié, comme son premier coup d'œil), avec les lignes de texte trouvées.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/photo_rayon_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/planche_etiquettes.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

const _lecteur = OcrArService();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final etat = ValueNotifier('Dossier vide');
  runApp(MaterialApp(
    home: Scaffold(
      body: Center(
        child: ValueListenableBuilder(valueListenable: etat, builder: (_, t, __) => Text(t, textAlign: TextAlign.center)),
      ),
    ),
  ));
  final dossier = await Directory('${(await getApplicationSupportDirectory()).path}/photos').create(recursive: true);
  await _lecteur.prechauffer();
  while (true) {
    for (final f in dossier.listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')).toList()
      ..sort((a, b) => a.path.compareTo(b.path))) {
      for (final e in const [0.5, 1.0]) {
        final sortie = File(f.path.replaceFirst(RegExp(r'\.jpg$'), '@${(e * 100).round()}.json'));
        if (sortie.existsSync()) continue;
        etat.value = '${f.uri.pathSegments.last} à $e';
        await sortie.writeAsString(jsonEncode(await _lire(f.path, e)), flush: true);
        etat.value = '${f.uri.pathSegments.last} à $e : lue';
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
}

Future<Map<String, Object?>> _lire(String chemin, double echelle) async {
  final ui.Size t;
  try {
    t = await taillePhotoRayon(chemin: chemin);
  } catch (e) {
    return {'erreur': '$e'};
  }
  final photo = PhotoRayonAr(id: 1, chemin: chemin, largeur: t.width.round(), hauteur: t.height.round());
  final tuiles = photo.tuiles(cote: 1280 ~/ echelle, recouvrement: 200 ~/ echelle);
  final total = Stopwatch()..start();
  final lues = List<Map<String, Object?>?>.filled(tuiles.length, null);
  var suivante = 0;
  Future<void> lecteur() async {
    while (suivante < tuiles.length) {
      final i = suivante++, r = tuiles[i];
      final c = Stopwatch()..start();
      final lignes = await _lecteur.lireTuile(chemin, r, echelle: echelle);
      final m = OcrArService.mesures.lastOrNull;
      lues[i] = {
        'zone': [r.left, r.top, r.right, r.bottom],
        'ms': c.elapsedMilliseconds,
        'ouvrir': m?.ouvrir,
        'lire': m?.lire,
        'lignes': [
          for (final l in lignes)
            {
              't': l.texte, 'x0': l.xmin, 'y0': l.ymin, 'x1': l.xmax, 'y1': l.ymax, //
              'm': [for (final m in l.mots) [m.texte, m.xmin, m.xmax]],
            },
        ],
      };
    }
  }

  await Future.wait([lecteur(), lecteur()]);
  return {'largeur': photo.largeur, 'hauteur': photo.hauteur, 'ms': total.elapsedMilliseconds, 'tuiles': lues};
}
