import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../shared/utils/langue.dart';
import '../../../config/router.dart';
import '../../../shared/utils/app_logger.dart';
import '../../journal/presentation/tasting_questionnaire_sheet.dart';
import '../../notifications/data/local_notification_service.dart';
import '../../notifications/data/notification_preferences_service.dart';
import '../../notifications/domain/notification_anti_spam_policy.dart';

/// A pending post-tasting notification stored in SharedPreferences.
///
/// Depuis le 05/12, une relance peut viser une dégustation déjà écrite au journal (« Déguster », noter plus
/// tard) plutôt qu'une bouteille sortie : elle porte alors [tastingId] et se range sous cette clé. Le JSON
/// d'avant (bouteille seule) se relit tel quel.
class PendingTastingNotification {
  /// La bouteille sortie ; vide pour une dégustation retenue hors de la cave.
  final String bottleId;
  final String wineName;
  final int? vintage;
  final String? producer;
  final String? region;
  final String? wineType;
  final DateTime scheduledAt; // When to show the notification
  final DateTime checkedOutAt; // When the bottle was checked out

  /// La dégustation déjà au journal, à compléter (05/12).
  final String? tastingId;
  final String? wineId;
  final List<String> wineGrapes;

  /// Bue hors de la cave : « Vous avez goûté … » plutôt que « Vous avez sorti … ».
  final bool isExternal;
  final String? locationName;

  PendingTastingNotification({
    required this.bottleId,
    required this.wineName,
    this.vintage,
    this.producer,
    this.region,
    this.wineType,
    required this.scheduledAt,
    required this.checkedOutAt,
    this.tastingId,
    this.wineId,
    this.wineGrapes = const [],
    this.isExternal = false,
    this.locationName,
  });

  /// La clé de la relance : la dégustation quand il y en a une, sinon la bouteille.
  String get cle => (tastingId ?? '').isNotEmpty ? tastingId! : bottleId;

  /// Cette relance concerne-t-elle [id] (une dégustation ou une bouteille) ?
  bool vise(String id) => id.isNotEmpty && (cle == id || bottleId == id || tastingId == id);

  Map<String, dynamic> toJson() => {
    'bottleId': bottleId,
    'wineName': wineName,
    'vintage': vintage,
    'producer': producer,
    'region': region,
    'wineType': wineType,
    'scheduledAt': scheduledAt.toIso8601String(),
    'checkedOutAt': checkedOutAt.toIso8601String(),
    if (tastingId != null) 'tastingId': tastingId,
    if (wineId != null) 'wineId': wineId,
    if (wineGrapes.isNotEmpty) 'wineGrapes': wineGrapes,
    if (isExternal) 'isExternal': true,
    if (locationName != null) 'locationName': locationName,
  };

  factory PendingTastingNotification.fromJson(Map<String, dynamic> json) =>
      PendingTastingNotification(
        bottleId: json['bottleId'] as String? ?? '',
        wineName: json['wineName'] as String,
        vintage: (json['vintage'] as num?)?.toInt() ?? int.tryParse(json['vintage']?.toString() ?? ''),
        producer: json['producer'] as String?,
        region: json['region'] as String?,
        wineType: json['wineType'] as String?,
        scheduledAt: DateTime.parse(json['scheduledAt'] as String),
        checkedOutAt: DateTime.parse(json['checkedOutAt'] as String),
        tastingId: json['tastingId'] as String?,
        wineId: json['wineId'] as String?,
        wineGrapes: [for (final g in (json['wineGrapes'] as List? ?? const [])) '$g'],
        isExternal: json['isExternal'] == true,
        locationName: json['locationName'] as String?,
      );

  PendingTastingNotification reportee(DateTime nouvelle) => PendingTastingNotification(
        bottleId: bottleId,
        wineName: wineName,
        vintage: vintage,
        producer: producer,
        region: region,
        wineType: wineType,
        scheduledAt: nouvelle,
        checkedOutAt: checkedOutAt,
        tastingId: tastingId,
        wineId: wineId,
        wineGrapes: wineGrapes,
        isExternal: isExternal,
        locationName: locationName,
      );

  bool get isDue => DateTime.now().isAfter(scheduledAt);
}

/// Manages scheduling and displaying post-tasting feedback notifications.
///
/// When a bottle is checked out, a notification is scheduled for 1 hour after
/// the estimated tasting time. The notification prompts the user to rate and
/// comment on the wine. Snooze options allow deferring by +1h, +2h, or "ce soir" (9 PM).
class PostTastingNotificationService {
  static const _storageKey = 'pending_tasting_notifications';

