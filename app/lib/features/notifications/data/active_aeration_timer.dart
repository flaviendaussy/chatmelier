import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/utils/app_logger.dart';
import 'local_notification_service.dart';

/// État persistant d'un chrono d'aération en cours sur cet appareil (Flavien, 13/12).
///
/// Avant cela, seule la notification Android portait le compte à rebours : la balayer faisait
/// disparaître le minuteur sans aucun moyen de le retrouver ni de réafficher la notification.
class ActiveAerationTimer {
  final String? bottleId;
  final String wineName;
  final int? vintage;
  final int startedAtMs;
  final int targetTimestampMs;
  final int totalSeconds;

  const ActiveAerationTimer({
    this.bottleId,
    required this.wineName,
    this.vintage,
    required this.startedAtMs,
    required this.targetTimestampMs,
    required this.totalSeconds,
  });

  /// Nom lisible du vin avec son millésime éventuel.
  String get displayTitle => vintage != null ? '$wineName $vintage' : wineName;

  /// Temps restant avant la fin de l'aération (jamais négatif).
  Duration remaining({DateTime? now}) {
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final diff = targetTimestampMs - nowMs;
    return diff > 0 ? Duration(milliseconds: diff) : Duration.zero;
  }

  /// Vrai quand le compte à rebours est arrivé à terme.
  bool isFinished({DateTime? now}) => remaining(now: now) == Duration.zero;

  /// Un chrono terminé reste visible 15 minutes dans l'app (« Prêt à servir »), puis s'efface seul.
  bool isStale({DateTime? now}) {
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return nowMs - targetTimestampMs > const Duration(minutes: 15).inMilliseconds;
  }

  /// Avancement entre 0.0 et 1.0.
  double progress({DateTime? now}) {
    if (totalSeconds <= 0) return 1.0;
    final remSec = remaining(now: now).inMilliseconds / 1000.0;
    return ((totalSeconds - remSec) / totalSeconds).clamp(0.0, 1.0);
  }

  /// Affichage tabulaire `HH:MM:SS` ou `MM:SS`.
  String formattedRemaining({DateTime? now}) {
    final rem = remaining(now: now);
    final totalSec = rem.inSeconds;
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    String pad(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '${pad(h)}:${pad(m)}:${pad(s)}' : '${pad(m)}:${pad(s)}';
  }

  Map<String, dynamic> toJson() => {
        'bottle_id': bottleId,
        'wine_name': wineName,
        'vintage': vintage,
        'started_at_ms': startedAtMs,
        'target_timestamp_ms': targetTimestampMs,
        'total_seconds': totalSeconds,
      };

  static ActiveAerationTimer? fromJson(Map<String, dynamic> json) {
    final wineName = (json['wine_name'] as String?)?.trim();
    final targetMs = json['target_timestamp_ms'];
    final totalSec = json['total_seconds'];
    if (wineName == null || wineName.isEmpty || targetMs is! num || totalSec is! num) return null;
    final startedMs = json['started_at_ms'] is num ? (json['started_at_ms'] as num).toInt() : targetMs.toInt() - totalSec.toInt() * 1000;
    return ActiveAerationTimer(
      bottleId: (json['bottle_id'] as String?)?.trim().isEmpty == true ? null : json['bottle_id'] as String?,
      wineName: wineName,
      vintage: json['vintage'] is num ? (json['vintage'] as num).toInt() : null,
      startedAtMs: startedMs,
      targetTimestampMs: targetMs.toInt(),
      totalSeconds: totalSec.toInt(),
    );
  }
}

/// Persistance locale + synchronisation avec [LocalNotificationService] pour le chrono d'aération.
class ActiveAerationTimerNotifier extends StateNotifier<ActiveAerationTimer?> {
  static const String storageKey = 'chatmelier_active_aeration_timer_v1';

  final LocalNotificationService Function() _getNotifications;
  final DateTime Function() _now;
  bool _finishedNotifSent = false;

