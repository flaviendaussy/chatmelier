import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/utils/langue.dart';
import '../data/active_aeration_timer.dart';

/// Bandeau compact persistant affiché dès qu'un chrono d'aération tourne (Flavien, 13/12).
///
/// Permet de retrouver immédiatement le temps restant même si la notification Android a été balayée,
/// de réafficher la notification lockscreen en un tap, d'ouvrir la fiche de la bouteille ou d'arrêter le chrono.
class ActiveAerationTimerBanner extends ConsumerStatefulWidget {
  const ActiveAerationTimerBanner({super.key});

  @override
  ConsumerState<ActiveAerationTimerBanner> createState() => _ActiveAerationTimerBannerState();
}

class _ActiveAerationTimerBannerState extends ConsumerState<ActiveAerationTimerBanner> {
  Timer? _ticker;

  void _syncTicker(ActiveAerationTimer? active) {
    if (active == null || active.isStale()) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    if (_ticker != null) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final current = ref.read(activeAerationTimerProvider);
      if (current == null || current.isStale()) {
        _ticker?.cancel();
        _ticker = null;
        if (current != null && current.isStale()) {
          unawaited(ref.read(activeAerationTimerProvider.notifier).stop());
        }
        return;
      }
      if (current.isFinished()) {
        unawaited(ref.read(activeAerationTimerProvider.notifier).notifyFinishedIfNeeded());
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(activeAerationTimerProvider);
    _syncTicker(active);
    if (active == null || active.isStale()) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final finished = active.isFinished();
    final progress = active.progress();
    const bordeaux = Color(0xFF8B1E3F);
    const or = Color(0xFFD4AF37);
    final accent = finished ? const Color(0xFF2E7D32) : const Color(0xFFD84315);

    return Material(
      color: isDark ? const Color(0xFF1F1824) : const Color(0xFFFFF8F2),
      elevation: 2,
      child: InkWell(
        onTap: active.bottleId != null
            ? () {
                HapticFeedback.selectionClick();
                context.push('/bottle/${active.bottleId}');
              }
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: (finished ? accent : or).withValues(alpha: 0.45)),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      finished ? Icons.check_circle_outline : Icons.hourglass_bottom_rounded,
                      size: 17,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${finished ? active.genre.fini : active.genre.enCours} · ${active.displayTitle}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: isDark ? Colors.white : const Color(0xFF261C24),
                          ),
                        ),
                        if (finished || active.bottleId != null)
                          Text(
                            finished ? active.genre.consigne : tr('Touchez pour ouvrir la bouteille', 'Tap to open the bottle'),
                            maxLines: finished ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white70 : Colors.black54,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: (finished ? accent : bordeaux).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      finished ? tr('Prêt', 'Ready') : active.formattedRemaining(),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: finished ? accent : (isDark ? or : bordeaux),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (!finished) ...[
                    const SizedBox(width: 2),
                    IconButton(
                      key: const ValueKey('aeration-banner-restore-notif'),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                      tooltip: tr('Rafficher la notification', 'Show notification again'),
                      icon: Icon(Icons.notifications_active_outlined, size: 19, color: isDark ? or : bordeaux),
                      onPressed: () async {
                        HapticFeedback.selectionClick();
                        final restored = await ref.read(activeAerationTimerProvider.notifier).restoreNotification();
                        if (!context.mounted) return;
                        if (restored) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(tr('Notification du chrono réaffichée', 'Timer notification restored')),
                              behavior: SnackBarBehavior.floating,
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                  IconButton(
                    key: const ValueKey('aeration-banner-stop'),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    tooltip: finished ? tr('Fermer', 'Dismiss') : tr('Arrêter le chrono', 'Stop timer'),
                    icon: Icon(Icons.close_rounded, size: 18, color: isDark ? Colors.white70 : Colors.black54),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      unawaited(ref.read(activeAerationTimerProvider.notifier).stop());
                    },
                  ),
                ],
              ),
            ),
            LinearProgressIndicator(
              value: progress,
              minHeight: 2.5,
              backgroundColor: (finished ? accent : or).withValues(alpha: 0.14),
              valueColor: AlwaysStoppedAnimation<Color>(finished ? accent : bordeaux),
            ),
          ],
        ),
      ),
    );
  }
}

/// Prévient qu'en lancer un ici arrête le minuteur d'un autre vin : l'app n'en compte qu'un à la fois.
class RemplaceLeMinuteur extends ConsumerWidget {
  final String? bottleId;
  final String wineName;
  final int? vintage;
  final Color? couleur;

