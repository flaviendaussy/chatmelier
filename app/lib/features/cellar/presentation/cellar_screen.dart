import 'package:flutter/material.dart';
import '../../../shared/widgets/chatmelier_shimmer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/widgets/bottle_card.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/cellar_filter_state.dart';
import '../domain/cellar_group_by.dart';
import '../domain/cellar_sort_by.dart';
import '../domain/bottle.dart';
import '../domain/wine.dart';
import '../domain/cellar_furniture.dart';
import 'bottle_list_item.dart';
import 'bottle_context_sheet.dart';
import 'cellar_filter_sheet.dart';
import 'cellar_switcher_sheet.dart';
import 'cellar_food_pairing_sheet.dart';
import 'choisir_ensemble.dart';
import 'deguster_a_plusieurs.dart';
import 'create_cellar_dialog.dart';
import 'shelf_grid_view_sheet.dart';
import '../../../shared/theme/saison_festive.dart';
import '../../../shared/widgets/decor_noel.dart';
import '../data/favorite_wines_service.dart';
import 'cellar_proximity_banner.dart';
import '../../../shared/widgets/offline_sync_banner.dart';
import '../../../shared/widgets/grape_chart.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/responsive_layout.dart';
import '../../../shared/widgets/notification_bell_button.dart';
import '../../../shared/utils/currency_helper.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/widgets/messages_devant.dart';
import '../../offline/presentation/chatmelier_offline_antenna_widget.dart';

enum CellarViewMode { grid, list }

class CellarScreen extends ConsumerStatefulWidget {
  /// La hauteur d'une carte de bouteille dans la grille, le texte du téléphone agrandi de
  /// [facteur].
  ///
  /// Mesurée le 17/10 en Roboto : la carte la plus chargée (domaine, nom sur deux lignes,
  /// lieu, jauge, prix) tient en 272 à taille normale, 316 à 150 %, 364 à 200 %. On garde
  /// 8 de marge. À 295, une carte au nom court laissait sous le lieu un vide que Flavien a
  /// entouré : « il y a pas mal d'espace vide, enlèves-en un peu pour compacter
  /// légèrement ». À 150 %, le prix sortait de la carte (09/10) : le test le garde.
  static double hauteurDesCartes(double facteur) => 280 + 92 * (facteur - 1);

  const CellarScreen({super.key});

  @override
  ConsumerState<CellarScreen> createState() => _CellarScreenState();
}

