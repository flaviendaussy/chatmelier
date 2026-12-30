import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../config/navigator_keys.dart';
import '../../journal/presentation/widgets/perfect_tasting_dab_dialog.dart';
import '../domain/badge.dart';
import '../presentation/badge_unlock_celebration_dialog.dart';
import 'badge_preferences.dart';
import 'badges_provider.dart';

/// Suit les badges déjà vus sur ce téléphone (clés isolées par compte dans `NettoyageDeSession`)
/// et déclenche la célébration animée dès qu'un nouveau palier se débloque.
///
/// - Au tout premier passage (données chargées), les badges déjà acquis sont marqués vus en
///   silence pour ne pas submerger un utilisateur existant de fenêtres au lancement.
/// - Si l'utilisateur a choisi « Ne plus voir les badges », les nouveaux paliers restent marqués
///   vus en silence sans jamais l'interrompre.
abstract final class BadgeUnlockTracker {
  static const cleVus = 'chatmelier_seen_badge_ids';
  static const cleInitialise = 'chatmelier_badge_tracker_initialized';

  static bool _enCours = false;

  /// À brancher dans la coque (`AdaptiveAppShell.build`) comme `NettoyageDesAversions.ecouter`.
  static void ecouter(BuildContext context, WidgetRef ref) {
    ref.listen<bool>(badgesDonneesPretesProvider, (_, pretes) {
      if (pretes) unawaited(_verifier(context, ref));
    });
    ref.listen<List<BadgeProgress>>(userBadgesProgressProvider, (_, __) {
      if (ref.read(badgesDonneesPretesProvider)) {
        unawaited(_verifier(context, ref));
      }
    });
  }

  static Future<List<BadgeProgress>> verifierEtCelebrer(
    BuildContext context,
    WidgetRef ref, {
    bool celebrer = true,
  }) async {
    if (_enCours) return const [];
    _enCours = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final all = ref.read(userBadgesProgressProvider);
      final unlocked = [for (final b in all) if (b.isUnlocked) b];

      final isInit = prefs.getBool(cleInitialise) ?? false;
      final seen = (prefs.getStringList(cleVus) ?? const <String>[]).toSet();

      if (!isInit) {
        await prefs.setStringList(cleVus, [for (final b in unlocked) b.badge.id]);
        await prefs.setBool(cleInitialise, true);
        return const [];
      }

      final nouveaux = [for (final b in unlocked) if (!seen.contains(b.badge.id)) b];
      if (nouveaux.isEmpty) return const [];

      // Marquer immédiatement tous les nouveaux comme vus pour éviter les doublons.
      seen.addAll(nouveaux.map((b) => b.badge.id));
      await prefs.setStringList(cleVus, seen.toList());

      final visibles = ref.read(badgesVisiblesProvider) && await BadgePreferences.sontVisibles();
      if (!visibles || !celebrer) return nouveaux;

      // Si une dégustation parfaite (100 % d'acuité) vient de lancer le dab du Chatmelier,
      // attendre sa fermeture pour ne pas superposer les deux célébrations.
      await PerfectTastingDabDialog.attendreFinSiEnCours();

      // Mettre en avant le palier le plus élevé (Diamant > Or > Argent > Bronze).
      nouveaux.sort((a, b) => b.badge.tier.index.compareTo(a.badge.tier.index));
      final principal = nouveaux.first;
      final dialogContext = rootNavigatorKey.currentContext ?? (context.mounted ? context : null);
      if (dialogContext != null && dialogContext.mounted) {
        await BadgeUnlockCelebrationDialog.show(
          dialogContext,
          principal,
          extraUnlockedCount: nouveaux.length - 1,
        );
      }
      return nouveaux;
    } finally {
      _enCours = false;
    }
  }

  static Future<void> _verifier(BuildContext context, WidgetRef ref) =>
      verifierEtCelebrer(context, ref);

  static Future<void> reinitialiser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(cleVus);
    await prefs.remove(cleInitialise);
  }
}
