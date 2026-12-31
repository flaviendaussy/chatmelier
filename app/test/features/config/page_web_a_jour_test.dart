// Du 24 au 29/12, un testeur est resté sur la 1.30.0 dans un onglet jamais rechargé : l'import de cave réparé était en
// ligne, et rien ne le lui disait.

import 'package:chatmelier/features/config/page_web_a_jour.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

String _site(int build) => '{"app_name":"chatmelier","version":"1.39.1","build_number":"$build"}';

void main() {
  test('le build d\'une page se lit avec ou sans suffixe', () {
    expect(PageWebAJour.build('1.30.0+107-pages'), 107);
    expect(PageWebAJour.build('1.39.1+133'), 133);
    expect(PageWebAJour.build('dev'), isNull);
    expect(PageWebAJour.buildPublie(_site(131)), 131);
    expect(PageWebAJour.buildPublie('<html>404</html>'), isNull);
    expect(PageWebAJour.buildPublie(null), isNull);
  });

  Future<bool> enRetard(String version, {String? site, bool web = true}) async {
    final p = PageWebAJour(version: version, surLeWeb: web, lire: () async => site);
    addTearDown(p.dispose);
    await p.verifier();
    return p.state;
  }

  test('en retard seulement quand le site publie plus récent', () async {
    expect(await enRetard('1.30.0+107-pages', site: _site(131)), isTrue);
    expect(await enRetard('1.39.1+131-pages', site: _site(131)), isFalse);
    expect(await enRetard('1.39.1+133', site: _site(131)), isFalse);
    expect(await enRetard('dev', site: _site(131)), isFalse);
    expect(await enRetard('1.30.0+107', site: _site(131), web: false), isFalse, reason: 'une app se met à jour par son magasin');
    expect(await enRetard('1.30.0+107-pages', site: null), isFalse);
  });

  test('sans réseau rien ne casse, et le site n\'est pas relu à chaque retour', () async {
    var lectures = 0;
    var heure = DateTime(2026, 12, 31, 10);
    final p = PageWebAJour(
      version: '1.30.0+107-pages',
      surLeWeb: true,
      maintenant: () => heure,
      lire: () async {
        lectures++;
        if (lectures == 1) throw Exception('sans réseau');
        return _site(131);
      },
    );
    addTearDown(p.dispose);
    await p.verifier();
    await p.verifier();
    expect((lectures, p.state), (1, false));
    heure = heure.add(const Duration(minutes: 11));
    await p.verifier();
    expect((lectures, p.state), (2, true));
  });

  testWidgets('au retour sur l\'onglet, le bandeau paraît ; « Plus tard » le ferme sans perdre l\'écran', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        pageWebAJourProvider.overrideWith((_) => PageWebAJour(version: '1.30.0+107-pages', surLeWeb: true, lire: () async => _site(131))),
      ],
      child: const MaterialApp(home: Scaffold(body: AvecBandeauNouvelleVersion(child: TextField()))),
    ));
    await tester.enterText(find.byType(TextField), 'une note en cours');
    expect(find.byKey(const ValueKey('bandeau-nouvelle-version')), findsNothing);

    for (final etat in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(etat);
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bandeau-nouvelle-version')), findsOneWidget);
    expect(find.text('Recharger'), findsOneWidget);
    expect(find.text('une note en cours'), findsOneWidget);

    await tester.tap(find.byTooltip('Plus tard'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bandeau-nouvelle-version')), findsNothing);
    expect(find.text('une note en cours'), findsOneWidget);
  });
}
