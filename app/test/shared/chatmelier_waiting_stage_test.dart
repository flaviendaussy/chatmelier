import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/shared/widgets/chatmelier_waiting_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// L'attente commune (03/12) : une mascotte, des phrases qui tournent, et rien qui bouge en mouvement réduit.
void main() {
  setUp(() => Langue.estFr = true);

  Widget scene({required bool reduit}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduit),
          child: const Scaffold(
            body: ChatmelierWaitingStage(mascotte: Mascotte.detective, phrases: [
              Phrase('Première', 'First'),
              Phrase('Deuxième', 'Second'),
            ]),
          ),
        ),
      );

  testWidgets('les phrases tournent toutes les 2,6 s, la mascotte est la bonne', (tester) async {
    await tester.pumpWidget(scene(reduit: false));
    expect(find.text('Première'), findsOneWidget);
    final image = tester.widget<Image>(find.byType(Image).first);
    expect((image.image as AssetImage).assetName, Mascotte.detective.chemin);
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Deuxième'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mouvement réduit : le logo fixe, la première phrase, aucune animation', (tester) async {
    await tester.pumpWidget(scene(reduit: true));
    await tester.pump();
    final image = tester.widget<Image>(find.byType(Image).first);
    expect((image.image as AssetImage).assetName, 'assets/images/logo_transparent_128.png');
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Première'), findsOneWidget);
  });

  testWidgets('la pilule d\'attente se lit, et se tait en mouvement réduit', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(data: MediaQueryData(disableAnimations: true), child: Scaffold(body: PiluleDAttente('Finalisation…'))),
    ));
    await tester.pump();
    expect(find.text('Finalisation…'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('03/12 : les phrases changent en route, jusqu\'à aucune — ni plantage ni division par zéro', (t) async {
    Widget scene(List<Phrase> phrases) => MaterialApp(
          home: Scaffold(body: ChatmelierWaitingStage(mascotte: Mascotte.sommelier, phrases: phrases)),
        );
    await t.pumpWidget(scene(const [Phrase('Un', 'One'), Phrase('Deux', 'Two'), Phrase('Trois', 'Three')]));
    await t.pump(const Duration(seconds: 6));
    await t.pumpWidget(scene(const [Phrase('Seule', 'Only')]));
    await t.pump(const Duration(seconds: 6));
    expect(find.text('Seule'), findsOneWidget);
    await t.pumpWidget(scene(const []));
    await t.pump(const Duration(seconds: 6));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
