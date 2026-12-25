// La courbe de garde à deux courbes (04/12) : la cave fraîche en trait plein, l'appartement en pointillés,
// chacune nommée dans la légende avec ses années, en thème clair comme sombre ; un vin sans millésime
// compte depuis son achat ; la source de la fenêtre se lit dessous.
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/shared/widgets/gaussian_drinking_curve.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Bottle _bouteille(Wine w, {String format = '75cl', DateTime? achat}) => Bottle(
      id: 'b',
      cellarId: 'c',
      wineId: w.id,
      addedBy: 'u',
      ownerId: 'u',
      createdAt: DateTime(2025, 3, 1),
      purchaseDate: achat,
      wine: w,
      bottleSize: format,
    );

Future<void> _montrer(WidgetTester t, Widget courbe, {Brightness theme = Brightness.light}) async {
  Langue.code = 'fr';
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: ThemeData(brightness: theme),
    locale: const Locale('fr'),
    supportedLocales: const [Locale('fr'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(body: SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(16), child: courbe))),
  ));
  await t.pumpAndSettle();
}

void main() {
  const pauillac = Wine(
    id: 'w',
    name: 'Château Lynch-Bages',
    type: 'red',
    country: 'France',
    region: 'Bordeaux',
    appellation: 'Pauillac',
    vintage: 2016,
  );

  for (final theme in Brightness.values) {
    testWidgets('deux courbes légendées, cave fraîche et appartement (thème ${theme.name})', (t) async {
      await _montrer(t, GaussianDrinkingCurve(wine: pauillac, bouteille: _bouteille(pauillac)), theme: theme);
      final cave = _bouteille(pauillac).fenetreEffective!;
      final apt = cave.pourAppartement();
      expect(find.byKey(const ValueKey('legende-cave')), findsOneWidget);
      expect(find.byKey(const ValueKey('legende-appartement')), findsOneWidget);
      expect(find.text('Cave fraîche (12–14 °C) · Apogée ${cave.peakStart}–${cave.peakEnd} (jusqu\'en ${cave.drinkEnd})'), findsOneWidget);
      expect(find.text('Appartement (18–20 °C) · Apogée ${apt.peakStart}–${apt.peakEnd} (jusqu\'en ${apt.drinkEnd})'), findsOneWidget);
      expect(find.byKey(const ValueKey('source-apogee')), findsOneWidget);
      expect(find.text('Estimation indicative'), findsOneWidget, reason: 'aucune fenêtre en base : l\'estimation locale le dit');
      expect(find.byKey(const ValueKey('ajuste-pour-format')), findsNothing, reason: 'une 75 cl n\'est pas ajustée');
      // L'ambre des pointillés reste lisible sur le fond.
      final ambre = GaussianDrinkingCurve.couleurAppartement(theme == Brightness.dark);
      final fond = theme == Brightness.dark ? Colors.black : Colors.white;
      final contraste = (fond.computeLuminance() + 0.05) / (ambre.computeLuminance() + 0.05);
      expect(contraste > 1 ? contraste : 1 / contraste, greaterThan(2.5));
    });
  }

  testWidgets('un magnum est ajusté, et le dit', (t) async {
    await _montrer(t, GaussianDrinkingCurve(wine: pauillac, bouteille: _bouteille(pauillac, format: '1.5L')));
    expect(find.byKey(const ValueKey('ajuste-pour-format')), findsOneWidget);
  });

  testWidgets('« Vérifier l\'apogée en ligne » : présent avec un rappel, absent sur une apogée écrite par la personne', (t) async {
    var appels = 0;
    await _montrer(t, GaussianDrinkingCurve(wine: pauillac, bouteille: _bouteille(pauillac), onVerifierEnLigne: () => appels++));
    await t.ensureVisible(find.byKey(const ValueKey('verifier-apogee-en-ligne')));
    await t.tap(find.byKey(const ValueKey('verifier-apogee-en-ligne')));
    expect(appels, 1);

    final saisi = pauillac.copyWith(drinkStart: 2020, drinkEnd: 2040, userOverrides: const ['ideal_drinking_start', 'ideal_drinking_end']);
    await _montrer(t, GaussianDrinkingCurve(wine: saisi, bouteille: _bouteille(saisi), onVerifierEnLigne: () => appels++));
    expect(find.byKey(const ValueKey('verifier-apogee-en-ligne')), findsNothing);
    expect(find.text('Modifié par vous'), findsOneWidget);
  });

  testWidgets('sans millésime : la garde depuis l\'achat, pas de courbe datée', (t) async {
    const brut = Wine(id: 'nm', name: 'Champagne Brut', type: 'sparkling', country: 'France', region: 'Champagne', appellation: 'Champagne');
    await _montrer(t, GaussianDrinkingCurve(wine: brut, bouteille: _bouteille(brut, achat: DateTime(2025, 6, 1))));
    expect(find.text('Sans millésime · À boire d\'ici 4 ans après achat'), findsOneWidget);
    expect(find.text('Jusqu\'en 2029'), findsOneWidget);
    expect(find.byKey(const ValueKey('legende-appartement')), findsNothing);
  });

  group('un vin tranquille dont on ignore l\'année (24/12)', () {
    const barolo = Wine(id: 'b', name: 'Barolo', type: 'red', country: 'Italie', region: 'Piémont', appellation: 'Barolo');

    testWidgets('consulté : ni « prêt à boire » ni chef de cave, mais sa garde habituelle et de quoi préciser', (t) async {
      var precise = false;
      await _montrer(t, GaussianDrinkingCurve(wine: barolo, onPreciserLeMillesime: () => precise = true));
      expect(find.byKey(const ValueKey('millesime-inconnu')), findsOneWidget);
      expect(find.textContaining('PRÊT À BOIRE'), findsNothing);
      expect(find.textContaining('chef de cave'), findsNothing);
      final g = GaussianDrinkingCurve.gardeHabituelle(barolo);
      expect(g.debut, greaterThanOrEqualTo(4), reason: 'un barolo ne se boit pas à la sortie');
      expect(find.text('En général, il se boit de ${g.debut} à ${g.fin} ans après la vendange, au mieux entre ${g.picDebut} et ${g.picFin} ans.'),
          findsOneWidget);
      await t.tap(find.byKey(const ValueKey('preciser-le-millesime')));
      expect(precise, isTrue);
    });

    testWidgets('en cave : sa garde compte depuis l\'achat, sans parler d\'assemblage', (t) async {
      await _montrer(t, GaussianDrinkingCurve(wine: barolo, bouteille: _bouteille(barolo, achat: DateTime(2025, 6, 1))));
      expect(find.byKey(const ValueKey('garde-sans-millesime')), findsOneWidget);
      expect(find.text('Assemblage équilibré multi-années'), findsNothing);
      expect(find.textContaining('chef de cave'), findsNothing);
      expect(find.textContaining('Si vous trouvez son année'), findsOneWidget);
    });

    testWidgets('des bulles, elles, s\'assemblent bien sur plusieurs années', (t) async {
      const brut = Wine(id: 'nm', name: 'Champagne Brut', type: 'sparkling', country: 'France', region: 'Champagne', appellation: 'Champagne');
      await _montrer(t, const GaussianDrinkingCurve(wine: brut));
      expect(find.text('Assemblage équilibré multi-années'), findsOneWidget);
      expect(find.byKey(const ValueKey('millesime-inconnu')), findsNothing);
    });
  });

  testWidgets('un spiritueux : pas d\'apogée', (t) async {
    const whisky = Wine(id: 'wh', name: 'Balblair 12', type: 'whisky', country: 'Écosse', region: 'Highlands', vintage: 2012);
    await _montrer(t, GaussianDrinkingCurve(wine: whisky, bouteille: _bouteille(whisky)));
    expect(find.byKey(const ValueKey('sans-apogee')), findsOneWidget);
    expect(find.byKey(const ValueKey('legende-cave')), findsNothing);
  });
}