  const RemplaceLeMinuteur({super.key, this.bottleId, required this.wineName, this.vintage, this.couleur});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final autre = ref.watch(activeAerationTimerProvider);
    if (autre == null || autre.isFinished() || autre.concerne(bottleId: bottleId, wineName: wineName, vintage: vintage)) {
      return const SizedBox.shrink();
    }
    final reste = (autre.remaining().inSeconds / 60).ceil();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        tr('Remplace le minuteur de {vin} (encore {duree}).', 'Replaces the timer for {vin} ({duree} left).', {'vin': autre.displayTitle, 'duree': dureeEnClair(reste)}),
        style: TextStyle(fontSize: 12, height: 1.3, color: couleur ?? Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// Contrôle d'aération intégré sur la fiche d'une bouteille (`BottleDetailScreen`).
///
/// Affiche le compte à rebours en direct si un chrono tourne pour cette bouteille (avec bouton
/// « Rafficher la notif » après un swipe accidentel et « Arrêter »), sinon permet de lancer le
/// chrono recommandé en un tap.
class BottleAerationTimerControl extends ConsumerStatefulWidget {
  final String bottleId;
  final String wineName;
  final int? vintage;
  final int carafeMinutes;

  const BottleAerationTimerControl({
    super.key,
    required this.bottleId,
    required this.wineName,
    this.vintage,
    required this.carafeMinutes,
  });

  @override
  ConsumerState<BottleAerationTimerControl> createState() => _BottleAerationTimerControlState();
}

class _BottleAerationTimerControlState extends ConsumerState<BottleAerationTimerControl> {
  Timer? _ticker;

  void _syncTicker(bool shouldTick) {
    if (!shouldTick) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    if (_ticker != null) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final current = ref.read(activeAerationTimerProvider);
      if (current == null || current.bottleId != widget.bottleId || current.isStale()) {
        _ticker?.cancel();
        _ticker = null;
        return;
      }
      if (current.isFinished()) {
        unawaited(ref.read(activeAerationTimerProvider.notifier).notifyFinishedIfNeeded());
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(activeAerationTimerProvider);
    final isForThisBottle = active != null && active.bottleId == widget.bottleId && !active.isStale();
    _syncTicker(isForThisBottle);

    if (!isForThisBottle && widget.carafeMinutes <= 0) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accentOrange = Color(0xFFD84315);
    const bordeaux = Color(0xFF8B1E3F);

    if (isForThisBottle) {
      final finished = active.isFinished();
      final color = finished ? const Color(0xFF2E7D32) : accentOrange;
      return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.18 : 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(finished ? Icons.check_circle_outline : Icons.timer_outlined, color: color, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    finished ? active.genre.fini : active.genre.enCours,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: color),
                  ),
                ),
                Text(
                  finished ? tr('Prêt', 'Ready') : active.formattedRemaining(),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: active.progress(),
                minHeight: 5,
                backgroundColor: color.withValues(alpha: 0.16),
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (!finished)
                  FilledButton.tonalIcon(
                    key: const ValueKey('bottle-aeration-restore-notif'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      backgroundColor: bordeaux.withValues(alpha: 0.14),
                      foregroundColor: isDark ? Colors.white : bordeaux,
                    ),
                    onPressed: () async {
                      HapticFeedback.selectionClick();
                      final restored = await ref.read(activeAerationTimerProvider.notifier).restoreNotification();
                      if (!context.mounted) return;
                      if (restored) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(tr('Notification du chrono réaffichée', 'Timer notification restored')),
                            behavior: SnackBarBehavior.floating,
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.notifications_active_outlined, size: 16),
                    label: Text(tr('Rafficher la notif', 'Show notification'), style: const TextStyle(fontSize: 12)),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('bottle-aeration-stop'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    side: BorderSide(color: color.withValues(alpha: 0.5)),
                    foregroundColor: color,
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    unawaited(ref.read(activeAerationTimerProvider.notifier).stop());
                  },
                  icon: Icon(finished ? Icons.check : Icons.stop_rounded, size: 16),
                  label: Text(finished ? tr('Fermer', 'Dismiss') : tr('Arrêter', 'Stop'), style: const TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilledButton.tonalIcon(
            key: const ValueKey('bottle-aeration-start'),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              backgroundColor: accentOrange.withValues(alpha: 0.14),
              foregroundColor: isDark ? const Color(0xFFFFAB91) : accentOrange,
            ),
            onPressed: () async {
              HapticFeedback.mediumImpact();
              await ref.read(activeAerationTimerProvider.notifier).start(
                    bottleId: widget.bottleId,
                    wineName: widget.wineName,
                    vintage: widget.vintage,
                    durationSeconds: widget.carafeMinutes * 60,
                  );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    tr(
                      'Chrono d\'aération ({m} min) lancé — visible dans l\'app et en notification',
                      'Aeration timer ({m} min) started — visible in-app and in notifications',
                      {'m': widget.carafeMinutes},
                    ),
                  ),
                  behavior: SnackBarBehavior.floating,
                  duration: const Duration(seconds: 3),
                ),
              );
            },
            icon: const Icon(Icons.timer_outlined, size: 16),
            label: Text(
              tr('Lancer le chrono d\'aération ({m} min)', 'Start aeration timer ({m} min)', {'m': widget.carafeMinutes}),
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
          RemplaceLeMinuteur(bottleId: widget.bottleId, wineName: widget.wineName, vintage: widget.vintage),
        ],
      ),
    );
  }
}
