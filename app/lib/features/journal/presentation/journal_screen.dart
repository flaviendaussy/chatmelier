import 'package:flutter/material.dart';
import '../../../shared/widgets/chatmelier_shimmer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../shared/providers/auth_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/utils/responsive_layout.dart';
import '../../../l10n/app_localizations.dart';
import '../data/tasting_deletion_service.dart';
import '../domain/filtres_du_journal.dart';
import '../domain/tasting_entry.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/data/zones_du_palais_sync.dart';
import 'external_tasting_dialog.dart';
import 'feuille_des_filtres.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;
import 'bandeau_a_noter.dart';
import '../data/degustations_ignorees_store.dart';
import '../domain/degustations_a_noter.dart';
import 'tasting_entry_detail_screen.dart';
import '../../cellar/data/favorite_wines_service.dart';

import '../../../features/offline/domain/offline_action.dart';
import '../../../features/offline/presentation/sync_provider.dart';
import '../../offline/data/offline_storage_service.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/pays.dart';
import '../../friends/data/friends_repository.dart';
import '../../friends/domain/user_notification.dart';
import '../domain/note_masquee.dart';
import '../../friends/domain/friend.dart';
import '../../monetization/presentation/annonce_native.dart';
import '../../../shared/providers/copie_puis_serveur.dart';
import '../../../shared/utils/usage.dart';

