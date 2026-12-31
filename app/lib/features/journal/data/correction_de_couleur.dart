import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../cellar/domain/apogee.dart';
import '../../cellar/domain/apogee_saisie.dart';
import '../../cellar/domain/wine.dart';
import '../../offline/data/offline_storage_service.dart';
import '../../offline/domain/offline_action.dart';
import '../../offline/presentation/sync_provider.dart';
import '../domain/signaux_de_degustation.dart';
import '../domain/tasting_entry.dart';
import '../presentation/journal_screen.dart';
import 'degustation_rapide.dart';

/// Corriger la couleur d'un vin depuis sa dégustation (28/12 : « c'était un rosé, tu peux me modifier ça ? »).
///
/// Une bouteille bue a quitté la cave : la feuille qui corrige une fiche n'est plus atteignable, et le journal ne
/// proposait que de changer la note. La couleur est écrite sur la fiche du vin, dans ce que le téléphone garde du
/// journal et, si la dégustation attend encore le réseau, dans la file ; le profil figé de la dégustation et le
/// palais suivent.
class CorrectionDeCouleur {
  CorrectionDeCouleur._();

  /// Rend le vin corrigé.
  static Future<Wine> appliquer(
    ProviderContainer conteneur, {
    required TastingEntry entree,
    Wine? fiche,
    required String type,
    double? note,
  }) async {
    final avant = fiche ?? entree.enVin;
    var vin = avant.copyWith(type: type);
    final horsLigne = conteneur.read(offlineStorageServiceProvider);

    await _dansLeTelephone(horsLigne, entree.id, type);

    if (entree.wineId.isNotEmpty) {
      final fenetre = _fenetre(avant, vin);
      if (fenetre != null) {
        vin = vin.copyWith(
          drinkStart: fenetre.drinkStart,
          peakStart: fenetre.peakStart,
          peakEnd: fenetre.peakEnd,
          drinkEnd: fenetre.drinkEnd,
        );
      }
      final corriges = {...?fenetre?.overrides, ...avant.userOverrides, 'wine_type'}.toList();
      await conteneur.read(cellarRepositoryProvider).updateWine(entree.wineId, rawUpdates: {
        'wine_type': type,
        'user_overrides': corriges,
        if (fenetre != null) ...{
          'ideal_drinking_start': fenetre.drinkStart,
          'peak_drinking_start': fenetre.peakStart,
          'peak_drinking_end': fenetre.peakEnd,
          'ideal_drinking_end': fenetre.drinkEnd,
        },
        'external_links': {
          'user_overrides': corriges,
          if (fenetre != null) ...{
            Apogee.cleSource: SourceApogee.estimationStyle.cle,
            Apogee.cleConfiance: 'faible',
            Apogee.cleCalculeeLe: DateTime.now().toIso8601String().substring(0, 10),
          },
        },
      });
    }

    // Le profil du vin, figé le jour où il a été bu, l'avait été avec l'autre couleur.
    final fige = SignauxDeDegustation.snapshotVin(vin, le: entree.consumedAt);
    await conteneur.read(degustationRapideProvider).completer(entree.id, {'wine_vector_snapshot': fige});

    // Un vin à défaut n'a rien appris au palais ; sans note, il n'y a rien à rapprendre.
    if (note != null && entree.fault == null) {
      await conteneur.read(tasteProfileServiceProvider).corrigerLaCouleur(
            tastingId: entree.id,
            avant: avant,
            vin: vin,
            note: note,
            signaux: entree.sensorySignals,
          );
      conteneur.invalidate(tasteProfilesListProvider);
    }
    notifyCellarChangedIn(conteneur, conteneur.read(currentCellarIdProvider));
    conteneur.invalidate(tastingLogProvider);
    AppLogger.info('JOURNAL', 'Couleur corrigée depuis une dégustation : ${avant.type} → $type');
    return vin;
  }

  static Future<void> _dansLeTelephone(OfflineStorageService horsLigne, String id, String type) async {
    try {
      final gardee = horsLigne.getCachedTastings().where((t) => t['id']?.toString() == id).firstOrNull;
      if (gardee != null) {
        await horsLigne.mergeCachedTasting(id, {
          'wine_type': type,
          if (gardee['wines'] case final Map<dynamic, dynamic> w) 'wines': {...Map<String, dynamic>.from(w), 'wine_type': type},
        });
      }
      // Bue sans réseau : c'est la file qui créera la fiche du vin, à la bonne couleur.
      final enAttente = horsLigne
          .getQueue()
          .where((a) => a.id == id && a.type == OfflineActionType.consumeBottle && a.status == OfflineActionStatus.pending)
          .firstOrNull;
      if (enAttente != null) {
        await horsLigne.updateAction(enAttente.copyWith(data: {
          ...enAttente.data,
          'wine_type': type,
          if (enAttente.data.containsKey('type')) 'type': type,
        }));
      }
    } catch (e) {
      AppLogger.warning('JOURNAL', 'Couleur non corrigée dans la mémoire du téléphone : $e');
    }
  }

  /// La garde calculée pour l'autre couleur ne vaut plus ; celle que la personne a écrite reste.
  static ApogeeSaisie? _fenetre(Wine avant, Wine apres) {
    if (avant.vintage == null || avant.drinkEnd == null || avant.apogeeSaisie) return null;
    return ApogeeSaisie.calculer(avant: avant, apres: apres, textes: const {});
  }
}
