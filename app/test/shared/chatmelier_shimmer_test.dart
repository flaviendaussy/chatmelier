import 'package:chatmelier/shared/widgets/chatmelier_shimmer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Les squelettes (03/12) : une seule lueur par écran, immobile en mouvement réduit.
void main() {
  Widget squelette({required bool reduit}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduit),
          child: const Scaffold(body: SqueletteDeListe(lignes: 8)),
        ),
      );

  testWidgets('une seule lueur pour toute la liste', (tester) async {
    await tester.pumpWidget(squelette(reduit: false));
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    expect(find.byType(ChatmelierShimmer), findsOneWidget, reason: 'un contrôleur pour l\'écran, pas un par carte');
    expect(find.byType(OsDeSquelette), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mouvement réduit : immobile', (tester) async {
    await tester.pumpWidget(squelette(reduit: true));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });
}
