import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chatmelier/features/rayon_scan/domain/photo_rayon_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/planche_etiquettes.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Une photo dont chaque étiquette a sa couleur.
Future<ui.Image> _photo(List<(ui.Rect, ui.Color)> etiquettes) {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec)..drawColor(const ui.Color(0xFF202020), ui.BlendMode.src);
  for (final (r, couleur) in etiquettes) {
    c.drawRect(ui.Rect.fromLTRB(r.left * 1200, r.top * 1600, r.right * 1200, r.bottom * 1600), ui.Paint()..color = couleur);
  }
  return rec.endRecording().toImage(1200, 1600);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const couleurs = [0xFFD02020, 0xFF20D020, 0xFF2020D0, 0xFFD0D020, 0xFF20D0D0];
  final etiquettes = [
    for (var i = 0; i < 5; i++) ui.Rect.fromLTWH(0.04 + i * 0.19, 0.3 + (i % 2) * 0.2, 0.12, 0.10),
  ];

  test('chaque case montre l’étiquette demandée, et la réponse retrouve la sienne', () async {
    final photo = await _photo([for (var i = 0; i < 5; i++) (etiquettes[i], ui.Color(couleurs[i]))]);
    final p = await PlancheEtiquettes.composer(photo, etiquettes);
    expect(p!.cases, hasLength(5));
    final lue = img.decodeJpg(p.jpeg)!;
    for (var i = 0; i < 5; i++) {
      final c = p.cases[i].center;
      final px = lue.getPixel((c.dx * lue.width).round(), (c.dy * lue.height).round());
      final v = ui.Color(couleurs[i]);
      expect((px.r - v.r * 255).abs() + (px.g - v.g * 255).abs() + (px.b - v.b * 255).abs(), lessThan(40), reason: 'case $i');
      // L'IA encadre rarement au point près.
      expect(
        p.caseDe(BoiteBouteille(ymin: c.dy - .1, xmin: c.dx - .03, ymax: c.dy + .14, xmax: c.dx + .05)),
        i,
      );
    }
    expect(p.caseDe(null), isNull);
    // Rien n'est agrandi : une étiquette de 144 points garde ses 144 points.
    expect(p.cases.first.width * lue.width, lessThan(200));
    expect(lue.width, lessThan(700));
  });

  test('une étiquette vue de très près est réduite à sa case', () async {
    const e = ui.Rect.fromLTWH(0.1, 0.1, 0.8, 0.5);
    final p = await PlancheEtiquettes.composer(await _photo([(e, const ui.Color(0xFFD02020))]), [e]);
    final lue = img.decodeJpg(p!.jpeg)!;
    expect(lue.width, lessThanOrEqualTo(340));
    expect(lue.height, lessThanOrEqualTo(460));
  });

  test('des étiquettes de toutes les tailles tiennent serrées, sans se toucher', () async {
    const tailles = [(.10, .25), (.25, .06), (.11, .11), (.18, .12), (.10, .24), (.20, .05), (.11, .12), (.12, .10)];
    final e = [
      for (final (i, t) in tailles.indexed) ui.Rect.fromLTWH(0.02 + (i % 4) * 0.25, 0.05 + (i ~/ 4) * 0.4, t.$1, t.$2),
    ];
    final p = (await PlancheEtiquettes.composer(await _photo([for (final r in e) (r, const ui.Color(0xFFD02020))]), e))!;
    for (var i = 0; i < 8; i++) {
      for (var j = 0; j < i; j++) {
        expect(p.cases[i].inflate(0.005).overlaps(p.cases[j]), isFalse, reason: '$i et $j');
      }
      expect(p.caseDe(BoiteBouteille(
        ymin: p.cases[i].top, xmin: p.cases[i].left, ymax: p.cases[i].bottom, xmax: p.cases[i].right, //
      )), i);
    }
    expect(p.cases.fold(0.0, (s, c) => s + c.width * c.height), greaterThan(0.4), reason: 'le reste est du blanc');
  });

  test('une photo couchée se lit debout : l’appareil Android note à côté de combien la tourner', () async {
    // Le haut du rayon est à gauche du capteur : tourner d'un quart de tour vers la droite le remet en haut.
    final src = img.Image(width: 1600, height: 1200);
    img.fillRect(src, x1: 0, y1: 0, x2: 799, y2: 1199, color: img.ColorRgb8(240, 240, 240));
    src.exif.imageIfd.orientation = 6;
    final octets = Uint8List.fromList(img.encodeJpg(src));
    final t = await taillePhotoRayon(octets: octets);
    expect((t.width, t.height), (1200, 1600));
    final photo = PhotoRayonAr(id: 1, octets: octets, largeur: 1200, hauteur: 1600);
    for (final cible in [null, 360]) {
      final im = await ouvrirPhotoRayon(photo, largeurCible: cible);
      expect((im.width, im.height), (cible ?? 1200, cible == null ? 1600 : 480));
      final px = (await im.toByteData())!.buffer.asUint8List();
      int gris(double x, double y) => px[((y * im.height).floor() * im.width + (x * im.width).floor()) * 4];
      expect([gris(0.1, 0.1), gris(0.9, 0.1)], everyElement(greaterThan(220)), reason: 'clair en haut');
      expect([gris(0.1, 0.9), gris(0.9, 0.9)], everyElement(lessThan(20)), reason: 'sombre en bas');
    }
  });

  test('la photo se décode réduite, et donne la petite image du suivi', () async {
    // Moitié gauche sombre, moitié droite claire : 4:3, donc le viseur n'en voit que le milieu.
    final src = img.Image(width: 1200, height: 1600);
    img.fillRect(src, x1: 600, y1: 0, x2: 1199, y2: 1599, color: img.ColorRgb8(240, 240, 240));
    final octets = Uint8List.fromList(img.encodeJpg(src));
    final t = await taillePhotoRayon(octets: octets);
    final photo = PhotoRayonAr(id: 1, octets: octets, largeur: t.width.round(), hauteur: t.height.round());
    expect((photo.largeur, photo.hauteur), (1200, 1600));
    final petite = await ouvrirPhotoRayon(photo, largeurCible: 360);
    expect(petite.width, 360);
    final g = photo.grilleDeLaVue((await petite.toByteData())!.buffer.asUint8List(), petite.width, petite.height);
    expect(g[80 * 120 + 20], lessThan(20));
    expect(g[80 * 120 + 100], greaterThan(220));
    final r = await PlancheEtiquettes.reduire(await ouvrirPhotoRayon(photo), cadre: photo.cadreDeLaVue, cote: 800);
    final lue = img.decodeJpg(r!)!;
    expect((lue.width, lue.height), (450, 800));
  });
}
