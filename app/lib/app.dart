import 'features/auth/presentation/porte_du_nom.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'config/garde_des_routes.dart';
import 'config/router.dart';
import 'config/theme.dart';
import 'l10n/app_localizations.dart';
import 'shared/l10n/fallback_localizations_delegates.dart';
import 'shared/providers/locale_provider.dart';
import 'shared/providers/theme_provider.dart';
import 'features/checkout/data/post_tasting_notification_service.dart';
import 'features/offline/data/connectivity_service.dart';
import 'features/monetization/admob_service.dart';
import 'shared/providers/premium_provider.dart';

import 'features/feedback/data/shake_feedback_service.dart';
import 'features/friends/data/friends_repository.dart';
import 'features/notifications/data/notifications_push.dart';
import 'features/notifications/presentation/notifications_inbox_sheet.dart';
import 'shared/providers/auth_provider.dart';
import 'shared/providers/cellar_provider.dart';
import 'features/config/porte_de_l_age.dart';
import 'shared/utils/app_logger.dart';
import 'shared/utils/langue.dart';
import 'shared/widgets/clavier_qui_se_ferme.dart';
import 'shared/providers/oublier_le_compte.dart';
import 'shared/services/nettoyage_de_session.dart';
import 'features/auth/data/zones_du_palais_sync.dart';

/// Ce qui ne se lance qu'une fois par démarrage (T8). Le rappel d'après-image du `builder`
/// était réinscrit à chaque reconstruction de la racine — langue, thème… — et relançait la
/// minuterie des rappels de dégustation (et un contrôle cinq secondes plus tard), l'écoute
/// de la secousse et la pub d'ouverture. Un drapeau par conteneur, pas global : chaque
/// essai qui monte l'app repart d'un démarrage.
class _Demarrage {
  bool fait = false;
}

final _demarrageProvider = Provider<_Demarrage>((ref) => _Demarrage());

class ChatmelierApp extends ConsumerWidget {
  const ChatmelierApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final userLocale = ref.watch(localeProvider);
    final themeMode = ref.watch(appThemeModeProvider);

    return MaterialApp.router(
      title: 'Chatmelier',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      locale: userLocale,
      localizationsDelegates: kAppLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      localeListResolutionCallback: (locales, supportedLocales) {
        if (locales == null || locales.isEmpty) {
          return const Locale('en');
        }
        for (final locale in locales) {
          // Exact match
          for (final supported in supportedLocales) {
            if (supported.languageCode == locale.languageCode &&
                (supported.countryCode == null || supported.countryCode == locale.countryCode)) {
              return supported;
            }
          }
          // Language code match
          for (final supported in supportedLocales) {
            if (supported.languageCode == locale.languageCode) {
              return supported;
            }
          }
        }
        // Fallback for unsupported locales is English
        return const Locale('en');
      },
      routerConfig: router,
      builder: (context, child) {
        // La langue des textes écrits en dur (`tr`), à chaque changement de langue.
        Langue.definir(Localizations.localeOf(context));
        return RepaintBoundary(
          key: ShakeFeedbackService.rootRepaintBoundaryKey,
          // Toucher ailleurs referme le clavier (V2.4 · R3).
          child: ClavierQuiSeFerme(
            // L'âge légal, déclaré une fois (PROD_MIGRATION.md · Alcool).
            child: PorteDeLAge(
              quandOuverte: () => _demarrer(context, ref),
              // Pas de compte sans nom (01/12).
              child: PorteDuNom(child: child ?? const SizedBox.shrink()),
            ),
          ),
        );
      },
    );
  }
}

