import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../cellar/data/favorite_wines_service.dart';
import '../../journal/presentation/journal_screen.dart';
import '../domain/carte_des_gouts.dart';
import '../domain/palais.dart';
import 'corrections_de_la_carte.dart';
import 'taste_profile_service.dart';

/// La carte des goûts reportée dans le palais principal (28/10).
///
/// Les plages qui plaisent se lisent dans le journal — chaque vin goûté, sa note, sa place
/// sur l'axe. Reportées dans le profil, elles comptent dans tous les accords : le
/// pourcentage d'une carte de restaurant, la bouteille de la cave, la table des amis (le
/// palais envoyé à table les emporte). Recalculées à chaque journal relu, écrites
/// seulement si elles ont changé : une dégustation supprimée retire sa contribution.
final zonesDuPalaisSyncProvider = FutureProvider<void>((ref) async {
  final journal = await ref.watch(mesDegustationsProvider.future);
  final corrections = await ref.watch(correctionsDeLaCarteProvider.future);
  final favoris = ref.watch(favoriteWineIdsProvider);
  final service = ref.read(tasteProfileServiceProvider);
  final principal = await service.getPrimaryProfile();
  final zones = CarteDesGouts.zones(principal, journal, corrections: corrections, favoris: favoris);
  String empreinte(Map<String, Map<String, List<Plage>>> z) =>
      jsonEncode({for (final e in z.entries) e.key: PalaisDeFamille.plagesVersJson(e.value)});
  if (empreinte(zones) == empreinte(principal.zonesPalais)) return;
  await service.updateProfile(principal.copyWith(zonesPalais: zones));
  ref.invalidate(tasteProfilesListProvider);
});
