import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chatmelier/shared/widgets/empty_state.dart';

void main() {
  testWidgets('EmptyState widget renders icon, title and description', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: EmptyState(
            icon: Icons.wine_bar,
            title: 'Cave vide',
            subtitle: 'Ajoutez votre première bouteille pour commencer.',
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.wine_bar), findsOneWidget);
    expect(find.text('Cave vide'), findsOneWidget);
    expect(find.text('Ajoutez votre première bouteille pour commencer.'), findsOneWidget);
  });

}
