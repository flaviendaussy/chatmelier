import 'package:chatmelier/features/cellar/domain/apogee.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/shared/widgets/gaussian_drinking_curve.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Retour du 06/12 : une apogée vérifiée en ligne ne se re-vérifie pas avant un an (coût, réponses changeantes).
void main() {
  final maintenant = DateTime(2026, 12, 10);

  test('vérifiée en ligne depuis moins d\'un an, et seulement par une vraie recherche', () {
    expect(Apogee.verifieeRecemment({'apogee_source': 'sources_web', 'apogee_calculee_le': '2026-06-01'}, maintenant: maintenant), isTrue);
    expect(Apogee.verifieeRecemment({'apogee_source': 'sources_web', 'apogee_calculee_le': '2025-11-01'}, maintenant: maintenant), isFalse);
    expect(Apogee.verifieeRecemment({'apogee_source': 'ia_sommelier', 'apogee_calculee_le': '2026-12-01'}, maintenant: maintenant), isFalse);
    expect(Apogee.verifieeRecemment({'apogee_source': 'sources_web'}, maintenant: maintenant), isFalse);
    expect(Apogee.verifieeRecemment(const {}, maintenant: maintenant), isFalse);
  });

  Wine vin(Map<String, dynamic> liens) => Wine(
        id: 'w',
        name: 'Gigondas',
        type: 'red',
        country: 'France',
        region: 'Rhône',
        vintage: 2019,
        drinkStart: 2023,
        drinkEnd: 2034,
        peakStart: 2026,
        peakEnd: 2031,
        liensExternes: liens,
      );

  Future<void> courbe(WidgetTester tester, Wine w) => tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: GaussianDrinkingCurve(wine: w, onVerifierEnLigne: () {}))),
      ));

  testWidgets('le bouton disparaît après une vérification en ligne récente, reste sinon', (tester) async {
    final hier = DateTime.now().subtract(const Duration(days: 1)).toIso8601String().substring(0, 10);
    await courbe(tester, vin({'apogee_source': 'sources_web', 'apogee_calculee_le': hier}));
    expect(find.byKey(const ValueKey('verifier-apogee-en-ligne')), findsNothing);
    await courbe(tester, vin({'apogee_source': 'ia_sommelier', 'apogee_calculee_le': hier}));
    expect(find.byKey(const ValueKey('verifier-apogee-en-ligne')), findsOneWidget);
  });
}
