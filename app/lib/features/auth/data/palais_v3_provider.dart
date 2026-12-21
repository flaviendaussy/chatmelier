import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/wine.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart';
import '../domain/v3/bradley_terry.dart';
import '../domain/v3/cold_start_v3.dart';
import '../domain/v3/critique_jumeau.dart';
import '../domain/v3/modele_palais_v3.dart';
import 'taste_profile_service.dart';
import 'tasting_comparisons_repository.dart';

/// Comparaisons relatives (Bradley-Terry, préféré de soirée, choix) de l'utilisateur courant.
/// Dépend de `monIdentifiantProvider` pour ne jamais fuiter entre deux comptes sur le même appareil.
final tastingComparisonsProvider = FutureProvider<List<ComparaisonV3>>((ref) {
  ref.watch(monIdentifiantProvider);
  return ref.watch(tastingComparisonsRepositoryProvider).lister();
});

/// Repères boissons débutant (bornés à m = 1.5, s'effacent automatiquement à 3 dégustations).
/// Lu en priorité depuis `TasteProfile.reperesBoissons` (synchronisé via `PalaisDistant`),
/// avec repli sur `SharedPreferences` par utilisateur.
final reperesBoissonsProvider = FutureProvider<ReperesBoissons?>((ref) async {
  ref.watch(monIdentifiantProvider);
  final profils = ref.watch(tasteProfilesListProvider).valueOrNull;
  final principal = profils?.where((p) => p.isPrimary).firstOrNull;
  if (principal?.reperesBoissons != null && principal!.reperesBoissons!.estRenseigne) {
    return principal.reperesBoissons;
  }
  return ref.watch(tastingComparisonsRepositoryProvider).lireReperesBoissons();
});

/// Modèle scientifique **Palais V3** de l'utilisateur courant, recalculé réactivement dès que
/// le journal, le profil, l'ensemble de ses caves ou les comparaisons changent (coût < 1 ms).
///
/// Retourne `null` tant que le palais ne dispose d'aucun signal exploitable.
final modelePalaisV3Provider = Provider<ModelePalaisV3?>((ref) {
  final monId = ref.watch(monIdentifiantProvider);
  final profils = ref.watch(tasteProfilesListProvider).valueOrNull;
  final moi = profils?.where((p) => p.isPrimary).firstOrNull;
  final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
  final comparaisons = ref.watch(tastingComparisonsProvider).valueOrNull ?? const <ComparaisonV3>[];
  // Multi-caves + filtrage strict par `ownerId == monId` (évite la contamination en cave partagée).
  final bouteilles = ref.watch(bouteillesDeMesCavesProvider).valueOrNull ?? const <Bottle>[];
  final reperes = ref.watch(reperesBoissonsProvider).valueOrNull ?? moi?.reperesBoissons;
  final critiques = ref.watch(critiquesJumeauxProvider);

  final modele = ModelePalaisV3.entrainer(
    profil: moi,
    journal: journal,
    comparaisons: comparaisons,
    bouteillesCave: bouteilles,
    reperesBoissons: reperes,
    critiquesJumeaux: critiques,
    ownerId: monId,
  );
  return modele.estRenseigne ? modele : null;
});

/// Affinités de l'utilisateur avec les critiques œnologiques (corrélation de Spearman,
/// actif dès ≥ 5 vins notés en commun avec un critique).
final critiquesJumeauxProvider = Provider<List<AffiniteCritique>>((ref) {
  ref.watch(monIdentifiantProvider);
  final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
  if (journal.length < 5) return const [];
  final bouteilles = ref.watch(bouteillesDeMesCavesProvider).valueOrNull ?? const <Bottle>[];

  final vinsParId = <String, Wine>{};
  for (final b in bouteilles) {
    final w = b.wine;
    if (w != null && w.criticScores.isNotEmpty) {
      vinsParId[w.id] = w;
    }
  }
  // Inclure aussi les dégustations externes dont le vin porte des notes critiques (`wines(*)`).
  for (final e in journal) {
    if (!vinsParId.containsKey(e.wineId) && e.criticScores.isNotEmpty) {
      vinsParId[e.wineId] = e.enVin;
    }
  }
  if (vinsParId.isEmpty) return const [];

  return CritiqueJumeau.analyser(journal: journal, vinsParId: vinsParId);
});
