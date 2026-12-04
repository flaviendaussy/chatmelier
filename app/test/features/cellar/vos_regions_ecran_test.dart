// « Vos régions » à l'écran (04/12) : la mention discrète « Selon vos goûts » quand le palais reconnaît une
// région à découvrir, et les barres des pays quand aucune bouteille ne dit sa région.
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/presentation/cellar_gap_analyzer_sheet.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Cave extends StateNotifier<String?> implements CurrentCellarNotifier {
  _Cave(super.state);

  @override
  void selectCellar(String? cellarId) => state = cellarId;
}

Bottle _b(String id, String region, String pays, {int n = 1}) => Bottle(
      id: id,
      cellarId: 'c',
      wineId: 'w$id',
      addedBy: 'u',
      ownerId: 'u',
      createdAt: DateTime(2026, 12, 4),
      quantity: n,
      wine: Wine(id: 'w$id', name: 'Vin $id', type: 'red', country: pays, region: region),
    );

const _blancsVifs = TasteProfile(
  id: 'moi',
  name: 'Moi',
  isPrimary: true,
  palais: {
    'blanc': {'acidity': 0.85, 'body': 0.3, 'oak': 0.1, 'sweetness': 0.05},
  },
  observationsPalais: {
    'blanc': {'acidity': 6, 'body': 6, 'oak': 6, 'sweetness': 6},
  },
);

Future<void> _ouvrir(WidgetTester t, List<Bottle> cave, {TasteProfile? palais}) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  await t.pumpWidget(ProviderScope(
    overrides: [
      currentCellarIdProvider.overrideWith((ref) => _Cave('c')),
      bottlesProvider.overrideWith((ref, id) async => cave),
      tasteProfilesListProvider.overrideWith((ref) async => [if (palais != null) palais]),
    ],
    child: MaterialApp(
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: CellarGapAnalyzerSheet(preloadedBottles: cave)),
    ),
  ));
  await t.pumpAndSettle();
}

Future<void> _jusquA(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(f, 300, scrollable: find.byType(Scrollable).first);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('un palais de blancs vifs : Marlborough et la Moselle d\'abord, « Selon vos goûts »', (t) async {
    await _ouvrir(t, [_b('1', 'Provence', 'France', n: 6)], palais: _blancsVifs);
    await _jusquA(t, find.text('Régions à découvrir'));
    await _jusquA(t, find.text('Selon vos goûts').last);
    expect(find.text('Selon vos goûts'), findsNWidgets(2));
    expect(find.textContaining('Marlborough (Nouvelle-Zélande)', findRichText: true), findsOneWidget);
    expect(find.textContaining('Moselle (Allemagne)', findRichText: true), findsOneWidget);
  });

  testWidgets('sans palais, aucune mention ; sans régions, les barres des pays', (t) async {
    await _ouvrir(t, [_b('1', '', 'Italy', n: 4), _b('2', '', 'Italie', n: 2), _b('3', '', 'Spain', n: 2)]);
    await _jusquA(t, find.text('Régions à découvrir'));
    expect(find.text('Selon vos goûts'), findsNothing);
    expect(find.text('Italie'), findsOneWidget, reason: 'Italy et Italie : une seule barre, dite en français');
    expect(find.text('Espagne'), findsOneWidget);
    expect(find.text('75 %'), findsOneWidget);
  });
}
