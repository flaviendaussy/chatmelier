import 'package:chatmelier/features/config/porte_de_l_age.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// L'âge légal, demandé une fois (PROD_MIGRATION.md · Alcool).
void main() {
  setUp(() => Langue.code = 'fr');

  Future<SharedPreferences> ouvrir(WidgetTester tester, Map<String, Object> valeurs) async {
    SharedPreferences.setMockInitialValues(valeurs);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [sharedPreferencesInstanceProvider.overrideWithValue(prefs)],
      child: const MaterialApp(home: PorteDeLAge(child: Text('La cave'))),
    ));
    await tester.pumpAndSettle();
    return prefs;
  }

  testWidgets('à la première ouverture, la question ; une fois dit, plus jamais', (tester) async {
    final prefs = await ouvrir(tester, {});
    expect(find.text('La cave'), findsNothing);
    expect(find.text('Chatmelier parle de vin'), findsOneWidget);
    expect(find.textContaining('À consommer avec modération'), findsOneWidget);

    await tester.tap(find.text('J\'ai l\'âge légal'));
    await tester.pumpAndSettle();
    expect(find.text('La cave'), findsOneWidget);
    expect(prefs.getBool(PorteDeLAge.cle), isTrue);
  });

  testWidgets('déjà déclaré : l\'app s\'ouvre directement', (tester) async {
    await ouvrir(tester, {PorteDeLAge.cle: true});
    expect(find.text('La cave'), findsOneWidget);
  });

  // Audit du 01/12 : le consentement de la pub, le suivi d'Apple et les rappels partaient au
  // lancement, par-dessus la question de l'âge.
  testWidgets('ce qui peut ouvrir une fenêtre attend que l\'âge soit déclaré, et ne part qu\'une fois', (tester) async {
    var departs = 0;
    Future<void> monter(Map<String, Object> valeurs) async {
      SharedPreferences.setMockInitialValues(valeurs);
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [sharedPreferencesInstanceProvider.overrideWithValue(prefs)],
        child: MaterialApp(home: PorteDeLAge(quandOuverte: () => departs++, child: const Text('La cave'))),
      ));
      await tester.pumpAndSettle();
    }

    await monter({});
    expect(departs, 0, reason: 'la question est à l\'écran');
    await tester.tap(find.text('Je ne l\'ai pas'));
    await tester.pumpAndSettle();
    expect(departs, 0);
    await tester.tap(find.text('Revenir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('J\'ai l\'âge légal'));
    await tester.pumpAndSettle();
    expect(departs, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(departs, 1);
    await monter({PorteDeLAge.cle: true});
    expect(departs, 2, reason: 'déjà déclaré : tout de suite, au lancement suivant');
  });

  testWidgets('un « non » ne laisse pas passer, et n\'est pas retenu', (tester) async {
    final prefs = await ouvrir(tester, {});
    await tester.tap(find.text('Je ne l\'ai pas'));
    await tester.pumpAndSettle();
    expect(find.text('La cave'), findsNothing);
    expect(find.text('À bientôt'), findsOneWidget);
    expect(prefs.getBool(PorteDeLAge.cle), isNull);
    await tester.tap(find.text('Revenir'));
    await tester.pumpAndSettle();
    expect(find.text('Chatmelier parle de vin'), findsOneWidget);
  });
}
