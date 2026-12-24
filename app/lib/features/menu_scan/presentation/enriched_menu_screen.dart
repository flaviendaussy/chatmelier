import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/currency_helper.dart';
import '../../auth/presentation/taste_profiles_dialog.dart';
import '../domain/menu_wine.dart';
import '../domain/a_prix_egal.dart';
import '../domain/cellar_bridge.dart';
import '../data/cellar_context_provider.dart';
import '../data/recent_menus_store.dart';
import 'fiche_du_vin_de_la_carte.dart';
import 'pastille_du_vin.dart';
import 'mes_verres_sheet.dart';
import '../data/verres_de_la_soiree_store.dart';
import 'menu_chat_assistant_sheet.dart';
import 'menu_matchmaker_sheet.dart';
import 'menu_photo_capture_screen.dart';
import 'menu_wine_compare_sheet.dart';
import 'menu_table_consensus_sheet.dart';
import 'menu_flight_sheet.dart';
import '../domain/menu_flight_engine.dart';
import '../domain/explication_du_score.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/v3/auto_calibration.dart';
import '../../auth/domain/v3/bradley_terry.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../sommelier/domain/taste_frontier_engine.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/domain/taste_profile.dart';
import 'comptoir_screen.dart';
import 'options_du_comptoir_sheet.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/widgets/libere_a_la_fermeture.dart';

/// L'écran de résultat ouvert sans carte (lien direct, historique du navigateur, app
/// restaurée sans son état) : on rouvre la dernière carte scannée, ou on propose d'en
/// scanner une. Jamais d'écran rouge.
class DerniereCarteOuScan extends ConsumerWidget {
  const DerniereCarteOuScan({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recentes = ref.watch(recentMenusProvider);
    return recentes.when(
      data: (menus) => menus.isNotEmpty
          ? EnrichedMenuScreen(menu: menus.first)
          : const MenuPhotoCaptureScreen(),
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, __) => const MenuPhotoCaptureScreen(),
    );
  }
}

class EnrichedMenuScreen extends ConsumerStatefulWidget {
  final ScannedMenu menu;

  const EnrichedMenuScreen({super.key, required this.menu});

  @override
  ConsumerState<EnrichedMenuScreen> createState() => _EnrichedMenuScreenState();
}

class _EnrichedMenuScreenState extends ConsumerState<EnrichedMenuScreen> {
  late ScannedMenu _menu;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _selectedColor = 'all'; // 'all', 'red', 'white', 'rose', 'sparkling'
  String? _selectedTag; // e.g. 'minéral', 'beurré', 'tannique', etc.
  /// Plafond de prix. Existait déjà dans le filtrage — et n'avait aucune interface : il
  /// n'était jamais écrit, seulement remis à zéro. Un filtre budget sur une carte de
  /// restaurant est pourtant le premier geste de beaucoup de gens.
  double? _maxPrice;

  /// Le drapeau du sommelier retenu, s'il y en a un.
  ///
  /// Un seul interrupteur « Pépites & Bons plans » fusionnait les deux, ce qui est
  /// exactement à l'envers du besoin : une pépite est une cuvée rare qu'on accepte de
  /// payer, un bon plan une bouteille au prix juste. Qui cherche l'une ne cherche pas
  /// l'autre.
  MenuWineFlagType? _filtreDrapeau;

  /// Seulement ce qui se sert au verre (22/12).
  bool _auVerre = false;

  /// Ne montrer que les vins que la cave ou le journal reconnaissent.
  bool _seulementConnus = false;
  bool _isCompactView = true; // High density compact mode for viewing many wines simultaneously

  /// Les vins rangés du plus au moins « pour vous » (Caro, 18/10 ; Flavien, 19/10) ; faux :
  /// l'ordre de la carte.
  bool _parPourVous = true;

  /// Les blocs du haut (choisir ensemble, filtres) se replient quand on descend dans la liste, et
  /// reviennent en haut de la liste ou d'un geste (audit 1.3) : sur un téléphone, ils prenaient la
  /// moitié de l'écran avant le premier vin.
  bool _blocsReplies = false;
  final Set<String> _selectedWineIds = {};

  final List<String> _sensoryFilters = [
    'minéral',
    'beurré',
    'tannique',
    'fruité',
    'léger',
    'puissant',
    'boisé',
    'rond',
    'frais',
  ];

  /// Les pourcentages tels qu'au scan, avant d'être recalculés avec le palais du jour.
  late final Map<String, double?> _scoresAuScan = {for (final w in widget.menu.wines) w.id: w.userMatchScore};

