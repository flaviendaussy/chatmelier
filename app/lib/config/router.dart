import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../shared/providers/auth_provider.dart';

import '../features/feedback/domain/fil_d_ariane.dart';
import '../shared/widgets/page_introuvable.dart';
import '../features/admin/presentation/admin_dashboard_screen.dart';
import '../features/auth/domain/retour_du_lien.dart';
import '../features/auth/presentation/login_screen.dart';
import 'garde_des_routes.dart';
import '../features/auth/presentation/register_screen.dart';
import '../features/auth/presentation/profile_screen.dart';
import '../features/cellar/presentation/cellar_screen.dart';
import '../features/cellar/presentation/bottle_detail_screen.dart';
import '../features/cellar/presentation/cellar_sharing_screen.dart';
import '../features/prise_en_main/presentation/demonstration_apogee.dart';
import '../features/cellar/presentation/pending_invites_screen.dart';
import '../features/cellar/data/invitation_en_attente.dart';
import '../features/offline/presentation/sync_provider.dart';
import '../features/cellar/presentation/excel_import_screen.dart';
import '../features/cellar/presentation/vivino_import_screen.dart';
import '../features/cellar/domain/bottle.dart';
import '../features/scan/presentation/scan_screen.dart';
import '../features/scan/presentation/scan_rafale_screen.dart';
import '../features/scan/presentation/review_screen.dart';
import '../features/scan/presentation/consultation_vin_screen.dart';
import '../features/scan/presentation/degustation_differee_screen.dart';
import '../features/scan/domain/mode_de_scan.dart';
import '../features/scan/domain/scan_result.dart';
import '../features/checkout/presentation/checkout_screen.dart';
import '../features/checkout/presentation/match_confirm_screen.dart';
import '../features/checkout/presentation/consumption_review_screen.dart';
import '../features/chat/domain/sujet_de_chat.dart';
import '../features/chat/presentation/chat_screen.dart';
import '../features/journal/presentation/journal_screen.dart';
import '../features/stats/presentation/stats_screen.dart';
import '../features/auth/presentation/ai_cost_estimator_screen.dart';
import '../features/friends/presentation/friends_screen.dart';
import '../features/menu_scan/domain/menu_wine.dart';
import '../features/menu_scan/presentation/menu_photo_capture_screen.dart';
import '../features/menu_scan/presentation/enriched_menu_screen.dart';
import '../features/menu_scan/presentation/menu_table_consensus_guest_screen.dart';
import '../features/rayon_scan/data/rayon_scan_service.dart';
import '../features/rayon_scan/domain/rayon_scanne.dart';
import '../features/rayon_scan/presentation/rayon_augmente_screen.dart';
import '../features/rayon_scan/presentation/rayon_capture_screen.dart';
import '../shared/widgets/adaptive_app_shell.dart';
import '../shared/providers/supabase_provider.dart';

export 'navigator_keys.dart';
import 'navigator_keys.dart';
import '../features/ce_soir/presentation/ce_soir_screen.dart';
import '../features/atlas/presentation/atlas_screen.dart';
import '../features/recherche/presentation/recherche_de_vin_screen.dart';
import '../features/sharing/presentation/vin_partage_screen.dart';

/// Extrait en toute sécurité une carte clé/valeur depuis `GoRouterState.extra`.
/// Après restauration d'état iOS/Android ou passage par le navigateur, `extra` peut revenir
/// en `Map<Object?, Object?>` au lieu de `Map<String, dynamic>`.
@visibleForTesting
Map<String, dynamic> carteDepuisExtra(Object? valeur) {
  if (valeur is Map) {
    return {for (final e in valeur.entries) '${e.key}': e.value};
  }
  return const <String, dynamic>{};
}

/// Extrait en toute sécurité des octets d'image depuis `GoRouterState.extra`.
/// Après restauration d'état par GoRouter (plantage iOS du 12/12 : écran gris après dégustation),
/// un `Uint8List` sérialisé en JSON revient sous forme de `List<dynamic>` d'entiers.
@visibleForTesting
Uint8List? octetsDepuisExtra(Object? valeur) {
  if (valeur is Uint8List) return valeur;
  if (valeur is List) {
    final octets = <int>[];
    for (final e in valeur) {
      if (e is! int || e < 0 || e > 255) return null;
      octets.add(e);
    }
    return Uint8List.fromList(octets);
  }
  return null;
}

