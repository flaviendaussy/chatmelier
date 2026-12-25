// Audit 1.3 : une reconstruction du radar aux mêmes valeurs ne rejoue pas l'animation.
import 'package:chatmelier/features/auth/presentation/widgets/wine_taste_radar_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget radar(List<double> valeurs) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: WineTasteRadarChart(
              size: 200,
              customAxisLabels: const ['Fraîcheur', 'Corps', 'Tanins', 'Boisé', 'Évolution'],
              datasets: [RadarChartDataset(label: 'Un vin', color: Colors.red, customValues: valeurs)],
            ),
          ),
        ),
      );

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
