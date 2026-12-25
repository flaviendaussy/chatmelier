// Mesuré le 24/12 sur 32 écrans : le bordeaux en thème sombre (1,8 de contraste) et l'or en thème clair (1,9) ne se
// lisaient pas ; un prix, un domaine, une note s'y perdaient. Il en faut 4,5.

import 'dart:math' as math;

import 'package:chatmelier/shared/utils/accent_lisible.dart';
import 'package:chatmelier/shared/widgets/wine_type_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contraste(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// Les accents écrits dans l'application : bordeaux, or, verts, bleus, oranges, violet, gris-bleu.
const accents = {
  'bordeaux': Color(0xFF8B1E3F),
  'bordeaux du thème': Color(0xFF9E2A2B),
  'or': Color(0xFFD4AF37),
  'vert': Color(0xFF2E7D32),
  'vert clair': Color(0xFF81C784),
  'turquoise': Color(0xFF00897B),
  'émeraude': Color(0xFF10B981),
  'bleu': Color(0xFF1565C0),
  'bleu ciel': Color(0xFF38BDF8),
  'orange': Color(0xFFE65100),
  'ambre': Color(0xFFF59E0B),
  'violet': Color(0xFF9C27B0),
  'gris-bleu': Color(0xFF607D8B),
};

void main() {
  Future<BuildContext> contexte(WidgetTester t, Brightness clarte) async {
    late BuildContext c;
    await t.pumpWidget(Theme(
      data: ThemeData(brightness: clarte),
      child: Builder(builder: (context) {
        c = context;
        return const SizedBox.shrink();
      }),
    ));
    return c;
  }

  for (final (nom, clarte, fonds) in [
    ('sombre', Brightness.dark, [const Color(0xFF181214), const Color(0xFF201818), const Color(0xFF24202C)]),
    ('clair', Brightness.light, [Colors.white, const Color(0xFFFAF6F2), const Color(0xFFFFF0F0)]),
  ]) {
    testWidgets('en thème $nom, un accent se lit sur le fond, et sur une pastille de sa propre teinte', (t) async {
      final c = await contexte(t, clarte);
      accents.forEach((accent, couleur) {
        final encre = accentLisible(c, couleur);
        for (final fond in fonds) {
          expect(contraste(encre, fond), greaterThan(4.5), reason: '$accent sur $fond');
          final pastille = Color.alphaBlend(couleur.withValues(alpha: 0.15), fond);
          expect(contraste(encre, pastille), greaterThan(4.4), reason: '$accent sur sa pastille ($pastille)');
        }
      });
    });
  }

  test("l'étiquette de couleur d'un vin se lit : encre sombre sur l'or des blancs et des bulles", () {
    for (final type in ['red', 'white', 'rosé', 'sparkling', 'dessert', 'orange', 'fortified', 'whisky', 'rum', 'gin']) {
      final fond = WineTypeBadge.getColor(type);
      expect(contraste(WineTypeBadge.encre(fond), fond), greaterThan(4.0), reason: '$type sur $fond');
    }
  });
}