/// Extrait en toute sécurité une `Bottle` depuis `GoRouterState.extra` (instance ou JSON restauré).
@visibleForTesting
Bottle? bouteilleDepuisExtra(Object? valeur) {
  if (valeur is Bottle) return valeur;
  if (valeur is Map) {
    try {
      return Bottle.fromJson(carteDepuisExtra(valeur));
    } catch (_) {
      return null;
    }
  }
  return null;
}

/// Extrait en toute sécurité un `ScanResult` depuis `GoRouterState.extra` (instance ou JSON restauré).
@visibleForTesting
ScanResult? scanResultDepuisExtra(Object? valeur) {
  if (valeur is ScanResult) return valeur;
  if (valeur is Map) {
    try {
      return ScanResult.fromJson(carteDepuisExtra(valeur));
    } catch (_) {
      return null;
    }
  }
  return null;
}

/// Extrait en toute sécurité une liste de chaînes depuis `GoRouterState.extra` (`List<String>` ou `List<dynamic>`).
@visibleForTesting
List<String> textesDepuisExtra(Object? valeur) {
  if (valeur is List<String>) return valeur;
  if (valeur is List) return [for (final e in valeur) if (e is String) e];
  return const [];
}

class GoRouterRefreshStream extends ChangeNotifier {
  GoRouterRefreshStream(Stream<dynamic> stream) {
    notifyListeners();
    _subscription = stream.asBroadcastStream().listen(
          (dynamic _) => notifyListeners(),
          // Un lien refusé arrive comme une erreur : sans ceci, elle remontait jusqu'au journal
          // des plantages. Ce qu'il faut en dire l'est ailleurs (`lienSansEffet`).
          onError: (Object _) => notifyListeners(),
        );
  }

  late final StreamSubscription<dynamic> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final supabase = ref.watch(supabaseProvider);