class _CellarScreenState extends ConsumerState<CellarScreen>
    with TickerProviderStateMixin {
  CellarViewMode _viewMode = CellarViewMode.grid;
  CellarSortBy _sortBy = CellarSortBy.recentlyAdded;
  String _searchQuery = '';
  bool _showSearchBar = false;
  final _searchController = TextEditingController();

  CellarFilterState _filter = const CellarFilterState();

  /// Les listes dérivées de la cave, gardées tant que rien de ce qui les fait ne change
  /// (T2, revue du 20/10). Chaque frappe dans la recherche et chaque `setState` refaisaient
  /// le partage vins / spiritueux, le filtre, le tri et le regroupement (60 à 120 ms au banc
  /// pour 300 bouteilles groupées par millésime). Les clés comparent par identité : la liste
  /// du fournisseur, le filtre et les favoris sont remplacés, jamais modifiés en place.
  List<Bottle>? _partageDe;
  (List<Bottle>, List<Bottle>) _partage = (const [], const []);
  final Map<Object, _VueDeLaCave> _vues = {};

  (List<Bottle>, List<Bottle>) _vinsEtSpiritueux(List<Bottle> bouteilles) {
    if (!identical(bouteilles, _partageDe)) {
      _partageDe = bouteilles;
      _partage = (
        bouteilles.where((b) => !(b.wine?.isSpirit ?? false)).toList(),
        bouteilles.where((b) => (b.wine?.isSpirit ?? false)).toList(),
      );
    }
    return _partage;
  }

  // Tab controller for swipeable Vins vs Spiritueux zones
  TabController? _tabController;
  int _activeTabIndex = 0; // 0 = wines, 1 = spirits (when both exist)

  // Custom Grouping State
  CellarGroupBy _groupBy = CellarGroupBy.none;
  final Set<String> _collapsedGroups = {};

  // Total Costs display toggle (defaults to false)
  bool _showTotalCosts = false;

  bool get _isViewOnly => ref.watch(currentCellarRoleProvider) == 'viewer';

  @override
  void initState() {
    super.initState();
    Usage.trace('cave');
    _loadGroupByPreference();
    _loadSortByPreference();
    _loadViewModePreference();
    _loadTotalCostsPreference();
    // Le palais de départ et l'écran d'arrivée (cave vide → « Ce soir ») : le coordinateur des premières
    // minutes s'en charge (`PriseEnMainAuDemarrage`), une fenêtre après l'autre (03/12).
  }

  Future<void> _loadTotalCostsPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool('cellar_show_total_costs') ?? false;
      if (mounted) setState(() => _showTotalCosts = saved);
    } catch (_) {}
  }

  Future<void> _toggleTotalCosts() async {
    HapticFeedback.selectionClick();
    final next = !_showTotalCosts;
    setState(() => _showTotalCosts = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('cellar_show_total_costs', next);
    } catch (_) {}
  }

  Future<void> _loadSortByPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('cellar_sort_by_mode');
      if (saved != null) {
        final mode = CellarSortBy.fromKey(saved);
        if (mounted) setState(() => _sortBy = mode);
      }
    } catch (_) {}
  }

  Future<void> _setSortBy(CellarSortBy newSortBy) async {
    HapticFeedback.selectionClick();
    setState(() => _sortBy = newSortBy);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cellar_sort_by_mode', newSortBy.key);
    } catch (_) {}
  }

  Future<void> _loadViewModePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('cellar_view_mode');
      if (saved != null) {
        final mode = (saved == 'grid') ? CellarViewMode.grid : CellarViewMode.list;
        if (mounted) setState(() => _viewMode = mode);
      }
    } catch (_) {}
  }

  Future<void> _setViewMode(CellarViewMode newMode) async {
    HapticFeedback.selectionClick();
    setState(() => _viewMode = newMode);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cellar_view_mode', newMode.name);
    } catch (_) {}
  }

  Future<void> _loadGroupByPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('cellar_group_by_mode');
      if (saved != null) {
        final mode = CellarGroupBy.values.firstWhere(
          (e) => e.name == saved,
          orElse: () => CellarGroupBy.none,
        );
        if (mounted) setState(() => _groupBy = mode);
      }
    } catch (_) {}
  }

  Future<void> _setGroupBy(CellarGroupBy newGroupBy) async {
    HapticFeedback.selectionClick();
    setState(() {
      _groupBy = newGroupBy;
      _collapsedGroups.clear();
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cellar_group_by_mode', newGroupBy.name);
    } catch (_) {}
  }

  void _toggleGroupCollapse(String key) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_collapsedGroups.contains(key)) {
        _collapsedGroups.remove(key);
      } else {
        _collapsedGroups.add(key);
      }
    });
  }

  void _expandAllGroups() {
    HapticFeedback.selectionClick();
    setState(() {
      _collapsedGroups.clear();
    });
  }

  void _collapseAllGroups(List<CellarGroupSection> sections) {
    HapticFeedback.selectionClick();
    setState(() {
      _collapsedGroups.addAll(sections.map((s) => s.key));
    });
  }

  void _onTabChanged() {
    if (mounted && _tabController != null && _activeTabIndex != _tabController!.index) {
      setState(() {
        _activeTabIndex = _tabController!.index;
        // Reset specific type filter when switching between Vins and Spiritueux
        _filter = _filter.copyWith(wineType: () => null);
      });
    }
  }

  void _updateTabController(int count) {
    if (_tabController == null || _tabController!.length != count) {
      final oldIndex = _tabController?.index ?? 0;
      _tabController?.removeListener(_onTabChanged);
      _tabController?.dispose();
      _tabController = TabController(
        length: count,
        vsync: this,
        initialIndex: oldIndex.clamp(0, count - 1),
      );
      _activeTabIndex = _tabController!.index;
      _tabController!.addListener(_onTabChanged);
    }
  }

  @override
  void dispose() {
    _tabController?.removeListener(_onTabChanged);
    _tabController?.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<Bottle> _filterBottles(List<Bottle> bottleList) {
    final favIds = ref.watch(favoriteWineIdsProvider);

    return bottleList.where((b) {
      // Un vin bu jusqu'à la dernière bouteille reste en base (son journal, son rachat) mais
      // quitte la cave, sans option pour l'y revoir : « je ne veux jamais voir les vins à 0
      // bouteilles […] même pas en avoir l'option. c'est pour ça que l'historique existe ! »
      // (Flavien, 11/10 ; Caro, 04/10).
      if (b.quantity <= 0) return false;
      final wine = b.wine;
      if (wine == null) return true;

      // 0. Favorites filter
      if (_filter.onlyFavorites) {
        final isFav = favIds.contains(b.id) || (favIds.contains(wine.id));
        if (!isFav) return false;
      }

      // 1. Wine or Spirit Type filter
      if (_filter.wineType != null && _filter.wineType!.isNotEmpty) {
        final targetType = _filter.wineType!.toLowerCase();
        final actualType = wine.type.toLowerCase();
        final actualName = wine.name.toLowerCase();

        if (targetType == 'red') {
          if (actualType != 'red' && actualType != 'rouge') return false;
        } else if (targetType == 'white') {
          if (actualType != 'white' && actualType != 'blanc') return false;
        } else if (targetType == 'rose') {
          if (!actualType.contains('ros')) return false;
        } else if (targetType == 'sparkling') {
          if (!actualType.contains('spark') && !actualType.contains('bull') && !actualType.contains('champ')) return false;
        } else if (targetType == 'dessert') {
          if (!actualType.contains('dessert') && !actualType.contains('moell') && !actualType.contains('liquor')) return false;
        } else if (targetType == 'gin') {
          if (!RegExp(r'\bgin\b', caseSensitive: false).hasMatch(actualType) &&
              !RegExp(r'\bgin\b', caseSensitive: false).hasMatch(actualName)) {
            return false;
          }
        } else if (targetType == 'whisky') {
          if (!actualType.contains('whisk') && !actualType.contains('bourbon') && !actualType.contains('scotch') && !actualName.contains('whisk') && !actualName.contains('bourbon')) return false;
        } else if (targetType == 'rum') {
          if (!actualType.contains('rum') && !actualType.contains('rhum') && !actualName.contains('rum') && !actualName.contains('rhum')) return false;
        } else if (targetType == 'vodka') {
          if (!actualType.contains('vodka') && !actualName.contains('vodka')) return false;
        } else if (targetType == 'liqueur') {
          if (!actualType.contains('liqueur') && !actualType.contains('rosolio') && !actualType.contains('amaretto') && !actualName.contains('liqueur') && !actualName.contains('crème de') && !actualName.contains('creme de')) return false;
        } else if (targetType == 'grappa') {
          if (!actualType.contains('grappa') && !actualType.contains('eau-de-vie') && !actualType.contains('eau de vie') && !actualName.contains('grappa') && !actualName.contains('eau de vie') && !actualName.contains('eau-de-vie')) return false;
        } else if (targetType == 'tequila') {
          if (!actualType.contains('tequila') && !actualType.contains('mezcal') && !actualName.contains('tequila') && !actualName.contains('mezcal')) return false;
        } else if (targetType == 'cognac') {
          if (!actualType.contains('cognac') && !actualType.contains('armagnac') && !actualType.contains('calvados') && !actualName.contains('cognac') && !actualName.contains('armagnac') && !actualName.contains('calvados')) return false;
        } else {
          if (actualType != targetType && !actualName.contains(targetType)) return false;
        }
      }

      // 2. Continent filter
      if (_filter.continent != null) {
        final country = wine.country.toLowerCase();
        if (_filter.continent == 'Europe') {
          if (!country.contains('france') &&
              !country.contains('ital') &&
              !country.contains('spain') &&
              !country.contains('espag') &&
              !country.contains('portug') &&
              !country.contains('german') &&
              !country.contains('allemag')) {
            return false;
          }
        } else if (_filter.continent == 'Amériques') {
          if (!country.contains('state') &&
              !country.contains('unis') &&
              !country.contains('usa') &&
              !country.contains('calif') &&
              !country.contains('argentin') &&
              !country.contains('chili') &&
              !country.contains('canada')) {
            return false;
          }
        } else if (_filter.continent == 'Océanie') {
          if (!country.contains('austral') && !country.contains('zealand') && !country.contains('zélande')) {
            return false;
          }
        }
      }

      // 3. Country filter
      if (_filter.country != null) {
        final country = wine.country.toLowerCase();
        if (!country.contains(_filter.country!.toLowerCase())) return false;
      }

      // 4. Grape variety filter
      if (_filter.grape != null) {
        final targetGrape = _filter.grape!.toLowerCase();
        final grapeMatch = wine.grapes.any((g) => g.name.toLowerCase().contains(targetGrape));
        final nameMatch = wine.name.toLowerCase().contains(targetGrape);
        
        bool blendMatch = false;
        if (!grapeMatch && !nameMatch) {
          final resolvedGrapes = GrapeBlendResolver.resolveGrapes(
            existingGrapes: wine.grapes,
            wineType: wine.type,
            appellation: wine.appellation,
            region: wine.region,
            wineName: wine.name,
            producer: wine.producer,
            cuveeParcel: wine.cuveeParcel,
          );
          blendMatch = resolvedGrapes.any((g) => g.name.toLowerCase().contains(targetGrape));
        }

        if (!grapeMatch && !nameMatch && !blendMatch) return false;
      }

      // 5. Appellation / Region filter
      if (_filter.appellation != null) {
        final reg = wine.region.toLowerCase();
        final app = (wine.appellation ?? '').toLowerCase();
        final sub = (wine.subRegion ?? '').toLowerCase();
        final target = _filter.appellation!.toLowerCase();
        if (!reg.contains(target) && !app.contains(target) && !sub.contains(target)) return false;
      }

      // 6. Maturity status filter
      if (_filter.maturityStatus != null) {
        final status = b.windowStatus;
        if (_filter.maturityStatus == 'peak' && status != DrinkWindowStatus.inPeak) return false;
        if (_filter.maturityStatus == 'drink_soon' && status != DrinkWindowStatus.drinkSoon) return false;
        if (_filter.maturityStatus == 'aging' && (status != DrinkWindowStatus.aging && status != DrinkWindowStatus.tooYoung)) return false;
        if (_filter.maturityStatus == 'young' && status != DrinkWindowStatus.tooYoung) return false;
        if (_filter.maturityStatus == 'past' && status != DrinkWindowStatus.pastPeak) return false;
      }

      // 7. Vintage filter
      if (_filter.vintage != null) {
        if (wine.vintage != _filter.vintage) return false;
      }

      // 7. Multi-field search query ("Où est ma bouteille ?")
      if (_searchQuery.isNotEmpty) {
        final queryTokens = _searchQuery.toLowerCase().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
        
        for (final token in queryTokens) {
          final matchName = wine.name.toLowerCase().contains(token);
          final matchProd = (wine.producer ?? '').toLowerCase().contains(token);
          final matchReg = wine.region.toLowerCase().contains(token);
          final matchSubReg = (wine.subRegion ?? '').toLowerCase().contains(token);
          final matchApp = (wine.appellation ?? '').toLowerCase().contains(token);
          final matchCountry = wine.country.toLowerCase().contains(token);
          final matchVintage = wine.vintage != null && wine.vintage.toString().contains(token);
          final matchGrapes = wine.grapes.any((g) => g.name.toLowerCase().contains(token));
          final matchRack = (b.rack ?? '').toLowerCase().contains(token);
          final matchShelf = (b.shelf ?? '').toLowerCase().contains(token);
          final matchPosition = (b.position ?? '').toLowerCase().contains(token);
          final matchPurchaseLoc = (b.purchaseLocation ?? '').toLowerCase().contains(token);
          final matchNotes = (b.notes ?? '').toLowerCase().contains(token);
          final matchTastingNotes = (wine.tastingNotes ?? '').toLowerCase().contains(token);

          final tokenMatches = matchName ||
              matchProd ||
              matchReg ||
              matchSubReg ||
              matchApp ||
              matchCountry ||
              matchVintage ||
              matchGrapes ||
              matchRack ||
              matchShelf ||
              matchPosition ||
              matchPurchaseLoc ||
              matchNotes ||
              matchTastingNotes;

          if (!tokenMatches) return false;
        }
      }

      return true;
    }).toList();
  }

  List<Widget> _buildLocationSummaryChips(List<Bottle> bottleList, {dynamic lang = 'fr'}) {
    final code = codeDeLangue(lang);
    final isFr = code == 'fr';
    final isLa = code == 'la';

    final currentCellarId = ref.watch(currentCellarIdProvider);
    final furnitures = currentCellarId != null
        ? (ref.watch(cellarFurnitureProvider(currentCellarId)).value ?? const <CellarFurniture>[])
        : const <CellarFurniture>[];
    final furnitureMap = {for (final f in furnitures) f.id: f};

    final Map<String, int> locations = {};
    for (final b in bottleList) {
      String loc = isLa ? 'Inordinatum' : (trSi(isFr, 'Non classé', 'Unassigned'));
      if (b.furnitureId != null && b.furnitureId!.isNotEmpty) {
        final f = furnitureMap[b.furnitureId];
        final fName = f?.name ?? (isLa ? 'Armarium' : (trSi(isFr, 'Meuble', 'Furniture')));
        if (b.furnitureSlot != null && b.furnitureSlot!.isNotEmpty) {
          final slotStr = b.furnitureSlot!;
          final lower = slotStr.trim().toLowerCase();
          String slotDesc;
          if (f?.isCupboard == true) {
            if (lower.startsWith('etagere') || lower.startsWith('étagère') || lower.startsWith('niveau') || lower.startsWith('shelf')) {
              slotDesc = slotStr.trim();
            } else {
              final parsed = CellarFurniture.parseSlotCode(slotStr);
              if (parsed != null) {
                slotDesc = isLa ? 'Tabula ${parsed.row + 1}' : (trSi(isFr, 'Étagère {v1}', 'Shelf {v1}', {'v1': parsed.row + 1}));
              } else {
                final match = RegExp(r'\d+').firstMatch(slotStr);
                slotDesc = match != null
                    ? (isLa ? 'Tabula ${match.group(0)}' : (trSi(isFr, 'Étagère {v1}', 'Shelf {v1}', {'v1': match.group(0)})))
                    : slotStr;
              }
            }
          } else {
            slotDesc = CellarFurniture.describeSlotCode(slotStr, isFr);
          }
          loc = '📍 $fName ($slotDesc)';
        } else {
          loc = '📍 $fName';
        }
      } else if (b.furnitureSlot != null && b.furnitureSlot!.isNotEmpty) {
        loc = '📍 ${CellarFurniture.describeSlotCode(b.furnitureSlot!, isFr)}';
      } else if (b.rack != null && b.rack!.isNotEmpty) {
        loc = isLa ? '📍 Loculamentum ${b.rack}' : '📍 ${Bottle.nomDuCasier(b.rack!, isFr)}';
        if (b.shelf != null && b.shelf!.isNotEmpty) {
          loc += isLa ? ' • Tabula ${b.shelf}' : ' • ${Bottle.nomDeLaTablette(b.shelf!, isFr)}';
        }
      } else if (b.shelf != null && b.shelf!.isNotEmpty) {
        loc = isLa ? '📍 Tabula ${b.shelf}' : '📍 ${Bottle.nomDeLaTablette(b.shelf!, isFr)}';
      }
      locations[loc] = (locations[loc] ?? 0) + b.quantity;
    }

    return locations.entries.map((e) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          isLa ? '${e.key} (${e.value} amp.)' : '${e.key} (${e.value} btl)',
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
        ),
      );
    }).toList();
  }

  Widget _buildLocationSummaryHeader(ThemeData theme, List<Bottle> filteredList, {dynamic lang = 'fr'}) {
    if (_searchQuery.isEmpty) return const SizedBox.shrink();

    final totalCount = filteredList.fold<int>(0, (sum, b) => sum + b.quantity);
    final code = codeDeLangue(lang);
    final isFr = code == 'fr';
    final isLa = code == 'la';

    final headerText = isLa
        ? '$totalCount ${totalCount > 1 ? "ampullae inventae" : "ampulla inventa"} (${filteredList.length} ${filteredList.length > 1 ? "vina" : "vinum"})'
        : '${totalCount > 1 ? trSi(isFr, '{n} bouteilles trouvées', '{n} bottles found', {'n': totalCount}) : trSi(isFr, '{n} bouteille trouvée', '{n} bottle found', {'n': totalCount})} '
            '(${filteredList.length > 1 ? trSi(isFr, '{n} références', '{n} references', {'n': filteredList.length}) : trSi(isFr, '{n} référence', '{n} reference', {'n': filteredList.length})})';

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFD4AF37).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.saved_search, size: 20, color: Color(0xFFD4AF37)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  headerText,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: _buildLocationSummaryChips(filteredList, lang: lang),
          ),
        ],
      ),
    );
  }

  /// La devise du compte (Profil → Réglages), dans laquelle la cave compte sa valeur.
  String get _devise {
    final d = (ref.read(currentUserProvider)?.userMetadata?['default_currency'] as String?)?.toUpperCase();
    return CurrencyHelper.supportedCurrencies.any((c) => c.code == d) ? d! : 'EUR';
  }

  static double _hauteurDesCartes(BuildContext context) =>
      CellarScreen.hauteurDesCartes((MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 3.0));

  /// Rien sur le téléphone, et le serveur ne répond pas : une cave jamais ouverte ici.
  /// Le nom de la cave passe avant le décor : le chameau de Noël ne se montre que s'il tient à côté.
  static bool _leNomTientAvecLeChameau(BuildContext context, String nom, double largeur) {
    final texte = TextPainter(
      text: TextSpan(text: nom, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    // Les marges, la flèche et le chameau avec leurs écarts.
    final besoin = texte.width + 8 + 28 + 34;
    texte.dispose();
    return besoin <= largeur;
  }

  Widget _pasDeReseau(VoidCallback reessayer) => SingleChildScrollView(
        child: ChatmelierOfflineAntennaWidget(
          title: tr('Chatmelier cherche du réseau…', 'Chatmelier is looking for a connection…'),
          message: tr('Cette cave n\'a pas encore été ouverte sur ce téléphone : il faut du réseau une première fois. Ensuite, elle reste là, même sans connexion.',
              'This cellar hasn\'t been opened on this phone yet: it needs a connection the first time. After that it stays here, even offline.'),
          onRetry: reessayer,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final langCode = Localizations.localeOf(context).languageCode;
    
    final cellarsAsync = ref.watch(userCellarsProvider);
    final currentCellarId = ref.watch(currentCellarIdProvider);
    final activeRole = ref.watch(currentCellarRoleProvider);
    final isViewOnly = activeRole == 'viewer';

    final cellarsList = cellarsAsync.value ?? const [];
    
    String? resolvedCellarId = currentCellarId;
    String currentDisplayName = cellarsList.isEmpty
        ? (l10n?.emptyCellarButton ?? (trSi(isFr, 'Créer une cave', 'Create a cellar')))
        : (l10n?.navCellar ?? (trSi(isFr, 'Cave', 'Cellar')));
    String? currentWifiSsid;

    if (cellarsList.isNotEmpty) {
      final existsInList = cellarsList.any((item) {
        final cMap = item['cellars'];
        final id = cMap is Map ? cMap['id']?.toString() : item['cellar_id']?.toString();
        return id == resolvedCellarId;
      });

      if (resolvedCellarId == null || !existsInList) {
        final first = cellarsList.first;
        final cMap = first['cellars'];
        if (cMap is Map) {
          resolvedCellarId = cMap['id']?.toString();
          final raw = cMap['name']?.toString() ?? (l10n?.navCellar ?? (trSi(isFr, 'Cave', 'Cellar')));
          currentDisplayName = (raw == 'Ma Cave' || raw == 'My Cellar' || raw == 'Cella Mea')
              ? (l10n?.defaultCellarName ?? raw)
              : raw;
        } else {
          resolvedCellarId = first['cellar_id']?.toString();
        }
        if (resolvedCellarId != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              ref.read(currentCellarIdProvider.notifier).state = resolvedCellarId;
            }
          });
        }
      } else {
        for (final item in cellarsList) {
          final cMap = item['cellars'];
          if (cMap is Map && cMap['id']?.toString() == resolvedCellarId) {
            final raw = cMap['name']?.toString() ?? (l10n?.navCellar ?? (trSi(isFr, 'Cave', 'Cellar')));
            currentDisplayName = (raw == 'Ma Cave' || raw == 'My Cellar' || raw == 'Cella Mea')
                ? (l10n?.defaultCellarName ?? raw)
                : raw;
            currentWifiSsid = cMap['wifi_ssid'] as String?;
            break;
          }
        }
      }
    }

    final activeCellarId = resolvedCellarId;
    final bottles = ref.watch(bottlesProvider(activeCellarId));
    // Effet de bord silencieux : réécrit en base les apogées que la correction juge
    // fausses, au bénéfice des lecteurs qui n'ont pas cette correction — version web,
    // versions installées plus anciennes, exports.
    ref.watch(apogeeBackfillProvider);
    ref.watch(elevageBackfillProvider);

    final canPopCellar = !_showSearchBar && !(_tabController != null && _tabController!.index > 0);

    return PopScope(
      canPop: canPopCellar,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_showSearchBar) {
          setState(() {
            _showSearchBar = false;
            _searchQuery = '';
            _searchController.clear();
          });
          return;
        }
        if (_tabController != null && _tabController!.index > 0) {
          _tabController!.animateTo(0);
          return;
        }
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
        title: LayoutBuilder(builder: (context, place) => InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => CellarSwitcherSheet.show(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Le chameau de Noël, seulement s'il laisse la place du nom (« Ma C… », 24/12).
                    if (ref.watch(estNoelActifProvider) && _leNomTientAvecLeChameau(context, currentDisplayName, place.maxWidth)) ...[
                      const ChatmelierSeasonalLogo(size: 28),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        currentDisplayName,
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
                if (currentWifiSsid != null && currentWifiSsid.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.wifi, size: 11, color: Color(0xFF1976D2)),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          'Wi-Fi : "$currentWifiSsid"',
                          style: const TextStyle(fontSize: 10.5, color: Color(0xFF1976D2), fontWeight: FontWeight.w500),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        )),
        actions: [
          _GestesSerres(gestes: [
          // Notification Bell with live badge
          const NotificationBellButton(),
          // Mon Atlas (planisphère à gratter cave + dégustations)
          IconButton(
            key: const Key('cellar_atlas_button'),
            icon: const Icon(Icons.public_rounded, color: Color(0xFFD4AF37)),
            tooltip: trSi(isFr, 'Mon Atlas', 'My Atlas'),
            onPressed: () => context.push('/atlas'),
          ),
          // Mode Shelves (Meubles & Rayonnages)
          IconButton(
            icon: const Icon(Icons.shelves, color: Color(0xFFD4AF37)),
            tooltip: trSi(isFr, 'Mes étagères', 'My shelves'),
            onPressed: () {
              final cid = currentCellarId;
              if (cid != null) {
                ShelfGridViewSheet.show(context, cellarId: cid);
              }
            },
          ),
          // Voice Dictation
          // View Mode Selector (Grid / Liste)
          PopupMenuButton<CellarViewMode>(
            icon: Icon(
              _viewMode == CellarViewMode.grid ? Icons.grid_view : Icons.view_list,
            ),
            tooltip: trSi(isFr, 'Mode d\'affichage (Grille / Liste)', 'View mode (Grid / List)'),
            initialValue: _viewMode,
            onSelected: _setViewMode,
            itemBuilder: (context) => [
              PopupMenuItem(
                value: CellarViewMode.grid,
                child: Row(
                  children: [
                    const Icon(Icons.grid_view, size: 20),
                    const SizedBox(width: 12),
                    Text(l10n?.cellarGridView ?? (trSi(isFr, 'Grille', 'Grid'))),
                  ],
                ),
              ),
              PopupMenuItem(
                value: CellarViewMode.list,
                child: Row(
                  children: [
                    const Icon(Icons.view_list, size: 20),
                    const SizedBox(width: 12),
                    Text(l10n?.cellarListView ?? (trSi(isFr, 'Liste', 'List'))),
                  ],
                ),
              ),
            ],
          ),
          ]),
        ],
      ),
      body: Column(
        children: [
          const OfflineSyncBanner(),
          const CellarProximityBanner(),
          // View-only banner for shared cellars
          if (isViewOnly)
            Container(
              width: double.infinity,
              color: theme.colorScheme.tertiaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.visibility, size: 16, color: theme.colorScheme.onTertiaryContainer),
                  const SizedBox(width: 8),
                  Text(
                    trSi(isFr, 'Mode consultation (lecture seule)', 'Consultation mode (read-only)'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onTertiaryContainer,
                    ),
                  ),
                ],
              ),
            ),

          // Search bar
          if (_showSearchBar)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: TextField(
                controller: _searchController,
                autofocus: true,
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  hintText: l10n?.searchWinePlaceholder ?? (trSi(isFr, 'Rechercher un millésime, domaine, appellation...', 'Search vintage, estate, appellation...')),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(tooltip: tr('Effacer', 'Clear'), 
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ),

          // Bottle grid, list or empty state.
          // Tant que la liste des caves n'est pas arrivée (démarrage, réseau lent ou coupé),
          // ce n'est pas « aucune cave » : l'accueil « Créer ma première cave » s'affichait
          // alors quelques secondes chez quelqu'un qui en a déjà, de quoi en créer une en double.
          if (!cellarsAsync.hasValue)
            Expanded(
              child: cellarsAsync.hasError
                  ? _pasDeReseau(() => ref.invalidate(userCellarsProvider))
                  // Les caves arrivent : la forme de la liste, pas un rond (03/12) ; le même squelette continue
                  // pendant que les bouteilles arrivent, sans second rond.
                  : const SqueletteDeListe(),
            )
          else if (cellarsList.isEmpty)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: const Color(0xFF8B1E3F).withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.wine_bar, size: 64, color: Color(0xFF8B1E3F)),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        trSi(isFr, 'Bienvenue sur Chatmelier 🍷', 'Welcome to Chatmelier 🍷'),
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        trSi(isFr, 'Pour commencer à gérer vos bouteilles, créez votre première cave à vin personnalisée.', 'To start managing your bottles, create your first custom wine cellar.'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.textTheme.bodySmall?.color,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 28),
                      FilledButton.icon(
                        icon: const Icon(Icons.add),
                        label: Text(trSi(isFr, 'Créer ma première cave', 'Create my first cellar')),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                          backgroundColor: const Color(0xFF8B1E3F),
                        ),
                        onPressed: () => montrerAvecMessages(
          context,
          builder: (ctx) => const CreateCellarDialog(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: bottles.when(
                data: (bottleList) {
                  if (bottleList.isEmpty) {
                    // La cave vide (03/12) : le geste d'abord — scanner sa première bouteille —, l'import
                    // ensuite ; plus de « Touchez Actions Cave », un menu que personne ne trouvait par ce nom.
                    return EmptyState(
                      icon: Icons.wine_bar_outlined,
                      title: isViewOnly ? trSi(isFr, 'Aucune bouteille', 'No bottles') : trSi(isFr, 'Votre cave est vide', 'Your cellar is empty'),
                      subtitle: isViewOnly
                          ? (trSi(isFr, 'Cette cave est vide', 'This cellar is empty'))
                          : (trSi(isFr, 'Photographiez l\'étiquette d\'une bouteille : Chatmelier remplit sa fiche et vous dit quand l\'ouvrir.',
                              'Take a photo of a bottle\'s label: Chatmelier fills in its details and tells you when to open it.')),
                      action: isViewOnly
                          ? null
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FilledButton.icon(
                                  key: const ValueKey('scanner-ma-premiere-bouteille'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF8B1E3F),
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(0, 52),
                                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  ),
                                  icon: const Icon(Icons.add_a_photo_outlined),
                                  label: Text(trSi(isFr, 'Scanner ma première bouteille', 'Scan my first bottle'),
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                  onPressed: () => context.push('/scan'),
                                ),
                                const SizedBox(height: 10),
                                TextButton.icon(
                                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                                  icon: const Icon(Icons.table_chart_outlined, size: 18),
                                  label: Text(trSi(isFr, 'Ou importer ma liste (Excel, CSV, texte)', 'Or import my list (Excel, CSV, text)')),
                                  onPressed: () {
                                    context.push('/cellar/import-excel?cellarId=${currentCellarId ?? ""}');
                                  },
                                ),
                              ],
                            ),
                    );
                  }

                  final (wineBottles, spiritBottles) = _vinsEtSpiritueux(bottleList);
                  final hasWines = wineBottles.isNotEmpty;
                  final hasSpirits = spiritBottles.isNotEmpty;
                  final hasBoth = hasWines && hasSpirits;

                  _updateTabController(hasBoth ? 2 : 1);
                  final isSpiritsView = hasBoth ? (_activeTabIndex == 1) : (!hasWines && hasSpirits);
                  final displayedBottles = isSpiritsView ? spiritBottles : wineBottles;

                  return Column(
                    children: [
                      // Search button to the left of the Vins / Spiritueux selector
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                        child: Row(
                          children: [
                            // Search toggle button
                            Material(
                              color: _showSearchBar
                                  ? const Color(0xFF8B1E3F)
                                  : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _showSearchBar = !_showSearchBar;
                                    if (!_showSearchBar) {
                                      _searchQuery = '';
                                      _searchController.clear();
                                    }
                                  });
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _showSearchBar ? Icons.search_off : Icons.search,
                                        size: 20,
                                        color: _showSearchBar ? Colors.white : theme.colorScheme.onSurface,
                                      ),
                                      if (_searchQuery.isNotEmpty) ...[
                                        const SizedBox(width: 4),
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFD4AF37),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),

                            // Swipeable category tabs or single view header
                            if (hasBoth)
                              Expanded(
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: TabBar(
                                    controller: _tabController,
                                    indicator: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      color: const Color(0xFF8B1E3F),
                                    ),
                                    labelColor: Colors.white,
                                    unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
                                    indicatorSize: TabBarIndicatorSize.tab,
                                    dividerColor: Colors.transparent,
                                    tabs: [
                                      Tab(
                                        height: 38,
                                        // Texte agrandi du téléphone : le libellé rétrécit plutôt que de déborder.
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(l10n?.cellarWinesTab ?? (trSi(isFr, '🍷 Vins', '🍷 Wines')), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: _activeTabIndex == 0
                                                    ? Colors.white.withValues(alpha: 0.25)
                                                    : const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                              child: Text(
                                                '${wineBottles.fold<int>(0, (sum, b) => sum + b.quantity)}',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: _activeTabIndex == 0 ? Colors.white : accentLisible(context, const Color(0xFF8B1E3F)),
                                                ),
                                              ),
                                            ),
                                          ],
                                          ),
                                        ),
                                      ),
                                      Tab(
                                        height: 38,
                                        // Texte agrandi du téléphone : le libellé rétrécit plutôt que de déborder.
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(l10n?.cellarSpiritsTab ?? (trSi(isFr, '🥃 Spiritueux', '🥃 Spirits')), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: _activeTabIndex == 1
                                                    ? Colors.white.withValues(alpha: 0.25)
                                                    : const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                              child: Text(
                                                '${spiritBottles.fold<int>(0, (sum, b) => sum + b.quantity)}',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: _activeTabIndex == 1 ? Colors.white : accentLisible(context, const Color(0xFF8B1E3F)),
                                                ),
                                              ),
                                            ),
                                          ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else
                              Expanded(
                                child: Container(
                                  height: 38,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  alignment: Alignment.centerLeft,
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        isSpiritsView
                                            ? (l10n?.cellarSpiritsTab ?? (trSi(isFr, '🥃 Spiritueux', '🥃 Spirits')))
                                            : (l10n?.cellarWinesTab ?? (trSi(isFr, '🍷 Vins', '🍷 Wines'))),
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF8B1E3F).withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          '${displayedBottles.fold<int>(0, (sum, b) => sum + b.quantity)}',
                                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFF8B1E3F))),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                      // Filter chips row
                      _buildFilterRow(
                        theme: theme,
                        l10n: l10n,
                        isSpiritsView: isSpiritsView,
                        displayedBottles: displayedBottles,
                        currentDisplayName: currentDisplayName,
                        isFr: isFr,
                      ),

                      // Swipeable or single bottle view
                      Expanded(
                        child: hasBoth
                            ? TabBarView(
                                controller: _tabController,
                                children: [
                                  _buildBottleView(
                                    theme: theme,
                                    sourceBottles: wineBottles,
                                    activeCellarId: activeCellarId ?? '',
                                    isViewOnly: isViewOnly,
                                    isFr: isFr,
                                    langCode: langCode,
                                    l10n: l10n,
                                  ),
                                  _buildBottleView(
                                    theme: theme,
                                    sourceBottles: spiritBottles,
                                    activeCellarId: activeCellarId ?? '',
                                    isViewOnly: isViewOnly,
                                    isFr: isFr,
                                    langCode: langCode,
                                    l10n: l10n,
                                  ),
                                ],
                              )
                            : _buildBottleView(
                                theme: theme,
                                sourceBottles: isSpiritsView ? spiritBottles : wineBottles,
                                activeCellarId: activeCellarId ?? '',
                                isViewOnly: isViewOnly,
                                isFr: isFr,
                                langCode: langCode,
                                l10n: l10n,
                              ),
                      ),
                    ],
                  );
                },
                loading: () => const SqueletteDeListe(),
                error: (_, __) => _pasDeReseau(() => ref.invalidate(bottlesProvider(activeCellarId))),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterRow({
    required ThemeData theme,
    required AppLocalizations? l10n,
    required bool isSpiritsView,
    required List<Bottle> displayedBottles,
    required String currentDisplayName,
    required bool isFr,
  }) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          // 1. Prominent unnamed filter icon button with badge
          InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => CellarFilterSheet(
                  initialFilter: _filter,
                  bottles: displayedBottles,
                  onApply: (newFilter) => setState(() => _filter = newFilter),
                ),
              );
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _filter.activeFilterCount > 0
                    ? const Color(0xFF8B1E3F).withValues(alpha: 0.18)
                    : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _filter.activeFilterCount > 0
                      ? const Color(0xFF8B1E3F)
                      : theme.dividerColor.withValues(alpha: 0.4),
                  width: 1.5,
                ),
              ),
              child: Badge(
                isLabelVisible: _filter.activeFilterCount > 0,
                backgroundColor: const Color(0xFFD4AF37),
                textColor: Colors.black,
                label: Text(
                  '${_filter.activeFilterCount}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10),
                ),
                child: Icon(
                  Icons.tune,
                  size: 20,
                  color: _filter.activeFilterCount > 0
                      ? const Color(0xFF8B1E3F)
                      : theme.colorScheme.onSurface,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),


          // 2. Adaptive filter chips: Wines vs Spirits
          if (!isSpiritsView) ...[
            // Food Pairing Sommelier Matcher Shortcut - prominent at the very front!
            ActionChip(
              avatar: const Text('🍽️', style: TextStyle(fontSize: 14)),
              label: Text(
                l10n?.cellarPairWithDish ?? (trSi(isFr, 'Quel vin pour mon plat ?', 'Pair wine with dish')),
                style: TextStyle(fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFFD4AF37))),
              ),
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF2B221E)
                : const Color(0xFFFAF0E6),
              side: const BorderSide(color: Color(0xFFD4AF37), width: 1.2),
              onPressed: () {
                HapticFeedback.mediumImpact();
                CellarFoodPairingSheet.show(
                  context,
                  bottles: displayedBottles,
                  cellarName: currentDisplayName,
                );
              },
            ),
            const SizedBox(width: 8),

            // Choisir ensemble (28/10) : la table du restaurant, dans la cave — QR, code,
            // matchmaker. Remplace l'accord multi-palais, qui ne connaissait que les convives
            // saisis sur ce téléphone.
            ActionChip(
              avatar: const Text('👥', style: TextStyle(fontSize: 14)),
              label: Text(
                trSi(isFr, 'Choisir ensemble', 'Choose together'),
                style: TextStyle(fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFF8B1E3F))),
              ),
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF2B1E22)
                : const Color(0xFFFBF0F2),
              side: const BorderSide(color: Color(0xFF8B1E3F), width: 1.2),
              onPressed: () {
                HapticFeedback.mediumImpact();
                ChoisirEnsemble.ouvrir(context, ref, bouteilles: displayedBottles, nomDeLaCave: currentDisplayName);
              },
            ),
            const SizedBox(width: 8),

            // Déguster à plusieurs (31/12) : chacun note en secret, puis tout se révèle.
            ActionChip(
              avatar: const Text('🍷', style: TextStyle(fontSize: 14)),
              label: Text(
                trSi(isFr, 'Déguster à plusieurs', 'Taste together'),
                style: TextStyle(fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFF8B1E3F))),
              ),
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF2B1E22)
                : const Color(0xFFFBF0F2),
              side: const BorderSide(color: Color(0xFF8B1E3F), width: 1.2),
              onPressed: () {
                HapticFeedback.mediumImpact();
                DegusterAPlusieurs.ouvrir(context, ref, bouteilles: displayedBottles, nomDeLaCave: currentDisplayName);
              },
            ),
            const SizedBox(width: 8),

            // « Équilibre de ma cave » est sorti de cette rangée, où il se coupait (03/12) : il est dans le
            // menu du « + » et dans Profil → Outils.

            // All Wine Types
            FilterChip(
              label: Text(l10n?.filterAll ?? (trSi(isFr, 'Tous', 'All'))),
              selected: _filter.wineType == null && !_filter.onlyFavorites,
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                if (selected) {
                  setState(() => _filter = _filter.copyWith(wineType: () => null, onlyFavorites: false));
                }
              },
            ),
            const SizedBox(width: 6),

            // Favoris FilterChip
            FilterChip(
              avatar: const Text('❤️', style: TextStyle(fontSize: 12)),
              label: Text(l10n?.cellarFavorites ?? (trSi(isFr, 'Favoris', 'Favorites'))),
              selected: _filter.onlyFavorites,
              selectedColor: Colors.pink.withValues(alpha: 0.18),
              checkmarkColor: Colors.pink,
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(onlyFavorites: selected));
              },
            ),
            const SizedBox(width: 6),

            // Red
            FilterChip(
              avatar: const _PastilleDeCouleur(Color(0xFF8B1E3F)),
              label: Text(l10n?.filterRed ?? (trSi(isFr, 'Rouge', 'Red'))),
              selected: _filter.wineType == 'red',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'red' : null));
              },
            ),
            const SizedBox(width: 6),

            // White
            FilterChip(
              avatar: const _PastilleDeCouleur(Color(0xFFE8D08D)),
              label: Text(l10n?.filterWhite ?? (trSi(isFr, 'Blanc', 'White'))),
              selected: _filter.wineType == 'white',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'white' : null));
              },
            ),
            const SizedBox(width: 6),

            // Rosé
            FilterChip(
              avatar: const _PastilleDeCouleur(Color(0xFFF48FB1)),
              label: Text(l10n?.filterRose ?? (trSi(isFr, 'Rosé', 'Rosé'))),
              selected: _filter.wineType == 'rose',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'rose' : null));
              },
            ),
            const SizedBox(width: 6),

            // Sparkling
            FilterChip(
              avatar: const _PastilleDeCouleur(Color(0xFFD4AF37)),
              label: Text(l10n?.filterSparkling ?? (trSi(isFr, 'Bulles', 'Sparkling'))),
              selected: _filter.wineType == 'sparkling',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'sparkling' : null));
              },
            ),
          ] else ...[
            // All Spirits
            FilterChip(
              label: Text(l10n?.filterAll ?? (trSi(isFr, 'Tous', 'All'))),
              selected: _filter.wineType == null,
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                if (selected) {
                  setState(() => _filter = _filter.copyWith(wineType: () => null, onlyFavorites: false));
                }
              },
            ),
            const SizedBox(width: 6),

            // Favoris FilterChip
            FilterChip(
              avatar: const Text('❤️', style: TextStyle(fontSize: 12)),
              label: Text(l10n?.cellarFavorites ?? (trSi(isFr, 'Favoris', 'Favorites'))),
              selected: _filter.onlyFavorites,
              selectedColor: Colors.pink.withValues(alpha: 0.18),
              checkmarkColor: Colors.pink,
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(onlyFavorites: selected));
              },
            ),
            const SizedBox(width: 6),

            // Gin
            FilterChip(
              avatar: const Text('🍸', style: TextStyle(fontSize: 12)),
              label: const Text('Gin'),
              selected: _filter.wineType == 'gin',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'gin' : null));
              },
            ),
            const SizedBox(width: 6),

            // Whisky
            FilterChip(
              avatar: const Text('🥃', style: TextStyle(fontSize: 12)),
              label: const Text('Whisky'),
              selected: _filter.wineType == 'whisky',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'whisky' : null));
              },
            ),
            const SizedBox(width: 6),

            // Rhum
            FilterChip(
              avatar: const Text('🍹', style: TextStyle(fontSize: 12)),
              label: Text(trSi(isFr, 'Rhum', 'Rum')),
              selected: _filter.wineType == 'rum',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'rum' : null));
              },
            ),
            const SizedBox(width: 6),

            // Vodka
            FilterChip(
              avatar: const Text('🧊', style: TextStyle(fontSize: 12)),
              label: const Text('Vodka'),
              selected: _filter.wineType == 'vodka',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'vodka' : null));
              },
            ),
            const SizedBox(width: 6),

            // Liqueur
            FilterChip(
              avatar: const Text('🌿', style: TextStyle(fontSize: 12)),
              label: const Text('Liqueur'),
              selected: _filter.wineType == 'liqueur',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'liqueur' : null));
              },
            ),
            const SizedBox(width: 6),

            // Grappa / Eau-de-vie
            FilterChip(
              avatar: const Text('🍇', style: TextStyle(fontSize: 12)),
              label: const Text('Grappa / Eau-de-vie'),
              selected: _filter.wineType == 'grappa',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'grappa' : null));
              },
            ),
            const SizedBox(width: 6),

            // Tequila
            FilterChip(
              avatar: const Text('🌵', style: TextStyle(fontSize: 12)),
              label: const Text('Tequila'),
              selected: _filter.wineType == 'tequila',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'tequila' : null));
              },
            ),
            const SizedBox(width: 6),

            // Cognac / Armagnac
            FilterChip(
              avatar: const Text('🍷', style: TextStyle(fontSize: 12)),
              label: const Text('Cognac / Armagnac'),
              selected: _filter.wineType == 'cognac',
              selectedColor: accentLisible(context, const Color(0xFF8B1E3F)).withAlpha(40),
              checkmarkColor: accentLisible(context, const Color(0xFF8B1E3F)),
              onSelected: (selected) {
                HapticFeedback.selectionClick();
                setState(() => _filter = _filter.copyWith(wineType: () => selected ? 'cognac' : null));
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSortButton(ThemeData theme, dynamic lang, [AppLocalizations? l10n]) {
    final sortLabel = l10n?.cellarSort ?? (lang == 'fr' || lang == true ? 'Trier' : 'Sort');
    return PopupMenuButton<CellarSortBy>(
      tooltip: sortLabel,
      initialValue: _sortBy,
      onSelected: _setSortBy,
      itemBuilder: (context) => CellarSortBy.values.map((sb) {
        final isSelected = _sortBy == sb;
        return PopupMenuItem<CellarSortBy>(
          value: sb,
          child: Row(
            children: [
              Icon(sb.icon, size: 18, color: isSelected ? accentLisible(context, const Color(0xFFD4AF37)) : null),
              const SizedBox(width: 10),
              Text(
                sb.localizedLabel(lang),
                style: TextStyle(
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  color: isSelected ? accentLisible(context, const Color(0xFFD4AF37)) : null,
                ),
              ),
              if (isSelected) ...[
                const Spacer(),
                Icon(Icons.check, size: 16, color: accentLisible(context, const Color(0xFFD4AF37))),
              ]
            ],
          ),
        );
      }).toList(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: _sortBy != CellarSortBy.recentlyAdded
              ? const Color(0xFFD4AF37).withValues(alpha: 0.18)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _sortBy != CellarSortBy.recentlyAdded
                ? const Color(0xFFD4AF37)
                : theme.dividerColor.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _sortBy.icon,
              size: 14,
              color: _sortBy != CellarSortBy.recentlyAdded ? accentLisible(context, const Color(0xFFD4AF37)) : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text(
              sortLabel,
              style: TextStyle(
                fontSize: 12,
                fontWeight: _sortBy != CellarSortBy.recentlyAdded ? FontWeight.bold : FontWeight.w500,
                color: _sortBy != CellarSortBy.recentlyAdded ? accentLisible(context, const Color(0xFFD4AF37)) : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down,
              size: 14,
              color: _sortBy != CellarSortBy.recentlyAdded ? accentLisible(context, const Color(0xFFD4AF37)) : theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupByButton(ThemeData theme, dynamic lang, [AppLocalizations? l10n]) {
    final catLabel = l10n?.cellarCategories ?? (lang == 'fr' || lang == true ? 'Catégories' : 'Categories');
    return PopupMenuButton<CellarGroupBy>(
      tooltip: catLabel,
      initialValue: _groupBy,
      onSelected: _setGroupBy,
      itemBuilder: (context) => CellarGroupBy.values.map((gb) {
        final isSelected = _groupBy == gb;
        return PopupMenuItem<CellarGroupBy>(
          value: gb,
          child: Row(
            children: [
              Icon(gb.icon, size: 18, color: isSelected ? accentLisible(context, const Color(0xFF8B1E3F)) : null),
              const SizedBox(width: 10),
              Text(
                gb.localizedLabel(lang),
                style: TextStyle(
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  color: isSelected ? accentLisible(context, const Color(0xFF8B1E3F)) : null,
                ),
              ),
              if (isSelected) ...[
                const Spacer(),
                Icon(Icons.check, size: 16, color: accentLisible(context, const Color(0xFF8B1E3F))),
              ]
            ],
          ),
        );
      }).toList(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: _groupBy != CellarGroupBy.none
              ? const Color(0xFF8B1E3F).withValues(alpha: 0.15)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _groupBy != CellarGroupBy.none
                ? const Color(0xFF8B1E3F)
                : theme.dividerColor.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _groupBy != CellarGroupBy.none ? _groupBy.icon : Icons.folder_copy_outlined,
              size: 14,
              color: _groupBy != CellarGroupBy.none ? accentLisible(context, const Color(0xFF8B1E3F)) : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text(
              catLabel,
              style: TextStyle(
                fontSize: 12,
                fontWeight: _groupBy != CellarGroupBy.none ? FontWeight.bold : FontWeight.w500,
                color: _groupBy != CellarGroupBy.none ? accentLisible(context, const Color(0xFF8B1E3F)) : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down,
              size: 14,
              color: _groupBy != CellarGroupBy.none ? accentLisible(context, const Color(0xFF8B1E3F)) : theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottleView({
    required ThemeData theme,
    required List<Bottle> sourceBottles,
    required String activeCellarId,
    required bool isViewOnly,
    required bool isFr,
    String? langCode,
    AppLocalizations? l10n,
  }) {
    final cle = (sourceBottles, _filter, ref.watch(favoriteWineIdsProvider), _searchQuery, _sortBy, _groupBy, langCode, isFr, _devise);
    var vue = _vues[cle];
    if (vue == null) {
      if (_vues.length > 3) _vues.clear();
      final filtrees = _filterBottles(sourceBottles);
      final triees = _sortBy.sort(filtrees);
      vue = _vues[cle] = _VueDeLaCave(
        filtrees: filtrees,
        triees: triees,
        totalBouteilles: triees.fold<int>(0, (sum, b) => sum + b.quantity),
        valeur: valeurDesBouteilles(triees, devise: _devise),
        sections: _groupBy == CellarGroupBy.none
            ? const []
            : CellarGroupEngine.partitionBottles(
                triees,
                _groupBy,
                sortBy: _sortBy,
                lang: langCode ?? (trSi(isFr, 'fr', 'en')),
              ),
      );
    }
    final filteredList = vue.filtrees;

    // Tout est bu : la cave le dit, et l'historique est au Journal.
    if (filteredList.isEmpty && sourceBottles.isNotEmpty && sourceBottles.every((b) => b.quantity <= 0)) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              tr('Toutes ces bouteilles sont bues.', 'All these bottles have been drunk.'),
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            TextButton.icon(
              icon: const Icon(Icons.menu_book_outlined, size: 16),
              label: Text(tr('Les retrouver dans le Journal', 'Find them in your Journal')),
              onPressed: () => context.go('/journal'),
            ),
          ],
        ),
      );
    }

    if (filteredList.isEmpty) {
      if (sourceBottles.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              l10n?.cellarNoBottlesCategory ?? (trSi(isFr, 'Aucune bouteille dans cette catégorie', 'No bottles in this category')),
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
        );
      }
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.filter_alt_off, size: 48, color: theme.colorScheme.onSurfaceVariant.withAlpha(120)),
            const SizedBox(height: 12),
            Text(
              l10n?.cellarNoBottlesCriteria ?? (trSi(isFr, 'Aucune bouteille ne correspond à ces critères', 'No bottles match these criteria')),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => setState(() => _filter = const CellarFilterState()),
              child: Text(l10n?.cellarClearFilters ?? (trSi(isFr, 'Effacer les filtres', 'Clear filters'))),
            ),
          ],
        ),
      );
    }

    final sortedList = vue.triees;
    final totalBottles = vue.totalBouteilles;
    final totalValue = vue.valeur;

    Widget mainContent;

    if (_groupBy != CellarGroupBy.none) {
      final sections = vue.sections;
      mainContent = _buildGroupedBottleView(
        theme: theme,
        sections: sections,
        activeCellarId: activeCellarId,
        totalBottles: totalBottles,
        totalReferences: sortedList.length,
        isFr: isFr,
        langCode: langCode,
        l10n: l10n,
      );
    } else {
      mainContent = Column(
        children: [
          // Toolbar for ungrouped mode: 2-line summary on left, Trier & Catégories on right
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B1E3F).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        langCode == 'la'
                            ? '${sortedList.length} ${sortedList.length > 1 ? "vina" : "vinum"}'
                            : (sortedList.length > 1
                                ? trSi(isFr, '{n} références', '{n} references', {'n': sortedList.length})
                                : trSi(isFr, '{n} référence', '{n} reference', {'n': sortedList.length})),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: accentLisible(context, const Color(0xFF8B1E3F)),
                        ),
                      ),
                      Text(
                        langCode == 'la'
                            ? '$totalBottles amp.'
                            : '$totalBottles btl',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: accentLisible(context, const Color(0xFF8B1E3F)),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _buildSortButton(theme, langCode ?? isFr, l10n),
                const SizedBox(width: 6),
                _buildGroupByButton(theme, langCode ?? isFr, l10n),
              ],
            ),
          ),
          if (_searchQuery.isNotEmpty)
            _buildLocationSummaryHeader(theme, sortedList, lang: langCode ?? (trSi(isFr, 'fr', 'en')))
          else if (!isViewOnly && _showTotalCosts && totalValue > 0)
            _buildTotalCostsBanner(theme, totalBottles, sortedList.length, totalValue, langCode ?? (trSi(isFr, 'fr', 'en'))),
          Expanded(
            child: _viewMode == CellarViewMode.grid
                ? GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 260,
                      mainAxisExtent: _hauteurDesCartes(context),
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    itemCount: sortedList.length,
                    itemBuilder: (context, index) {
                      final bottle = sortedList[index];
                      return BottleCard(
                        bottle: bottle,
                        onTap: () => context.push('/cellar/${bottle.id}'),
                        onLongPress: () => BottleContextSheet.show(
                          context,
                          bottle: bottle,
                          cellarId: activeCellarId,
                        ),
                      ).animate()
                        .fadeIn(delay: Duration(milliseconds: index.clamp(0, 6) * 35))
                        .slideY(begin: 0.08, end: 0);
                    },
                  )
                : ResponsiveContentWrapper(
                    maxWidth: 1000,
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      itemCount: sortedList.length,
                      itemBuilder: (context, index) {
                        final bottle = sortedList[index];
                        return BottleListItem(
                          bottle: bottle,
                          isUltraCompact: true,
                          onTap: () => context.push('/cellar/${bottle.id}'),
                          onLongPress: () => BottleContextSheet.show(
                            context,
                            bottle: bottle,
                            cellarId: activeCellarId,
                          ),
                        ).animate()
                          .fadeIn(delay: Duration(milliseconds: index.clamp(0, 6) * 35));
                      },
                    ),
                  ),
          ),
        ],
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        notifyCellarChanged(ref, activeCellarId);
        await Future.delayed(const Duration(milliseconds: 200));
      },
      child: mainContent,
    );
  }

  Widget _buildTotalCostsBanner(ThemeData theme, int totalBottles, int totalReferences, double totalValue, dynamic lang) {
    final code = codeDeLangue(lang);
    final isFr = code == 'fr';
    final isLa = code == 'la';

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFD4AF37).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.account_balance_wallet_outlined, size: 18, color: Color(0xFFD4AF37)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isLa
                  ? 'Pretium totale aestimatum : ${CurrencyHelper.formatPrice(totalValue, currency: _devise)} ($totalBottles amp. • $totalReferences ref.)'
                  : (trSi(isFr, 'Coût total estimé : {v1} ({totalBottles} btl • {totalReferences} réf.)', 'Estimated total value: {v1} ({totalBottles} btl • {totalReferences} ref.)', {'v1': CurrencyHelper.formatPrice(totalValue, currency: _devise), 'totalBottles': totalBottles, 'totalReferences': totalReferences})),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: accentLisible(context, const Color(0xFFD4AF37)),
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _toggleTotalCosts,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.visibility_off_outlined, size: 17, color: Color(0xFFD4AF37)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupedBottleView({
    required ThemeData theme,
    required List<CellarGroupSection> sections,
    required String activeCellarId,
    required int totalBottles,
    required int totalReferences,
    required bool isFr,
    String? langCode,
    AppLocalizations? l10n,
  }) {
    final allCollapsed = sections.isNotEmpty && sections.every((s) => _collapsedGroups.contains(s.key));
    final grandTotalValue = sections.fold<double>(0.0, (sum, s) => sum + s.valeurEn(_devise));

    return Column(
      children: [
        // Group summary on 2 lines & controls: Tout replier, Trier, Catégories
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          // Texte agrandi du téléphone : les commandes passent à la ligne au lieu de
          // déborder (« Catégories » coupée à 150 %, 09/10). À taille normale, une ligne.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF8B1E3F).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      langCode == 'la'
                          ? '${sections.length} ${sections.length > 1 ? "greces" : "grex"}'
                          : (sections.length > 1
                              ? trSi(isFr, '{n} groupes', '{n} groups', {'n': sections.length})
                              : trSi(isFr, '{n} groupe', '{n} group', {'n': sections.length})),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: accentLisible(context, const Color(0xFF8B1E3F)),
                      ),
                    ),
                    Text(
                      langCode == 'la'
                          ? '$totalBottles amp.'
                          : '$totalBottles btl',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: accentLisible(context, const Color(0xFF8B1E3F)),
                      ),
                    ),
                  ],
                ),
              ),
              if (!_isViewOnly && _showTotalCosts && grandTotalValue > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4AF37).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.account_balance_wallet_outlined, size: 13, color: Color(0xFFD4AF37)),
                      const SizedBox(width: 3),
                      Text(
                        CurrencyHelper.formatPrice(grandTotalValue, currency: _devise),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: accentLisible(context, const Color(0xFFD4AF37)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
                ],
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                icon: Icon(
                  allCollapsed ? Icons.unfold_more : Icons.unfold_less,
                  size: 15,
                  color: accentLisible(context, const Color(0xFFD4AF37)),
                ),
                label: Text(
                  allCollapsed
                      ? (l10n?.cellarExpandAll ?? (trSi(isFr, 'Tout déplier', 'Expand all')))
                      : (l10n?.cellarCollapseAll ?? (trSi(isFr, 'Tout replier', 'Collapse all'))),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: accentLisible(context, const Color(0xFFD4AF37)),
                  ),
                ),
                onPressed: () {
                  if (allCollapsed) {
                    _expandAllGroups();
                  } else {
                    _collapseAllGroups(sections);
                  }
                },
              ),
              _buildSortButton(theme, langCode ?? isFr, l10n),
              _buildGroupByButton(theme, langCode ?? isFr, l10n),
                ],
              ),
            ],
          ),
        ),

        // Group sections list — en slivers (revue du 20/10) : les bouteilles d'une section se
        // construisent au fil du défilement, et non toutes d'un coup dans une grille
        // `shrinkWrap`, retriée à chaque construction.
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    for (final section in sections) ...[
                      _sectionEnSlivers(theme, section, activeCellarId, langCode),
                      const SliverToBoxAdapter(child: SizedBox(height: 12)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Une section de la cave regroupée : son en-tête, puis ses bouteilles (déjà triées par
  /// le regroupement), construites à mesure qu'elles paraissent.
  Widget _sectionEnSlivers(ThemeData theme, CellarGroupSection section, String activeCellarId, String? langCode) {
    final isCollapsed = _collapsedGroups.contains(section.key);
    final bouteilles = section.bottles;
    void ouvrir(Bottle bottle) => context.push('/cellar/${bottle.id}');
    void menu(Bottle bottle) => BottleContextSheet.show(context, bottle: bottle, cellarId: activeCellarId);
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: section.color?.withValues(alpha: 0.3) ?? theme.dividerColor.withValues(alpha: 0.2),
          width: 1.2,
        ),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: InkWell(
              borderRadius: BorderRadius.vertical(
                top: const Radius.circular(16),
                bottom: Radius.circular(isCollapsed ? 16 : 0),
              ),
              onTap: () => _toggleGroupCollapse(section.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: (section.color ?? const Color(0xFF8B1E3F)).withValues(
                    alpha: theme.brightness == Brightness.dark ? 0.16 : 0.06,
                  ),
                  borderRadius: BorderRadius.vertical(
                    top: const Radius.circular(16),
                    bottom: Radius.circular(isCollapsed ? 16 : 0),
                  ),
                ),
                child: Row(
                  children: [
                    if (section.emoji.isNotEmpty)
                      Text(section.emoji, style: const TextStyle(fontSize: 18))
                    else if (section.icon != null)
                      Icon(section.icon, size: 18, color: accentLisible(context, section.color ?? const Color(0xFF8B1E3F))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        section.title,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, fontSize: 14.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // Bottle count badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: (section.color ?? const Color(0xFF8B1E3F)).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        langCode == 'la' ? '${section.totalBottleCount} amp.' : '${section.totalBottleCount} btl',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: accentLisible(context, section.color ?? const Color(0xFF8B1E3F)),
                        ),
                      ),
                    ),
                    if (!_isViewOnly && _showTotalCosts && section.totalEstimatedValue > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD4AF37).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          CurrencyHelper.formatPrice(section.valeurEn(_devise), currency: _devise),
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFFD4AF37))),
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: isCollapsed ? -0.25 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(Icons.expand_more, size: 20),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!isCollapsed) ...[
            const SliverToBoxAdapter(child: Divider(height: 1, thickness: 0.8)),
            SliverPadding(
              padding: const EdgeInsets.all(6),
              sliver: _viewMode == CellarViewMode.grid
                  ? SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 250,
                        mainAxisExtent: _hauteurDesCartes(context),
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                      ),
                      itemCount: bouteilles.length,
                      itemBuilder: (context, i) => BottleCard(
                        bottle: bouteilles[i],
                        onTap: () => ouvrir(bouteilles[i]),
                        onLongPress: () => menu(bouteilles[i]),
                      ),
                    )
                  : SliverList.separated(
                      itemCount: bouteilles.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 3),
                      itemBuilder: (context, i) => BottleListItem(
                        bottle: bouteilles[i],
                        isUltraCompact: true,
                        onTap: () => ouvrir(bouteilles[i]),
                        onLongPress: () => menu(bouteilles[i]),
                      ),
                    ),
            ),
          ],
        ],
      ),
    );
  }

}

