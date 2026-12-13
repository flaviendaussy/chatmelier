import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chatmelier/features/journal/presentation/widgets/perfect_tasting_dab_dialog.dart';

void main() {
  group('estDegustationParfaite', () {
    test('retourne vrai uniquement pour 10/10 sur un vin sans défaut', () {
      expect(estDegustationParfaite(note: 10.0), isTrue);
      expect(estDegustationParfaite(note: 10.0, defaut: null), isTrue);
      expect(estDegustationParfaite(note: 10.0, defaut: '   '), isTrue);
    });

    test('retourne faux sous 10/10, sans note, ou sur un vin avec défaut', () {
      expect(estDegustationParfaite(note: null), isFalse);
      expect(estDegustationParfaite(note: 9.5), isFalse);
      expect(estDegustationParfaite(note: 9.9), isFalse);
      expect(estDegustationParfaite(note: 10.0, defaut: 'bouchonne'), isFalse);
      expect(estDegustationParfaite(note: 10.0, defaut: 'oxyde'), isFalse);
    });
  });

  group('PerfectTastingDabDialog', () {
    testWidgets('affiche le dab du Chatmelier et le nom du vin, puis se ferme au tap', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  unawaited(PerfectTastingDabDialog.celebrerSiParfaite(
                    context,
                    note: 10.0,
                    nomDuVin: 'Château Margaux 2015',
                  ));
                },
                child: const Text('Noter 10'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Noter 10'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(PerfectTastingDabDialog), findsOneWidget);
      expect(find.text('Château Margaux 2015'), findsOneWidget);
      expect(find.text('Coup de maître !'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == chatmelierDabAsset,
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Santé !'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(PerfectTastingDabDialog), findsNothing);
    });

    testWidgets('ne s\'ouvre pas sous 10/10 ni si un défaut est signalé', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => PerfectTastingDabDialog.celebrerSiParfaite(context, note: 9.5, nomDuVin: 'A'),
                    child: const Text('Noter 9.5'),
                  ),
                  ElevatedButton(
                    onPressed: () => PerfectTastingDabDialog.celebrerSiParfaite(
                      context,
                      note: 10.0,
                      defaut: 'bouchonne',
                      nomDuVin: 'B',
                    ),
                    child: const Text('Noter défaut'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Noter 9.5'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(PerfectTastingDabDialog), findsNothing);

      await tester.tap(find.text('Noter défaut'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(PerfectTastingDabDialog), findsNothing);
    });

    testWidgets('respecte disableAnimations et débloque attendreFinSiEnCours à la fermeture', (tester) async {
      var termine = false;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    PerfectTastingDabDialog.planifierSiParfaite(
                      context,
                      note: 10.0,
                      nomDuVin: 'Romanée-Conti 2018',
                    );
                    unawaited(PerfectTastingDabDialog.attendreFinSiEnCours().then((_) => termine = true));
                  },
                  child: const Text('Planifier'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Planifier'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(PerfectTastingDabDialog), findsOneWidget);
      expect(termine, isFalse);

      await tester.tap(find.text('Santé !'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(PerfectTastingDabDialog), findsNothing);
      expect(termine, isTrue);
    });
  });
}