  var sessionVue = false;

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/login',
    // Le fil d'Ariane des retours (16/10) : les feuilles et dialogues ouverts.
    observers: [FilDAriane.racine],
    // Une adresse qui n'existe pas (ou plus : un ancien lien « /blind… », 03/12) : une page qui le dit,
    // et qui ramène à l'accueil — plus l'écran d'erreur brut de go_router.
    errorBuilder: (context, state) => const PageIntrouvable(),
    refreshListenable: Listenable.merge([GoRouterRefreshStream(supabase.auth.onAuthStateChange), lienSansEffet]),
    redirect: (context, state) {
      final session = supabase.auth.currentSession;

      // UNE SESSION ANONYME N'EST PAS UN COMPTE.
      //
      // Le garde testait `session != null`. Depuis que rejoindre une table ouvre un
      // compte anonyme, ce test devenait vrai pour un invité de passage — avec deux
      // conséquences, l'une gênante et l'autre bloquante :
      //
      //   · il était déposé dans la cave, un écran qui suppose un compte, où la création
      //     de cave lui est désormais refusée par la RLS (migration 039) : il aurait vu
      //     des échecs sans explication ;
      //   · `isLoggedIn && isAuthRoute → '/'` l'empêchait d'atteindre /login et /register.
      //     Il se retrouvait enfermé dans un compte anonyme, sans aucun chemin visible
      //     pour s'inscrire — exactement la conversion qu'on venait de construire.
      //
      // Un anonyme est donc traité comme un visiteur : les parcours invités lui sont
      // ouverts, le reste demande un vrai compte. Ce n'est pas une restriction ajoutée,
      // c'est l'état antérieur préservé.
      //
      // Depuis le 07/10 (V2.4 · R2), l'app installée exige un vrai compte dès la première
      // ouverture ; seule la page web garde ses parcours invités sans compte.
      final estAnonyme = session?.user.isAnonymous ?? false;
      final isLoggedIn = session != null && !estAnonyme;
      if (isLoggedIn) sessionVue = true;
      if (kIsWeb &&
          GardeDesRoutes.attendreLaSession(Uri.base,
              connecte: isLoggedIn, dejaVue: sessionVue, sansEffet: lienSansEffet.value != null)) {
        // Allow Supabase auth to process incoming tokens without wiping URL
        return null;
      }

      // Une invitation par lien ouverte avant la connexion (V2.5 · Q3) : on y revient une fois,
      // puis elle s'efface.
      String? invitation;
      if (isLoggedIn) {
        try {
          invitation = InvitationEnAttente.lire(ref.read(sharedPreferencesInstanceProvider));
        } catch (_) {
          invitation = null;
        }
      }
      final cible = GardeDesRoutes.redirection(
        web: kIsWeb,
        connecte: isLoggedIn,
        chemin: state.matchedLocation,
        emplacement: state.uri.toString(),
        suite: state.uri.queryParameters['suite'],
        invitationEnAttente: invitation,
      );
      if (invitation != null && (cible == '/invite/$invitation' || state.matchedLocation.startsWith('/invite/'))) {
        try {
          unawaited(InvitationEnAttente.effacer(ref.read(sharedPreferencesInstanceProvider)));
        } catch (_) {}
      }
      return cible;
    },
    routes: [
      // Auth routes
      GoRoute(
        path: '/login',
        builder: (context, state) => LoginScreen(suite: GardeDesRoutes.suiteSure(state.uri.queryParameters['suite'])),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => RegisterScreen(suite: GardeDesRoutes.suiteSure(state.uri.queryParameters['suite'])),
      ),

      // Deep link for invite codes
      GoRoute(
        path: '/invite/:code',
        // Le code du lien d'invitation (V2.5 · Q3) : la route le jetait.
        builder: (context, state) => PendingInvitesScreen(code: state.pathParameters['code']),
      ),

      // La bataille à l'aveugle, les badges et la carte à gratter ont été supprimés le 03/12 : un ancien
      // lien (« /blind… ») tombe sur la page « introuvable », qui ramène à l'accueil.

      // Le lien d'un vin partagé par un ami : https://chatmelier.github.io/vin/?d=PAYLOAD
      // Ouvre la fiche dans l'app (ou la webapp) pour enregistrer le vin en 1 tap dans sa liste d'envies.
      GoRoute(
        path: '/vin',
        builder: (context, state) => VinPartageScreen(
          donneesBrutes: state.uri.queryParameters['d'],
          enregistrerAuto: state.uri.queryParameters['auto'] == '1',
        ),
      ),

      // Le lien d'une table (QR, partage) : https://chatmelier.github.io/table/?t=CODE. Sur le
      // web, c'est la page invité légère ; ouvert dans l'app installée (#25), l'écran invité
      // de l'app, avec le palais de son compte.
      GoRoute(
        path: '/table',
        builder: (context, state) => MenuTableConsensusGuestScreen(codeTable: state.uri.queryParameters['t']),
      ),

      // Table Consensus routes (public access for guests via QR code on web or app)
      GoRoute(
        path: '/table-consensus',
        builder: (context, state) {
          final sessionId = state.uri.queryParameters['session'] ?? state.uri.queryParameters['s'];
          final data = state.uri.queryParameters['data'] ?? state.uri.queryParameters['d'];
          return MenuTableConsensusGuestScreen(
            initialSessionId: sessionId,
            initialData: data,
            codeTable: state.uri.queryParameters['table'],
          );
        },
      ),
      GoRoute(
        path: '/menu-match',
        builder: (context, state) {
          final sessionId = state.uri.queryParameters['session'] ?? state.uri.queryParameters['s'];
          final data = state.uri.queryParameters['data'] ?? state.uri.queryParameters['d'];
          return MenuTableConsensusGuestScreen(
            initialSessionId: sessionId,
            initialData: data,
            codeTable: state.uri.queryParameters['table'],
          );
        },
      ),

      // Public Restaurant Menu Scan routes (no account required)
      GoRoute(
        path: '/scan/menu',
        builder: (context, state) => const MenuPhotoCaptureScreen(),
      ),
      GoRoute(
        path: '/scan/menu/result',
        builder: (context, state) {
          // `extra` n'est pas toujours une ScannedMenu : restauré après que le système a
          // tué l'app, ou rejoué par le navigateur, il revient sérialisé en Map — d'où le
          // plantage du 18/09 (« _Map<String, dynamic> is not a subtype of ScannedMenu »).
          final extra = state.extra;
          if (extra is ScannedMenu) return EnrichedMenuScreen(menu: extra);
          if (extra is Map) {
            try {
              return EnrichedMenuScreen(menu: ScannedMenu.fromJson(carteDepuisExtra(extra)));
            } catch (_) {
              return const DerniereCarteOuScan();
            }
          }
          return const DerniereCarteOuScan();
        },
      ),

      // Scan d'un rayon de supermarché / caviste (V1/V2/V3 — réservé aux essais internes admin)
      GoRoute(
        path: '/scan/rayon',
        builder: (context, state) => const _GardeAdminRayon(enfant: RayonCaptureScreen()),
      ),
      GoRoute(
        path: '/scan/rayon/result',
        builder: (context, state) {
          final extra = state.extra;
          Widget ecran;
          if (extra is RayonScanne) {
            ecran = RayonAugmenteScreen(rayon: extra);
          } else if (extra is ({RayonScanne rayon, Stream<EvenementFluxRayon>? flux})) {
            ecran = RayonAugmenteScreen(rayon: extra.rayon, fluxEnCours: extra.flux);
          } else if (extra is ({RayonScanne rayon, Stream<EvenementFluxRayon>? flux, bool horsLigne})) {
            ecran = RayonAugmenteScreen(
              rayon: extra.rayon,
              fluxEnCours: extra.flux,
              initialHorsLigne: extra.horsLigne,
            );
          } else if (extra is Map) {
            try {
              ecran = RayonAugmenteScreen(rayon: RayonScanne.fromJson(carteDepuisExtra(extra)));
            } catch (_) {
              ecran = const DernierRayonOuScan();
            }
          } else {
            ecran = const DernierRayonOuScan();
          }
          return _GardeAdminRayon(enfant: ecran);
        },
      ),

      // Main app shell with adaptive responsive navigation (Mobile / Tablet / Desktop)
      ShellRoute(
        navigatorKey: shellNavigatorKey,
        observers: [FilDAriane.coquille],
        builder: (context, state, child) {
          return AdaptiveAppShell(child: child);
        },
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: CellarScreen(),
            ),
          ),
          GoRoute(
            path: '/ce-soir',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: CeSoirScreen(),
            ),
          ),
          GoRoute(
            path: '/journal',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: JournalScreen(),
            ),
          ),
          GoRoute(
            path: '/history',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: JournalScreen(),
            ),
          ),
          GoRoute(
            path: '/historique',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: JournalScreen(),
            ),
          ),
          GoRoute(
            path: '/stats',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: StatsScreen(),
            ),
          ),
          GoRoute(
            path: '/profile',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: ProfileScreen(),
            ),
          ),
        ],
      ),

      // Le sommelier (le chat) n'a plus d'onglet : un bouton l'ouvre de partout, en plein
      // écran par-dessus l'onglet en cours (V2.3 · E1). Une question peut l'accompagner :
      // jusqu'ici elle était transmise puis ignorée (« demander au sommelier » depuis les
      // accords inversés ou la pédagogie ouvrait un chat vide).
      GoRoute(
        path: '/chat',
        builder: (context, state) => ChatScreen(
          // La fiche d'une bouteille ouvre la conversation de son vin (V2.5 · F4) : ses
          // paramètres étaient jusqu'ici ignorés, et le chat général s'ouvrait.
          sujet: SujetDeChat.depuisLAdresse(state.uri.queryParameters),
          questionInitiale: state.extra is String ? state.extra as String : null,
        ),
      ),

      // Full-screen routes (outside shell)
      // « Me montrer » de l'apogée, sur une cave de démonstration (V2.5 · E6).
      GoRoute(
        path: '/demo/apogee',
        builder: (context, state) => const DemonstrationApogee(),
      ),
      GoRoute(
        path: '/cellar/import-excel',
        builder: (context, state) {
          final cellarId = state.uri.queryParameters['cellarId'] ?? '';
          return ExcelImportScreen(cellarId: cellarId);
        },
      ),
      GoRoute(
        path: '/cellar-import-excel',
        builder: (context, state) {
          final cellarId = state.uri.queryParameters['cellarId'] ?? '';
          return ExcelImportScreen(cellarId: cellarId);
        },
      ),
      GoRoute(
        path: '/cellar/import-vivino',
        builder: (context, state) {
          final cellarId = state.uri.queryParameters['cellarId'] ?? '';
          return VivinoImportScreen(cellarId: cellarId);
        },
      ),
      GoRoute(
        path: '/bottle/:id',
        redirect: (context, state) {
          final rawId = state.pathParameters['id']?.replaceAll(' ', '').trim() ?? '';
          return '/cellar/bottle/$rawId';
        },
      ),
      GoRoute(
        path: '/cellar/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']?.replaceAll(' ', '').trim() ?? '';
          return BottleDetailScreen(id: id);
        },
      ),
      GoRoute(
        path: '/cellar/bottle/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']?.replaceAll(' ', '').trim() ?? '';
          return BottleDetailScreen(id: id);
        },
      ),
      GoRoute(
        path: '/scan',
        // `?mode=consulter|deguster` (05/12) : sans mode, le scan d'avant (ajouter à la cave).
        builder: (context, state) => ScanScreen(modeInitial: ModeDeScan.depuis(state.uri.queryParameters['mode'])),
      ),
      GoRoute(
        path: '/scan/consulter',
        builder: (context, state) {
          final m = carteDepuisExtra(state.extra);
          return ConsultationVinScreen(
            imagePath: m['path'] is String ? m['path'] as String : '',
            imageBytes: octetsDepuisExtra(m['bytes']),
            depuisLeScan: m['depuisLeScan'] == true,
            initialScanResult: scanResultDepuisExtra(m['scanResult']),
            depuisLaRecherche: m['recherche'] == true,
          );
        },
      ),
      GoRoute(
        path: '/scan/deguster',
        builder: (context, state) {
          final m = carteDepuisExtra(state.extra);
          return DegustationDiffereeScreen(
            imagePath: m['path'] is String ? m['path'] as String : '',
            imageBytes: octetsDepuisExtra(m['bytes']),
            depuisLeScan: m['depuisLeScan'] == true,
            initialScanResult: scanResultDepuisExtra(m['scanResult']),
          );
        },
      ),
      GoRoute(
        path: '/scan/rafale',
        builder: (context, state) => const ScanRafaleScreen(),
      ),
      GoRoute(
        path: '/review',
        builder: (context, state) {
          if (state.extra is Map) {
            final map = carteDepuisExtra(state.extra);
            return ReviewScreen(
              imagePath: map['path'] is String ? map['path'] as String : '',
              imageBytes: octetsDepuisExtra(map['bytes']),
              prefillBottle: bouteilleDepuisExtra(map['prefillBottle']),
              depuisLeScan: map['depuisLeScan'] == true,
              // Une fiche déjà lue (« Consulter » → « Ajouter à ma cave », 05/12) : pas de nouvelle lecture.
              initialScanResult: scanResultDepuisExtra(map['initialScanResult']),
            );
          }
          return ReviewScreen(
            imagePath: state.extra is String ? state.extra! as String : '',
          );
        },
      ),
      GoRoute(
        path: '/checkout',
        builder: (context, state) => CheckoutScreen(
          bottleId: state.uri.queryParameters['bottleId'],
          // Les convives d'une table « Choisir ensemble » : des prénoms, jamais dans l'adresse.
          convives: textesDepuisExtra(state.extra),
        ),
      ),
      GoRoute(
        path: '/checkout/confirm',
        builder: (context, state) => const MatchConfirmScreen(),
      ),
      GoRoute(
        path: '/checkout/review',
        builder: (context, state) => const ConsumptionReviewScreen(),
      ),
      GoRoute(
        path: '/sharing/:cellarId',
        builder: (context, state) => CellarSharingScreen(
          cellarId: state.pathParameters['cellarId']!,
          cellarName: state.uri.queryParameters['name'] ?? 'Cellar',
        ),
      ),
      GoRoute(
        path: '/invites',
        builder: (context, state) => const PendingInvitesScreen(),
      ),
      GoRoute(
        path: '/ai-costs',
        builder: (context, state) => const AiCostEstimatorScreen(),
      ),
      // La console d'administration. L'écran ne porte AUCUNE clé : il appelle des
      // fonctions SQL qui vérifient `profiles.is_admin` côté serveur (migration 041).
      // Y arriver sans le droit ne montre donc qu'un refus, pas des données.
      GoRoute(
        path: '/admin/console',
        builder: (context, state) => const AdminDashboardScreen(),
      ),
      GoRoute(
        path: '/recherche',
        builder: (context, state) => const RechercheDeVinScreen(),
      ),
      GoRoute(
        path: '/friends',
        builder: (context, state) => const FriendsScreen(),
      ),
      GoRoute(
        path: '/atlas',
        builder: (context, state) => const AtlasScreen(),
      ),
    ],
  );
  // Et l'écran affiché, à chaque changement d'adresse.
  router.routerDelegate.addListener(
      () => FilDAriane.noterEmplacement(router.routerDelegate.currentConfiguration.uri.toString()));
  return router;
});

/// Garde d'accès pour le module supermarché : ouvert aux comptes administrateurs
/// (`profiles.is_admin`) et aux testeurs à qui un admin a offert `scan_rayon`.
class _GardeAdminRayon extends ConsumerWidget {
  final Widget enfant;
  const _GardeAdminRayon({required this.enfant});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final autorise = ref.watch(accesScanRayonProvider);
    return autorise.when(
      data: (ok) => ok ? enfant : const CeSoirScreen(),
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, __) => const CeSoirScreen(),
    );
  }
}
