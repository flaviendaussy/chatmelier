import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'rayon_scanne.dart';

/// Une photo haute définition prise pendant que le viseur tourne, et ce qu'elle montre par rapport à lui.
///
/// Le viseur est une image 16:9 ; le capteur est en 4:3. La photo voit donc la même hauteur, mais plus large : les
/// bouteilles juste à côté de l'écran sont déjà dessus. Deux repères, tous deux de `0` à `1` : celui de la **photo**,
/// et celui de la **vue** (ce que l'écran montrait), où la photo déborde.
class PhotoRayonAr {
  final int id;

  /// Le fichier JPEG de l'appareil photo ; `null` quand on lit une simple image du flux ([octets]).
  final String? chemin;
  final Uint8List? octets;

  /// Taille dans le bon sens de lecture.
  final int largeur;
  final int hauteur;

  /// Hauteur sur largeur de l'image du viseur.
  final double ratioVue;

  /// `false` : une image du flux vidéo, moins fine qu'une vraie photo.
  final bool hauteDefinition;

  /// De combien le viseur est recadré de plus que la photo : certains téléphones y perdent les bords.
  final double recadrageVue;

  const PhotoRayonAr({
    required this.id,
    required this.largeur,
    required this.hauteur,
    this.chemin,
    this.octets,
    this.ratioVue = 16 / 9,
    this.hauteDefinition = true,
    this.recadrageVue = 1,
  });

  PhotoRayonAr recadree(double recadrage) => PhotoRayonAr(
        id: id,
        largeur: largeur,
        hauteur: hauteur,
        chemin: chemin,
        octets: octets,
        ratioVue: ratioVue,
        hauteDefinition: hauteDefinition,
        recadrageVue: recadrage,
      );

  /// Combien de fois la photo est plus large, ou plus haute, que la vue.
  double get debordX => math.max(1, largeur / hauteur * ratioVue) * recadrageVue;
  double get debordY => math.max(1, hauteur / largeur / ratioVue) * recadrageVue;

  Offset versVue(Offset p) => Offset(0.5 + (p.dx - 0.5) * debordX, 0.5 + (p.dy - 0.5) * debordY);
  Offset versPhoto(Offset v) => Offset(0.5 + (v.dx - 0.5) / debordX, 0.5 + (v.dy - 0.5) / debordY);

  BoiteBouteille boiteVersVue(Rect r) {
    final a = versVue(r.topLeft), b = versVue(r.bottomRight);
    return BoiteBouteille(ymin: a.dy, xmin: a.dx, ymax: b.dy, xmax: b.dx);
  }

  BoiteBouteille boiteVersPhoto(BoiteBouteille b) {
    final h = versPhoto(Offset(b.xmin, b.ymin)), d = versPhoto(Offset(b.xmax, b.ymax));
    return BoiteBouteille(
      ymin: h.dy.clamp(0.0, 1.0),
      xmin: h.dx.clamp(0.0, 1.0),
      ymax: d.dy.clamp(0.0, 1.0),
      xmax: d.dx.clamp(0.0, 1.0),
    );
  }

  /// Toute la photo, dans le repère de la vue : elle en déborde.
  Rect get cadreDansLaVue => Rect.fromPoints(versVue(Offset.zero), versVue(const Offset(1, 1)));

  /// La part de la photo que l'écran montrait.
  Rect get cadreDeLaVue => Rect.fromPoints(versPhoto(Offset.zero), versPhoto(const Offset(1, 1)));

  /// Côté visé d'une tuile, en pixels : le lecteur de texte du téléphone réduit les images plus grandes, et y perd
  /// justement les petites lignes d'une étiquette.
  static const int coteTuile = 1280;
  static const int recouvrementTuile = 200;

  /// La photo découpée en tuiles qui se recouvrent, les plus proches du centre de l'écran d'abord : ce que la
  /// personne regarde se lit avant les bords.
  List<Rect> tuiles({int cote = coteTuile, int recouvrement = recouvrementTuile}) {
    final cols = _bornes(largeur, cote, recouvrement), rangs = _bornes(hauteur, cote, recouvrement);
    final out = [
      for (final y in rangs)
        for (final x in cols) Rect.fromLTRB(x.$1 / largeur, y.$1 / hauteur, x.$2 / largeur, y.$2 / hauteur),
    ];
    double loin(Rect r) {
      final v = versVue(r.center) - const Offset(0.5, 0.5);
      return v.dx * v.dx + v.dy * v.dy * ratioVue;
    }

    return out..sort((a, b) => loin(a).compareTo(loin(b)));
  }

  /// Le premier coup d'œil, lu à moitié de la finesse : deux morceaux au lieu de douze. Chacun coûte à certains
  /// téléphones plus de deux secondes, quoi qu'il contienne. Vide si la photo est déjà petite.
  List<Rect> survol() => !hauteDefinition || largeur < 2400
      ? const []
      : tuiles(cote: 2 * coteTuile, recouvrement: 2 * recouvrementTuile);

  /// À moitié de la finesse, une étiquette se lit encore si la bouteille a cette largeur, en points de la photo. Mesuré :
  /// à 205 et au-delà presque toutes, à 150 une sur trois.
  static const double largeurDuSurvol = 170;

  static List<(int, int)> _bornes(int taille, int cote, int recouvrement) {
    if (taille <= cote * 1.25) return [(0, taille)];
    final n = ((taille - recouvrement) / (cote - recouvrement)).ceil();
    final pas = (taille - cote) / (n - 1);
    return [for (var i = 0; i < n; i++) ((i * pas).round(), (i * pas).round() + cote)];
  }

  /// La photo ramenée à la petite image du suivi : c'est elle qui dit où la photo a été prise.
  ///
  /// [rgba] est une copie réduite de la photo, dans le bon sens.
  Uint8List grilleDeLaVue(Uint8List rgba, int w, int h, {int gw = 120, int gh = 160}) {
    final c = cadreDeLaVue;
    final out = Uint8List(gw * gh);
    for (var gy = 0; gy < gh; gy++) {
      final y0 = ((c.top + c.height * gy / gh) * h).floor().clamp(0, h - 1);
      final y1 = ((c.top + c.height * (gy + 1) / gh) * h).ceil().clamp(y0 + 1, h);
      for (var gx = 0; gx < gw; gx++) {
        final x0 = ((c.left + c.width * gx / gw) * w).floor().clamp(0, w - 1);
        final x1 = ((c.left + c.width * (gx + 1) / gw) * w).ceil().clamp(x0 + 1, w);
        var s = 0, n = 0;
        for (var y = y0; y < y1; y++) {
          for (var i = (y * w + x0) * 4; i < (y * w + x1) * 4; i += 4) {
            s += (rgba[i] * 77 + rgba[i + 1] * 150 + rgba[i + 2] * 29) >> 8;
            n++;
          }
        }
        out[gy * gw + gx] = s ~/ n;
      }
    }
    return out;
  }
}
