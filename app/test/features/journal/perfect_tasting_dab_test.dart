import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chatmelier/features/journal/presentation/widgets/perfect_tasting_dab_dialog.dart';

void main() {
  group('estDegustationParfaite', () {
    test('vrai uniquement à 100 % d\'acuité, sur un vin sans défaut', () {
      expect(estDegustationParfaite(acuite: 100), isTrue);
      expect(estDegustationParfaite(acuite: 100, defaut: null), isTrue);
      expect(estDegustationParfaite(acuite: 100, defaut: '   '), isTrue);
    });

    test('faux sous 100 %, sans acuité, ou sur un vin avec défaut', () {
      expect(estDegustationParfaite(acuite: null), isFalse);
      expect(estDegustationParfaite(acuite: 10), isFalse);
      expect(estDegustationParfaite(acuite: 99), isFalse);
      expect(estDegustationParfaite(acuite: 100, defaut: 'bouchonne'), isFalse);
      expect(estDegustationParfaite(acuite: 100, defaut: 'oxyde'), isFalse);
    });

    // Flavien, 30/12 : « Le dab ne doit pas sortir sur le 10/10 de note donné à un vin ! »
    test('seul le questionnaire, qui mesure l\'acuité, peut lancer le dab', () {
      final appelants = [
        for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') &&
              !f.path.endsWith('perfect_tasting_dab_dialog.dart') &&
              RegExp(r'PerfectTastingDabDialog\.(planifierSiParfaite|celebrerSiParfaite|show)\b')
                  .hasMatch(f.readAsStringSync()))
            f.uri.pathSegments.last,
      ];
      expect(appelants, ['tasting_questionnaire_sheet.dart']);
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
                    acuite: 100,
                    nomDuVin: 'Château Margaux 2015',
                  ));
                },
                child: const Text('Cent'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Cent'));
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

    testWidgets('ne s\'ouvre pas sous 100 % ni si un défaut est signalé', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => PerfectTastingDabDialog.celebrerSiParfaite(context, acuite: 99, nomDuVin: 'A'),
                    child: const Text('Presque'),
                  ),
                  ElevatedButton(
                    onPressed: () => PerfectTastingDabDialog.celebrerSiParfaite(
                      context,
                      acuite: 100,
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

      await tester.tap(find.text('Presque'));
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
                      acuite: 100,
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
