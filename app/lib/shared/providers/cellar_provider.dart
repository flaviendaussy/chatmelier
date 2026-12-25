import '../../features/notifications/data/local_notification_service.dart';
import '../../features/notifications/data/planificateur_apogee.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/cellar/data/cellar_repository.dart';
import '../../features/cellar/domain/bottle.dart';
import '../../features/cellar/domain/cellar_furniture.dart';
import '../../features/offline/presentation/sync_provider.dart';
import '../../features/offline/data/offline_storage_service.dart';
import '../../features/offline/data/sync_service.dart';
import 'auth_provider.dart';
import 'copie_puis_serveur.dart';
import 'supabase_provider.dart';
import 'package:flutter/foundation.dart';
import '../../features/cellar/domain/apogee.dart';
import '../../features/cellar/domain/apogee_backfill.dart';
import '../../features/cellar/domain/elevage_backfill.dart';
import '../../features/cellar/domain/wine.dart';
import '../utils/app_logger.dart';
import '../services/cache_des_etiquettes.dart';
import '../../features/cellar/domain/wine_image_service.dart';

final cellarRepositoryProvider = Provider<CellarRepository>((ref) {
  final supabase = ref.watch(supabaseProvider);
  final offlineStorage = ref.watch(offlineStorageServiceProvider);
  return CellarRepository(supabase, offlineStorage);
});

class CurrentCellarNotifier extends StateNotifier<String?> {
  final OfflineStorageService _storage;
  StreamSubscription<(String, String)>? _cavesRecreees;

  CurrentCellarNotifier(this._storage) : super(_storage.getLastSelectedCellarId()) {
    // Une cave créée hors ligne puis recréée sur le serveur : la sélection la suit (V2.5 · Q2).
    _cavesRecreees = SyncService.cavesRecreees.listen((remplacement) {
      if (mounted && state == remplacement.$1) state = remplacement.$2;
    });
  }

  @override
  void dispose() {
    _cavesRecreees?.cancel();
    super.dispose();
  }

  @override
  set state(String? value) {
    super.state = value;
    _storage.saveLastSelectedCellarId(value);
  }

  void selectCellar(String? cellarId) {
    state = cellarId;
  }
}

final currentCellarIdProvider = StateNotifierProvider<CurrentCellarNotifier, String?>((ref) {
  final storage = ref.watch(offlineStorageServiceProvider);
  return CurrentCellarNotifier(storage);
});
final currentCellarRoleProvider = Provider<String>((ref) {
  final currentCellarId = ref.watch(currentCellarIdProvider);
  final cellars = ref.watch(userCellarsProvider).value;

  if (cellars == null || cellars.isEmpty) {
    return 'admin';
  }

  if (currentCellarId != null && currentCellarId.isNotEmpty) {
    for (final item in cellars) {
      final cMap = item['cellars'];
      final id = cMap is Map ? cMap['id']?.toString() : item['cellar_id']?.toString();
      if (id == currentCellarId) {
        final role = item['role']?.toString().toLowerCase();
        if (role != null && role.isNotEmpty) {
          return role;
        }
      }
    }
  }

  final firstRole = cellars.first['role']?.toString().toLowerCase();
  return firstRole ?? 'admin';
});

final userCellarsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  // Sans compte, rien à demander au serveur : ce que garde le téléphone.
  final moi = ref.watch(monIdentifiantProvider);
  final repo = ref.watch(cellarRepositoryProvider);
  if (moi == null) return repo.getUserCellarsWithRole();
  return copiePuisServeur(ref, cle: 'caves', copie: repo.copieDesCaves, serveur: repo.cavesDuServeur);
});

final cellarVersionProvider = StateProvider<int>((ref) => 0);

/// Helper to immediately invalidate all cellar bottles and stats across the app
void notifyCellarChanged(WidgetRef ref, [String? cellarId]) {
  ref.read(cellarVersionProvider.notifier).state++;
  if (cellarId != null) {
    ref.invalidate(bottlesProvider(cellarId));
    ref.invalidate(cellarFurnitureProvider(cellarId));
  }
  ref.invalidate(bottlesProvider(null));
  ref.invalidate(userCellarsProvider);
}

/// Même chose depuis un [ProviderContainer], pour un écran qui peut avoir été quitté
/// entre-temps : son `WidgetRef` ne sert plus, le conteneur de l'app, si.
void notifyCellarChangedIn(ProviderContainer container, [String? cellarId]) {
  container.read(cellarVersionProvider.notifier).state++;
  if (cellarId != null) {
    container.invalidate(bottlesProvider(cellarId));
    container.invalidate(cellarFurnitureProvider(cellarId));
  }
  container.invalidate(bottlesProvider(null));
  container.invalidate(userCellarsProvider);
}

final cellarFurnitureProvider = FutureProvider.family<List<CellarFurniture>, String>((ref, cellarId) async {
  ref.watch(cellarVersionProvider);
  ref.watch(monIdentifiantProvider);
  final repo = ref.watch(cellarRepositoryProvider);
  return copiePuisServeur(
    ref,
    cle: 'meubles:$cellarId',
    copie: () => repo.copieDesMeubles(cellarId),
    serveur: () => repo.meublesDuServeur(cellarId),
    aDefaut: () => const [],
  );
});

