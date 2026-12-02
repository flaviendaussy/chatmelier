import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Une couleur d'accent (bordeaux, or, vert…) à écrire sur un fond du thème : éclaircie en thème
/// sombre, assombrie en thème clair. Le bordeaux sur fond sombre ne se lisait pas (1,7 de contraste),
/// l'or sur fond crème non plus (1,9) ; il en faut 4,5.
Color accentLisible(BuildContext context, Color couleur) {
  final hsl = HSLColor.fromColor(couleur);
  return Theme.of(context).brightness == Brightness.dark
      ? hsl.withLightness(math.max(hsl.lightness, 0.72)).toColor()
      : hsl.withLightness(math.min(hsl.lightness, 0.32)).toColor();
}