final tastingLogProvider = FutureProvider<List<TastingEntry>>((ref) async {
  final supabase = ref.watch(supabaseProvider);
  final offlineStorage = ref.watch(offlineStorageServiceProvider);
  // Un autre compte sur ce téléphone : un autre journal.
  ref.watch(currentUserProvider);
  final user = supabase.auth.currentUser;

  final lignes = user == null
      ? offlineStorage.getCachedTastings()
      : await copiePuisServeur(
          ref,
          cle: 'journal',
          copie: () => offlineStorage.compteDesCopies == user.id && offlineStorage.aUnJournalGarde
              ? offlineStorage.getCachedTastings()
              : null,
          serveur: () => _journalDuServeur(supabase, offlineStorage),
          aDefaut: offlineStorage.getCachedTastings,
        );
  final entries = <TastingEntry>[];
  for (final ligne in lignes) {
    try {
      entries.add(TastingEntry.fromJson(ligne));
    } catch (_) {}
  }

  // Fusionner avec les actions hors-ligne de consommation
  final queue = offlineStorage.getQueue();
  for (final action in queue) {
    if (action.type == OfflineActionType.consumeBottle && action.data[OfflineAction.sansDegustationKey] != true) {
      final data = action.data;
      final wineMap = data['wines'] as Map<String, dynamic>?;
      final wineName = data['wine_name'] as String? ?? data['name'] as String? ?? wineMap?['name'] as String? ?? 'Vin dégusté';
      final vintage = (data['vintage'] as num?)?.toInt() ?? int.tryParse(data['vintage']?.toString() ?? '') ?? (wineMap?['vintage'] as num?)?.toInt();
      final rating = (data['rating'] as num?)?.toDouble();
      final notes = data['tasting_notes'] as String? ?? data['notes'] as String?;
      final paired = data['food_paired'] as String? ?? data['paired'] as String?;
      final photoUrl = data['photo_url'] as String? ?? data['image_url'] as String?;
      final region = data['region'] as String? ?? wineMap?['region'] as String?;
      final country = data['country'] as String? ?? wineMap?['country'] as String?;
      final appellation = data['appellation'] as String? ?? wineMap?['appellation'] as String?;
      final wineType = data['wine_type'] as String? ?? data['type'] as String? ?? wineMap?['wine_type'] as String? ?? wineMap?['type'] as String?;
      final coTasters = (data['co_tasters'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [];
      final bottleOwnerName = data['bottle_owner_name'] as String?;
      final bottleOwnerId = data['bottle_owner_id'] as String?;
      final locationName = data['location_name'] as String?;
      final isExternal = data['is_external'] == true;
      final rawBottleId = data['bottle_id'] as String?;

      // Éviter les doublons si déjà présent par ID ou par bouteille/timestamp
      final alreadyPresent = entries.any((e) =>
        e.id == action.id ||
        (rawBottleId != null && rawBottleId.isNotEmpty && e.bottleId == rawBottleId && e.consumedAt.difference(action.createdAt).inMinutes.abs() < 5)
      );

      if (!alreadyPresent) {
        entries.insert(0, TastingEntry(
          id: action.id,
          userId: user?.id,
          bottleId: rawBottleId,
          wineId: data['wine_id'] as String? ?? '',
          wineName: wineName,
          vintage: vintage,
          region: region,
          country: country,
          appellation: appellation,
          wineType: wineType,
          rating: rating,
          ratingScale: (data['rating_scale'] as num?)?.toInt() ?? 10,
          foodPaired: paired,
          tastingNotes: notes,
          photoUrl: photoUrl,
          coTasters: coTasters,
          bottleOwnerId: bottleOwnerId,
          bottleOwnerName: bottleOwnerName,
          locationName: locationName,
          isExternal: isExternal,
          isFavorite: data['is_favorite'] == true,
          isBlind: data['is_blind'] == true,
          fault: data['fault'] as String?,
          sensorySignals: data['sensory_signals'] is Map
              ? Map<String, dynamic>.from(data['sensory_signals'] as Map)
              : null,
          predictedMatchScore: (data['predicted_match_score'] as num?)?.toDouble(),
          wineVectorSnapshot: data['wine_vector_snapshot'] is Map
              ? Map<String, dynamic>.from(data['wine_vector_snapshot'] as Map)
              : null,
          surpriseReason: data['surprise_reason'] as String?,
          consumedAt: action.createdAt,
        ));
      }
    }
  }

  // Sort strictly descending by date
  entries.sort((a, b) => b.consumedAt.compareTo(a.consumedAt));
  return entries;
});

/// Le journal lu au serveur, et gardé. Lève si le serveur ne répond pas.
Future<List<Map<String, dynamic>>> _journalDuServeur(SupabaseClient supabase, OfflineStorageService offlineStorage) async {
  final res = await supabase
      .from('tasting_log')
      .select('*, wines(*)')
      .order('consumed_at', ascending: false)
      .timeout(const Duration(seconds: 12));

  // Supprimées hors ligne : elles ne reviennent pas le temps que la suppression parte.
  final supprimees = {
    for (final a in offlineStorage.getQueue())
      if (a.type == OfflineActionType.deleteTasting) a.data['tasting_id']?.toString(),
  };
  final remoteMaps = (res as List<dynamic>)
      .map((j) => Map<String, dynamic>.from(j as Map))
      .where((m) => !supprimees.contains(m['id']?.toString()))
      .toList();

  // Un journal vide au serveur est une réponse comme une autre : le cache la suit, sinon les
  // dégustations d'un autre compte ou d'une cave quittée restaient affichées.
  //
  // Fusionner le serveur avec les dégustations encore en attente de synchronisation.
  //
  // Une entrée du cache absente du serveur peut signifier deux choses opposées :
  // « pas encore partie » ou « supprimée ailleurs ». L'ancienne version supposait
  // toujours la première, si bien qu'une dégustation effacée en base restait
  // affichée indéfiniment — constaté sur appareil. Seul le marqueur tranche.
  //
  // Transition : les entrées mises en cache par une version antérieure n'ont pas le
  // marqueur. On garde celles dont l'identifiant est horodaté plutôt qu'un UUID,
  // preuve qu'elles ont été fabriquées localement et n'ont jamais atteint la base.
  final remoteIds = remoteMaps.map((m) => m['id']?.toString()).whereType<String>().toSet();
  final localOnly = offlineStorage.getCachedTastings().where((m) {
    final id = m['id']?.toString();
    if (id == null || id.isEmpty || remoteIds.contains(id)) return false;
    if (m[OfflineStorageService.pendingSyncKey] == true) return true;
    return !_looksLikeUuid(id);
  });

  final toutes = [...remoteMaps, ...localOnly];
  await offlineStorage.saveCachedTastings(toutes);
  return toutes;
}

/// Mes dégustations : les miennes seules, parmi celles d'une cave partagée.
///
/// Tout ce qui parle de « moi » lit ceci : la carte des goûts, les badges, les terroirs, ce que
/// le sommelier sait de mes habitudes. Dans la cave London, sept notes de Flavien comptaient
/// dans le palais de Caro (revue du 30/11).
final mesDegustationsProvider = FutureProvider<List<TastingEntry>>((ref) async {
  final moi = ref.watch(monIdentifiantProvider);
  final toutes = await ref.watch(tastingLogProvider.future);
  return [for (final e in toutes) if (e.estDe(moi)) e];
});

/// La note d'un autre, sur un vin bu ensemble, attend la mienne (`NoteMasquee`).
final noteMasqueeProvider = Provider.autoDispose<bool Function(TastingEntry)>((ref) {
  final moi = ref.watch(monIdentifiantProvider);
  // Sans compte (ou sans serveur), tout est à soi : rien à masquer, rien à lire.
  if (moi == null) return (_) => false;
  final miennes = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
  final invitations = ref.watch(userNotificationsProvider).valueOrNull ?? const <UserNotification>[];
  final prenom = ref.watch(currentUserProvider)?.userMetadata?['display_name'] as String?;
  return (e) => NoteMasquee.pour(e, moi: moi, prenom: prenom, miennes: miennes, invitations: invitations);
});

/// Un identifiant fabriqué localement est un horodatage, pas un UUID : c'est ce qui permet
/// de reconnaître, parmi les entrées mises en cache avant l'introduction du marqueur de
/// synchronisation, celles qui n'ont jamais atteint la base.
bool _looksLikeUuid(String id) => RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(id);

class JournalScreen extends ConsumerStatefulWidget {
  const JournalScreen({super.key});

  @override
  ConsumerState<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends ConsumerState<JournalScreen> {
  @override
  void initState() {
    super.initState();
    Usage.trace('journal');
  }

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedYear;
  String _selectedOriginFilter = 'all'; // 'all', 'cellar', 'external'
  bool _onlyFavorites = false;

  /// Le journal est le sien. Dans une cave partagée, les dégustations des autres membres se
  /// montrent à la demande (Caro, 06/11 : « pas la note de Flavien »).
  bool _touteLaCave = false;

  /// Pays, couleur, appellation, lieu, note minimale (V2.5 · F6). « Coups de cœur » en est
  /// le raccourci : une note d'au moins 8.
  FiltresDuJournal _filtres = FiltresDuJournal.vides;

  /// Balayées, en attente de la fermeture du bandeau « Annuler » (V2.4 · R3).
  final Set<String> _enSuppression = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Sans [avecFiltres], la recherche et les pastilles seules : ce que la feuille des filtres
  /// part pour compter ses valeurs.
  List<TastingEntry> _filterEntries(List<TastingEntry> entries, Set<String> favoriteWineIds,
      {bool avecFiltres = true}) {
    return entries.where((entry) {
      if (avecFiltres && !_filtres.garde(entry)) return false;

      // Filter by favorites
      if (_onlyFavorites) {
        final isFav = favoriteWineIds.contains(entry.id) ||
            favoriteWineIds.contains(entry.wineId) ||
            (entry.bottleId != null && favoriteWineIds.contains(entry.bottleId));
        if (!isFav) return false;
      }

      // Filter by origin (Cave vs Hors-cave)
      if (_selectedOriginFilter == 'cellar' && entry.isExternal) return false;
      if (_selectedOriginFilter == 'external' && !entry.isExternal) return false;

      // Filter by year
      if (_selectedYear != null && entry.consumedAt.year.toString() != _selectedYear) {
        return false;
      }

      // Filter by search query
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final wineName = (entry.wineName ?? '').toLowerCase();
        final domaine = (entry.producer ?? '').toLowerCase();
        final notes = (entry.tastingNotes ?? '').toLowerCase();
        final food = (entry.foodPaired ?? '').toLowerCase();
        final region = (entry.region ?? '').toLowerCase();
        final country = (entry.country ?? '').toLowerCase();
        final appellation = (entry.appellation ?? '').toLowerCase();
        final loc = (entry.locationName ?? '').toLowerCase();
        final yearStr = entry.consumedAt.year.toString();
        final guests = entry.coTasters.map((g) => g.toLowerCase()).join(' ');

        final matches = wineName.contains(q) ||
            domaine.contains(q) ||
            notes.contains(q) ||
            food.contains(q) ||
            region.contains(q) ||
            country.contains(q) ||
            appellation.contains(q) ||
            loc.contains(q) ||
            yearStr.contains(q) ||
            guests.contains(q);

        if (!matches) return false;
      }

      return true;
    }).toList();
  }

  /// Le nom d'un autre membre, s'il est parmi ses amis.
  String _nomDuMembre(String? id) {
    for (final a in ref.read(friendsListProvider).valueOrNull ?? const <Friend>[]) {
      if (a.friendUserId == id) return a.displayName;
    }
    return tr('Un autre membre', 'Another member');
  }

  String _formatDate(DateTime dt, [bool isFr = true]) {
    try {
      return DateFormat('d MMMM yyyy', trSi(isFr, 'fr_FR', 'en_US')).format(dt);
    } catch (_) {
      return '${dt.day}/${dt.month}/${dt.year}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final entriesAsync = ref.watch(tastingLogProvider);
    // La carte des goûts suit le journal : ce qui plaît, axe par axe, passe dans le palais.
    ref.watch(zonesDuPalaisSyncProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final l10n = AppLocalizations.of(context);
    final favoriteWineIds = ref.watch(favoriteWineIdsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(trSi(isFr, 'Journal de dégustation', 'Tasting journal')),
        actions: [
          // Photographier une bouteille dégustée, la noter plus tard (05/12).
          IconButton(
            key: const ValueKey('journal-scanner-deguste'),
            icon: const Icon(Icons.photo_camera_outlined),
            tooltip: tr('Scanner une bouteille dégustée', 'Scan a bottle you tasted'),
            onPressed: () => context.push('/scan?mode=deguster'),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline, color: Color(0xFF8B1E3F)),
            tooltip: trSi(isFr, 'Noter un vin (restaurant, amis)', 'Rate a wine (restaurant, friends)'),
            onPressed: () => ExternalTastingDialog.show(context),
          ),
        ],
      ),
      // Sur un téléphone, la bulle du sommelier occupe le coin droit et recouvrait ce bouton (28/12).
      floatingActionButtonLocation: Responsive.isMobile(context) ? FloatingActionButtonLocation.startFloat : null,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'journal_external_tasting_fab',
        onPressed: () => ExternalTastingDialog.show(context),
        icon: const Icon(Icons.restaurant),
        label: Text(trSi(isFr, 'Noter un vin', 'Rate a wine')),
        backgroundColor: const Color(0xFF8B1E3F),
        foregroundColor: Colors.white,
      ),
      body: entriesAsync.when(
        loading: () => const SqueletteDeListe(),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(trSi(isFr, 'Erreur : {err}', 'Error: {err}', {'err': err})),
          ),
        ),
        data: (toutes) {
          final moi = ref.watch(monIdentifiantProvider);
          final dAutres = toutes.any((e) => !e.estDe(moi));
          // Leurs noms, lus quand on les montre.
          if (dAutres && _touteLaCave) ref.watch(friendsListProvider);
          final allEntries = toutes
              .where((e) => !_enSuppression.contains(e.id) && (_touteLaCave || e.estDe(moi)))
              .toList();
          if (allEntries.isEmpty && !dAutres) {
            return SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  EmptyState(
                    icon: Icons.menu_book,
                    title: l10n?.journalEmpty ?? (trSi(isFr, 'Aucun souvenir de dégustation pour le moment', 'No tasting memories yet')),
                    subtitle: l10n?.journalEmptySub ??
                        (trSi(isFr, 'Dégustez et sortez une bouteille de votre cave, notez un vin bu au restaurant ou scannez une carte.', 'Taste and check out a bottle from your cellar, rate a wine at a restaurant or scan a menu.')),
                    action: FilledButton.icon(
                      icon: const Icon(Icons.restaurant_menu),
                      label: Text(trSi(isFr, 'Noter un vin (restaurant, amis)', 'Rate a wine (restaurant, friends)')),
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF8B1E3F),
                          foregroundColor: Colors.white),
                      onPressed: () => ExternalTastingDialog.show(context),
                    ),
                  ),
                ],
              ),
            );
          }

          // Extract available years for filter
          final availableYears = allEntries
              .map((e) => e.consumedAt.year.toString())
              .toSet()
              .toList()
            ..sort((a, b) => b.compareTo(a));

          final filteredEntries = _filterEntries(allEntries, favoriteWineIds);

          return RefreshIndicator(
            onRefresh: () async => ref.refresh(tastingLogProvider.future),
            child: CustomScrollView(
              slivers: [
                // Les vins retenus pour être notés (05/12), tant qu'aucune recherche ne masque la liste.
                if (_searchQuery.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: BandeauANoter(
                        aNoter: degustationsANoter(
                          allEntries,
                          moi: ref.watch(monIdentifiantProvider),
                          ignorees: ref.watch(degustationsIgnoreesANoterProvider).valueOrNull ?? const <String>{},
                        ),
                      ),
                    ),
                  ),
                // L'« Espace Dégustation » (scanner une carte, rejoindre une table, rouvrir
                // la dernière carte…) est devenu l'onglet « Ce soir » (V2.3 · E1).
                // 1. Search Bar & Multi-fields Search Filter Header
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Search textfield
                        TextField(
                          controller: _searchController,
                          onChanged: (val) =>
                              setState(() => _searchQuery = val.trim()),
                          decoration: InputDecoration(
                            hintText: trSi(isFr, 'Rechercher : vin, lieu, invité, plat, note, année...', 'Search: wine, place, guest, dish, rating, year...'),
                            hintStyle: TextStyle(
                                fontSize: 13,
                                color: isDark ? Colors.white54 : Colors.black45),
                            prefixIcon:
                                const Icon(Icons.search, color: Color(0xFF8B1E3F)),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(tooltip: tr('Effacer', 'Clear'), 
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  )
                                : null,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Filters Chips Row
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              // Pays, couleur, appellation, lieu, note (V2.5 · F6).
                              FilterChip(
                                key: const ValueKey('journal-filtres'),
                                avatar: const Icon(Icons.tune, size: 16, color: Color(0xFF8B1E3F)),
                                label: Text(_filtres.actifs
                                    ? trSi(isFr, 'Filtres · {n}', 'Filters · {n}', {'n': _filtres.nombreActifs})
                                    : trSi(isFr, 'Filtres', 'Filters')),
                                selected: _filtres.actifs,
                                showCheckmark: false,
                                selectedColor: const Color(0xFF8B1E3F).withValues(alpha: 0.2),
                                onSelected: (_) => FeuilleDesFiltres.montrer(
                                  context,
                                  entrees: _filterEntries(allEntries, favoriteWineIds, avecFiltres: false),
                                  filtres: _filtres,
                                  onChanged: (f) => setState(() => _filtres = f),
                                ),
                              ),
                              if (dAutres) ...[
                                const SizedBox(width: 6),
                                FilterChip(
                                  key: const ValueKey('journal-toute-la-cave'),
                                  avatar: const Icon(Icons.groups_2_outlined, size: 16, color: Color(0xFF8B1E3F)),
                                  label: Text(trSi(isFr, 'Toute la cave', 'Whole cellar')),
                                  selected: _touteLaCave,
                                  showCheckmark: false,
                                  selectedColor: const Color(0xFF8B1E3F).withValues(alpha: 0.2),
                                  onSelected: (sel) => setState(() => _touteLaCave = sel),
                                ),
                              ],
                              const SizedBox(width: 6),
                              // All / Cave / Hors-cave Segmented Filter
                              FilterChip(
                                label: Text(trSi(isFr, 'Tous', 'All')),
                                selected: _selectedOriginFilter == 'all',
                                selectedColor:
                                    const Color(0xFF8B1E3F).withValues(alpha: 0.2),
                                onSelected: (sel) {
                                  if (sel) {
                                    setState(
                                        () => _selectedOriginFilter = 'all');
                                  }
                                },
                              ),
                              const SizedBox(width: 6),
                              FilterChip(
                                avatar: const Text('🍷',
                                    style: TextStyle(fontSize: 12)),
                                label: Text(trSi(isFr, 'Ma Cave', 'My Cellar')),
                                selected: _selectedOriginFilter == 'cellar',
                                selectedColor:
                                    const Color(0xFF8B1E3F).withValues(alpha: 0.2),
                                onSelected: (sel) {
                                  setState(() => _selectedOriginFilter =
                                      sel ? 'cellar' : 'all');
                                },
                              ),
                              const SizedBox(width: 6),
                              FilterChip(
                                avatar: const Text('🍽️',
                                    style: TextStyle(fontSize: 12)),
                                label: Text(trSi(isFr, 'Hors cave', 'Outside the cellar')),
                                selected: _selectedOriginFilter == 'external',
                                selectedColor:
                                    Colors.orange.withValues(alpha: 0.2),
                                onSelected: (sel) {
                                  setState(() => _selectedOriginFilter =
                                      sel ? 'external' : 'all');
                                },
                              ),
                              const SizedBox(width: 8),

                              // Favorites Filter Chip
                              FilterChip(
                                avatar: const Icon(Icons.favorite,
                                    size: 13, color: Color(0xFFE91E63)),
                                label: Text(trSi(isFr, 'Favoris', 'Favorites')),
                                selected: _onlyFavorites,
                                selectedColor:
                                    const Color(0xFFE91E63).withValues(alpha: 0.2),
                                onSelected: (sel) {
                                  setState(() => _onlyFavorites = sel);
                                },
                              ),
                              const SizedBox(width: 8),

                              // High Rating Filter (>= 8/10)
                              FilterChip(
                                avatar: const Icon(Icons.star,
                                    size: 14, color: Color(0xFFD4AF37)),
                                label: Text(trSi(isFr, 'Coups de Cœur (≥ 8/10)', 'Top Rated (≥ 8/10)')),
                                selected: _filtres.noteMin == 8,
                                selectedColor: const Color(0xFFD4AF37)
                                    .withValues(alpha: 0.2),
                                onSelected: (sel) {
                                  setState(() => _filtres = _filtres.avecNoteMin(sel ? 8 : null));
                                },
                              ),
                              const SizedBox(width: 8),

                              // Year Filter Dropdown / Chips
                              if (availableYears.length > 1)
                                DropdownButtonHideUnderline(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: _selectedYear != null
                                          ? const Color(0xFF8B1E3F)
                                              .withValues(alpha: 0.15)
                                          : (isDark
                                              ? Colors.white10
                                              : Colors.grey.shade200),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: _selectedYear != null
                                            ? const Color(0xFF8B1E3F)
                                            : Colors.transparent,
                                      ),
                                    ),
                                    child: DropdownButton<String?>(
                                      value: _selectedYear,
                                      hint: Text(trSi(isFr, 'Année', 'Year'),
                                          style: const TextStyle(fontSize: 12)),
                                      isDense: true,
                                      items: [
                                        DropdownMenuItem<String?>(
                                          value: null,
                                          child: Text(trSi(isFr, 'Toutes les années', 'All years'),
                                              style: const TextStyle(fontSize: 12)),
                                        ),
                                        ...availableYears.map(
                                          (yr) => DropdownMenuItem<String?>(
                                            value: yr,
                                            child: Text(yr,
                                                style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold)),
                                          ),
                                        ),
                                      ],
                                      onChanged: (yr) {
                                        setState(() => _selectedYear = yr);
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_filtres.actifs) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final e in _filtres.etiquettes(allEntries))
                                InputChip(
                                  avatar: e.famille == FamilleDeFiltre.couleur
                                      ? Container(
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(
                                              color: FeuilleDesFiltres.teinte(e.cle), shape: BoxShape.circle),
                                        )
                                      : null,
                                  label: Text(e.libelle, style: const TextStyle(fontSize: 12)),
                                  visualDensity: VisualDensity.compact,
                                  deleteButtonTooltipMessage: trSi(isFr, 'Retirer ce filtre', 'Remove this filter'),
                                  onDeleted: () => setState(() => _filtres = e.famille == null
                                      ? _filtres.avecNoteMin(null)
                                      : _filtres.basculer(e.famille!, e.cle)),
                                ),
                            ],
                          ),
                        ],
                        if (filteredEntries.length != allEntries.length) ...[
                          const SizedBox(height: 8),
                          Text(
                            filteredEntries.length <= 1
                                ? trSi(isFr, '{n} dégustation sur {total}', '{n} of {total} tastings',
                                    {'n': filteredEntries.length, 'total': allEntries.length})
                                : trSi(isFr, '{n} dégustations sur {total}', '{n} of {total} tastings',
                                    {'n': filteredEntries.length, 'total': allEntries.length}),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: isDark ? Colors.white60 : Colors.black54,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // 2. List of entries or empty filter state
                if (filteredEntries.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.search_off,
                                size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            const SizedBox(height: 12),
                            Text(
                              trSi(isFr, 'Aucun souvenir trouvé', 'No memories found'),
                              style: theme.textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              trSi(isFr, 'Aucune dégustation ne correspond aux filtres actuels.', 'No tastings match current filters.'),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.filter_alt_off),
                              label: Text(trSi(isFr, 'Réinitialiser les filtres', 'Reset filters')),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                  _selectedYear = null;
                                  _selectedOriginFilter = 'all';
                                  _filtres = FiltresDuJournal.vides;
                                  _onlyFavorites = false;
                                });
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
                    sliver: Responsive.isTabletOrDesktop(context)
                        ? SliverGrid(
                            // Hauteur fixe de la grille : de la place pour le domaine (09/10), et
                            // ce qu'il faut en plus quand le texte du téléphone est agrandi.
                            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 460,
                              mainAxisExtent: 240 +
                                  90 * ((MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 3.0) - 1),
                              crossAxisSpacing: 14,
                              mainAxisSpacing: 14,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => _buildTastingCard(
                                context,
                                filteredEntries[index],
                                isDark,
                                theme,
                                isFr,
                                enGrille: true,
                              ),
                              childCount: filteredEntries.length,
                            ),
                          )
                        : SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) {
                                final carte = _buildTastingCard(
                                  context,
                                  filteredEntries[index],
                                  isDark,
                                  theme,
                                  isFr,
                                );
                                // Une carte « Annonce » toutes les N dégustations, si la console a
                                // réglé un bloc natif (modèle économique, 87) ; sinon, rien.
                                if (!AnnonceNative.apres(index)) return carte;
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [carte, AnnonceNative(key: ValueKey('annonce_$index'), emplacement: 'journal')],
                                );
                              },
                              childCount: filteredEntries.length,
                            ),
                          ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildTastingCard(
    BuildContext context,
    TastingEntry entry,
    bool isDark,
    ThemeData theme,
    bool isFr, {
    bool enGrille = false,
  }) {
    final wineName = entry.wineName ?? (trSi(isFr, 'Vin dégusté', 'Tasted wine'));
    // Un millésime inconnu n'est pas un « non millésimé » : on n'écrit rien plutôt que « (NV) ».
    final millesime = entry.vintage != null && entry.vintage! > 0 ? '${entry.vintage}' : null;
    final dateStr = _formatDate(entry.consumedAt, isFr);

    return Dismissible(
      key: ObjectKey(entry),
      // La dégustation d'un autre membre ne se supprime pas d'ici : le serveur le refuserait en silence.
      direction: entry.estDe(ref.read(monIdentifiantProvider)) ? DismissDirection.endToStart : DismissDirection.none,
      background: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: theme.colorScheme.error,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              trSi(isFr, 'Supprimer', 'Delete'),
              style: TextStyle(color: theme.colorScheme.onError, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            Icon(Icons.delete_outline, color: theme.colorScheme.onError),
          ],
        ),
      ),
      // Un balayage par erreur supprimait d'emblée (Flavien, 18/10) : il demande d'abord,
      // et le seuil est plus long. L'« Annuler » du bandeau reste.
      dismissThresholds: const {DismissDirection.endToStart: 0.6},
      confirmDismiss: (_) => _confirmerLaSuppression(wineName, isFr),
      onDismissed: (_) => _supprimerAvecAnnulation(entry, isFr),
      child: _carteDeDegustation(context, entry, isDark, theme, isFr, wineName, millesime, dateStr, enGrille),
    );
  }

  Future<bool> _confirmerLaSuppression(String nom, bool isFr) async {
    HapticFeedback.selectionClick();
    final oui = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(trSi(isFr, 'Supprimer cette dégustation ?', 'Delete this tasting?')),
        content: Text(trSi(isFr, '« {nom} » quittera votre journal, et ce qu\'elle avait appris à votre palais avec elle.',
            '"{nom}" will leave your journal, along with what it taught your palate.', {'nom': nom})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(trSi(isFr, 'Garder', 'Keep'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
            onPressed: () => Navigator.pop(c, true),
            child: Text(trSi(isFr, 'Supprimer', 'Delete')),
          ),
        ],
      ),
    );
    return oui ?? false;
  }

  /// Balayer une dégustation la supprime, avec « Annuler » (V2.4 · R3 ; Dimitri, 04/10).
  ///
  /// Elle disparaît tout de suite de la liste, mais n'est vraiment supprimée (serveur,
  /// cache, file d'attente, profils de goût) qu'à la fermeture du bandeau sans « Annuler » :
  /// défaire une suppression déjà faite demanderait de rejouer ce qu'elle avait appris au
  /// profil. Un second balayage referme le bandeau précédent, dont la suppression part.
  void _supprimerAvecAnnulation(TastingEntry entry, bool isFr) {
    setState(() => _enSuppression.add(entry.id));
    final service = ref.read(tastingDeletionServiceProvider);
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final messager = ScaffoldMessenger.of(context);
    final nom = entry.wineName ?? trSi(isFr, 'Vin dégusté', 'Tasted wine');
    messager.hideCurrentSnackBar();
    messager
        .showSnackBar(SnackBar(
          content: Text(trSi(isFr, '« {nom} » supprimé du journal.', '"{nom}" removed from your journal.', {'nom': nom})),
          duration: const Duration(seconds: 5),
          // Un bandeau qui porte une action reste affiché sans fin (`persist` vaut alors
          // vrai par défaut) : la suppression ne partirait jamais.
          persist: false,
          action: SnackBarAction(label: trSi(isFr, 'Annuler', 'Undo'), onPressed: () {}),
        ))
        .closed
        .then((raison) async {
      if (raison == SnackBarClosedReason.action) {
        if (mounted) setState(() => _enSuppression.remove(entry.id));
        return;
      }
      final resultat = await service.supprimer(entry.id);
      conteneur.invalidate(tastingLogProvider);
      conteneur.invalidate(tasteProfilesListProvider);
      final message = !resultat.supprimeeEnLigne && !resultat.enAttente
          ? trSi(
              isFr,
              'Suppression refusée : « {nom} » reviendra au journal. Réessayez un peu plus tard.',
              'Deletion refused: "{nom}" will come back to your journal. Try again a little later.',
              {'nom': nom},
            )
          : TastingDeletionService.phraseDesRestes(resultat.restes);
      if (message != null) {
        messager.showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 6)));
      }
    });
  }

  Widget _carteDeDegustation(
    BuildContext context,
    TastingEntry entry,
    bool isDark,
    ThemeData theme,
    bool isFr,
    String wineName,
    String? millesime,
    String dateStr,
    bool enGrille,
  ) {
    // Le drapeau, la pastille de couleur et le pays dans la langue de l'écran (V2.5 · F6).
    final paysDuVin = FiltresDuJournal.paysDe(entry);
    final drapeau = Pays.code(paysDuVin) != null ? Pays.drapeau(paysDuVin) : null;
    final couleur = FiltresDuJournal.couleurDe(entry.wineType);
    final pays = Pays.nom(paysDuVin);
    final masquee = ref.watch(noteMasqueeProvider)(entry);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      elevation: 1,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => TastingEntryDetailScreen(entry: entry),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: Wine Name & Vintage + Rating on 10
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(children: [
                            if (drapeau != null) TextSpan(text: '$drapeau '),
                            TextSpan(text: wineName),
                            if (millesime != null)
                              TextSpan(
                                text: ' $millesime',
                                style: TextStyle(
                                  fontWeight: FontWeight.w500,
                                  color: isDark ? Colors.white70 : Colors.black54,
                                ),
                              ),
                          ]),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (entry.domaineAffiche case final domaine?)
                          Text(
                            domaine,
                            style: TextStyle(
                              color: isDark ? const Color(0xFFE8A0B4) : const Color(0xFF8B1E3F),
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            if (couleur != null) ...[
                              Semantics(
                                label: FiltresDuJournal.libelleDeCouleur(couleur),
                                child: Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    color: FeuilleDesFiltres.teinte(couleur),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: isDark ? Colors.white24 : Colors.black12, width: 0.5),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                [
                                  if (FiltresDuJournal.appellationDe(entry) case final lieu?) lieu,
                                  if (pays.isNotEmpty) pays,
                                  dateStr,
                                ].join(' • '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: isDark ? Colors.white60 : Colors.black54,
                                  fontSize: 12,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Favorite Heart Button
                  FavoriteHeartButton(
                    wineOrBottleId: entry.wineId.isNotEmpty
                        ? entry.wineId
                        : (entry.bottleId ?? entry.id),
                    size: 20,
                    inactiveColor: isDark ? Colors.white38 : Colors.black26,
                  ),
                  const SizedBox(width: 4),
                  // Rating Badge on 10
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD4AF37).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(masquee ? Icons.visibility_off_outlined : Icons.star,
                            size: 14, color: const Color(0xFFD4AF37)),
                        const SizedBox(width: 4),
                        Text(
                          masquee ? tr('après la vôtre', 'after yours') : entry.formattedRating,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: accentLisible(context, const Color(0xFFD4AF37)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // Badges row: Provenance / Location / Co-tasters
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  // Dans « Toute la cave », de qui est cette note.
                  if (!entry.estDe(ref.read(monIdentifiantProvider)))
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD4AF37).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('👤 ${_nomDuMembre(entry.userId)}',
                          style: TextStyle(fontSize: 10.5, color: isDark ? const Color(0xFFD4AF37) : const Color(0xFF8A6D1B))),
                    ),
                  if (entry.isExternal)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.orange.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(trSi(isFr, '🍽️ Hors cave', '🍽️ Outside the cellar'),
                          style: TextStyle(
                              fontSize: 10.5, color: accentLisible(context, Colors.deepOrange))),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(trSi(isFr, '🍷 Cave', '🍷 Cellar'),
                          style: TextStyle(
                              fontSize: 10.5, color: accentLisible(context, const Color(0xFF8B1E3F)))),
                    ),
                  if (entry.locationName != null &&
                       entry.locationName!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.blueGrey.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('📍 ${entry.locationName}',
                          style: TextStyle(
                              fontSize: 10.5, color: accentLisible(context, Colors.blueGrey))),
                    ),
                  if (entry.coTasters.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.purple.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('👥 ${entry.coTasters.join(", ")}',
                          style: TextStyle(
                              fontSize: 10.5, color: accentLisible(context, Colors.purple))),
                    ),
                ],
              ),

              if (entry.foodPaired != null && entry.foodPaired!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.restaurant, size: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        '${trSi(isFr, "Accord", "Pairing")}${deuxPoints(isFr)}${entry.foodPaired}',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontStyle: FontStyle.italic,
                            color: Theme.of(context).colorScheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],

              if (!masquee &&
                  entry.tastingNotes != null &&
                  entry.tastingNotes!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '"${entry.tastingNotes}"',
                  style: TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],

              // Dans la grille (tablette), la carte a une hauteur fixe et le bas de carte s'y
              // aligne. Dans la liste du téléphone, la hauteur n'est pas bornée : un Spacer y
              // faisait échouer la mise en page, et l'onglet entier restait vide (01/10).
              if (enGrille) const Spacer() else const SizedBox(height: 8),

              // Bottom Actions: Questionnaire Sheet & Detail Link
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Souple : en espagnol, ou sur un petit écran, la ligne débordait. Un lien qui se voit
                  // (03/12) : la carte entière s'ouvre, mais rien ne le disait.
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            trSi(isFr, 'Voir la fiche', 'See the details'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: accentLisible(context, const Color(0xFF8B1E3F)),
                            ),
                          ),
                        ),
                        Icon(Icons.chevron_right, size: 18, color: accentLisible(context, const Color(0xFF8B1E3F))),
                      ],
                    ),
                  ),
                  // Le quiz complète SA dégustation : sur celle d'un autre membre de la cave, il n'apparaît pas.
                  if (entry.estDe(ref.read(monIdentifiantProvider))) TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.quiz_outlined, size: 15),
                    label: Text(trSi(isFr, 'Quiz sommelier', 'Sommelier quiz'),
                        style: const TextStyle(fontSize: 11)),
                    // La dégustation de la carte se complète (05/12) : le quiz en écrivait une seconde, sans
                    // vin ni cépages.
                    onPressed: () => noterLaDegustation(context, ref, entry),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
