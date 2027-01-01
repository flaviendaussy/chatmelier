import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

import 'photo_rayon_ar.dart';
import 'rayon_scanne.dart';

/// Quelques étiquettes découpées dans la photo et posées côte à côte, pour les montrer à l'IA en une fois.
///
/// L'IA regarde toute image avec la même finesse, quelle que soit sa taille : un rayon entier ne lui laisse que
/// quelques points par étiquette. Huit étiquettes serrées en ont chacune dix fois plus, et on sait déjà où elles sont.
class PlancheEtiquettes {
  final Uint8List jpeg;

  /// Où est chaque étiquette sur la planche, de `0` à `1`, dans l'ordre demandé.
  final List<ui.Rect> cases;

  const PlancheEtiquettes(this.jpeg, this.cases);

  static const int maxEtiquettes = 8;
  static const int maxEtiquettesReseauLent = 4;
  static const double _caseL = 300, _caseH = 420, _marge = 20;

  /// L'étiquette dont parle une réponse de l'IA : la case où tombe le centre de son cadre.
  int? caseDe(BoiteBouteille? b) {
    if (b == null) return cases.length == 1 ? 0 : null;
    final c = ui.Offset((b.xmin + b.xmax) / 2, (b.ymin + b.ymax) / 2);
    int? best;
    var d = double.infinity;
    for (var i = 0; i < cases.length; i++) {
      final r = cases[i];
      final e = math.max(0.0, (c.dx - r.center.dx).abs() - r.width / 2) + math.max(0.0, (c.dy - r.center.dy).abs() - r.height / 2);
      if (e < d) {
        d = e;
        best = i;
      }
    }
    // Un cadre loin de toute case ne parle d'aucune étiquette demandée.
    return d <= 0.04 ? best : null;
  }

  /// Compose la planche. [morceaux] : ce qu'il faut voir de la photo, de `0` à `1`.
  static Future<PlancheEtiquettes?> composer(
    ui.Image photo,
    List<ui.Rect> morceaux, {
    int qualite = 80,
  }) async {
    if (morceaux.isEmpty) return null;
    final w = photo.width.toDouble(), h = photo.height.toDouble();
    final sources = [for (final m in morceaux) ui.Rect.fromLTRB(m.left * w, m.top * h, m.right * w, m.bottom * h)];
    // Jamais agrandie : inventer des points n'aide pas à lire.
    final tailles = [
      for (final s in sources)
        s.size * math.min(1.0, math.min(_caseL / math.max(1.0, s.width), _caseH / math.max(1.0, s.height))),
    ];
    // Les plus hautes ensemble, et serrées : du blanc, c'est autant de points que l'IA ne donne pas aux étiquettes.
    final ordre = [for (var i = 0; i < sources.length; i++) i]
      ..sort((a, b) => tailles[a].height == tailles[b].height ? a - b : tailles[b].height.compareTo(tailles[a].height));
    final cols = sources.length <= 3 ? sources.length : (sources.length / 2).ceil();
    final places = List.filled(sources.length, ui.Rect.zero);
    var droite = 0.0, bas = _marge;
    for (var n = 0; n < ordre.length; n += cols) {
      var x = _marge;
      for (final i in ordre.skip(n).take(cols)) {
        places[i] = ui.Offset(x, bas) & tailles[i];
        x = places[i].right + _marge;
      }
      droite = math.max(droite, x);
      bas += tailles[ordre[n]].height + _marge;
    }
    final tl = droite.ceil(), th = bas.ceil();

    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec)..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src);
    final peinture = ui.Paint()..filterQuality = ui.FilterQuality.medium;
    for (final (i, p) in places.indexed) {
      canvas.drawImageRect(photo, sources[i], p, peinture);
    }
    final cases = [for (final p in places) ui.Rect.fromLTRB(p.left / tl, p.top / th, p.right / tl, p.bottom / th)];
    final jpeg = await _enJpeg(rec.endRecording(), tl, th, qualite);
    return jpeg == null ? null : PlancheEtiquettes(jpeg, cases);
  }

  /// Un morceau de la photo, réduit à [cote] pixels au plus.
  static Future<Uint8List?> reduire(ui.Image photo, {ui.Rect? cadre, int cote = 1440, int qualite = 78}) async {
    final c = cadre ?? const ui.Rect.fromLTRB(0, 0, 1, 1);
    final src = ui.Rect.fromLTRB(c.left * photo.width, c.top * photo.height, c.right * photo.width, c.bottom * photo.height);
    final k = math.min(1.0, cote / math.max(src.width, src.height));
    final w = math.max(1, (src.width * k).round()), h = math.max(1, (src.height * k).round());
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawImageRect(
      photo,
      src,
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    return _enJpeg(rec.endRecording(), w, h, qualite);
  }

  static Future<Uint8List?> _enJpeg(ui.Picture dessin, int w, int h, int qualite) async {
    final image = await dessin.toImage(w, h);
    dessin.dispose();
    try {
      final octets = await image.toByteData();
      if (octets == null) return null;
      return await compute(_encoder, (octets.buffer.asUint8List(), w, h, qualite));
    } finally {
      image.dispose();
    }
  }

  static Uint8List _encoder((Uint8List, int, int, int) r) => img.encodeJpg(
        img.Image.fromBytes(width: r.$2, height: r.$3, bytes: r.$1.buffer, numChannels: 4),
        quality: r.$4,
      );
}

/// La photo en mémoire, dans le bon sens. [largeurCible] la décode plus petite, et bien plus vite.
Future<ui.Image> ouvrirPhotoRayon(PhotoRayonAr photo, {int? largeurCible}) async {
  final chemin = photo.chemin;
  final tampon = chemin != null
      ? await ui.ImmutableBuffer.fromFilePath(chemin)
      : await ui.ImmutableBuffer.fromUint8List(photo.octets!);
  final desc = await ui.ImageDescriptor.encoded(tampon);
  final codec = await desc.instantiateCodec(
    targetWidth: largeurCible == null || largeurCible >= desc.width ? null : largeurCible,
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
    desc.dispose();
    tampon.dispose();
  }
}

/// Taille de la photo dans le bon sens, sans la décoder.
Future<ui.Size> taillePhotoRayon({String? chemin, Uint8List? octets}) async {
  final tampon = chemin != null
      ? await ui.ImmutableBuffer.fromFilePath(chemin)
      : await ui.ImmutableBuffer.fromUint8List(octets!);
  final desc = await ui.ImageDescriptor.encoded(tampon);
  final t = ui.Size(desc.width.toDouble(), desc.height.toDouble());
  desc.dispose();
  tampon.dispose();
  return t;
}
