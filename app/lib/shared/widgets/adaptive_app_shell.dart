import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../l10n/app_localizations.dart';
import '../../features/cellar/presentation/cellar_switcher_sheet.dart';
import '../../features/cellar/presentation/cellar_food_pairing_sheet.dart';
import '../../features/cellar/presentation/cellar_gap_analyzer_sheet.dart';
import '../../features/journal/presentation/external_tasting_dialog.dart';
import '../providers/cellar_provider.dart';
import '../providers/supabase_provider.dart';
import '../utils/responsive_layout.dart';
import '../../features/cellar/presentation/shelf_grid_view_sheet.dart';
import '../../config/navigator_keys.dart';
import '../../shared/utils/langue.dart';
import 'onglets.dart';
import '../../features/prise_en_main/presentation/le_saviez_vous.dart';
import '../../features/auth/presentation/nettoyage_des_aversions.dart';
import '../../features/badges/data/badge_unlock_tracker.dart';
import '../../features/config/page_web_a_jour.dart';
import '../../features/rayon_scan/presentation/annonce_rayon_lu.dart';
import '../../features/scan/presentation/etiquettes_en_attente_sheet.dart';
import '../../features/envies/presentation/liste_envies_sheet.dart';
import '../../features/notifications/presentation/active_aeration_timer_banner.dart';
import '../../features/offline/presentation/bandeau_hors_ligne.dart';
import 'bulle_chat_sommelier.dart';
import 'decor_noel.dart';

class AdaptiveAppShell extends ConsumerWidget {
  final Widget child;

  const AdaptiveAppShell({super.key, required this.child});

  void _onNavigate(BuildContext context, String chemin) {
    // Pop any open modal bottom sheets, dialogs or pushed routes first
    while (shellNavigatorKey.currentState?.canPop() ?? false) {
      shellNavigatorKey.currentState?.pop();
    }
    while (rootNavigatorKey.currentState?.canPop() ?? false) {
      rootNavigatorKey.currentState?.pop();
    }
    context.go(chemin);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Les aversions apprises que les vins aimés contredisent : retirées, et dit (12/12).
    NettoyageDesAversions.ecouter(context, ref);
    // Déblocage progressif des badges (silencieux au premier chargement et si l'utilisateur les masque).
    BadgeUnlockTracker.ecouter(context, ref);
    // Les étiquettes photographiées sans réseau, lues à son retour (31/12).
    EtiquettesEnAttenteSheet.ecouter(context, ref);
    AnnonceRayonLu.ecouter(context, ref);
    final formFactor = Responsive.formFactor(context);
    final onglets = ongletsDeLApp(grandEcran: formFactor != FormFactor.mobile);
    final currentIndex = indexDeLOnglet(GoRouterState.of(context).matchedLocation, onglets);
    void naviguer(int i) => _onNavigate(context, onglets[i].chemin);

    final contenu = AvecBandeauNouvelleVersion(child: AvecBandeauHorsLigne(child: child));

    final Widget shell;
    if (formFactor == FormFactor.desktop) {
      shell = _DesktopAppShell(
        onglets: onglets,
        currentIndex: currentIndex,
        onNavigate: naviguer,
        child: contenu,
      );
    } else if (formFactor == FormFactor.tablet) {
      shell = _TabletAppShell(
        onglets: onglets,
        currentIndex: currentIndex,
        onNavigate: naviguer,
        child: contenu,
      );
    } else {
      shell = _MobileAppShell(
        onglets: onglets,
        currentIndex: currentIndex,
        onNavigate: naviguer,
        child: contenu,
      );
    }

    final isRootCellar = onglets[currentIndex].chemin == '/';
    final canPopShell = shellNavigatorKey.currentState?.canPop() ?? false;
    final chatFlottantOuvert = ref.watch(chatFlottantOuvertProvider);

    return PopScope(
      canPop: isRootCellar && !canPopShell && !chatFlottantOuvert,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        // 0. If floating sommelier chat is open, collapse it first
        if (ref.read(chatFlottantOuvertProvider)) {
          ref.read(chatFlottantOuvertProvider.notifier).state = false;
          return;
        }
        // 1. If an inner modal/sheet is open in the shell navigator, close it first
        if (shellNavigatorKey.currentState?.canPop() ?? false) {
          shellNavigatorKey.currentState?.maybePop();
          return;
        }
        // 2. If anywhere other than the Cave, return to the Cave (accueil)
        if (!isRootCellar) {
          if (context.mounted) {
            context.go('/');
          }
        }
      },
      // Le guide au premier lancement, ensuite « Le saviez-vous ? » (R10) + habillage léger de Noël
      // + fenêtre flottante du chat sommelier façon Messenger.
      child: PriseEnMainAuDemarrage(
        child: DecorNoelOverlay(
          child: OverlayChatSommelierFlottant(
            grandEcran: formFactor != FormFactor.mobile,
            child: shell,
          ),
        ),
      ),
    );
  }
}