/// Ce qui ne se lance qu'une fois l'âge légal déclaré : les rappels, les notifications, la pub
/// (consentement, puis suivi d'Apple, puis SDK). Aucune fenêtre ne passe devant la question de l'âge.
void _demarrer(BuildContext context, WidgetRef ref) {
  final demarrage = ref.read(_demarrageProvider);
  if (demarrage.fait) return;
  demarrage.fait = true;
  ref.read(connectivityServiceProvider);
  ref.read(postTastingNotificationProvider).init(context);

  // La pub ne retarde pas l'ouverture (V2.5 · E7) : elle se prépare après le premier écran ; une
  // pub demandée avant qu'elle soit prête est simplement sautée.
  final admob = ref.read(admobServiceProvider);
  unawaited(admob.initialize().catchError((Object e) {
    AppLogger.warning('ADMOB_INIT', 'Préparation de la pub impossible : $e');
  }));
  admob.startAppLifecycleObservation(isPremium: () => ref.read(premiumProvider));
  if (!ref.read(premiumProvider)) admob.showAppOpenAdOnLaunch();

  // Déconnexion, ou autre compte sur ce téléphone : les écrans oublient ce qu'ils avaient lu.
  final conteneur = ProviderScope.containerOf(context, listen: false);
  NettoyageDeSession.nettoyages.listen((_) => oublierLeCompte(conteneur));
  // Les plages qui plaisent suivent le journal dès le lancement, pas seulement quand on ouvre le
  // profil : elles comptent dans le classement d'une carte et dans « Choisir ensemble ».
  Timer(const Duration(seconds: 5), () {
    try {
      conteneur.listen(zonesDuPalaisSyncProvider, (_, __) {});
    } catch (e) {
      AppLogger.info('PALAIS', 'Plages non suivies : $e');
    }
  });

  // Initialize shake-to-report feedback service for testers
  ShakeFeedbackService.instance.startListening();

  // Les notifications push (lot N) : rien n'est demandé ici, le téléphone s'inscrit seulement si
  // les notifications sont déjà permises.
  unawaited(NotificationsPush.demarrer(
    ouvrir: (ouvrir, caveId) => unawaited(_ouvrirDepuisUnPush(ref, ouvrir, caveId)),
    alerte: (titre, texte, ouvrir, caveId) => _alerteDuPush(ref, titre, texte, ouvrir, caveId),
  ));
}

/// Une notification push touchée : l'écran qu'elle annonce (lot N). La cave concernée
/// devient la cave affichée ; les demandes et invitations s'ouvrent dans la boîte.
Future<void> _ouvrirDepuisUnPush(WidgetRef ref, String ouvrir, String? caveId) async {
  refreshFriendsAndNotifications(ref);
  final ctx = rootNavigatorKey.currentContext;
  if (ctx == null) return;
  if (caveId != null) ref.read(currentCellarIdProvider.notifier).state = caveId;
  final estAdmin = ouvrir == '/admin/console'
      ? await ref.read(isAdminProvider.future).catchError((_) => false)
      : (ref.read(isAdminProvider).value ?? false);
  if (!ctx.mounted) return;
  // Une destination que cette version ne connaît pas (un serveur plus récent) ouvre la boîte, où
  // la notification se lit, au lieu d'un écran d'erreur.
  if (ouvrir == 'boite' || !GardeDesRoutes.destinationDUnPush(ouvrir, estAdmin: estAdmin)) {
    unawaited(NotificationsInboxSheet.show(ctx));
    return;
  }
  final cible = ouvrir == '/cellar' ? '/' : ouvrir;
  final router = GoRouter.of(ctx);
  const ongletsRacine = {'/', '/ce-soir', '/journal', '/stats', '/profile'};
  if (ongletsRacine.contains(cible)) {
    router.go(cible);
    return;
  }
  // Écran secondaire (ex. `/admin/console`, `/atlas`, `/cellar/:id`, `/friends`) : on empile
  // par-dessus l'écran courant pour que « Retour » sur Android ramène dans l'app au lieu de
  // quitter vers l'écran d'accueil du téléphone.
  final actuel = router.routeInformationProvider.value.uri.toString();
  if (actuel == cible) return;
  if (!router.canPop() && !ongletsRacine.contains(router.state.matchedLocation)) {
    router.go('/');
  }
  unawaited(router.push(cible));
}

/// App ouverte : pas de bannière du système, un bandeau avec « Voir », et les listes à jour.
void _alerteDuPush(WidgetRef ref, String titre, String texte, String ouvrir, String? caveId) {
  refreshFriendsAndNotifications(ref);
  if (caveId != null) notifyCellarChanged(ref, caveId);
  final ctx = rootNavigatorKey.currentContext;
  if (ctx == null) return;
  ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(SnackBar(
    content: Text(texte.isEmpty ? titre : texte),
    duration: const Duration(seconds: 6),
    // Un bandeau qui porte un bouton reste sans fin par défaut (« je dois pouvoir enlever cette vue », 24/12).
    persist: false,
    showCloseIcon: true,
    action: SnackBarAction(
      label: tr('Voir', 'View'),
      onPressed: () => unawaited(_ouvrirDepuisUnPush(ref, ouvrir, caveId)),
    ),
  ));
}
