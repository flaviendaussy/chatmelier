import '../../features/rayon_scan/data/file_attente_photos_rayon.dart';
import '../../features/rayon_scan/data/rayons_recents_store.dart';
import '../../features/rayon_scan/data/reprise_rayon.dart';
import '../../features/scan/data/etiquettes_en_attente.dart';
import '../../features/scan/data/historique_consultations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/prise_en_main/domain/usage_de_l_app.dart';

import '../../features/auth/data/corrections_de_la_carte.dart';
import '../../features/auth/data/palais_v3_provider.dart';
import '../../features/auth/data/taste_profile_service.dart';
import '../../features/auth/data/tasting_comparisons_repository.dart';
import '../../features/auth/presentation/porte_du_nom.dart';
import '../../features/badges/data/badge_preferences.dart';
import '../../features/badges/data/compteur_de_scans.dart';
import '../../features/cellar/data/dernier_meuble_utilise.dart';
import '../../features/cellar/data/favorite_wines_service.dart';
import '../../features/envies/data/envies_repository.dart';
import '../../features/friends/data/friends_repository.dart';
import '../../features/journal/data/degustations_ignorees_store.dart';
import '../../features/journal/presentation/journal_screen.dart';
import '../../features/menu_scan/data/prix_communautaire_service.dart';
import '../../features/menu_scan/data/recent_menus_store.dart';
import '../../features/menu_scan/presentation/menu_table_consensus_sheet.dart';
import '../../features/menu_scan/data/verres_de_la_soiree_store.dart';
import '../../features/notifications/data/active_aeration_timer.dart';
import '../../features/notifications/presentation/noter_une_invitation.dart';
import '../../features/offline/presentation/sync_provider.dart';
import 'auth_provider.dart';
import 'cellar_provider.dart';
import 'copie_puis_serveur.dart';
import 'premium_provider.dart';

/// Tout ce que les écrans avaient lu pour un compte, oublié : le téléphone a changé de mains, ou
/// n'est plus à personne (`NettoyageDeSession`).
void oublierLeCompte(ProviderContainer c) {
  c.read(currentCellarIdProvider.notifier).state = null;
  // Les tables ouvertes par l'autre compte ne se rouvrent pas sous celui-ci.
  MenuTableConsensusSheet.oublierLesTablesOuvertes();
  DernierMeubleUtilise.reinitialiserMemoire();
  for (final p in <ProviderOrFamily>[
    lecturesDuServeurProvider,
    userCellarsProvider,
    bottlesProvider,
    bottleDetailProvider,
    statsBottlesProvider,
    bouteillesDeMesCavesProvider,
    cellarFurnitureProvider,
    tastingLogProvider,
    mesDegustationsProvider,
    degustationsIgnoreesANoterProvider,
    tasteProfilesListProvider,
    correctionsDeLaCarteProvider,
    tastingComparisonsRepositoryProvider,
    tastingComparisonsProvider,
    reperesBoissonsProvider,
    modelePalaisV3Provider,
    critiquesJumeauxProvider,
    enviesRepositoryProvider,
    enviesProvider,
    prixCommunautaireServiceProvider,
    favoriteWineIdsProvider,
    friendsListProvider,
    palaisDesAmisProvider,
    pendingIncomingRequestsProvider,
    pendingOutgoingRequestsProvider,
    incomingCellarRequestsProvider,
    userNotificationsProvider,
    dismissedNotificationIdsProvider,
    activeAerationTimerProvider,
    recentMenusProvider,
    // Les vins consultés au scan (05/12) : jamais ceux du compte d'avant.
    historiqueConsultationsProvider,
    etiquettesEnAttenteProvider,
    fileAttentePhotosRayonProvider,
    rayonsRecentsProvider,
    repriseRayonProvider,
    verresDeLaSoireeStoreProvider,
    verresDeLaSoireeProvider,
    invitationsNoteesProvider,
    premiumProvider,
    pendingSyncCountProvider,
    pendingResolutionWinesProvider,
    compteSansNomProvider,
    isAdminProvider,
    mesFonctionnalitesBetaProvider,
    aAccesFonctionnaliteProvider,
    accesScanRayonProvider,
    accesBoiteNoireArProvider,
    // L'usage déclaré suit le compte (sa clé passe au coffre) : relu pour le suivant (03/12).
    usageDeLAppProvider,
    badgesVisiblesProvider,
    compteurDeScansProvider,
  ]) {
    c.invalidate(p);
  }
}