/// 📱 Mobile Layout: Bottom Navigation Bar + FAB
class _MobileAppShell extends ConsumerWidget {
  final List<OngletDeLApp> onglets;
  final int currentIndex;
  final ValueChanged<int> onNavigate;
  final Widget child;

  const _MobileAppShell({
    required this.onglets,
    required this.currentIndex,
    required this.onNavigate,
    required this.child,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = ref.watch(currentCellarRoleProvider) != 'viewer';

    return Scaffold(
      body: child,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ActiveAerationTimerBanner(),
          NavigationBar(
            selectedIndex: currentIndex,
            onDestinationSelected: onNavigate,
            destinations: [
              for (final o in onglets)
                NavigationDestination(
                  icon: Icon(o.icone),
                  selectedIcon: Icon(o.iconeActive),
                  label: o.libelle(context),
                ),
            ],
          ),
        ],
      ),
      floatingActionButton: ref.watch(chatFlottantOuvertProvider)
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const BoutonBulleChatA2(),
                if (onglets[currentIndex].chemin == '/' && canEdit) ...[
                  const SizedBox(height: 12),
                  FloatingActionButton(
                    onPressed: () => showCellarActionMenu(context, ref),
                    backgroundColor: const Color(0xFF8B1E3F),
                    foregroundColor: Colors.white,
                    elevation: 4,
                    child: const Icon(Icons.add, size: 28),
                  ),
                ],
              ],
            ),
    );
  }

  /// Le menu du « + » de la cave, le même sur le téléphone et la tablette (03/12).
  static void showCellarActionMenu(BuildContext context, WidgetRef ref) {
    // Le routeur, pris tant que le bouton est là (08/12, Axel sur iPhone) : après la fermeture du menu,
    // `context.push` cherchait le routeur depuis un écran qui n'était plus monté — « Null check operator »,
    // et « Ajouter une bouteille » ne faisait rien.
    final router = GoRouter.of(context);
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      // Défilant : sur un petit écran ou en grands caractères, la dernière action sortait
      // de l'écran sans qu'on puisse l'atteindre (07/10).
      isScrollControlled: true,
      builder: (ctx) => Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E2A) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withAlpha(80),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n?.actionMenuTitle ?? (trSi(isFr, 'Actions Cave', 'Cellar Actions')),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 16),
                // Seulement ce qui touche à la cave (Caro, 04/10) : la carte d'un restaurant et le
                // vin bu dehors vivent sous « Ce soir », le sommelier a son bouton partout.
                _ActionMenuItem(
                  icon: Icons.add_a_photo_outlined,
                  color: const Color(0xFF8B1E3F),
                  title: l10n?.actionAddBottle ?? (trSi(isFr, 'Ajouter une bouteille', 'Add a bottle')),
                  subtitle: l10n?.actionAddBottleSub ??
                      (trSi(isFr, 'Scanner une étiquette ou saisie manuelle', 'Scan a label or enter manually')),
                  onTap: () {
                    Navigator.pop(ctx);
                    router.push('/scan');
                  },
                ),
                const SizedBox(height: 8),
                _ActionMenuItem(
                  icon: Icons.wine_bar_outlined,
                  color: const Color(0xFFD4AF37),
                  title: l10n?.actionCheckoutBottle ??
                      (trSi(isFr, 'Ouvrir une bouteille', 'Open a bottle')),
                  subtitle: l10n?.actionCheckoutBottleSub ??
                      (trSi(isFr, 'Enregistrer une dégustation et sortir du stock', 'Log a tasting and deduct from stock')),
                  onTap: () {
                    Navigator.pop(ctx);
                    router.push('/checkout');
                  },
                ),
                const SizedBox(height: 8),
                // La liste d'envies à portée de la cave (Flavien, 12/12) : elle n'était qu'au fond du Profil.
                _ActionMenuItem(
                  icon: Icons.bookmark_add_outlined,
                  color: const Color(0xFFD4AF37),
                  title: trSi(isFr, 'Ma liste d\'envies', 'My wishlist'),
                  subtitle: trSi(isFr, 'Les vins à acheter, et une alerte si vous en croisez un', 'Wines to buy, and an alert when you come across one'),
                  onTap: () {
                    Navigator.pop(ctx);
                    ListeEnviesSheet.show(context);
                  },
                ),
                const SizedBox(height: 8),
                _ActionMenuItem(
                  icon: Icons.table_chart_outlined,
                  color: const Color(0xFF1B5E20),
                  title: trSi(isFr, 'Importer ma liste (Excel, CSV ou texte)', 'Import my list (Excel, CSV or text)'),
                  subtitle: trSi(isFr, 'Toute votre cave en une fois, vérifiée avant d\'entrer', 'Your whole cellar in one go, checked before it goes in'),
                  onTap: () {
                    Navigator.pop(ctx);
                    final currentCellarId = ref.read(currentCellarIdProvider);
                    router.push('/cellar/import-excel?cellarId=${currentCellarId ?? ""}');
                  },
                ),
                const SizedBox(height: 8),
                _ActionMenuItem(
                  icon: Icons.download_for_offline_outlined,
                  color: const Color(0xFF8B1E3F),
                  title: trSi(isFr, 'Importer depuis Vivino', 'Import from Vivino'),
                  subtitle: trSi(isFr, 'Cave, dégustations (converties /10) & envies en 1 import (.zip / .csv)', 'Cellar, tastings (converted to /10) & wishlist in 1 import (.zip / .csv)'),
                  onTap: () {
                    Navigator.pop(ctx);
                    final currentCellarId = ref.read(currentCellarIdProvider);
                    router.push('/cellar/import-vivino?cellarId=${currentCellarId ?? ""}');
                  },
                ),
                const SizedBox(height: 8),
                _ActionMenuItem(
                  icon: Icons.restaurant_menu_rounded,
                  color: const Color(0xFFD4AF37),
                  title: trSi(isFr, 'Quel vin pour mon plat ? (Accords Mets & Vins)', 'Which wine for my dish? (Food Pairings)'),
                  subtitle: trSi(isFr, 'L\'IA sommelier trouve les meilleurs accords dans votre cave', 'AI Sommelier finds the best pairings from your cellar'),
                  onTap: () {
                    Navigator.pop(ctx);
                    final currentCellarId = ref.read(currentCellarIdProvider);
                    final bottles = (ref.read(bottlesProvider(currentCellarId)).valueOrNull ?? []);
                    final cellars = ref.read(userCellarsProvider).valueOrNull ?? [];
                    String cellarName = trSi(isFr, 'Ma Cave', 'My Cellar');
                    for (final item in cellars) {
                      final cMap = item['cellars'];
                      if (cMap is Map && cMap['id']?.toString() == currentCellarId) {
                        final raw = cMap['name']?.toString() ?? '';
                        if (raw.isEmpty || raw == 'Ma Cave' || raw == 'My Cellar') {
                          cellarName = trSi(isFr, 'Ma Cave', 'My Cellar');
                        } else {
                          cellarName = raw;
                        }
                        break;
                      }
                    }
                    CellarFoodPairingSheet.show(
                      context,
                      bottles: bottles,
                      cellarName: cellarName,
                    );
                  },
                ),
                const SizedBox(height: 8),
                _ActionMenuItem(
                  icon: Icons.pie_chart_outline,
                  color: const Color(0xFF2E7D32),
                  title: trSi(isFr, 'Équilibre de ma cave', 'My cellar\'s balance'),
                  subtitle: trSi(isFr, 'Ce qui domine, ce qui manque, et quoi acheter ensuite', 'What dominates, what\'s missing, and what to buy next'),
                  onTap: () {
                    Navigator.pop(ctx);
                    CellarGapAnalyzerSheet.show(context);
                  },
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Le rôle dans la cave permet-il d'y ajouter ? Oui tant qu'on ne sait pas (un écran monté sans préférences).
bool _peutModifier(WidgetRef ref) {
  try {
    return ref.watch(currentCellarRoleProvider) != 'viewer';
  } catch (_) {
    return true;
  }
}

/// 📟 Tablet Layout: Sleek Side Navigation Rail
class _TabletAppShell extends ConsumerWidget {
  final List<OngletDeLApp> onglets;
  final int currentIndex;
  final ValueChanged<int> onNavigate;
  final Widget child;

  const _TabletAppShell({
    required this.onglets,
    required this.currentIndex,
    required this.onNavigate,
    required this.child,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: currentIndex,
            onDestinationSelected: onNavigate,
            labelType: NavigationRailLabelType.all,
            backgroundColor: isDark ? const Color(0xFF141318) : const Color(0xFFFBF8F6),
            leading: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 16),
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF8B1E3F).withValues(alpha: 0.25),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: const ChatmelierSeasonalLogo(
                        size: 44,
                        squareIcon: true,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Le même « + » que sur le téléphone (03/12) : son menu (ajouter, ouvrir, importer, un plat),
                  // et rien pour qui ne fait que lire la cave. Il menait droit à l'appareil photo.
                  if (_peutModifier(ref))
                    IconButton.filled(
                      key: const ValueKey('plus-de-la-tablette'),
                      icon: const Icon(Icons.add, size: 24),
                      tooltip: trSi(isFr, 'Ajouter, ouvrir, importer', 'Add, open, import'),
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF8B1E3F),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => _MobileAppShell.showCellarActionMenu(context, ref),
                    ),
                ],
              ),
            ),
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: IconButton(
                    icon: const Icon(Icons.person_outline),
                    tooltip: trSi(isFr, 'Mon Profil & Paramètres', 'My Profile & Settings'),
                    onPressed: () => context.push('/profile'),
                  ),
                ),
              ),
            ),
            destinations: [
              for (final o in onglets)
                NavigationRailDestination(
                  icon: Icon(o.icone),
                  selectedIcon: Icon(o.iconeActive, color: const Color(0xFF8B1E3F)),
                  label: Text(o.libelle(context)),
                ),
            ],
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(
            child: Column(
              children: [
                Expanded(child: child),
                const ActiveAerationTimerBanner(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 💻 Desktop / Computer Web Layout: Permanent Sidebar Navigation Drawer
class _DesktopAppShell extends ConsumerWidget {
  final List<OngletDeLApp> onglets;
  final int currentIndex;
  final ValueChanged<int> onNavigate;
  final Widget child;

  const _DesktopAppShell({
    required this.onglets,
    required this.currentIndex,
    required this.onNavigate,
    required this.child,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);

    final cellarsAsync = ref.watch(userCellarsProvider);
    final currentCellarId = ref.watch(currentCellarIdProvider);
    final supabase = ref.watch(supabaseProvider);
    final user = supabase.auth.currentUser;

    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    String currentCellarName = trSi(isFr, 'Ma Cave', 'My Cellar');
    final cellarsList = cellarsAsync.value ?? const [];
    for (final item in cellarsList) {
      final cMap = item['cellars'];
      if (cMap is Map && cMap['id']?.toString() == currentCellarId) {
        final raw = cMap['name']?.toString() ?? '';
        if (raw.isEmpty || raw == 'Ma Cave' || raw == 'My Cellar') {
          currentCellarName = trSi(isFr, 'Ma Cave', 'My Cellar');
        } else {
          currentCellarName = raw;
        }
        break;
      }
    }

    return Scaffold(
      body: Row(
        children: [
          // Sidebar (260px fixed width)
          Container(
            width: 270,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141318) : const Color(0xFFFAF7F5),
              border: Border(
                right: BorderSide(
                  color: theme.dividerColor.withValues(alpha: 0.2),
                  width: 1,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. App Brand Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF8B1E3F).withValues(alpha: 0.25),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: const ChatmelierSeasonalLogo(
                            size: 42,
                            squareIcon: true,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Chatmelier',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                            Text(
                              l10n?.appSubtitle ?? (trSi(isFr, 'Sommelier & Cave à Vin', 'Sommelier & Wine Cellar')),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // 2. Active Cellar Selector
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: InkWell(
                    onTap: () => CellarSwitcherSheet.show(context),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.05)
                            : const Color(0xFF8B1E3F).withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFF8B1E3F).withValues(alpha: 0.2),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.storefront, size: 18, color: Color(0xFF8B1E3F)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              currentCellarName,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Icon(Icons.unfold_more, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // 3. Primary Navigation Menu
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    children: [
                      for (var i = 0; i < onglets.length; i++) ...[
                        if (i > 0) const SizedBox(height: 4),
                        _SidebarNavItem(
                          icon: onglets[i].icone,
                          activeIcon: onglets[i].iconeActive,
                          label: onglets[i].libelle(context),
                          isSelected: currentIndex == i,
                          onTap: () => onNavigate(i),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Divider(color: theme.dividerColor.withValues(alpha: 0.15)),
                ),
                const SizedBox(height: 8),

                // 4. Quick Actions
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  child: Text(
                    l10n?.quickActions ?? (trSi(isFr, 'ACTIONS RAPIDES', 'QUICK ACTIONS')),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    children: [
                      // Le sommelier n'a plus d'onglet : il s'ouvre en fenêtre flottante façon Messenger.
                      _SidebarActionItem(
                        icon: Icons.auto_awesome,
                        label: tr('Demander au sommelier', 'Ask the sommelier'),
                        color: const Color(0xFFD4AF37),
                        onTap: () => ref.read(chatFlottantOuvertProvider.notifier).state = true,
                      ),
                      _SidebarActionItem(
                        icon: Icons.add_circle_outline,
                        label: l10n?.actionAddBottle ?? (trSi(isFr, 'Ajouter une bouteille', 'Add a bottle')),
                        color: const Color(0xFF8B1E3F),
                        onTap: () => context.push('/scan'),
                      ),
                      _SidebarActionItem(
                        icon: Icons.shelves,
                        label: trSi(isFr, 'Mes étagères', 'My shelves'),
                        color: const Color(0xFFD4AF37),
                        onTap: () {
                          if (currentCellarId != null) {
                            ShelfGridViewSheet.show(context, cellarId: currentCellarId);
                          }
                        },
                      ),
                      _SidebarActionItem(
                        icon: Icons.wine_bar,
                        label: l10n?.actionCheckoutBottle ?? (trSi(isFr, 'Ouvrir une bouteille', 'Open a bottle')),
                        color: const Color(0xFFD4AF37),
                        onTap: () => context.push('/checkout'),
                      ),
                      _SidebarActionItem(
                        icon: Icons.restaurant,
                        label: trSi(isFr, 'Noter un vin', 'Rate a wine'),
                        color: const Color(0xFFE65100),
                        onTap: () => ExternalTastingDialog.show(context),
                      ),
                    ],
                  ),
                ),

                const Spacer(),

                // 5. User Profile Footer
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Divider(color: theme.dividerColor.withValues(alpha: 0.15)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                  child: InkWell(
                    onTap: () => context.push('/profile'),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                            child: const Icon(Icons.person, size: 20, color: Color(0xFF8B1E3F)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user?.userMetadata?['full_name'] as String? ??
                                      user?.email?.split('@').first ??
                                      (trSi(isFr, 'Mon Profil', 'My Profile')),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  user?.email ?? '',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.settings_outlined,
                            size: 18,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Main Screen Content
          Expanded(
            child: Column(
              children: [
                Expanded(child: child),
                const ActiveAerationTimerBanner(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarNavItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  static const activeColor = Color(0xFF8B1E3F);

  const _SidebarNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: isSelected
          ? (isDark
              ? activeColor.withValues(alpha: 0.22)
              : activeColor.withValues(alpha: 0.12))
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Icon(
                isSelected ? activeIcon : icon,
                size: 20,
                color: isSelected ? activeColor : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected
                        ? (isDark ? Colors.white : activeColor)
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
              if (isSelected)
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: activeColor,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarActionItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _SidebarActionItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionMenuItem extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ActionMenuItem({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: color.withAlpha(25),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant.withAlpha(120),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