final bottlesProvider = FutureProvider.family<List<Bottle>, String?>((ref, cellarId) async {
  final bouteilles = await _chargerLesBouteilles(ref, cellarId);
  // Hors ligne, la cave doit rester complète, photos comprises (retour du 28/09) : on
  // garde d'avance celles qui ne sont pas encore sur l'appareil.
  if (!kIsWeb) {
    unawaited(CacheDesEtiquettes.precharger([
      for (final b in bouteilles) WineImageService.resolveBottleDisplayImage(b, b.wine),
    ].whereType<String>()));
  }
  return bouteilles;
});

Future<List<Bottle>> _chargerLesBouteilles(Ref ref, String? cellarId) async {
  // Automatically reload whenever cellarVersion changes
  ref.watch(cellarVersionProvider);
  // Un autre compte sur ce téléphone : une autre cave.
  ref.watch(monIdentifiantProvider);
  final repo = ref.watch(cellarRepositoryProvider);
  final cave = cellarId ?? await _caveParDefaut(ref);
  if (cave == null) return [];
  return copiePuisServeur(
    ref,
    cle: _cleDesBouteilles(cave),
    lecteur: cellarId == null ? 'par défaut' : '',
    copie: () => repo.copieDesBouteilles(cave),
    serveur: () => repo.bouteillesDuServeur(cave),
  );
}

String _cleDesBouteilles(String cave) => 'bouteilles:$cave';

/// La dernière cave ouverte, sinon la première.
Future<String?> _caveParDefaut(Ref ref) async {
  final derniere = ref.watch(offlineStorageServiceProvider).getLastSelectedCellarId();
  if (derniere != null && derniere.isNotEmpty) return derniere;
  final premiere = (await ref.watch(userCellarsProvider.future)).firstOrNull;
  final cave = premiere?['cellars'];
  return cave is Map ? cave['id']?.toString() : premiere?['cellar_id']?.toString();
}

/// La cave où ranger : celle qu'on a nommée, sinon celle qui est ouverte, sinon la première. Nulle quand il n'y en a pas.
Future<String?> caveOuRanger(WidgetRef ref, String nommee) async {
  if (nommee.isNotEmpty) return nommee;
  final ouverte = ref.read(currentCellarIdProvider);
  if (ouverte != null && ouverte.isNotEmpty) return ouverte;
  final caves = await ref.read(userCellarsProvider.future).catchError((_) => const <Map<String, dynamic>>[]);
  final premiere = caves.firstOrNull;
  final cave = premiere?['cellars'];
  final id = premiere?['cellar_id']?.toString() ?? (cave is Map ? cave['id']?.toString() : null);
  return id == null || id.isEmpty ? null : id;
}

/// Vrai si les bouteilles de la cave par défaut viennent du serveur. Réécrire une fiche d'après la
/// copie du téléphone effacerait une correction faite depuis, ailleurs.
Future<bool> _caveLueAuServeur(Ref ref) async {
  final cave = await _caveParDefaut(ref);
  return cave != null && ref.read(lecturesDuServeurProvider).dejaLue(_cleDesBouteilles(cave));
}

/// Réécrit en base les apogées que la correction juge fausses.
///
/// Déclenché au chargement de la cave, une fois par ouverture. Volontairement silencieux
/// et sans blocage : si le réseau manque ou qu'une écriture échoue, on réessaiera à la
/// prochaine ouverture. Rien dans l'affichage n'en dépend — l'app lit déjà tout à travers
/// la correction ; cette écriture sert les AUTRES lecteurs de la base (version web,
/// versions installées plus anciennes, exports, contexte du sommelier IA).
///
/// `wines` étant un catalogue partagé, une fiche corrigée pour une personne l'est pour
/// toutes celles qui scanneront le même vin.
final apogeeBackfillProvider = FutureProvider<int>((ref) async {
  final bottles = await ref.watch(bottlesProvider(null).future);
  // Le rendez-vous d'apogée de la semaine (V2.3 · D5), programmé à l'ouverture de la cave.
  unawaited(PlanificateurApogee.planifier(bottles, ref.read(localNotificationServiceProvider)));
  final vins = <String, Wine>{};
  for (final b in bottles) {
    final w = b.wine;
    // Pas un vin encore sur le téléphone (temp_) : il n'existe pas en base (05/12).
    if (w != null && w.id.isNotEmpty && !w.id.startsWith('temp_')) vins[w.id] = w;
  }
  if (vins.isEmpty || !await _caveLueAuServeur(ref)) return 0;

  final corrections = ApogeeBackfill.aCorriger(vins.values.toList());
  if (corrections.isEmpty) return 0;

  final client = ref.watch(supabaseProvider);
  var ecrites = 0;
  final repo = ref.read(cellarRepositoryProvider);
  for (final c in corrections) {
    try {
      await client.from('wines').update(c.payload).eq('id', c.wineId);
      // Une estimation locale le dit (04/12) : elle sera recalculée, ou remplacée par une vérification.
      if (c.source == SourceApogee.estimationStyle) {
        await repo.fusionnerLiensExternes(c.wineId, {
          Apogee.cleSource: SourceApogee.estimationStyle.cle,
          Apogee.cleConfiance: 'faible',
          Apogee.cleCalculeeLe: DateTime.now().toIso8601String().substring(0, 10),
          // La phrase et les sources d'une fenêtre qui n'est plus la sienne (05/12).
          Apogee.cleNote: null,
          Apogee.cleSources: null,
        });
      }
      ecrites++;
    } catch (e) {
      // Une fiche non corrigée reste affichée juste dans l'app : l'échec n'a pas de
      // conséquence visible, il sera retenté au prochain chargement.
      debugPrint('Backfill apogée ignoré pour ${c.wineId} : $e');
    }
  }
  AppLogger.info('APOGEE_BACKFILL',
      '$ecrites fenêtre(s) corrigée(s) sur ${corrections.length} détectée(s)');
  return ecrites;
});