  @override
  void initState() {
    super.initState();
    Usage.trace('carte_lue');
    _menu = widget.menu;
    _loadViewPreference();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // La suggestion « pour mieux vous connaître » vient APRÈS le croisement avec la cave :
      // elle écarte les vins qu'on a chez soi ou déjà goûtés (01/10 : elle proposait le
      // Clio, à 85 £, à quelqu'un qui en a une bouteille en cave).
      await _croiserAvecMaCave();
      _chercherLaFrontiere();
    });
    // Conserver la carte dès son ouverture, et non à la sortie : on quitte cet écran de
    // mille façons — retour, appel entrant, app tuée — et une seule d'entre elles serait
    // passée par un `dispose`.
    ref.read(recentMenusProvider.notifier).retenir(widget.menu).catchError((_) {});
  }

  /// Annote la carte avec ce que la cave et le journal savent.
  ///
  /// Après le premier rendu, et sans bloquer : la carte doit s'afficher tout de suite,
  /// les annotations arrivent quand elles peuvent. Si la cave est illisible — hors ligne,
  /// aucune cave choisie — la carte reste une carte utilisable.
  /// Le vin de la carte qui apprendrait le plus sur votre palais (moteur de frontière,
  /// S4) — parmi ceux qui ont des chances de vous plaire. Rien sans profil.
  SuggestionDeFrontiere<MenuWine>? _frontiere;

  /// Le palais principal, gardé pour le parcours qui apprend (V2.3 · J4).
  TasteProfile? _palais;

  /// Modulateur de contexte ponctuel (Apéro / À table / Découverte · Palais V4 Vague 3).
  ContexteDegustation _contexte = ContexteDegustation.neutre;

  void _appliquerContexte(ContexteDegustation nouveau) {
    if (_contexte == nouveau) return;
    final principal = _palais;
    final modeleV3 = ref.read(modelePalaisV3Provider);
    final rescores = principal == null
        ? _menu.wines
        : [
            for (final w in _menu.wines)
              if (ExplicationDuScore.expliquerAvecModele(w, principal, modeleV3, contexte: nouveau)?.score
                  case final score?)
                w.copyWith(userMatchScore: score)
              else
                w.copyWith(sansScore: true),
          ];
    setState(() {
      _contexte = nouveau;
      _menu = _menu.copie(wines: rescores);
    });
  }

  /// Un palais encore deviné (V2.3 · K5) : ses pourcentages s'affichent « ≈ 73 % » et le
  /// sommelier ne prend « sans doute » que tel vin. Même seuil qu'à table.
  bool get _palaisDevine => (_palais?.overallConfidence ?? 1.0) < GuestProfile.seuilAxeObserve;

  String _pourVous(double score) =>
      tr('{n} % pour vous', '{n}% for you', {'n': '${_palaisDevine ? '≈' : ''}${score.round()}'});

  /// « À prix égal, je prendrais celui-ci » (Robin, 08/10), recalculé quand la carte change.
  List<MenuWine>? _vinsDuChoix;
  Map<String, ChoixAPrixEgal> _choixDuPrix = const {};
  Map<String, ChoixAPrixEgal> get _aPrixEgal {
    if (!identical(_vinsDuChoix, _menu.wines)) {
      _vinsDuChoix = _menu.wines;
      _choixDuPrix = APrixEgal.choisir(_menu.wines, ardoise: _menu.ardoise);
    }
    return _choixDuPrix;
  }

  /// La ligne du sommelier sous un vin qui devance, à prix égal, les autres de sa couleur.
  Widget? _ligneAPrixEgal(MenuWine wine, bool isDark, {required double taille}) {
    final c = _aPrixEgal[wine.id];
    if (c == null) return null;
    final devine = _palaisDevine;
    final titre = devine
        ? tr('À prix égal, je prendrais sans doute celui-ci', 'At the same price, I\'d probably pick this one')
        : tr('À prix égal, je prendrais celui-ci', 'At the same price, I\'d pick this one');
    final String detail;
    if (c.autres.length == 1) {
      final autre = c.autres.first;
      final vals = {
        'autre': '${autre.name}${autre.vintage != null ? ' ${autre.vintage}' : ''}',
        'pct': '${devine ? '≈' : ''}${autre.userMatchScore!.round()}',
      };
      detail = c.auVerre
          ? tr('plus proche de vos goûts que {autre} ({pct} %), au même prix le verre',
              'closer to your taste than {autre} ({pct}%), same price by the glass', vals)
          : tr('plus proche de vos goûts que {autre} ({pct} %), au même prix',
              'closer to your taste than {autre} ({pct}%), at the same price', vals);
    } else {
      final vals = {'n': c.autres.length, 'prix': _prix(c.prix)};
      detail = switch ((c.couleur, c.auVerre)) {
        ('rouge', false) => tr('plus proche de vos goûts que les {n} autres rouges à {prix}',
            'closer to your taste than the {n} other reds at {prix}', vals),
        ('blanc', false) => tr('plus proche de vos goûts que les {n} autres blancs à {prix}',
            'closer to your taste than the {n} other whites at {prix}', vals),
        ('rose', false) => tr('plus proche de vos goûts que les {n} autres rosés à {prix}',
            'closer to your taste than the {n} other rosés at {prix}', vals),
        ('bulles', false) => tr('plus proche de vos goûts que les {n} autres effervescents à {prix}',
            'closer to your taste than the {n} other sparkling wines at {prix}', vals),
        (_, false) => tr('plus proche de vos goûts que les {n} autres vins à {prix}',
            'closer to your taste than the {n} other wines at {prix}', vals),
        (_, true) => tr('plus proche de vos goûts que les {n} autres verres à {prix}',
            'closer to your taste than the {n} other glasses at {prix}', vals),
      };
    }
    final vert = isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('⚖️', style: TextStyle(fontSize: taille)),
        const SizedBox(width: 5),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: TextStyle(fontSize: taille, height: 1.25),
              children: [
                TextSpan(text: titre, style: TextStyle(fontWeight: FontWeight.bold, color: vert)),
                TextSpan(
                  text: ' — $detail',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _chercherLaFrontiere() async {
    try {
      final profils = await ref.read(tasteProfilesListProvider.future);
      if (profils.isEmpty || !mounted) return;
      // Attendre les sources Palais V3 sans bloquer hors-ligne afin que la liste et la fiche
      // détail affichent exactement le même score (évite la race V2 → V3).
      await Future.wait([
        ref.read(mesDegustationsProvider.future).catchError((_) => const <TastingEntry>[]),
        ref.read(tastingComparisonsProvider.future).catchError((_) => const <ComparaisonV3>[]),
        ref.read(reperesBoissonsProvider.future).catchError((_) => null),
      ]);
      if (!mounted) return;
      final principal = profils.firstWhere((p) => p.isPrimary, orElse: () => profils.first);
      final modeleV3 = ref.read(modelePalaisV3Provider);
      // Redessiner tout de suite : le « ≈ » d'un palais deviné ne dépend pas de la suggestion.
      // Les pourcentages d'une carte rouverte dataient de son scan : ils suivent le palais
      // d'aujourd'hui (Palais V3 quand renseigné, repli V2 sinon).
      final rescores = [
        for (final w in _menu.wines)
          if (ExplicationDuScore.expliquerAvecModele(w, principal, modeleV3, contexte: _contexte)?.score
              case final score?)
            w.copyWith(userMatchScore: score)
          else
            w.copyWith(sansScore: true),
      ];
      setState(() {
        _palais = principal;
        _menu = _menu.copie(wines: rescores);
      });
      final s = TasteFrontierEngine.choisir<MenuWine>(
        TasteFrontierEngine.candidatsDeLaCarte(_menu.wines),
        principal,
        profilDe: ProfilDeVin.depuisLaCarte,
        plaisir: (w) => w.userMatchScore,
        prix: MenuFlightEngine.prixPourApprendre,
      );
      if (mounted) setState(() => _frontiere = s);
    } catch (_) {
      // Invité sans profil, hors ligne : la carte reste une carte.
    }
  }

  Widget _carteDeFrontiere(SuggestionDeFrontiere<MenuWine> f, bool isFr, bool isDark) {
    final vin = f.vin;
    final nom = '${vin.name}${vin.vintage != null ? ' ${vin.vintage}' : ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: isDark ? const Color(0xFF1F2530) : const Color(0xFFEFF4FA),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() {
            _searchCtrl.text = vin.name;
            _searchQuery = vin.name;
          }),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trSi(isFr, '🧭 Pour mieux vous connaître', '🧭 To get to know you better'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 6),
                Text(
                  TasteFrontierEngine.phrase(f, trSi(isFr, 'Ce {nom}', 'This {nom}', {'nom': nom}), isFr,
                      palaisDevine: _palaisDevine),
                  style: TextStyle(fontSize: 12.5, height: 1.35, color: isDark ? Colors.white70 : Colors.black87),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _croiserAvecMaCave() async {
    try {
      final contexte = await ref.read(cellarContextProvider.future);
      if (!mounted || contexte.estVide) return;
      setState(() {
        _menu = _menu.copie(wines: CellarBridgeEngine.lier(_menu.wines, contexte, isFr: _estFr));
      });
    } catch (_) {}
  }

  Widget _boutonDEnTete(bool isDark, {required IconData icone, required String libelle, required VoidCallback onTap}) =>
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: isDark ? Colors.white10 : Colors.white70,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isDark ? Colors.white24 : Colors.grey.shade300),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icone, size: 14, color: const Color(0xFF8B1E3F)),
              const SizedBox(width: 4),
              Text(libelle, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFF8B1E3F)))),
            ],
          ),
        ),
      );

  Future<void> _loadViewPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final val = prefs.getBool('menu_scan_compact_view');
      if (val != null && mounted) {
        setState(() => _isCompactView = val);
      }
    } catch (_) {}
  }

  /// Descendre dans la liste replie les blocs du haut ; revenir tout en haut les rouvre. Seule la
  /// liste des vins compte (pas une rangée de puces ni le champ de recherche, qui défilent de côté).
  bool _replierAuDefilement(ScrollUpdateNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final delta = n.scrollDelta ?? 0;
    if (!_blocsReplies && delta > 0 && n.metrics.pixels > 48) {
      setState(() => _blocsReplies = true);
    } else if (_blocsReplies && delta < 0 && n.metrics.pixels <= 0) {
      setState(() => _blocsReplies = false);
    }
    return false;
  }

  Future<void> _toggleViewMode() async {
    final next = !_isCompactView;
    setState(() => _isCompactView = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('menu_scan_compact_view', next);
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Une puce de filtre pour un drapeau, rendue seulement si la carte en porte.
  List<Widget> _puceDeDrapeau(
      MenuWineFlagType type, String emoji, String libelle, bool isDark) {
    final n = _menu.wines.where((w) => w.flag?.type == type).length;
    if (n == 0) return const [];
    final actif = _filtreDrapeau == type;
    return [
      FilterChip(
        avatar: Text(emoji, style: const TextStyle(fontSize: 13)),
        label: Text('$libelle ($n)',
            style: TextStyle(
              fontWeight: actif ? FontWeight.bold : FontWeight.w600,
              color: actif ? const Color(0xFFD4AF37) : null,
            )),
        selected: actif,
        selectedColor: const Color(0xFFD4AF37).withValues(alpha: 0.22),
        checkmarkColor: const Color(0xFFD4AF37),
        side: BorderSide(
          color: actif
              ? const Color(0xFFD4AF37)
              : (isDark ? Colors.white24 : Colors.grey.shade300),
        ),
        onSelected: (val) => setState(() => _filtreDrapeau = val ? type : null),
      ),
      const SizedBox(width: 8),
    ];
  }

  /// « Ce que je connais déjà » : le filtre que seul ce produit peut offrir.
  /// Un vin qu'on CONNAÎT : déjà goûté, ou dans sa cave. « Comblerait un manque » est
  /// l'inverse — un vin qu'on ne connaît pas — et la puce « Vous connaissez (2) » les
  /// comptait (The Kitchin, 29/09 : deux vins, tous deux « comblerait un manque »).
  static bool _estConnu(MenuWine w) =>
      w.pontDeCave?.type == TypeDeLien.dejaGoute || w.pontDeCave?.type == TypeDeLien.enCave;

  List<Widget> _puceDesConnus(bool isFr, bool isDark) {
    final n = _menu.wines.where(_estConnu).length;
    if (n == 0) return const [];
    return [
      FilterChip(
        avatar: const Text('📓', style: TextStyle(fontSize: 13)),
        label: Text(trSi(isFr, 'Vous connaissez ({n})', 'You know ({n})', {'n': n}),
            style: TextStyle(
              fontWeight: _seulementConnus ? FontWeight.bold : FontWeight.w600,
              color: _seulementConnus ? const Color(0xFF6A4C93) : null,
            )),
        selected: _seulementConnus,
        selectedColor: const Color(0xFF6A4C93).withValues(alpha: 0.22),
        checkmarkColor: const Color(0xFF6A4C93),
        side: BorderSide(
          color: _seulementConnus
              ? const Color(0xFF6A4C93)
              : (isDark ? Colors.white24 : Colors.grey.shade300),
        ),
        onSelected: (val) => setState(() => _seulementConnus = val),
      ),
      const SizedBox(width: 8),
    ];
  }

  /// Ce qui se sert au verre (22/12) : proposé dès que la carte mêle verres et bouteilles.
  List<Widget> _puceAuVerre(bool isDark) {
    final n = _menu.wines.where((w) => w.hasGlassPrice).length;
    if (n == 0 || n == _menu.wines.length) return const [];
    const couleur = Color(0xFF8B1E3F);
    return [
      FilterChip(
        key: const ValueKey('filtre-au-verre'),
        avatar: Icon(Icons.wine_bar, size: 15, color: accentLisible(context, couleur)),
        label: Text(tr('Au verre ({n})', 'By the glass ({n})', {'n': n}),
            style: TextStyle(fontWeight: _auVerre ? FontWeight.bold : FontWeight.w600)),
        selected: _auVerre,
        showCheckmark: false,
        selectedColor: couleur.withValues(alpha: 0.2),
        side: BorderSide(color: _auVerre ? couleur : (isDark ? Colors.white24 : Colors.grey.shade300)),
        // Le budget choisi ne se compare plus : il était à la bouteille, ou l'inverse.
        onSelected: (val) => setState(() {
          _auVerre = val;
          _maxPrice = null;
        }),
      ),
      const SizedBox(width: 8),
    ];
  }

  /// Au verre, un budget se compte au verre.
  double? _prixRetenu(MenuWine w) =>
      _auVerre ? w.primaryGlassPrice ?? w.bottlePrice : w.bottlePrice ?? w.primaryGlassPrice;

  /// Trois plafonds de prix, tirés de la carte elle-même.
  ///
  /// Des seuils fixes (20/50/100 €) seraient absurdes sur une carte de bistrot comme sur
  /// une carte étoilée. Les quartiles des prix réellement présents découpent toujours la
  /// carte en trois tiers qui veulent dire quelque chose ici.
  List<double> get _plafondsDePrix {
    final prix = _menu.wines
        .where((w) => !_auVerre || w.hasGlassPrice)
        .map(_prixRetenu)
        .whereType<double>()
        .where((p) => p > 0)
        .toList()
      ..sort();
    if (prix.length < 6) return const [];
    double quantile(double q) => prix[(prix.length * q).floor().clamp(0, prix.length - 1)];
    final seuils = <double>[];
    for (final q in const [0.33, 0.66]) {
      final pas = _auVerre ? 1.0 : 5.0;
      final v = (quantile(q) / pas).ceil() * pas;
      if (v > 0 && !seuils.contains(v)) seuils.add(v);
    }
    return seuils;
  }

  /// Les vins affichés : filtrés, puis du plus au moins « pour vous » si on le veut — à
  /// égalité, et sans pourcentage, dans l'ordre de la carte.
  List<MenuWine> _filterWines() {
    final filtres = _filtrer();
    if (!_parPourVous || !filtres.any((w) => w.userMatchScore != null)) return filtres;
    final rang = Map<MenuWine, int>.identity()..addAll({for (var i = 0; i < filtres.length; i++) filtres[i]: i});
    return [...filtres]..sort((a, b) {
        final c = (b.userMatchScore ?? -1).compareTo(a.userMatchScore ?? -1);
        return c != 0 ? c : rang[a]!.compareTo(rang[b]!);
      });
  }

  List<MenuWine> _filtrer() {
    return _menu.wines.where((wine) {
      // 0. Drapeau du sommelier, par nature
      if (_filtreDrapeau != null && wine.flag?.type != _filtreDrapeau) {
        return false;
      }

      // 0 bis. Ce que je connais déjà
      if (_seulementConnus && !_estConnu(wine)) {
        return false;
      }

      if (_auVerre && !wine.hasGlassPrice) return false;

      // 1. Text Search
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final match = wine.name.toLowerCase().contains(query) ||
            wine.producer.toLowerCase().contains(query) ||
            (wine.appellation?.toLowerCase().contains(query) ?? false) ||
            (wine.region?.toLowerCase().contains(query) ?? false) ||
            wine.grapes.any((g) => g.toLowerCase().contains(query));
        if (!match) return false;
      }

      // 2. Color filter
      if (_selectedColor != 'all') {
        if (_selectedColor == 'red' && !wine.isRed) return false;
        if (_selectedColor == 'white' && !wine.isWhite) return false;
        if (_selectedColor == 'rose' && !wine.isRose) return false;
        if (_selectedColor == 'sparkling' && !wine.isSparkling) return false;
      }

      // 3. Sensory tag filter
      if (_selectedTag != null && _selectedTag!.isNotEmpty) {
        if (!wine.aLeGout(_selectedTag!)) {
          return false;
        }
      }

      // 4. Max Price filter
      if (_maxPrice != null) {
        final effectivePrice = _prixRetenu(wine) ?? 999.0;
        if (effectivePrice > _maxPrice!) return false;
      }

      return true;
    }).toList();
  }

  void _editRestaurantName() {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final nameCtrl = TextEditingController(text: _menu.restaurantName);
    showDialog(
      context: context,
      builder: (ctx) => LibereALaFermeture(controleurs: [nameCtrl], child: AlertDialog(
        title: Text(trSi(isFr, 'Nom de l\'établissement', 'Venue Name')),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: InputDecoration(labelText: trSi(isFr, 'Restaurant / Bar', 'Restaurant / Bar')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(trSi(isFr, 'Annuler', 'Cancel'))),
          FilledButton(
            onPressed: () {
              final newName = nameCtrl.text.trim();
              if (newName.isNotEmpty) {
                setState(() {
                  _menu = _menu.copie(restaurantName: newName);
                });
              }
              Navigator.pop(ctx);
            },
            child: Text(trSi(isFr, 'Valider', 'Save')),
          ),
        ],
      )),
    );
  }

  /// « Inviter sur la carte » : choisir une bouteille ensemble (avec ses palais, ou en glissant), ou
  /// noter nos verres à plusieurs — devant n'importe quelle carte, plus seulement une ardoise (02/12).
  Future<void> _inviterSurLaCarte() async {
    final choix = await OptionsDuComptoirSheet.demander(context);
    if (choix == null || !mounted) return;
    switch (choix) {
      case OptionDuComptoir.avecNosPalais:
        await MenuTableConsensusSheet.show(context, menu: _menu, budgetMax: _maxPrice);
      case OptionDuComptoir.enGlissant:
        await MenuTableConsensusSheet.show(context, menu: _menu, enGlissant: true, budgetMax: _maxPrice);
      case OptionDuComptoir.noterNosVerres:
        // Les amis qui rejoignent par le QR voient le comptoir (des verres à noter), pas la table.
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ComptoirScreen(ardoise: _menu.copie(ardoise: true))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final filteredWines = _filterWines();

    final redCount = _menu.wines.where((w) => w.isRed).length;
    final whiteCount = _menu.wines.where((w) => w.isWhite).length;
    final sparklingCount = _menu.wines.where((w) => w.isSparkling).length;
    // Les rosés manquaient au décompte : « 7 références · 2 blancs • 3 rouges • 1 bulles »
    // (The Kitchin, 29/09) laissait un vin introuvable.
    final roseCount = _menu.wines.where((w) => w.isRose && !w.isSparkling).length;
    // Chaque langue accorde elle-même : « 1 Blanc », « 3 Blancs ».
    String compte(int n, Phrase un, Phrase plusieurs) => (n > 1 ? plusieurs : un).dans(isFr).replaceFirst('{n}', '$n');
    final decompte = [
      if (whiteCount > 0) compte(whiteCount, const Phrase('{n} Blanc', '{n} White'), const Phrase('{n} Blancs', '{n} Whites')),
      if (redCount > 0) compte(redCount, const Phrase('{n} Rouge', '{n} Red'), const Phrase('{n} Rouges', '{n} Reds')),
      if (roseCount > 0) compte(roseCount, const Phrase('{n} Rosé', '{n} Rosé'), const Phrase('{n} Rosés', '{n} Rosés')),
      if (sparklingCount > 0) compte(sparklingCount, const Phrase('{n} Effervescent', '{n} Sparkling'), const Phrase('{n} Effervescents', '{n} Sparkling')),
    ].join(' • ');

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: _editRestaurantName,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  _menu.restaurantName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.edit, size: 16, color: Colors.grey),
            ],
          ),
        ),
        // Rien d'autre dans la barre : « on montre deux fois la même chose, enlevons celle
        // du haut » (Flavien, 01/10). Le bouton « Compact » y doublait celui du bandeau
        // juste dessous, et les raccourcis En groupe, Flight et Chat les grandes cartes
        // de l'écran.
      ),
      body: NotificationListener<ScrollUpdateNotification>(onNotification: _replierAuDefilement, child: Column(
        children: [
          // Une page illisible ne doit pas passer pour une carte complète.
          if (_menu.pagesNonLues > 0)
            MaterialBanner(
              backgroundColor: isDark ? const Color(0xFF3A2A12) : Colors.orange.shade50,
              leading: const Icon(Icons.warning_amber_rounded, color: Colors.orange),
              content: Text(
                _menu.pagesNonLues == 1
                    ? trSi(isFr, 'Une page n\'a pas pu être lue : la carte ci-dessous est incomplète. Reprenez-la en photo pour l\'ajouter.',
                        'One page could not be read: this list is incomplete. Take the photo again to add it.')
                    : trSi(isFr, '{n} pages n\'ont pas pu être lues : la carte ci-dessous est incomplète. Reprenez-les en photo pour les ajouter.',
                        '{n} pages could not be read: this list is incomplete. Take the photos again to add them.', {'n': _menu.pagesNonLues}),
                style: const TextStyle(fontSize: 12.5),
              ),
              actions: [
                TextButton(
                  onPressed: () => context.pushReplacement('/scan/menu'),
                  child: Text(trSi(isFr, 'Reprendre', 'Retake')),
                ),
              ],
            ),
          // 1. Stats & Breakdown Banner with Compact Toggle
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: isDark ? const Color(0xFF1E1925) : Colors.amber.shade50.withValues(alpha: 0.6),
            child: Row(
              children: [
                const Icon(Icons.menu_book, size: 18, color: Color(0xFF8B1E3F)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        trSi(isFr, '{wines_length} références détectées', '{wines_length} references detected', {'wines_length': _menu.wines.length}),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      Text(
                        decompte,
                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                      // Salon d'aéroport, avion, formule : une carte sans aucun prix se
                      // choisit au goût, et l'écran le dit une fois plutôt que sous chaque vin.
                      if (_menu.sansPrix)
                        Text(
                          tr('Carte sans prix : on choisit au goût.', 'No prices on this list: choose by taste.'),
                          style: const TextStyle(fontSize: 11, color: Colors.grey, fontStyle: FontStyle.italic),
                        ),
                    ],
                  ),
                ),
                if (_menu.wines.any((w) => w.userMatchScore != null)) ...[
                  _boutonDEnTete(
                    isDark,
                    icone: _parPourVous ? Icons.favorite_rounded : Icons.format_list_numbered_rounded,
                    libelle: _parPourVous ? trSi(isFr, 'Pour vous', 'For you') : trSi(isFr, 'Ordre de la carte', 'List order'),
                    onTap: () => setState(() => _parPourVous = !_parPourVous),
                  ),
                  const SizedBox(width: 6),
                ],
                _boutonDEnTete(
                  isDark,
                  icone: _isCompactView ? Icons.view_headline_rounded : Icons.view_agenda_outlined,
                  libelle: _isCompactView ? (trSi(isFr, 'Compact', 'Compact')) : (trSi(isFr, 'Détaillé', 'Detailed')),
                  onTap: _toggleViewMode,
                ),
                IconButton(
                  key: const Key('replier_les_blocs'),
                  visualDensity: VisualDensity.compact,
                  tooltip: _blocsReplies ? trSi(isFr, 'Afficher les filtres', 'Show filters') : trSi(isFr, 'Masquer les filtres', 'Hide filters'),
                  icon: Icon(_blocsReplies ? Icons.expand_more_rounded : Icons.expand_less_rounded),
                  onPressed: () => setState(() => _blocsReplies = !_blocsReplies),
                ),
              ],
            ),
          ),

          // 1b. Choisir ensemble, en grand ; discuter et les parcours, en petit (Flavien, 24/10 :
          // « discuter plus petit, groupe plus grand »).
          _Repliable(
            replie: _blocsReplies,
            enfants: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: _ActionDeLaCarte(
                  key: const Key('choisir_en_groupe'),
                  grande: true,
                  icone: Icons.qr_code_2_rounded,
                  titre: trSi(isFr, 'Inviter sur la carte', 'Invite to this list'),
                  detail: trSi(isFr, 'Choisir une bouteille ensemble, ou noter nos verres à plusieurs — chacun sur son téléphone, même sans l\'app',
                      'Choose a bottle together, or rate our glasses together — each on their own phone, even without the app'),
                  fond: const [Color(0xFF8B1E3F), Color(0xFF530E26)],
                  accent: const Color(0xFFD4AF37),
                  onTap: _inviterSurLaCarte,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: _ActionDeLaCarte(
                        key: const Key('discuter_avec_la_carte'),
                        icone: Icons.chat_bubble_rounded,
                        titre: trSi(isFr, 'Demander au sommelier', 'Ask the sommelier'),
                        detail: trSi(isFr, 'Sur cette carte : accords, conseils', 'About this list: pairings, advice'),
                        fond: const [Color(0xFF33163A), Color(0xFF1E0B24)],
                        accent: const Color(0xFFD4AF37),
                        onTap: () => MenuChatAssistantSheet.show(context, _menu),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ActionDeLaCarte(
                        key: const Key('parcours_de_verres'),
                        icone: Icons.flight_takeoff_rounded,
                        titre: trSi(isFr, 'Parcours en 3 verres', '3-glass flight'),
                        detail: trSi(isFr, '3 ou 5 verres en ordre', '3 or 5 glasses in order'),
                        fond: const [Color(0xFF1E1F3B), Color(0xFF0F1024)],
                        accent: const Color(0xFFBA68C8),
                        onTap: () => MenuFlightSheet.show(context, menu: _menu, palais: _palais),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // 2. Search Field
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (val) => setState(() => _searchQuery = val.trim()),
              decoration: InputDecoration(
                hintText: trSi(isFr, 'Rechercher un vin, domaine, cépage, appellation...', 'Search wine, estate, grape, appellation...'),
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(tooltip: tr('Effacer', 'Clear'), 
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: isDark ? Colors.white10 : Colors.grey.shade100,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
          ),

          _Repliable(
            replie: _blocsReplies,
            enfants: [
              // 3. Color Filter Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    // Une puce par nature de drapeau, et seulement si la carte en contient.
                    // Un menu sans bonne affaire n'affiche pas de puce « Bons plans » : mieux
                    // vaut un filtre de moins qu'un filtre qui ne filtre rien.
                    ..._puceAuVerre(isDark),
                    ..._puceDeDrapeau(MenuWineFlagType.deal, '💎',
                        trSi(isFr, 'Bons plans', 'Deals'), isDark),
                    ..._puceDeDrapeau(MenuWineFlagType.gem, '✨',
                        trSi(isFr, 'Pépites', 'Gems'), isDark),
                    ..._puceDeDrapeau(MenuWineFlagType.tasteMatch, '🎯',
                        trSi(isFr, 'Pour vous', 'For you'), isDark),
                    ..._puceDesConnus(isFr, isDark),
                    // Le budget, enfin atteignable. Les seuils viennent de la carte.
                    for (final plafond in _plafondsDePrix) ...[
                      FilterChip(
                        label: Text(
                          '≤ ${_prix(plafond.roundToDouble())}',
                          style: TextStyle(
                            fontWeight: _maxPrice == plafond
                                ? FontWeight.bold
                                : FontWeight.w600,
                            color: _maxPrice == plafond
                                ? const Color(0xFF2E7D32)
                                : null,
                          ),
                        ),
                        selected: _maxPrice == plafond,
                        selectedColor: const Color(0xFF2E7D32).withValues(alpha: 0.18),
                        checkmarkColor: const Color(0xFF2E7D32),
                        side: BorderSide(
                          color: _maxPrice == plafond
                              ? const Color(0xFF2E7D32)
                              : (isDark ? Colors.white24 : Colors.grey.shade300),
                        ),
                        onSelected: (val) =>
                            setState(() => _maxPrice = val ? plafond : null),
                      ),
                      const SizedBox(width: 8),
                    ],
                    ChoiceChip(
                      label: Text(trSi(isFr, 'Tous', 'All')),
                      selected: _selectedColor == 'all',
                      onSelected: (_) => setState(() => _selectedColor = 'all'),
                    ),
                    if (!(_selectedTag == 'beurré' || _selectedTag == 'beurre')) ...[
                      const SizedBox(width: 6),
                      ChoiceChip(
                        avatar: const Icon(Icons.circle, size: 12, color: Color(0xFF8B1E3F)),
                        label: Text(trSi(isFr, 'Rouges ({redCount})', 'Reds ({redCount})', {'redCount': redCount})),
                        selected: _selectedColor == 'red',
                        onSelected: (_) => setState(() {
                          _selectedColor = 'red';
                          if (_selectedTag == 'beurré' || _selectedTag == 'beurre') {
                            _selectedTag = null;
                          }
                        }),
                      ),
                    ],
                    if (_selectedTag != 'tannique') ...[
                      const SizedBox(width: 6),
                      ChoiceChip(
                        avatar: const Icon(Icons.circle, size: 12, color: Color(0xFFE8D08D)),
                        label: Text(trSi(isFr, 'Blancs ({whiteCount})', 'Whites ({whiteCount})', {'whiteCount': whiteCount})),
                        selected: _selectedColor == 'white',
                        onSelected: (_) => setState(() {
                          _selectedColor = 'white';
                          if (_selectedTag == 'tannique') {
                            _selectedTag = null;
                          }
                        }),
                      ),
                      if (roseCount > 0 && !(_selectedTag == 'beurré' || _selectedTag == 'beurre')) ...[
                        const SizedBox(width: 6),
                        ChoiceChip(
                          avatar: const Icon(Icons.circle, size: 12, color: Color(0xFFE8A0A8)),
                          label: Text('Rosés ($roseCount)'),
                          selected: _selectedColor == 'rose',
                          onSelected: (_) => setState(() => _selectedColor = 'rose'),
                        ),
                      ],
                      const SizedBox(width: 6),
                      ChoiceChip(
                        avatar: const Icon(Icons.circle, size: 12, color: Color(0xFFD4AF37)),
                        label: Text(trSi(isFr, 'Bulles ({sparklingCount})', 'Sparkling ({sparklingCount})', {'sparklingCount': sparklingCount})),
                        selected: _selectedColor == 'sparkling',
                        onSelected: (_) => setState(() {
                          _selectedColor = 'sparkling';
                          if (_selectedTag == 'tannique') {
                            _selectedTag = null;
                          }
                        }),
                      ),
                    ],
                  ],
                ),
              ),

              // 3b. Intention de dégustation (Palais V4 · CARS léger sans polluer le palais)
              if (_palais != null)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  child: Row(
                    children: [
                      Text(
                        trSi(isFr, 'Envie : ', 'Mood: '),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey),
                      ),
                      for (final ctx in ContexteDegustation.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 6.0),
                          child: ChoiceChip(
                            key: ValueKey('menu-contexte-${ctx.name}'),
                            label: Text(ctx.libelle, style: const TextStyle(fontSize: 12)),
                            selected: _contexte == ctx,
                            selectedColor: const Color(0xFFD4AF37).withValues(alpha: 0.25),
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => _appliquerContexte(ctx),
                          ),
                        ),
                    ],
                  ),
                ),

              // 4. Sensory Tags Filter Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    Text(
                      trSi(isFr, 'Profil : ', 'Profile: '),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey),
                    ),
                    ..._sensoryFilters.where((tag) {
                      if (_selectedColor == 'red' && (tag == 'beurré' || tag == 'beurre')) return false;
                      if ((_selectedColor == 'white' || _selectedColor == 'sparkling') && tag == 'tannique') return false;
                      return true;
                    }).map((tag) {
                      final isSelected = _selectedTag == tag;
                      final localizedLabel = switch (tag) {
                        'minéral' => trSi(isFr, 'Minéral', 'Mineral'),
                        'beurré' => trSi(isFr, 'Beurré', 'Buttery'),
                        'tannique' => trSi(isFr, 'Tannique', 'Tannic'),
                        'fruité' => trSi(isFr, 'Fruité', 'Fruity'),
                        'léger' => trSi(isFr, 'Léger', 'Light'),
                        'puissant' => trSi(isFr, 'Puissant', 'Bold'),
                        'boisé' => trSi(isFr, 'Boisé', 'Oaked'),
                        'rond' => trSi(isFr, 'Rond', 'Round'),
                        'frais' => trSi(isFr, 'Frais', 'Fresh'),
                        _ => tag[0].toUpperCase() + tag.substring(1),
                      };
                      return Padding(
                        padding: const EdgeInsets.only(right: 6.0),
                        child: FilterChip(
                          label: Text(localizedLabel),
                          selected: isSelected,
                          selectedColor: const Color(0xFF8B1E3F).withValues(alpha: 0.2),
                          onSelected: (val) {
                            setState(() {
                              _selectedTag = val ? tag : null;
                              if (val && (tag == 'beurré' || tag == 'beurre') && _selectedColor == 'red') {
                                _selectedColor = 'white';
                              } else if (val && tag == 'tannique' && (_selectedColor == 'white' || _selectedColor == 'sparkling')) {
                                _selectedColor = 'red';
                              }
                            });
                          },
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),

          const Divider(height: 1),

          // 5. Wine List
          Expanded(
            child: filteredWines.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.filter_list_off, size: 48, color: Colors.grey),
                        const SizedBox(height: 12),
                        Text(
                          trSi(isFr, 'Aucun vin ne correspond à vos filtres', 'No wines match your filters'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _filtreDrapeau = null;
                              _auVerre = false;
                              _seulementConnus = false;
                              _selectedColor = 'all';
                              _selectedTag = null;
                              _maxPrice = null;
                              _searchCtrl.clear();
                              _searchQuery = '';
                            });
                          },
                          child: Text(trSi(isFr, 'Réinitialiser les filtres', 'Reset filters')),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      _isCompactView ? 12 : 16,
                      _isCompactView ? 6 : 10,
                      _isCompactView ? 12 : 16,
                      90,
                    ),
                    itemCount: filteredWines.length + (_frontiere != null && _searchQuery.isEmpty ? 1 : 0),
                    itemBuilder: (context, i) {
                      final avecFrontiere = _frontiere != null && _searchQuery.isEmpty;
                      if (avecFrontiere && i == 0) return _carteDeFrontiere(_frontiere!, isFr, isDark);
                      final index = avecFrontiere ? i - 1 : i;
                      final wine = filteredWines[index];
                      final isSelected = _selectedWineIds.contains(wine.id);

                      if (_isCompactView) {
                        return _buildCompactWineCard(context, wine, isDark, isSelected);
                      }
                      return _buildDetailedWineCard(context, wine, isDark, isSelected);
                    },
                  ),
          ),
        ],
      )),

      // Floating Action Bar: Compare / Matchmaker / Sommelier Chat
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 10,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Les verres choisis, à déguster sans rescanner (22/10).
            if (ref.watch(verresDeLaSoireeProvider(carteDeLaSoiree(_menu))) case final soiree when soiree.verres.isNotEmpty) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF8B1E3F),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => MesVerresSheet.show(context, carteDeLaSoiree(_menu)),
                  icon: const Icon(Icons.wine_bar, size: 18),
                  label: Text(
                    soiree.notes == 0
                        ? tr('Mes verres ({n}) · Déguster', 'My glasses ({n}) · Taste', {'n': soiree.verres.length})
                        : tr('Mes verres · {notes} notés sur {n}', 'My glasses · {notes} of {n} rated',
                            {'notes': soiree.notes, 'n': soiree.verres.length}),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Row(
          children: [
            // « Demander au sommelier » est la tuile du haut (03/12) : le doublon « Chat Menu » est parti.
            // Compare Button (active when >= 2 selected)
            Expanded(
              flex: 4,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _selectedWineIds.length >= 2
                      ? const Color(0xFF530E26)
                      : Colors.grey.withValues(alpha: 0.3),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _selectedWineIds.length >= 2
                    ? () {
                        final selected =
                            _menu.wines.where((w) => _selectedWineIds.contains(w.id)).toList();
                        MenuWineCompareSheet.show(context, selected, carte: carteDeLaSoiree(_menu));
                      }
                    : null,
                icon: const Icon(Icons.radar, size: 16),
                label: Text(
                  _selectedWineIds.length >= 2
                      ? (trSi(isFr, 'Comparer ({selectedWineIds_length})', 'Compare ({selectedWineIds_length})', {'selectedWineIds_length': _selectedWineIds.length}))
                      : (trSi(isFr, 'Comparer', 'Compare')),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
            ),
            const SizedBox(width: 6),

            // L'aide au choix, seul (03/12) ; à table, c'est « Donner son avis ».
            Expanded(
              flex: 4,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFD4AF37)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () {
                  final pool = filteredWines.isNotEmpty ? filteredWines : _menu.wines;
                  MenuMatchmakerSheet.show(context, pool, profile: _palais, carte: carteDeLaSoiree(_menu));
                },
                icon: const Icon(Icons.style_outlined, size: 16, color: Color(0xFFD4AF37)),
                label: Text(
                  trSi(isFr, 'Aide au choix', 'Help me choose'),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: accentLisible(context, const Color(0xFFD4AF37)),
                  ),
                ),
              ),
            ),
          ],
        ),
          ],
        ),
      ),
    );
  }

  /// Le verre de chaque vin : « je le goûte ce soir » (Flavien, 22/10). Plein quand il est
  /// dans « Mes verres », d'où on le déguste sans photographier l'étiquette.
  Widget _boutonVerre(MenuWine wine) {
    final carte = carteDeLaSoiree(_menu);
    final pris = ref.watch(verresDeLaSoireeProvider(carte)).contient(wine.id);
    final couleur = accentLisible(context, const Color(0xFF8B1E3F));
    // Une icône seule ne se comprenait pas, et sa cible faisait 25 px (03/12) : un libellé court, et
    // 44 dp à toucher sans grandir la ligne plus que la case du comparatif.
    return Semantics(
      button: true,
      selected: pris,
      label: pris ? tr('Retirer de mes verres', 'Remove from my glasses') : tr('Je le goûte', 'I\'m tasting it'),
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('verre-${wine.id}'),
        borderRadius: BorderRadius.circular(22),
        onTap: () {
          HapticFeedback.selectionClick();
          ref.read(verresDeLaSoireeProvider(carte).notifier).basculer(wine);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Padding(
            padding: const EdgeInsets.only(left: 6, right: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(pris ? Icons.wine_bar : Icons.wine_bar_outlined, size: 18, color: couleur),
                const SizedBox(width: 2),
                Text(pris ? tr('Mon verre', 'My glass') : tr('Goûter', 'Taste'),
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: couleur)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Compact Wine Card: Optimized for high density (6-8+ wines visible simultaneously)
  bool get _estFr => Localizations.localeOf(context).languageCode == 'fr';

  /// Un prix de la carte, dans sa devise ; à défaut — carte sans symbole — dans celle de
  /// la langue du téléphone. Les cartes de vin prenaient toujours la seconde : « $42 » sur
  /// une carte d'Édimbourg, lue par un téléphone réglé en anglais américain (29/09).
  String _prix(double v) => CurrencyHelper.formatPrice(v,
      currency: _menu.currency ?? CurrencyHelper.getCurrencyForLocale(Localizations.localeOf(context)),
      decimals: v % 1 == 0 ? 0 : 2);

  /// La fiche du vin : pourquoi il vous va ou non, son profil face au vôtre, ses détails
  /// (Flavien, 13/10 : « je devrais pouvoir cliquer sur chaque vin pour savoir pourquoi »).
  /// La fiche reçoit le vin avec son pourcentage du jour du scan : elle calcule celui
  /// d'aujourd'hui, et dit « au moment du scan, il était à … » quand le palais a changé.
  void _ouvrirLaFiche(MenuWine wine) => FicheDuVinDeLaCarte.montrer(
        context,
        vin: switch (_scoresAuScan[wine.id]) {
          final avant? => wine.copyWith(userMatchScore: avant),
          null => wine.copyWith(sansScore: true),
        },
        selectionne: _selectedWineIds.contains(wine.id),
        onComparer: (retenu) => setState(() => retenu ? _selectedWineIds.add(wine.id) : _selectedWineIds.remove(wine.id)),
        carte: carteDeLaSoiree(_menu),
        contexte: _contexte,
      );

  Widget _buildCompactWineCard(
    BuildContext context,
    MenuWine wine,
    bool isDark,
    bool isSelected,
  ) {
    final effectiveBottlePrice = wine.bottlePrice;
    final effectiveGlassPrice = wine.glassPrices.isNotEmpty ? wine.glassPrices.first : null;
    // Sur une ardoise (V2.3 · J4), on commande au verre : son prix passe devant.
    final verreDabord = _menu.ardoise && effectiveGlassPrice != null;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF231D2A) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
        border: Border.all(
          color: isSelected
              ? const Color(0xFF8B1E3F)
              : (wine.flag != null
                  ? wine.flag!.color.withValues(alpha: 0.45)
                  : (isDark ? Colors.white10 : Colors.grey.shade200)),
          width: isSelected ? 1.8 : (wine.flag != null ? 1.2 : 1.0),
        ),
      ),
      child: InkWell(
        // Toucher un vin ouvre sa fiche (V2.5 · F1) ; la case le retient pour le comparatif.
        onTap: () => _ouvrirLaFiche(wine),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Line 1: Compact Checkbox, Color Dot, Name, Inline Flag, Bottle/Glass Price
              Row(
                children: [
                  // 44 dp à toucher (03/12), la case visible garde sa taille : la vue compacte reste dense.
                  SizedBox(
                    width: 30,
                    height: 44,
                    child: Checkbox(
                      value: isSelected,
                      activeColor: const Color(0xFF8B1E3F),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      visualDensity: VisualDensity.compact,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                      onChanged: (val) {
                        setState(() {
                          if (val == true) {
                            _selectedWineIds.add(wine.id);
                          } else {
                            _selectedWineIds.remove(wine.id);
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  pastilleDuVin(wine),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            wine.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        if (wine.flag != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: wine.flag!.backgroundColor,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: wine.flag!.color.withValues(alpha: 0.35),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(wine.flag!.iconEmoji, style: const TextStyle(fontSize: 10.5)),
                                const SizedBox(width: 3),
                                Text(
                                  wine.flag!.libelle(_estFr),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: wine.flag!.color,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (effectiveBottlePrice != null && !verreDabord)
                    Text(
                      _prix(effectiveBottlePrice),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Color(0xFF8B1E3F),
                      ),
                    )
                  else if (effectiveGlassPrice != null)
                    Text(
                      '${_prix(effectiveGlassPrice.price)}/${trSi(_estFr, 'v', 'glass')}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Color(0xFF8B1E3F),
                      ),
                    ),
                  _boutonVerre(wine),
                ],
              ),

              // Ce que VOTRE cave et VOTRE journal disent de ce vin.
              //
              // Sur sa propre ligne, et non fondu dans le badge du sommelier : « le
              // sommelier remarque » et « vous savez déjà » répondent à deux questions
              // différentes, et la seconde vaut souvent plus que la première.
              if (wine.pontDeCave != null)
                Padding(
                  padding: const EdgeInsets.only(left: 36, top: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(wine.pontDeCave!.emoji,
                          style: const TextStyle(fontSize: 11)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: RichText(
                          text: TextSpan(
                            style: const TextStyle(fontSize: 11, height: 1.25),
                            children: [
                              TextSpan(
                                text: wine.pontDeCave!.libelle,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF6A4C93),
                                ),
                              ),
                              if (wine.pontDeCave!.detail != null)
                                TextSpan(
                                  text: ' — ${wine.pontDeCave!.detail}',
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              if (_ligneAPrixEgal(wine, isDark, taille: 11) case final ligne?)
                Padding(padding: const EdgeInsets.only(left: 36, top: 4), child: ligne),

              // Line 2: Origin & Producer + Glass Price / Match score
              Padding(
                padding: const EdgeInsets.only(left: 36, top: 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${wine.producer.isNotEmpty ? "${wine.producer} • " : ""}'
                        '${wine.vintage != null ? wine.vintage.toString() : (trSi(_estFr, 'NM', 'NV'))}'
                        '${wine.countryWithFlag.isNotEmpty ? " • ${wine.countryWithFlag}" : ""}'
                        '${wine.appellation != null ? " • ${wine.appellation}" : (wine.region != null ? " • ${wine.region}" : "")}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.white60 : Colors.grey.shade700,
                        ),
                      ),
                    ),
                    if (effectiveBottlePrice != null && effectiveGlassPrice != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        verreDabord
                            ? '${_prix(effectiveBottlePrice)}/${tr('bt', 'btl')}'
                            : '${_prix(effectiveGlassPrice.price)}/${trSi(_estFr, 'v', 'glass')}',
                        style: TextStyle(fontSize: 10.5, color: isDark ? Colors.white54 : Colors.grey.shade600),
                      ),
                    ],
                    if (wine.userMatchScore != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2E7D32).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _pourVous(wine.userMatchScore!),
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF2E7D32),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Line 3: Compact chips & sommelier quote snippet (if present)
              if (wine.tags.isNotEmpty ||
                  (wine.isRed && wine.metrics.tannins > 0) ||
                  (wine.isWhite && wine.metrics.minerality > 0) ||
                  (wine.sommelierComment != null && wine.sommelierComment!.isNotEmpty)) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 36, top: 3),
                  child: Row(
                    children: [
                      if (wine.isRed && wine.metrics.tannins > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: _buildCompactMetricPill(
                            '${trSi(Localizations.localeOf(context).languageCode == 'fr', 'Tanins', 'Tannins')} ${aUneDecimale(wine.metrics.tannins)}',
                            const Color(0xFF8B1E3F),
                          ),
                        ),
                      if (wine.isWhite && wine.metrics.minerality > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: _buildCompactMetricPill(
                            '${trSi(Localizations.localeOf(context).languageCode == 'fr', 'Minéralité', 'Minerality')} ${aUneDecimale(wine.metrics.minerality)}',
                            const Color(0xFF00897B),
                          ),
                        ),
                      ...wine.tags.take(2).map((t) => Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: _buildCompactTagPill(t, isDark),
                          )),
                      if (wine.sommelierComment != null && wine.sommelierComment!.isNotEmpty)
                        Expanded(
                          child: Tooltip(
                            message: wine.sommelierComment!,
                            child: Text(
                              guillemets(wine.sommelierComment!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontStyle: FontStyle.italic,
                                color: isDark ? Colors.white54 : Colors.black54,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Detailed Wine Card: Generous spacing with full radar pills, sommelier flags and notes
  Widget _buildDetailedWineCard(
    BuildContext context,
    MenuWine wine,
    bool isDark,
    bool isSelected,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF231D2A) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
        border: Border.all(
          color: isSelected
              ? const Color(0xFF8B1E3F)
              : (wine.flag != null
                  ? wine.flag!.color.withValues(alpha: 0.45)
                  : (isDark ? Colors.white10 : Colors.grey.shade200)),
          width: isSelected ? 2.0 : (wine.flag != null ? 1.5 : 1.0),
        ),
      ),
      child: InkWell(
        // Toucher un vin ouvre sa fiche (V2.5 · F1) ; la case le retient pour le comparatif.
        onTap: () => _ouvrirLaFiche(wine),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (wine.flag != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: wine.flag!.backgroundColor,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: wine.flag!.color.withValues(alpha: 0.35),
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(wine.flag!.iconEmoji, style: const TextStyle(fontSize: 14)),
                      const SizedBox(width: 6),
                      Text(
                        wine.flag!.libelle(_estFr),
                        style: TextStyle(
                          color: wine.flag!.color,
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                      if (wine.flag!.raisonAffichee(_estFr) != null) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '• ${wine.flag!.raisonAffichee(_estFr)!}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? Colors.white70 : Colors.black87,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: isSelected,
                    activeColor: const Color(0xFF8B1E3F),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    onChanged: (val) {
                      setState(() {
                        if (val == true) {
                          _selectedWineIds.add(wine.id);
                        } else {
                          _selectedWineIds.remove(wine.id);
                        }
                      });
                    },
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            pastilleDuVin(wine),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                wine.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${wine.producer} • ${wine.vintage != null ? wine.vintage.toString() : (trSi(_estFr, 'NM', 'NV'))}'
                          '${wine.countryWithFlag.isNotEmpty ? " • ${wine.countryWithFlag}" : ""}'
                          '${wine.appellation != null ? " • ${wine.appellation}" : (wine.region != null ? " • ${wine.region}" : "")}',
                          style: const TextStyle(fontSize: 12.5, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // Sur une ardoise, le prix au verre en grand, la bouteille en petit.
                      if (_menu.ardoise && wine.glassPrices.isNotEmpty) ...[
                        Text(
                          wine.glassPrices.map((g) => '${_prix(g.price)}/${g.format}').join(' • '),
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: accentLisible(context, const Color(0xFF8B1E3F))),
                        ),
                        if (wine.bottlePrice != null)
                          Text('${_prix(wine.bottlePrice!)}/${wine.uniteDuPrix()}',
                              style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ] else ...[
                        // « 8 £ / 187 ml » : le prix d'une mignonnette n'est pas celui d'une bouteille.
                        if (wine.bottlePrice != null)
                          Text.rich(
                            TextSpan(
                              text: _prix(wine.bottlePrice!),
                              children: [
                                if (wine.contenanceAffichee != null)
                                  TextSpan(
                                    text: ' / ${wine.contenanceAffichee}',
                                    style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 11),
                                  ),
                              ],
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: Color(0xFF8B1E3F),
                            ),
                          ),
                        if (wine.glassPrices.isNotEmpty)
                          Text(
                            wine.glassPrices
                                .map((g) => '${_prix(g.price)}/${g.format}')
                                .join(' • '),
                            style: const TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                      ],
                    ],
                  ),
                  _boutonVerre(wine),
                ],
              ),

              const SizedBox(height: 8),

              // Sensory Tags & Match Score Pill
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (wine.isRed && wine.metrics.tannins > 0)
                          _buildMetricPill(
                            '${trSi(Localizations.localeOf(context).languageCode == 'fr', 'Tanins', 'Tannins')} ${aUneDecimale(wine.metrics.tannins)}/10',
                            const Color(0xFF8B1E3F),
                          ),
                        if (wine.isWhite && wine.metrics.minerality > 0)
                          _buildMetricPill(
                            '${trSi(Localizations.localeOf(context).languageCode == 'fr', 'Minéralité', 'Minerality')} ${aUneDecimale(wine.metrics.minerality)}/10',
                            const Color(0xFF00897B),
                          ),
                        ...wine.tags.take(3).map((t) => _buildTagPill(t, isDark)),
                      ],
                    ),
                  ),
                  if (wine.userMatchScore != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2E7D32).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFF2E7D32).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.favorite, size: 12, color: Color(0xFF2E7D32)),
                          const SizedBox(width: 4),
                          Text(
                            _pourVous(wine.userMatchScore!),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF2E7D32),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    InkWell(
                      onTap: () => TasteProfilesDialog.show(context),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.amber.shade700.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.tune_rounded, size: 12, color: Colors.amber.shade900),
                            const SizedBox(width: 4),
                            Text(
                              tr('Profil à compléter', 'Complete profile'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.amber.shade900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),

              if (_ligneAPrixEgal(wine, isDark, taille: 12) case final ligne?) ...[
                const SizedBox(height: 8),
                ligne,
              ],

              if (wine.sommelierComment != null && wine.sommelierComment!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  guillemets(wine.sommelierComment!),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                    color: isDark ? Colors.white60 : Colors.black54,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactMetricPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  Widget _buildCompactTagPill(String tag, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '#$tag',
        style: TextStyle(
          fontSize: 9.5,
          color: isDark ? Colors.white70 : Colors.black87,
        ),
      ),
    );
  }

  Widget _buildMetricPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  Widget _buildTagPill(String tag, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '#$tag',
        style: TextStyle(
          fontSize: 10,
          color: isDark ? Colors.white70 : Colors.black87,
        ),
      ),
    );
  }
}

/// Une action de tête de carte : grande (le geste principal) ou petite.
class _ActionDeLaCarte extends StatelessWidget {
  final bool grande;
  final IconData icone;
  final String titre;
  final String detail;
  final List<Color> fond;
  final Color accent;
  final VoidCallback onTap;

  const _ActionDeLaCarte({
    super.key,
    this.grande = false,
    required this.icone,
    required this.titre,
    required this.detail,
    required this.fond,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rayon = BorderRadius.circular(grande ? 16 : 14);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: rayon,
        onTap: onTap,
        child: Ink(
          padding: EdgeInsets.symmetric(horizontal: grande ? 16 : 10, vertical: grande ? 16 : 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: fond, begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: rayon,
            border: Border.all(color: accent.withValues(alpha: grande ? 1 : 0.7), width: grande ? 1.6 : 1.1),
          ),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(grande ? 11 : 6),
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                child: Icon(icone, color: fond.last, size: grande ? 24 : 16),
              ),
              SizedBox(width: grande ? 14 : 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // « Discuter avec la Ca… » : le titre rétrécit plutôt que de se couper.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        titre,
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: grande ? 17 : 12.5),
                        maxLines: 1,
                      ),
                    ),
                    if (grande) const SizedBox(height: 2),
                    Text(
                      detail,
                      style: TextStyle(
                          color: grande ? Colors.white.withValues(alpha: 0.88) : Color.lerp(accent, Colors.white, 0.25),
                          fontSize: grande ? 12.5 : 10),
                      maxLines: grande ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (grande) Icon(Icons.arrow_forward_ios_rounded, color: accent, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// Des blocs du haut de la carte qui se replient vers le haut, en glissant (audit 1.3).
class _Repliable extends StatelessWidget {
  final bool replie;
  final List<Widget> enfants;
  const _Repliable({required this.replie, required this.enfants});

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        child: replie ? const SizedBox(width: double.infinity) : Column(mainAxisSize: MainAxisSize.min, children: enfants),
      );
}
