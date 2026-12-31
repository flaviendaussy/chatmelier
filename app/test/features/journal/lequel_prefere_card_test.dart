import 'package:chatmelier/features/auth/data/tasting_comparisons_repository.dart';
import 'package:chatmelier/features/auth/domain/v3/bradley_terry.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart' show mesDegustationsProvider;
import 'package:chatmelier/features/journal/presentation/lequel_prefere_card.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Depot extends Fake implements TastingComparisonsRepository {
  final recues = <ComparaisonV3>[];
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #enregistrer) {
      recues.add(i.positionalArguments.first as ComparaisonV3);
      return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

void main() {
  const madiran = Wine(id: 'm', name: 'Madiran', appellation: 'Madiran', region: 'Sud-Ouest', country: 'France', type: 'red', vintage: 2019, grapes: [Grape(name: 'Tannat')]);
  final fleurie = TastingEntry(id: 'j', wineId: 'f', wineName: 'Fleurie', appellation: 'Fleurie', region: 'Beaujolais', country: 'France', wineType: 'red', vintage: 2022,
      grapes: const [Grape(name: 'Gamay')], rating: 7.5, consumedAt: DateTime.now().subtract(const Duration(days: 2)));

  Future<_Depot> poser(WidgetTester tester) async {
    final depot = _Depot();
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        mesDegustationsProvider.overrideWith((_) async => [fleurie]),
        monIdentifiantProvider.overrideWithValue(null),
        tastingComparisonsRepositoryProvider.overrideWithValue(depot),
      ],
      child: const MaterialApp(home: Scaffold(body: LequelPrefereCard(vin: madiran, note: 7.5))),
    ));
    await tester.pumpAndSettle();
    return depot;
  }

  testWidgets('un choix s\'enregistre, une fois, et la paire n\'est plus demandée', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final depot = await poser(tester);
    await tester.tap(find.byKey(const ValueKey('prefere-l-autre')));
    await tester.pumpAndSettle();
    expect(depot.recues.single.context, 'soiree_prefere');
    expect(depot.recues.single.winnerVector.tanins, lessThan(depot.recues.single.loserVector.tanins));
    expect(find.byKey(const ValueKey('prefere-l-autre')), findsNothing);
    await poser(tester);
    expect(find.byKey(const ValueKey('carte-lequel-prefere')), findsNothing);
  });

  testWidgets('« Autant l\'un que l\'autre » n\'apprend rien, et ne redemande pas', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final depot = await poser(tester);
    await tester.tap(find.byKey(const ValueKey('prefere-autant')));
    await tester.pumpAndSettle();
    expect(depot.recues, isEmpty);
    await poser(tester);
    expect(find.byKey(const ValueKey('carte-lequel-prefere')), findsNothing);
  });
}
