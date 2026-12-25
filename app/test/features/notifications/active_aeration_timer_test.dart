import 'package:chatmelier/features/notifications/data/active_aeration_timer.dart';
import 'package:chatmelier/features/notifications/data/local_notification_service.dart';
import 'package:chatmelier/features/notifications/presentation/active_aeration_timer_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeLocalNotificationService extends LocalNotificationService {
  int liveCalls = 0;
  int scheduledCalls = 0;
  int stopCalls = 0;
  int finishedCalls = 0;
  int? lastRemainingSeconds;
  String? lastWineName;

  @override
  Future<void> showLiveAerationNotification({
    required String wineName,
    int? vintage,
    required int remainingSeconds,
    String? bottleId,
    GenreDeMinuteur genre = GenreDeMinuteur.aeration,
  }) async {
    liveCalls++;
    lastRemainingSeconds = remainingSeconds;
    lastWineName = wineName;
  }

  @override
  Future<void> scheduleAerationFinishedNotification({
    required String wineName,
    int? vintage,
    required Duration delay,
    String? bottleId,
    GenreDeMinuteur genre = GenreDeMinuteur.aeration,
  }) async {
    scheduledCalls++;
  }

  @override
  Future<void> stopLiveAerationNotification() async {
    stopCalls++;
  }

  @override
  Future<void> showAerationFinishedNotification({
    required String wineName,
    int? vintage,
    GenreDeMinuteur genre = GenreDeMinuteur.aeration,
  }) async {
    finishedCalls++;
  }
}

/// Régression Flavien (13/12) : « j'avais mis un timer, j'ai enlevé la notification,
/// et maintenant je ne la trouve plus ! »
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ActiveAerationTimerNotifier', () {
    test('persiste le chrono, réaffiche la notif après un swipe et nettoie à l\'arrêt', () async {
      var now = DateTime(2026, 12, 14, 19, 0, 0);
      final fakeNotif = _FakeLocalNotificationService();
      final notifier = ActiveAerationTimerNotifier(fakeNotif, now: () => now);

      await notifier.start(
        bottleId: 'b-lecque',
        wineName: 'La Lecque',
        vintage: 2021,
        durationSeconds: 45 * 60,
      );

      expect(notifier.state, isNotNull);
      expect(notifier.state!.displayTitle, 'La Lecque 2021');
      expect(fakeNotif.liveCalls, 1);
      expect(fakeNotif.scheduledCalls, 1);
      expect(fakeNotif.lastRemainingSeconds, 2700);

      // 10 minutes plus tard, l'utilisateur a balayé la notif et revient dans l'app :
      now = now.add(const Duration(minutes: 10));
      final reloaded = ActiveAerationTimerNotifier(fakeNotif, now: () => now);
      // Laisser _load() lire SharedPreferences.
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(reloaded.state, isNotNull);
      expect(reloaded.state!.bottleId, 'b-lecque');
      expect(reloaded.state!.formattedRemaining(now: now), '35:00');

      final restored = await reloaded.restoreNotification();
      expect(restored, isTrue);
      expect(fakeNotif.liveCalls, 2);
      expect(fakeNotif.lastRemainingSeconds, 35 * 60);

      await reloaded.stop();
      expect(reloaded.state, isNull);
      expect(fakeNotif.stopCalls, 1);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ActiveAerationTimerNotifier.storageKey), isNull);
    });

    test('abandonne automatiquement un chrono périmé depuis plus de 15 minutes', () async {
      final start = DateTime(2026, 12, 14, 18, 0, 0);
      final fakeNotif = _FakeLocalNotificationService();
      final notifier = ActiveAerationTimerNotifier(fakeNotif, now: () => start);

      await notifier.start(
        bottleId: 'b-old',
        wineName: 'Château Test',
        durationSeconds: 600,
      );

      final muchLater = start.add(const Duration(hours: 2));
      final reloaded = ActiveAerationTimerNotifier(fakeNotif, now: () => muchLater);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reloaded.state, isNull);
    });
  });

  group('ActiveAerationTimerBanner & BottleAerationTimerControl', () {
    testWidgets('le bandeau persistant affiche le compte à rebours, réaffiche la notif et s\'arrête', (tester) async {
      final fakeNotif = _FakeLocalNotificationService();
      final notifier = ActiveAerationTimerNotifier(fakeNotif);
      await notifier.start(
        bottleId: 'b-1',
        wineName: 'La Lecque',
        vintage: 2021,
        durationSeconds: 45 * 60,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localNotificationServiceProvider.overrideWithValue(fakeNotif),
            activeAerationTimerProvider.overrideWith((_) => notifier),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox.expand(),
              bottomNavigationBar: ActiveAerationTimerBanner(),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('La Lecque 2021'), findsOneWidget);
      expect(find.byKey(const ValueKey('aeration-banner-restore-notif')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('aeration-banner-restore-notif')));
      await tester.pump();
      expect(fakeNotif.liveCalls, 2);

      await tester.tap(find.byKey(const ValueKey('aeration-banner-stop')));
      await tester.pump();
      expect(find.textContaining('La Lecque 2021'), findsNothing);
      expect(fakeNotif.stopCalls, 1);
    });

    testWidgets('BottleAerationTimerControl lance puis contrôle le chrono sur la fiche bouteille', (tester) async {
      final fakeNotif = _FakeLocalNotificationService();
      final notifier = ActiveAerationTimerNotifier(fakeNotif);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localNotificationServiceProvider.overrideWithValue(fakeNotif),
            activeAerationTimerProvider.overrideWith((_) => notifier),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: BottleAerationTimerControl(
                bottleId: 'b-lecque',
                wineName: 'La Lecque',
                vintage: 2021,
                carafeMinutes: 45,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('bottle-aeration-start')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bottle-aeration-start')));
      await tester.pump();

      expect(fakeNotif.liveCalls, 1);
      expect(find.byKey(const ValueKey('bottle-aeration-restore-notif')), findsOneWidget);
      expect(find.byKey(const ValueKey('bottle-aeration-stop')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('bottle-aeration-stop')));
      await tester.pump();
      expect(find.byKey(const ValueKey('bottle-aeration-start')), findsOneWidget);
    });
  });
}
