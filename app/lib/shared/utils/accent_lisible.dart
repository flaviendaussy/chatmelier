import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Une couleur d'accent (bordeaux, or, vert…) à écrire sur un fond du thème : éclaircie en thème
/// sombre, assombrie en thème clair. Le bordeaux sur fond sombre ne se lisait pas (1,7 de contraste),
/// l'or sur fond crème non plus (1,9) ; il en faut 4,5. Plafond de 0,29 en clair : à 0,32, l'or posé sur sa
/// propre teinte (un prix, une note) s'arrêtait à 4,1.
Color accentLisible(BuildContext context, Color couleur) {
  final hsl = HSLColor.fromColor(couleur);
  if (Theme.of(context).brightness == Brightness.dark) {
    return hsl.withLightness(math.max(hsl.lightness, 0.72)).toColor();
  }
  // À clarté égale, un vert ou un turquoise éclaire plus qu'un bordeaux : on descend jusqu'à ce qu'il se lise.
  var clarte = math.min(hsl.lightness, 0.29);
  while (clarte > 0.1 && hsl.withLightness(clarte).toColor().computeLuminance() > 0.12) {
    clarte -= 0.01;
  }
  return hsl.withLightness(clarte).toColor();
}