  final LocalNotificationService? localNotifications;

  Timer? _checkTimer;
  BuildContext? _appContext;

  PostTastingNotificationService({this.localNotifications});

  /// Initialize the service with the app's root context. Call once at app startup.
  void init(BuildContext context) {
    _appContext = context;
    _startPeriodicCheck();
  }

  void dispose() {
    _checkTimer?.cancel();
  }

  /// Schedule a notification after checkout for a given bottle,
  /// applying quiet hours adjustment and dinner session batching protections.
  Future<void> schedulePostCheckout({
    required String bottleId,
    required String wineName,
    int? vintage,
    String? producer,
    String? region,
    String? wineType,
    Duration delayAfterCheckout = const Duration(hours: 1),
    String? tastingId,
    String? wineId,
    List<String> wineGrapes = const [],
    bool isExternal = false,
    String? locationName,
  }) async {
    final now = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final notifPrefsService = NotificationPreferencesService(prefs);
    final userPrefs = notifPrefsService.loadPreferences();

    // Compute effective scheduled time taking quiet hours into account
    final effectiveScheduledAt = NotificationAntiSpamPolicy.computeScheduledTime(
      from: now,
      baseDelay: delayAfterCheckout,
      quietHoursEnabled: userPrefs.quietHoursEnabled,
    );

    final notification = PendingTastingNotification(
      bottleId: bottleId,
      wineName: wineName,
      vintage: vintage,
      producer: producer,
      region: region,
      wineType: wineType,
      scheduledAt: effectiveScheduledAt,
      checkedOutAt: now,
      tastingId: tastingId,
      wineId: wineId,
      wineGrapes: wineGrapes,
      isExternal: isExternal,
      locationName: locationName,
    );

    final existing = _loadAll(prefs);
    // Don't duplicate for same bottle (or the same tasting)
    existing.removeWhere((n) => n.cle == notification.cle);
    existing.add(notification);
    await _saveAll(prefs, existing);

    // Schedule system on-device notification with anti-spam / session batching
    if (userPrefs.postTastingEnabled && localNotifications != null) {
      try {
        final recentNotifications = existing.where((n) {
          final diff = now.difference(n.checkedOutAt).abs();
          return diff <= NotificationAntiSpamPolicy.sessionBatchingWindow;
        }).toList();

        final effectiveDelay = effectiveScheduledAt.isAfter(now)
            ? effectiveScheduledAt.difference(now)
            : const Duration(minutes: 1);

        if (userPrefs.batchMultipleTastingsEnabled && recentNotifications.length > 1) {
          // Cancel previous single bottle reminders to avoid repetitive alerts
          for (final prev in recentNotifications) {
            final prevId = prev.cle.hashCode.abs() % 100000;
            await localNotifications!.cancelReminder(prevId);
          }

          final wineNames = recentNotifications.map((n) {
            final v = n.vintage != null ? ' ${n.vintage}' : '';
            return '${n.wineName}$v';
          }).toList();

          await localNotifications!.scheduleNotification(
            id: 77777,
            title: NotificationAntiSpamPolicy.buildConsolidatedTitle(recentNotifications.length),
            body: NotificationAntiSpamPolicy.buildConsolidatedBody(wineNames),
            delay: effectiveDelay,
            channelId: NotificationChannels.tastingsId,
            channelName: NotificationChannels.tastingsName,
            payload: 'batch_tasting_reminder',
          );
          AppLogger.info('NOTIF_SPAM', 'Batched ${recentNotifications.length} tastings into a single reminder (delay: ${effectiveDelay.inMinutes}m)');
        } else {
          // Single bottle reminder
          await localNotifications!.scheduleTastingReminder(
            bottleId: notification.cle,
            wineName: wineName,
            vintage: vintage,
            delay: effectiveDelay,
            deguste: isExternal,
          );
        }
      } catch (e) {
        AppLogger.warning('NOTIFICATION', 'Could not schedule local notification: $e');
      }
    }
  }

  /// Computes the next 11:00 AM target time (today if before 10h, or tomorrow 11h).
  static DateTime computeNextMorningTarget({DateTime? now}) {
    final current = now ?? DateTime.now();
    if (current.hour < 10) {
      return DateTime(current.year, current.month, current.day, 11, 0);
    }
    return DateTime(current.year, current.month, current.day + 1, 11, 0);
  }

