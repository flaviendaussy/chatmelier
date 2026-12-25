import 'package:flutter/material.dart';

/// Ce qu'un vin goûté a laissé, au seuil de la personne. Chacun a sa forme autant que sa
/// couleur, un point plein, un anneau, une croix : le vert et le rouge se confondent pour un
/// homme sur douze (audit 1.3).
enum AvisDuVin {
  aPlu(Color(0xFF43A047)),
  tiede(Color(0xFFFFB300)),
  aDeplu(Color(0xFFE53935));

  final Color couleur;
  const AvisDuVin(this.couleur);

  /// L'avis que donne une note, au seuil de la personne : plu (point vert), tiède (anneau ambre),
  /// déplu (croix rouge).
  static AvisDuVin deLaNote(double note, double seuil) {
    if (note >= seuil) return AvisDuVin.aPlu;
    if (note >= seuil - 1.5) return AvisDuVin.tiede;
    return AvisDuVin.aDeplu;
  }

  /// Le signe, centré en [o], de rayon [r] : celui qui l'appelle peint le disque qui le détache.
  void peindre(Canvas canvas, Offset o, double r) {
    switch (this) {
      case AvisDuVin.aPlu:
        canvas.drawCircle(o, r, Paint()..color = couleur);
      case AvisDuVin.tiede:
        canvas.drawCircle(o, r * 0.72, Paint()
          ..color = couleur
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.56);
      case AvisDuVin.aDeplu:
        final trait = Paint()
          ..color = couleur
          ..strokeWidth = r * 0.55
          ..strokeCap = StrokeCap.round;
        final d = r * 0.62;
        canvas.drawLine(o + Offset(-d, -d), o + Offset(d, d), trait);
        canvas.drawLine(o + Offset(-d, d), o + Offset(d, -d), trait);
    }
  }
}

/// Le signe d'un vin goûté dans une liste, à la taille d'une puce.
class GlypheDuVin extends StatelessWidget {
  final AvisDuVin avis;
  final double taille;
  const GlypheDuVin(this.avis, {super.key, this.taille = 10});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(taille), painter: _PeintreDuGlyphe(avis));
}

class _PeintreDuGlyphe extends CustomPainter {
  final AvisDuVin avis;
  _PeintreDuGlyphe(this.avis);

  @override
  void paint(Canvas canvas, Size size) => avis.peindre(canvas, size.center(Offset.zero), size.shortestSide / 2);

  @override
  bool shouldRepaint(_PeintreDuGlyphe oldDelegate) => oldDelegate.avis != avis;
}
