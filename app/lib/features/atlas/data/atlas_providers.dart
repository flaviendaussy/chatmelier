import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../journal/presentation/journal_screen.dart';
import '../domain/atlas_aggregator.dart';
import '../domain/atlas_models.dart';
import 'atlas_geometries.dart';

/// Géométries vectorielles pré-chargées une fois pour toute la session.
final atlasGeometriesProvider = FutureProvider<AtlasGeometries>((ref) {
  ref.keepAlive();
  return AtlasGeometries.charger();
});

/// Filtre optionnel par couleur de vin (`null` = tous, `'red'`, `'white'`, `'rose'`, `'sparkling'`, `'sweet'`).
final atlasCouleurFiltreProvider = StateProvider<String?>((ref) => null);

/// Filtre optionnel par note minimale sur 10 (`null` = tous, `8.0`, `9.0`).
final atlasNoteMinProvider = StateProvider<double?>((ref) => null);

/// Ambiance visuelle choisie pour la mappemonde (`auto` suit le thème clair/sombre de l'app).
final atlasAmbianceProvider = StateProvider<AtlasAmbiance>((ref) => AtlasAmbiance.auto);

/// État agrégé réactif de « Mon Atlas » combinant cave + journal de dégustation + géométries.
final atlasSnapshotProvider = Provider<AsyncValue<AtlasSnapshot>>((ref) {
  final geomAsync = ref.watch(atlasGeometriesProvider);
  final bottlesAsync = ref.watch(bottlesProvider(null));
  final tastingsAsync = ref.watch(mesDegustationsProvider);
  final filtreCouleur = ref.watch(atlasCouleurFiltreProvider);
  final noteMin = ref.watch(atlasNoteMinProvider);

  return geomAsync.when(
    loading: () => const AsyncValue.loading(),
    error: AsyncValue.error,
    data: (geom) {
      final bottles = bottlesAsync.valueOrNull ?? const [];
      final tastings = tastingsAsync.valueOrNull ?? const [];
      return AsyncValue.data(
        AtlasAggregator.construire(
          bottles: bottles,
          tastings: tastings,
          paysGeoms: geom.pays,
          aopEuGeoms: geom.aopEu,
          filtreCouleur: filtreCouleur,
          noteMin: noteMin,
        ),
      );
    },
  );
});