  /// Schedule a notification for next morning at 11:00 AM (for the "Déboucher maintenant, noter plus tard 🌙" flow).
  Future<DateTime> scheduleNextMorning({
    required String bottleId,
    required String wineName,
    int? vintage,
    String? producer,
    String? region,
    String? wineType,
  }) async {
    final now = DateTime.now();
    final target = computeNextMorningTarget(now: now);
    final delay = target.difference(now);

    await schedulePostCheckout(
      bottleId: bottleId,
      wineName: wineName,
      vintage: vintage,
      producer: producer,
      region: region,
      wineType: wineType,
      delayAfterCheckout: delay > const Duration(minutes: 5) ? delay : const Duration(hours: 14),
    );

    return target;
  }

  /// Schedule a notification for an explicit target DateTime (e.g. from the reminder time picker)
  Future<DateTime> scheduleAtCustomTime({
    required String bottleId,
    required String wineName,
    int? vintage,
    String? producer,
    String? region,
    String? wineType,
    required DateTime targetTime,
  }) async {
    final now = DateTime.now();
    final delay = targetTime.difference(now);
    final effectiveDelay = delay > const Duration(minutes: 1) ? delay : const Duration(minutes: 15);

    await schedulePostCheckout(
      bottleId: bottleId,
      wineName: wineName,
      vintage: vintage,
      producer: producer,
      region: region,
      wineType: wineType,
      delayAfterCheckout: effectiveDelay,
    );

    return targetTime;
  }

  /// La relance d'une dégustation déjà au journal, retenue pour être notée plus tard (05/12, « Déguster ») :
  /// à l'heure choisie, sous la clé de la dégustation.
  Future<DateTime> scheduleForTasting({
    required String tastingId,
    required String wineName,
    required DateTime targetTime,
    String? wineId,
    int? vintage,
    String? producer,
    String? region,
    String? wineType,
    List<String> wineGrapes = const [],
    bool isExternal = true,
    String? locationName,
  }) async {
    final delay = targetTime.difference(DateTime.now());
    await schedulePostCheckout(
      bottleId: '',
      tastingId: tastingId,
      wineId: wineId,
      wineName: wineName,
      vintage: vintage,
      producer: producer,
      region: region,
      wineType: wineType,
      wineGrapes: wineGrapes,
      isExternal: isExternal,
      locationName: locationName,
      delayAfterCheckout: delay > const Duration(minutes: 1) ? delay : const Duration(minutes: 15),
    );
    // L'heure effective (les heures calmes peuvent la repousser), pour la dire juste.
    final prevue = (await getPending()).where((n) => n.tastingId == tastingId).map((n) => n.scheduledAt).firstOrNull;
    return prevue ?? targetTime;
  }

  /// Snooze a notification by a given duration, respecting quiet hours.
  Future<void> snooze(String bottleId, Duration duration) async {
    final prefs = await SharedPreferences.getInstance();
    final notifPrefsService = NotificationPreferencesService(prefs);
    final userPrefs = notifPrefsService.loadPreferences();

    final all = _loadAll(prefs);
    final idx = all.indexWhere((n) => n.vise(bottleId));
    if (idx >= 0) {
      final old = all[idx];
      final now = DateTime.now();
      final targetDate = NotificationAntiSpamPolicy.computeScheduledTime(
        from: now,
        baseDelay: duration,
        quietHoursEnabled: userPrefs.quietHoursEnabled,
      );

      all[idx] = old.reportee(targetDate);
      await _saveAll(prefs, all);

      // Reschedule system notification
      if (localNotifications != null && userPrefs.postTastingEnabled) {
        final effectiveDuration = targetDate.isAfter(now)
            ? targetDate.difference(now)
            : const Duration(minutes: 1);

        await localNotifications!.scheduleTastingReminder(
          bottleId: old.cle,
          wineName: old.wineName,
          vintage: old.vintage,
          delay: effectiveDuration,
          deguste: old.isExternal,
        );
      }
    }
  }

  /// Snooze until tonight at 9 PM (or tomorrow 9 PM if already past 9 PM).
  Future<void> snoozeToCeSoir(String bottleId) async {
    final now = DateTime.now();
    var tonight = DateTime(now.year, now.month, now.day, 21, 0);
    if (now.isAfter(tonight)) {
      tonight = tonight.add(const Duration(days: 1));
    }
    final duration = tonight.difference(now);
    await snooze(bottleId, duration);
  }

