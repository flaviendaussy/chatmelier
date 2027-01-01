import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/photo_rayon_ar.dart';

/// Un vin d'un faux rayon : ce qui est écrit sur l'étiquette, sur le rail, et le nombre de bouteilles côte à côte.
typedef VinDuFauxRayon = ({List<String> etiquette, List<String> rail, int facings});

/// Les lignes que le lecteur de texte rendrait devant un rayon : des bouteilles de 7,5 cm, des étiquettes de 6 cm, un
/// rail sous chaque étagère. Tout est placé en centimètres, puis ramené à la photo.
class FauxRayon {
  final PhotoRayonAr photo;
  final double largeurCm;
  final List<LigneOcrAr> lignes = [];

  /// Centre de chaque étiquette (repère de la photo) → premier mot de l'étiquette.
  final List<({double x, double y, String nom, int etagere})> verite = [];

  /// [ecart] : d'une bouteille à la suivante. [hautEtiquette] : le haut des étiquettes, au-dessus de l'étagère.
  FauxRayon(
    List<List<VinDuFauxRayon>> etageres, {
    this.largeurCm = 100,
    int largeur = 3072,
    int hauteur = 4096,
    double ecart = 8.2,
    double hautEtiquette = 13,
  }) : photo = PhotoRayonAr(id: 1, largeur: largeur, hauteur: hauteur) {
    for (var e = 0; e < etageres.length; e++) {
      final base = 32.0 + e * 40;
      var x = 5.0;
      for (final v in etageres[e]) {
        final debut = x;
        for (var f = 0; f < v.facings; f++) {
          // L'étiquette va de 13 à 4 cm au-dessus de l'étagère ; un dessin occupe le milieu.
          final haut = base - hautEtiquette;
          for (var i = 0; i < v.etiquette.length; i++) {
            final apresDessin = i >= (v.etiquette.length / 2).ceil() ? 2.4 : 0.0;
            ecrire(v.etiquette[i], x, haut + i * 1.5 + apresDessin, i == 0 ? 1.1 : 0.7);
          }
          verite.add((x: x / largeurCm, y: (haut + 3.5) / hauteurCm, nom: v.etiquette.first, etagere: e));
          x += ecart;
        }
        // L'étiquette de prix est au début de la suite de bouteilles.
        for (var i = 0; i < v.rail.length; i++) {
          final prix = i == v.rail.length - 1;
          ecrire(v.rail[i], debut - 0.4, base + 1.2 + i * 0.75, prix ? 1.3 : 0.45, w: prix ? 3.2 : null);
        }
        x += 0.6;
      }
    }
  }

  double get hauteurCm => largeurCm * photo.hauteur / photo.largeur;

  /// Une ligne de texte : son milieu, son haut et sa hauteur, en centimètres.
  void ecrire(String t, double cx, double y, double h, {double? w}) {
    final lw = w ?? (t.length * h * 0.58).clamp(0.5, 6.4);
    lignes.add(LigneOcrAr(
      texte: t,
      xmin: (cx - lw / 2) / largeurCm,
      xmax: (cx + lw / 2) / largeurCm,
      ymin: y / hauteurCm,
      ymax: (y + h) / hauteurCm,
    ));
  }
}
