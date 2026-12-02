// Audit 1.3 : toucher un axe du radar ouvre son détail ; une reconstruction aux mêmes valeurs ne
// rejoue pas l'animation.
import 'dart:math' as math;

import 'package:chatmelier/features/auth/presentation/widgets/wine_taste_radar_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Offset surLAxe(int i, int n, double taille, {double r = 90}) {
    final angle = i * 2 * math.pi / n - math.pi / 2;
    return Offset(taille / 2 + r * math.cos(angle), taille / 2 + r * math.sin(angle));
  }

  test('l\'axe le plus proche du doigt, dans le sens des aiguilles d\'une montre depuis le haut', () {
    for (var i = 0; i < 5; i++) {
      expect(WineTasteRadarChart.axeTouche(surLAxe(i, 5, 270), 270, 5), i);
    }
    // Un peu à côté de l'axe 2 : toujours lui.
    expect(WineTasteRadarChart.axeTouche(surLAxe(2, 5, 270) + const Offset(8, -6), 270, 5), 2);
    expect(WineTasteRadarChart.axeTouche(Offset.zero, 270, 5), isNull, reason: 'dans un coin, hors du cercle');
  });

  Widget radar(List<double> valeurs, {ValueChanged<int>? surAxe}) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: WineTasteRadarChart(
              size: 200,
              customAxisLabels: const ['Fraîcheur', 'Corps', 'Tanins', 'Boisé', 'Évolution'],
              datasets: [RadarChartDataset(label: 'Moi', color: Colors.red, customValues: valeurs)],
              surAxe: surAxe,
            ),
          ),
        ),
      );

  testWidgets('toucher le radar près d\'un axe le désigne', (tester) async {
    int? touche;
    await tester.pumpWidget(radar(const [5, 5, 5, 5, 5], surAxe: (i) => touche = i));
    await tester.pumpAndSettle();
    final origine = tester.getTopLeft(find.byType(WineTasteRadarChart));
    await tester.tapAt(origine + surLAxe(3, 5, 200, r: 60));
    expect(touche, 3);
  });

  testWidgets('mêmes valeurs dans une liste neuve : pas d\'animation rejouée ; valeurs neuves : elle rejoue', (tester) async {
    await tester.pumpWidget(radar([5, 5, 5, 5, 5]));
    await tester.pumpAndSettle();
    await tester.pumpWidget(radar([5, 5, 5, 5, 5]));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(radar([7, 5, 5, 5, 5]));
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
  });
}