  /// Dismiss / remove a notification permanently (after user gives feedback). [bottleId] peut être
  /// l'identifiant d'une dégustation (05/12) : noter ou supprimer une dégustation éteint sa relance.
  Future<void> dismiss(String bottleId) async {
    if (bottleId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final all = _loadAll(prefs);
    final cles = {bottleId, for (final n in all) if (n.vise(bottleId)) n.cle};
    all.removeWhere((n) => n.vise(bottleId));
    await _saveAll(prefs, all);

    // Cancel system notification
    if (localNotifications != null) {
      for (final c in cles) {
        await localNotifications!.cancelReminder(c.hashCode.abs() % 100000);
      }
      // Le rappel groupé de la soirée (77777) n'a plus lieu d'être pour une seule relance : il s'éteint, et la
      // dernière, si elle reste à venir, sonne seule (05/12).
      if (all.length <= 1) {
        await localNotifications!.cancelReminder(77777);
        final reste = all.firstOrNull;
        if (reste != null && reste.scheduledAt.isAfter(DateTime.now())) {
          try {
            await localNotifications!.scheduleTastingReminder(
              bottleId: reste.cle,
              wineName: reste.wineName,
              vintage: reste.vintage,
              delay: reste.scheduledAt.difference(DateTime.now()),
              deguste: reste.isExternal,
            );
          } catch (e) {
            AppLogger.warning('NOTIFICATION', 'Relance restante non reprogrammée : $e');
          }
        }
      }
    }
  }

  /// Check for due notifications and show a dialog if any are ready.
  Future<void> checkAndShow() async {
    final ctx = rootNavigatorKey.currentContext ?? _appContext;
    if (ctx == null || !ctx.mounted || Navigator.maybeOf(ctx) == null) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final all = _loadAll(prefs);
      final due = all.where((n) => n.isDue).toList();

      for (final notification in due) {
        final currentCtx = rootNavigatorKey.currentContext ?? _appContext;
        if (currentCtx == null || !currentCtx.mounted || Navigator.maybeOf(currentCtx) == null) return;
        await _showNotificationDialog(currentCtx, notification);
      }
    } catch (e) {
      AppLogger.warning('NOTIFICATION', 'Error checking post tasting notifications: $e');
    }
  }

  /// Get all pending notifications (for debugging or display).
  Future<List<PendingTastingNotification>> getPending() async {
    final prefs = await SharedPreferences.getInstance();
    return _loadAll(prefs);
  }

  // — Private helpers —

