import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../cellar/domain/bottle.dart';
import '../../envies/data/envies_repository.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../menu_scan/data/recent_menus_store.dart';
import '../../scan/data/historique_consultations.dart';
import '../domain/badge.dart';
import 'badge_evaluator.dart';
import 'compteur_de_scans.dart';

String? _safeCurrentCellarId(Ref ref) {
  try {
    return ref.watch(currentCellarIdProvider);
  } catch (_) {
    return null;
  }
}

/// Indique si les données nécessaires à l'évaluation (cave + journal) ont fini leur premier chargement.
/// Empêche le tracker d'initialiser ou de célébrer sur des listes encore vides au démarrage.
final badgesDonneesPretesProvider = Provider<bool>((ref) {
  final allAsync = ref.watch(bouteillesDeMesCavesProvider);
  final currentCellarId = _safeCurrentCellarId(ref);
  final bottlesAsync = currentCellarId != null ? ref.watch(bottlesProvider(currentCellarId)) : null;
  final tastingsAsync = ref.watch(mesDegustationsProvider);

  final cavePrete = allAsync.hasValue || (bottlesAsync?.hasValue ?? false);
  final journalPret = tastingsAsync.hasValue;
  return cavePrete && journalPret;
});

/// Progression complète des 64 badges pour l'utilisateur courant.
final userBadgesProgressProvider = Provider<List<BadgeProgress>>((ref) {
  final allBottles = ref.watch(bouteillesDeMesCavesProvider).valueOrNull;
  final currentCellarId = _safeCurrentCellarId(ref);
  final currentBottles = currentCellarId != null
      ? (ref.watch(bottlesProvider(currentCellarId)).valueOrNull ?? const <Bottle>[])
      : const <Bottle>[];
  final bottles = (allBottles != null && allBottles.isNotEmpty) ? allBottles : currentBottles;
  final tastings = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
  final consultations = ref.watch(historiqueConsultationsProvider).valueOrNull?.length ?? 0;
  final localScans = ref.watch(compteurDeScansProvider);
  final scannedMenus = ref.watch(recentMenusProvider).valueOrNull?.length ?? 0;
  final wishlistCount = ref.watch(enviesProvider).valueOrNull?.length ?? 0;

  return BadgeEvaluator.evaluate(
    bottles: bottles,
    tastings: tastings,
    consultationsCount: consultations,
    localScanCount: localScans,
    scannedMenusCount: scannedMenus,
    wishlistCount: wishlistCount,
  );
});

/// Les 25 familles regroupées (1 médaillon par famille, avec progression Bronze → Diamant).
final userBadgeFamiliesProvider = Provider<List<BadgeFamilyProgress>>((ref) {
  return BadgeEvaluator.groupByFamily(ref.watch(userBadgesProgressProvider));
});

/// Compteur global des paliers débloqués (ex. 12 / 64).
final unlockedBadgesCountProvider = Provider<({int unlocked, int total})>((ref) {
  final badges = ref.watch(userBadgesProgressProvider);
  final unlocked = badges.where((b) => b.isUnlocked).length;
  return (unlocked: unlocked, total: badges.length);
});
