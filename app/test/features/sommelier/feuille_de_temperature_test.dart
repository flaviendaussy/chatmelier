import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/notifications/data/active_aeration_timer.dart';
import 'package:chatmelier/features/notifications/data/local_notification_service.dart';
import 'package:chatmelier/features/sommelier/presentation/thermal_aeration_calculator_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Notifs extends LocalNotificationService {
  final genres = <GenreDeMinuteur>[];

  @override
  Future<void> showLiveAerationNotification(
          {required String wineName, int? vintage, required int remainingSeconds, String? bottleId, GenreDeMinuteur genre = GenreDeMinuteur.aeration}) async =>
      genres.add(genre);

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();

  @override
  Future<void> scheduleAerationFinishedNotification(
      {required String wineName, int? vintage, required Duration delay, String? bottleId, GenreDeMinuteur genre = GenreDeMinuteur.aeration}) async {}

  @override
  Future<void> stopLiveAerationNotification() async {}
}

Bottle _bouteille(String id, String nom, int millesime) => Bottle(
      id: id,
      cellarId: 'c1',
      wineId: 'v-$id',
      wine: Wine(id: 'v-$id', name: nom, type: 'red', region: 'Loire', country: 'France', vintage: millesime),
      quantity: 1,
      addedBy: 'moi',
      ownerId: 'moi',
      createdAt: DateTime(2026, 1, 1),
    );

/// « pourquoi le minuteur a recommencé ? » (24/12) : la feuille avait son propre compte à rebours, perdu en la fermant.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(ActiveAerationTimerNotifier, _Notifs, void Function(Duration))> monter(WidgetTester tester, List<Bottle> bouteilles) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifs = _Notifs();
    var maintenant = DateTime.now();
    final minuteur = ActiveAerationTimerNotifier(notifs, now: () => maintenant);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        localNotificationServiceProvider.overrideWithValue(notifs),
        activeAerationTimerProvider.overrideWith((_) => minuteur),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(children: [
              for (final b in bouteilles)
                TextButton(onPressed: () => ThermalAerationCalculatorSheet.show(context, bottle: b), child: Text('ouvrir ${b.id}')),
            ]),
          ),
        ),
      ),
    ));
    return (minuteur, notifs, (Duration d) => maintenant = maintenant.add(d));
  }

  Future<void> ouvrir(WidgetTester tester, String id) async {
    await tester.tap(find.text('ouvrir $id'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> fermer(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Fermer').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('fermer la feuille ne perd pas le minuteur, la rouvrir le retrouve', (tester) async {
    final (minuteur, notifs, _) = await monter(tester, [_bouteille('b1', 'Pur Ju', 2024)]);
    await ouvrir(tester, 'b1');
    await tester.tap(find.text('Pièce ambiante'));
    await tester.pump();
    final lancer = find.textContaining('Lancer le minuteur');
    await tester.ensureVisible(lancer);
    await tester.tap(lancer);
    await tester.pump();

    final lance = minuteur.state!;
    expect(lance.genre, GenreDeMinuteur.refrigerateur);
    expect(lance.bottleId, 'b1');
    expect(lance.depart, 20);
    expect(notifs.genres, [GenreDeMinuteur.refrigerateur]);
    expect(find.byKey(const ValueKey('minuteur-de-la-feuille')), findsOneWidget);
    expect(find.textContaining('Lancer le minuteur'), findsNothing);

    await fermer(tester);
    expect(find.byKey(const ValueKey('minuteur-de-la-feuille')), findsNothing);
    expect(minuteur.state, same(lance), reason: 'la fermeture ne touche pas au minuteur');

    await ouvrir(tester, 'b1');
    expect(find.byKey(const ValueKey('minuteur-de-la-feuille')), findsOneWidget);
    expect(minuteur.state!.targetTimestampMs, lance.targetTimestampMs, reason: 'il continue, il ne recommence pas');

    await tester.tap(find.byTooltip('Arrêter'));
    await tester.pump();
    expect(minuteur.state, isNull);
    expect(find.textContaining('Lancer le minuteur'), findsOneWidget);
    await fermer(tester);
  });

  testWidgets('un autre vin prévient avant de prendre la place', (tester) async {
    final (minuteur, _, _) = await monter(tester, [_bouteille('b1', 'Pur Ju', 2024), _bouteille('b2', 'Bandol', 2019)]);
    await minuteur.start(bottleId: 'b1', wineName: 'Pur Ju', vintage: 2024, durationSeconds: 1500);
    await ouvrir(tester, 'b2');
    expect(find.byKey(const ValueKey('minuteur-de-la-feuille')), findsNothing);
    expect(find.text('Remplace le minuteur de Pur Ju 2024 (encore 25 min).'), findsOneWidget);
    await fermer(tester);
  });

  test('le minuteur sait où en est la bouteille, même relu du téléphone', () {
    final debut = DateTime(2026, 12, 24, 19);
    final t = ActiveAerationTimer(
      wineName: 'Pur Ju',
      startedAtMs: debut.millisecondsSinceEpoch,
      targetTimestampMs: debut.add(const Duration(minutes: 40)).millisecondsSinceEpoch,
      totalSeconds: 2400,
      genre: GenreDeMinuteur.refrigerateur,
      depart: 20,
      milieu: 4,
    );
    final relu = ActiveAerationTimer.fromJson(t.toJson())!;
    expect(relu.genre, GenreDeMinuteur.refrigerateur);
    expect(relu.temperature(now: debut), 20);
    expect(relu.temperature(now: debut.add(const Duration(minutes: 20)))!, closeTo(17.1, 0.1));
    // Le temps écoulé, elle ne continue pas de baisser sur le papier.
    expect(relu.temperature(now: debut.add(const Duration(hours: 5)))!, closeTo(14.7, 0.1));
    // Un minuteur posé par une version d'avant est une aération.
    expect(ActiveAerationTimer.fromJson({'wine_name': 'X', 'target_timestamp_ms': 1, 'total_seconds': 60})!.genre, GenreDeMinuteur.aeration);
  });
}