/// La pastille d'une couleur de vin, la même pour les quatre filtres : un rond rose et non
/// une fleur à côté d'un rond rouge et d'un rond blanc (Caro, 04/10). Mêmes teintes que sur
/// les cartes de restaurant.
class _PastilleDeCouleur extends StatelessWidget {
  final Color couleur;
  const _PastilleDeCouleur(this.couleur);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: couleur,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black.withValues(alpha: 0.18), width: 0.8),
      ),
    );
  }
}

/// Ce que la cave affiche pour un jeu de bouteilles, un filtre, un tri et un regroupement.
class _VueDeLaCave {
  final List<Bottle> filtrees;
  final List<Bottle> triees;
  final int totalBouteilles;
  final double valeur;
  final List<CellarGroupSection> sections;

  const _VueDeLaCave({
    required this.filtrees,
    required this.triees,
    required this.totalBouteilles,
    required this.valeur,
    required this.sections,
  });
}

/// Les cinq gestes de la barre de la cave. Sur un téléphone, ils se serrent un peu : à 48 px chacun, il ne restait
/// que « Ma… » du nom de la cave sur un écran de 360 px (24/12).
class _GestesSerres extends StatelessWidget {
  final List<Widget> gestes;
  const _GestesSerres({required this.gestes});

  @override
  Widget build(BuildContext context) {
    final rangee = Row(mainAxisSize: MainAxisSize.min, children: gestes);
    final largeur = MediaQuery.sizeOf(context).width;
    if (largeur >= 600) return rangee;
    final cote = Size(largeur < 390 ? 40 : 44, 48);
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: (IconButtonTheme.of(context).style ?? const ButtonStyle()).copyWith(
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          minimumSize: WidgetStatePropertyAll(cote),
          maximumSize: WidgetStatePropertyAll(cote),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
      child: rangee,
    );
  }
}