  ActiveAerationTimerNotifier(
    LocalNotificationService notifications, {
    DateTime Function()? now,
  }) : this.lazy(() => notifications, now: now);

  /// Variante paresseuse : lire `activeAerationTimerProvider` (ex. dans le bandeau de l'app)
  /// n'initialise pas `FlutterLocalNotificationsPlugin` tant qu'aucun chrono n'est manipulé.
  ActiveAerationTimerNotifier.lazy(
    this._getNotifications, {
    DateTime Function()? now,
  })  : _now = now ?? DateTime.now,
        super(null) {
    unawaited(_load());
  }

  LocalNotificationService get _notifications => _getNotifications();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final timer = ActiveAerationTimer.fromJson(decoded);
      if (timer == null || timer.isStale(now: _now())) {
        await prefs.remove(storageKey);
        return;
      }
      if (mounted) {
        _finishedNotifSent = timer.isFinished(now: _now());
        state = timer;
      }
    } catch (e) {
      AppLogger.debug('AERATION_TIMER', 'Lecture locale impossible : $e');
    }
  }

  Future<void> _persist(ActiveAerationTimer? timer) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (timer == null) {
        await prefs.remove(storageKey);
      } else {
        await prefs.setString(storageKey, jsonEncode(timer.toJson()));
      }
    } catch (e) {
      AppLogger.debug('AERATION_TIMER', 'Écriture locale impossible : $e');
    }
  }

  /// Démarre (ou remplace) le chrono d'aération, le persiste localement, affiche la notification
  /// en direct et programme l'alerte de fin (qui sonnera même si la notification en direct est balayée).
  Future<void> start({
    String? bottleId,
    required String wineName,
    int? vintage,
    required int durationSeconds,
  }) async {
    final safeSeconds = durationSeconds < 1 ? 1 : durationSeconds;
    final nowMs = _now().millisecondsSinceEpoch;
    final timer = ActiveAerationTimer(
      bottleId: bottleId,
      wineName: wineName,
      vintage: vintage,
      startedAtMs: nowMs,
      targetTimestampMs: nowMs + safeSeconds * 1000,
      totalSeconds: safeSeconds,
    );
    _finishedNotifSent = false;
    state = timer;
    await _persist(timer);
    await _notifications.showLiveAerationNotification(
      wineName: wineName,
      vintage: vintage,
      remainingSeconds: safeSeconds,
      bottleId: bottleId,
    );
    await _notifications.scheduleAerationFinishedNotification(
      wineName: wineName,
      vintage: vintage,
      delay: Duration(seconds: safeSeconds),
      bottleId: bottleId,
    );
  }

  /// Réaffiche la notification de chrono en direct avec le temps restant exact (après un swipe accidentel).
  Future<bool> restoreNotification() async {
    final current = state;
    if (current == null) return false;
    final remSec = current.remaining(now: _now()).inSeconds;
    if (remSec <= 0) return false;
    await _notifications.showLiveAerationNotification(
      wineName: current.wineName,
      vintage: current.vintage,
      remainingSeconds: remSec,
      bottleId: current.bottleId,
    );
    return true;
  }

  /// Déclenche une seule fois la notification de fin quand le compte à rebours atteint 00:00 dans l'app.
  Future<void> notifyFinishedIfNeeded() async {
    final current = state;
    if (current == null || _finishedNotifSent) return;
    if (!current.isFinished(now: _now())) return;
    _finishedNotifSent = true;
    await _notifications.showAerationFinishedNotification(
      wineName: current.wineName,
      vintage: current.vintage,
    );
  }

  /// Arrête le chrono, efface la persistance locale et annule les notifications en direct et programmée.
  Future<void> stop() async {
    _finishedNotifSent = false;
    state = null;
    await _persist(null);
    await _notifications.stopLiveAerationNotification();
  }
}

final activeAerationTimerProvider = StateNotifierProvider<ActiveAerationTimerNotifier, ActiveAerationTimer?>((ref) {
  return ActiveAerationTimerNotifier.lazy(() => ref.read(localNotificationServiceProvider));
});
