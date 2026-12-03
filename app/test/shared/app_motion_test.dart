import 'package:chatmelier/features/auth/presentation/widgets/wine_taste_radar_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Le mouvement réduit (03/12) : quand le téléphone le demande, le radar est dessiné d'emblée.
void main() {
  Widget radar({required bool reduit}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduit),
          child: const Scaffold(
            body: WineTasteRadarChart(size: 200, customAxisLabels: ['A', 'B', 'C', 'D', 'E'], datasets: [
              RadarChartDataset(label: 'x', color: Colors.red, customValues: [0.2, 0.4, 0.6, 0.8, 0.5]),
            ]),
          ),
        ),
      );

  testWidgets('mouvement réduit : rien ne s\'anime', (tester) async {
    await tester.pumpWidget(radar(reduit: true));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('sinon, la forme se déploie', (tester) async {
    await tester.pumpWidget(radar(reduit: false));
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
  });
}
