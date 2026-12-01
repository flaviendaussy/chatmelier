import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../cellar/data/favorite_wines_service.dart';
import '../../journal/presentation/journal_screen.dart';
import '../domain/carte_des_gouts.dart';
import '../domain/exploration_de_la_carte.dart';
import '../domain/taste_profile.dart';
import 'corrections_de_la_carte.dart';
import 'taste_profile_service.dart';

/// Les vins connus d'une famille, placés sur les axes : deux mille estimations, hors de
/// l'écran, une fois par famille et par session.
final _vinsConnusPlacesProvider = FutureProvider.family<List<VinCandidat>, String>((ref, famille) {
  ref.keepAlive();
  return compute(ExplorationDeLaCarte.vinsConnusPlaces, famille);
});

/// Ce que la carte des goûts propose de goûter, pour une famille (28/10) : des bouteilles
/// de la cave d'abord, puis des vins connus.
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
  final connus = await ref.watch(_vinsConnusPlacesProvider(famille).future);
  return ExplorationDeLaCarte.proposer(
    carte,
    famille: famille,
    candidats: [...cave, ...connus],
    dejaGoutes: {for (final e in journal) if (e.wineName != null) e.wineName!},
  );
});
