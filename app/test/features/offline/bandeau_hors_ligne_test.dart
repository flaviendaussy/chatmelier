import 'package:chatmelier/features/offline/presentation/bandeau_hors_ligne.dart';
import 'package:chatmelier/features/offline/presentation/chatmelier_offline_antenna_widget.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Hors ligne, l'app le dit une fois pour tous les onglets (Flavien, 22/12 : écrans vides sans un mot).
void main() {
  final bandeau = find.byKey(const ValueKey('bandeau-hors-ligne'));

  testWidgets('le bandeau suit le réseau, et l\'écran dessous garde sa place', (tester) async {
    final conteneur = ProviderContainer();
    addTearDown(conteneur.dispose);
    final defilement = ScrollController();
    addTearDown(defilement.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: conteneur,
      child: MaterialApp(
        home: Scaffold(
          body: AvecBandeauHorsLigne(
            child: ListView(controller: defilement, children: [for (var i = 0; i < 60; i++) ListTile(title: Text('Vin $i'))]),
          ),
        ),
      ),
    ));
    expect(bandeau, findsNothing);
    defilement.jumpTo(400);

    conteneur.read(isOnlineProvider.notifier).state = false;
    await tester.pump();
    expect(bandeau, findsOneWidget);
    expect(find.text('Réessayer'), findsOneWidget);
    expect(defilement.offset, 400);

    conteneur.read(isOnlineProvider.notifier).state = true;
    await tester.pump();
    expect(bandeau, findsNothing);
    expect(defilement.offset, 400);
  });

  testWidgets('animations coupées : le chameau cherche sans bouger', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: true, size: Size(400, 800)),
        child: Scaffold(body: ChatmelierOfflineAntennaWidget(title: 'Réseau', message: 'Il cherche')),
      ),
    ));
    await tester.pump();
    final ondes = tester
        .widgetList<CustomPaint>(find.descendant(of: find.byType(ChatmelierOfflineAntennaWidget), matching: find.byType(CustomPaint)))
        .where((c) => c.foregroundPainter != null);
    expect(ondes, isNotEmpty);
  });
}