  void _startPeriodicCheck() {
    _checkTimer?.cancel();
    // Check every 2 minutes for due notifications
    _checkTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      checkAndShow();
    });
    // Also check immediately on init
    Future.delayed(const Duration(seconds: 5), () => checkAndShow());
  }

  List<PendingTastingNotification> _loadAll(SharedPreferences prefs) {
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => PendingTastingNotification.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveAll(SharedPreferences prefs, List<PendingTastingNotification> notifications) async {
    // Purge sur `scheduledAt` et non sur `checkedOutAt`.
    //
    // La purge visait l'accumulation : une relance qu'on n'a jamais ouverte doit finir par
    // disparaître. Mais la mesurer depuis la SORTIE de la bouteille effaçait tout report
    // de plus de 48 h AVANT qu'il ne sonne — la relance était enregistrée, puis oubliée,
    // sans que rien ne le signale. Une échéance qui n'est pas encore arrivée n'est pas
    // périmée : c'est celle qui a sonné il y a deux jours qui l'est.
    final cutoff = DateTime.now().subtract(const Duration(hours: 48));
    notifications.removeWhere((n) => n.scheduledAt.isBefore(cutoff));
    await prefs.setString(_storageKey, jsonEncode(notifications.map((n) => n.toJson()).toList()));
  }

  Future<void> _showNotificationDialog(BuildContext context, PendingTastingNotification notification) async {
    if (!context.mounted || Navigator.maybeOf(context) == null) return;

    final vintageStr = notification.vintage != null ? ' ${notification.vintage}' : '';
    final producerStr = notification.producer != null && notification.producer!.isNotEmpty
        ? ' — ${notification.producer}'
        : '';
    final vin = '${notification.wineName}$vintageStr$producerStr';
    final depuis = _formatTimeSince(notification.checkedOutAt);
    // Une dégustation retenue hors de la cave : « goûté » ; une bouteille sortie : « sorti » (05/12).
    final (avant, apres) = notification.isExternal
        ? (
            tr('Vous avez goûté ', 'You tasted '),
            tr(' il y a {d}. ', ' {d} ago. ', {'d': depuis}),
          )
        : (
            tr('Vous avez sorti ', 'You opened '),
            tr(' il y a {d}. ', ' {d} ago. ', {'d': depuis}),
          );

    try {
      final result = await showDialog<String>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Text('🍷', style: TextStyle(fontSize: 24)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr('Alors, cette dégustation ?', 'So, how was it?'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.grey, size: 22),
                tooltip: tr('Annuler', 'Cancel'),
                onPressed: () => Navigator.of(ctx).pop('dismiss'),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RichText(
                text: TextSpan(
                  style: Theme.of(ctx).textTheme.bodyMedium,
                  children: [
                    TextSpan(text: avant),
                    TextSpan(text: vin, style: const TextStyle(fontWeight: FontWeight.bold)),
                    TextSpan(text: apres),
                    TextSpan(
                      text: tr('Prenez 30 secondes pour noter vos impressions afin d\'affiner votre profil de goût !',
                          'Take 30 seconds to rate it and refine your taste profile!'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.auto_awesome, size: 16, color: Color(0xFFD4AF37)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr('Vos réponses permettent à l\'IA de mieux recommander vos prochaines bouteilles.',
                            'Your answers help the AI recommend your next bottles better.'),
                        style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('dismiss'),
              child: Text(tr('Ignorer', 'Ignore'), style: const TextStyle(color: Colors.grey)),
            ),
            PopupMenuButton<String>(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text(tr('Plus tard', 'Later'), style: TextStyle(color: Colors.grey.shade600)),
              ),
              onSelected: (val) => Navigator.of(ctx).pop(val),
              itemBuilder: (popCtx) => [
                PopupMenuItem(
                  value: 'snooze_1h',
                  child: Row(children: [
                    const Icon(Icons.timer_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text(tr('Dans 1 heure', 'In 1 hour')),
                  ]),
                ),
                PopupMenuItem(
                  value: 'snooze_2h',
                  child: Row(children: [
                    const Icon(Icons.timer_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text(tr('Dans 2 heures', 'In 2 hours')),
                  ]),
                ),
                PopupMenuItem(
                  value: 'snooze_tonight',
                  child: Row(children: [
                    const Icon(Icons.nightlight_round, size: 18),
                    const SizedBox(width: 8),
                    Text(tr('Ce soir à 21h', 'Tonight at 9 pm')),
                  ]),
                ),
              ],
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF8B1E3F),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => Navigator.of(ctx).pop('feedback'),
              icon: const Icon(Icons.rate_review_outlined, size: 18),
              label: Text(tr('Donner mon avis', 'Give my opinion'), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );

      if (result == null || result == 'dismiss') {
        await dismiss(notification.cle);
        return;
      }

      switch (result) {
        case 'snooze_1h':
          await snooze(notification.cle, const Duration(hours: 1));
        case 'snooze_2h':
          await snooze(notification.cle, const Duration(hours: 2));
        case 'snooze_tonight':
          await snoozeToCeSoir(notification.cle);
        case 'feedback':
          await dismiss(notification.cle);
          final targetCtx = rootNavigatorKey.currentContext ?? context;
          if (targetCtx.mounted && Navigator.maybeOf(targetCtx) != null) {
            // La dégustation déjà au journal se complète (05/12) : sans son identifiant, le questionnaire en
            // écrivait une seconde.
            TastingQuestionnaireSheet.show(
              targetCtx,
              wineName: notification.wineName,
              vintage: notification.vintage,
              producer: notification.producer,
              region: notification.region,
              wineType: notification.wineType,
              wineId: notification.wineId,
              wineGrapes: notification.wineGrapes.isEmpty ? null : notification.wineGrapes,
              tastingLogId: notification.tastingId,
              lieu: notification.locationName,
              dejaAuJournal: notification.tastingId != null,
            );
          }
      }
    } catch (e) {
      AppLogger.warning('NOTIFICATION', 'Could not show post tasting dialog: $e');
    }
  }

  String _formatTimeSince(DateTime since) {
    final diff = DateTime.now().difference(since);
    if (diff.inHours < 1) return '${diff.inMinutes} min';
    if (diff.inHours < 24) return '${diff.inHours}h';
    return diff.inDays > 1 ? tr('{n} jours', '{n} days', {'n': diff.inDays}) : tr('{n} jour', '{n} day', {'n': diff.inDays});
  }
}

/// Riverpod provider for the PostTastingNotificationService singleton.
final Provider<PostTastingNotificationService> postTastingNotificationProvider =
    Provider<PostTastingNotificationService>((ref) {
  final localNotifs = ref.watch(localNotificationServiceProvider);
  final service = PostTastingNotificationService(localNotifications: localNotifs);
  ref.onDispose(() => service.dispose());
  return service;
});