/// Renseigne l'élevage des vins qui n'en ont pas.
///
/// Même mécanisme que la correction d'apogée, et même raison de ne pas le faire en SQL :
/// les valeurs viennent d'une table de 90 régions écrite en Dart. Beaucoup d'appellations
/// imposent une durée minimale — c'est un fait du cahier des charges, pas une estimation,
/// et `Elevage.impose` le distingue.
final elevageBackfillProvider = FutureProvider<int>((ref) async {
  final bottles = await ref.watch(bottlesProvider(null).future);
  final vins = <String, Wine>{};
  for (final b in bottles) {
    final w = b.wine;
    if (w != null && w.id.isNotEmpty) vins[w.id] = w;
  }
  if (vins.isEmpty || !await _caveLueAuServeur(ref)) return 0;

  final corrections = ElevageBackfill.aCompleter(vins.values.toList());
  if (corrections.isEmpty) return 0;

  final client = ref.watch(supabaseProvider);
  var ecrites = 0;
  for (final c in corrections) {
    try {
      await client.from('wines').update(c.payload).eq('id', c.wineId);
      ecrites++;
    } catch (e) {
      debugPrint('Backfill élevage ignoré pour ${c.wineId} : $e');
    }
  }
  AppLogger.info('ELEVAGE_BACKFILL',
      '$ecrites élevage(s) renseigné(s) sur ${corrections.length} détecté(s)');
  return ecrites;
});

final bottleDetailProvider = FutureProvider.family<Bottle, String>((ref, id) async {
  ref.watch(cellarVersionProvider);
  ref.watch(monIdentifiantProvider);
  return ref.watch(cellarRepositoryProvider).getBottleById(id);
});

/// Les bouteilles de toutes les caves de la personne, une fois chacune.
final bouteillesDeMesCavesProvider = FutureProvider<List<Bottle>>((ref) async {
  final ids = <String>{
    for (final c in await ref.watch(userCellarsProvider.future))
      if ('${(c['cellars'] is Map ? c['cellars']['id'] : null) ?? c['cellar_id'] ?? ''}' case final id when id.isNotEmpty) id,
  };
  final parId = <String, Bottle>{};
  for (final id in ids) {
    for (final b in await ref.watch(bottlesProvider(id).future)) {
      parId[b.id] = b;
    }
  }
  return parId.values.toList();
});

/// Provider to select a specific cellar or 'overall' (all cellars aggregated) for Statistics
final statsSelectedCellarIdProvider = StateProvider<String?>((ref) => 'overall');

final statsBottlesProvider = FutureProvider<List<Bottle>>((ref) async {
  ref.watch(cellarVersionProvider);
  ref.watch(monIdentifiantProvider);
  final selected = ref.watch(statsSelectedCellarIdProvider);

  // If a specific cellar is selected (and not 'overall')
  if (selected != null && selected != 'overall') {
    return ref.watch(bottlesProvider(selected).future);
  }

  // Overall: aggregate bottles from ALL cellars belonging to the user
  final cellars = await ref.watch(userCellarsProvider.future);
  if (cellars.isEmpty) {
    final currentCellarId = ref.watch(currentCellarIdProvider);
    if (currentCellarId != null) {
      return ref.watch(bottlesProvider(currentCellarId).future);
    }
    return [];
  }

  final Set<String> loadedCellarIds = {};
  final List<Bottle> allBottles = [];
  for (final item in cellars) {
    final cMap = item['cellars'] as Map<String, dynamic>?;
    final id = (cMap != null && cMap['id'] != null)
        ? cMap['id'].toString()
        : item['cellar_id']?.toString();
    if (id != null && id.isNotEmpty && !loadedCellarIds.contains(id)) {
      loadedCellarIds.add(id);
      final bottles = await ref.watch(bottlesProvider(id).future);
      allBottles.addAll(bottles);
    }
  }

  // Deduplicate bottles by id if present in multiple cellar memberships
  final Map<String, Bottle> uniqueBottles = {};
  for (final b in allBottles) {
    uniqueBottles[b.id] = b;
  }
  return uniqueBottles.values.toList();
});