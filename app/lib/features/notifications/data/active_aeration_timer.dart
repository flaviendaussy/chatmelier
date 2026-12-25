import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../sommelier/domain/wine_thermal_engine.dart';
import 'local_notification_service.dart';

/// Ce que le minuteur attend (24/12) : l'air, le froid, ou la chaleur de la pièce.
enum GenreDeMinuteur {
  aeration,
  refrigerateur,
  seau,
  piece;

  /// Le début d'une ligne : « Au réfrigérateur · Bandol 2019 ».
  String get enCours => switch (this) {
        aeration => tr('Aération', 'Aeration'),
        refrigerateur => tr('Au réfrigérateur', 'In the fridge'),
        seau => tr('Au seau à glace', 'In the ice bucket'),
        piece => tr('Se réchauffe', 'Warming up'),
      };

  /// La même ligne, le temps écoulé.
  String get fini => switch (this) {
        aeration => tr('Prêt à servir', 'Ready to serve'),
        refrigerateur || seau => tr('À sortir du froid', 'Take it out of the cold'),
        piece => tr('À bonne température', 'At the right temperature'),
      };

  /// Ce que dit l'alerte de fin.
  String get consigne => switch (this) {
        aeration => tr('L\'aération recommandée est terminée : le vin s\'est ouvert.', 'Aeration done: the wine has opened up.'),
        refrigerateur => tr('Sortez la bouteille du réfrigérateur : elle est à la bonne température.', 'Take the bottle out of the fridge: it is at the right temperature.'),
        seau => tr('Sortez la bouteille du seau : elle est à la bonne température.', 'Take the bottle out of the bucket: it is at the right temperature.'),
        piece => tr('La bouteille est à la bonne température pour être servie.', 'The bottle is at the right temperature to serve.'),
      };

  static GenreDeMinuteur depuis(Object? nom) => values.where((g) => g.name == nom).firstOrNull ?? aeration;
}

/// État persistant du minuteur en cours sur cet appareil (Flavien, 13/12).
///
/// Avant cela, seule la notification Android portait le compte à rebours : la balayer faisait
/// disparaître le minuteur sans aucun moyen de le retrouver ni de réafficher la notification.
///
/// Un seul minuteur pour toute l'app (24/12). La feuille de température avait le sien, perdu dès qu'on la fermait ou
/// que le téléphone s'endormait : « pourquoi le minuteur a recommencé ? ».
class ActiveAerationTimer {
  final String? bottleId;
  final String wineName;
  final int? vintage;
  final int startedAtMs;
  final int targetTimestampMs;
  final int totalSeconds;
  final GenreDeMinuteur genre;

  /// D'où part la bouteille et ce qui l'entoure, en degrés ; nuls pour une aération.
  final double? depart;
  final double? milieu;

  const ActiveAerationTimer({
    this.bottleId,
    required this.wineName,
    this.vintage,
    required this.startedAtMs,
    required this.targetTimestampMs,
    required this.totalSeconds,
    this.genre = GenreDeMinuteur.aeration,
    this.depart,
    this.milieu,
  });

  /// Ce minuteur est-il celui de ce vin ? Par la bouteille, sinon par le nom et le millésime.
  bool concerne({String? bottleId, String? wineName, int? vintage}) => this.bottleId != null && bottleId != null
      ? this.bottleId == bottleId
      : this.wineName == wineName && this.vintage == vintage;

  /// La température où la bouteille en est, estimée.
  double? temperature({DateTime? now}) {
    if (depart == null || milieu == null) return null;
    final fin = targetTimestampMs - (now ?? DateTime.now()).millisecondsSinceEpoch;
    final minutes = (targetTimestampMs - startedAtMs - (fin > 0 ? fin : 0)) / 60000;
    return WineThermalEngine.temperatureApres(
        depart: depart!, milieu: milieu!, minutes: minutes, seau: genre == GenreDeMinuteur.seau);
  }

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
        if (genre != GenreDeMinuteur.aeration) 'genre': genre.name,
        if (depart != null) 'depart': depart,
        if (milieu != null) 'milieu': milieu,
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
      genre: GenreDeMinuteur.depuis(json['genre']),
      depart: (json['depart'] as num?)?.toDouble(),
      milieu: (json['milieu'] as num?)?.toDouble(),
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
    GenreDeMinuteur genre = GenreDeMinuteur.aeration,
    double? depart,
    double? milieu,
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
      genre: genre,
      depart: depart,
      milieu: milieu,
    );
    _finishedNotifSent = false;
    state = timer;
    await _persist(timer);
    await _notifications.showLiveAerationNotification(
      wineName: wineName,
      vintage: vintage,
      remainingSeconds: safeSeconds,
      bottleId: bottleId,
      genre: genre,
    );
    await _notifications.scheduleAerationFinishedNotification(
      wineName: wineName,
      vintage: vintage,
      delay: Duration(seconds: safeSeconds),
      bottleId: bottleId,
      genre: genre,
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
      genre: current.genre,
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
      genre: current.genre,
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
