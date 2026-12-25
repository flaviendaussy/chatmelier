import 'package:chatmelier/config/theme.dart';
import 'package:chatmelier/features/menu_scan/presentation/fond_de_table.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Un texte cliquable se lit dans les deux thèmes (24/12) : en sombre, les liens et les boutons à contour étaient en
/// bordeaux sur presque noir (2,5 de contraste, il en faut 4,5).
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  double contraste(Color a, Color b) {
    final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
    return x > y ? x / y : y / x;
  }

  for (final nom in ['clair', 'sombre']) {
    testWidgets('liens, boutons à contour et onglet choisi se lisent (thème $nom)', (tester) async {
      final theme = nom == 'sombre' ? AppTheme.darkTheme : AppTheme.lightTheme;
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: DefaultTabController(
          length: 1,
          child: Scaffold(
            appBar: AppBar(bottom: const TabBar(tabs: [Tab(text: 'Onglet')])),
            body: Column(children: [
              TextButton(onPressed: () {}, child: const Text('Lien')),
              OutlinedButton(onPressed: () {}, child: const Text('Contour')),
            ]),
          ),
        ),
      ));
      for (final texte in ['Lien', 'Contour', 'Onglet']) {
        final couleur = tester.renderObject<RenderParagraph>(find.text(texte)).text.style!.color!;
        expect(contraste(couleur, theme.colorScheme.surface), greaterThan(4.5), reason: '$texte en thème $nom');
      }
    });
  }

  testWidgets('la table se lit en sombre, même sur un téléphone en thème clair', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: FondDeTable(builder: (context) => Text(Theme.of(context).brightness.name)),
    ));
    expect(find.text('dark'), findsOneWidget);
  });
}
