import 'dart:async';

import 'package:chatmelier/shared/widgets/chatmelier_busy_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Zéro clic mort, zéro double envoi (03/12).
void main() {
  testWidgets('verrouillé pendant l\'action : trois touchers, un envoi, et l\'anneau à la place de l\'icône', (tester) async {
    var envois = 0;
    final fin = Completer<void>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: ChatmelierBusyButton(
            onPressed: () {
              envois++;
              return fin.future;
            },
            icon: const Icon(Icons.send),
            label: const Text('Envoyer'),
          ),
        ),
      ),
    ));
    final largeurAvant = tester.getSize(find.byType(FilledButton)).width;
    await tester.tap(find.text('Envoyer'));
    await tester.pump();
    await tester.tap(find.text('Envoyer'));
    await tester.tap(find.text('Envoyer'));
    await tester.pump();
    expect(envois, 1);
    expect(find.byType(AnneauDeBouton), findsOneWidget);
    expect(find.byIcon(Icons.send), findsNothing);
    expect(tester.getSize(find.byType(FilledButton)).width, largeurAvant, reason: 'sans saut de largeur');
    fin.complete();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.send), findsOneWidget, reason: 'le verrou tombe à la fin');
  });
}
