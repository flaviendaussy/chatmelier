import 'package:chatmelier/shared/widgets/bulle_chat_sommelier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BoutonBulleChatA2 & OverlayChatSommelierFlottant', () {
    testWidgets('affiche le médaillon A2 avec la pilule Chat en CormorantGaramond et bascule l’état ouvert',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              floatingActionButton: BoutonBulleChatA2(),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('bulle_chat_sommelier_a2')), findsOneWidget);
      final chatText = tester.widget<Text>(find.text('Chat'));
      expect(chatText.style?.fontFamily, 'CormorantGaramond');

      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('bulle_chat_sommelier_a2'))),
      );
      expect(container.read(chatFlottantOuvertProvider), isFalse);

      await tester.tap(find.byKey(const Key('bulle_chat_sommelier_a2')));
      await tester.pump();
      expect(container.read(chatFlottantOuvertProvider), isTrue);

      await tester.tap(find.byKey(const Key('bulle_chat_sommelier_a2')));
      await tester.pump();
      expect(container.read(chatFlottantOuvertProvider), isFalse);
    });

    testWidgets('rend proprement en mode clair et en mode sombre sans exception', (tester) async {
      for (final mode in [Brightness.dark, Brightness.light]) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: ThemeData(brightness: mode),
              home: const Scaffold(
                floatingActionButton: BoutonBulleChatA2(),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('bulle_chat_sommelier_a2')), findsOneWidget);
      }
    });
  });
}
