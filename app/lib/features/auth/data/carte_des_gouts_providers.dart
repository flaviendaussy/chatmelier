import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../cellar/data/favorite_wines_service.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart';
import '../domain/carte_des_gouts.dart';
import '../domain/exploration_de_la_carte.dart';
import '../domain/taste_profile.dart';
import 'corrections_de_la_carte.dart';
import 'taste_profile_service.dart';

/// Ma carte des goûts pour une famille, tirée de mon journal : mes courbes, partout où on les montre. Vide tant que mon
/// profil n'est pas lu ; sans vin goûté, elle suit mon palais.
final maCarteDesGoutsProvider = Provider.autoDispose.family<Map<String, AxeDeLaCarte>, String>((ref, famille) {
  final profils = ref.watch(tasteProfilesListProvider).valueOrNull ?? const <TasteProfile>[];
  final moi = profils.where((p) => p.isPrimary).firstOrNull;
  if (moi == null) return const {};
  return CarteDesGouts.pour(
    moi,
    famille,
    ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[],
    corrections: ref.watch(correctionsDeLaCarteProvider).valueOrNull ?? const {},
    favoris: ref.watch(favoriteWineIdsProvider),
  );
});

/// Ce que la carte des goûts propose de goûter, pour une famille : uniquement des
/// bouteilles présentes dans la cave (18/12 — jamais de vins hors cave).
final aExplorerProvider = FutureProvider.autoDispose.family<List<VinAExplorer>, String>((ref, famille) async {
  final profils = await ref.watch(tasteProfilesListProvider.future);
  final moi = profils.where((p) => p.isPrimary).firstOrNull;
  if (moi == null) return const [];
  final journal = await ref.watch(mesDegustationsProvider.future);
  final corrections = await ref.watch(correctionsDeLaCarteProvider.future);
  final carte = CarteDesGouts.pour(moi, famille, journal, corrections: corrections, favoris: ref.watch(favoriteWineIdsProvider));
  if (!carte.values.any((a) => a.vins.isNotEmpty)) return const [];
  final bouteilles = ref.watch(bottlesProvider(null)).valueOrNull ?? const [];
  final cave = [
    for (final b in bouteilles)
      if (b.quantity > 0 && b.isInCellar && b.wine != null && TasteProfile.familleDe(b.wine!.type) == famille)
        ExplorationDeLaCarte.candidat(b.wine!, enCave: true),
  ];
  if (cave.isEmpty) return const [];
  return ExplorationDeLaCarte.proposer(
    carte,
    famille: famille,
    candidats: cave,
    dejaGoutes: {for (final e in journal) if (e.wineName != null) e.wineName!},
  );
});
