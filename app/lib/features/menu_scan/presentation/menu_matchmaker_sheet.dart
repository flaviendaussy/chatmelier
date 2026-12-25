import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../shared/utils/currency_helper.dart';
import '../../auth/domain/taste_profile.dart';
import '../domain/explication_du_score.dart';
import '../domain/menu_table_matcher_engine.dart';
import '../domain/menu_wine.dart';
import '../data/verres_de_la_soiree_store.dart' show CarteDeLaSoiree;
import 'je_prends_celui_ci.dart';
import 'menu_wine_compare_sheet.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/accent_lisible.dart';

class MenuMatchmakerSheet extends StatefulWidget {
  final List<MenuWine> allWines;

  /// Palais principal optionnel pour départager le podium final (Cycle 1 · W5).
  /// Reste optionnel pour conserver le widget testable sans `ProviderScope`.
  final TasteProfile? profile;

  /// La carte ouverte : sans elle, pas de « Je prends celui-ci ».
  final CarteDeLaSoiree? carte;

  const MenuMatchmakerSheet({super.key, required this.allWines, this.profile, this.carte});

  static Future<void> show(BuildContext context, List<MenuWine> wines, {TasteProfile? profile, CarteDeLaSoiree? carte}) {
    // Trace d'usage : la console d'administration compte ce qui ne laisse rien en base.
    AppLogger.info('USAGE', 'matchmaker');
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MenuMatchmakerSheet(allWines: wines, profile: profile, carte: carte),
    );
  }

  @override
  State<MenuMatchmakerSheet> createState() => _MenuMatchmakerSheetState();
}

class _MatchmakerQuestion {
  final String id;
  final String titleFr;
  final String titleEn;
  final String subtitleFr;
  final String subtitleEn;
  final IconData icon;
  final Color iconColor;
  final String userPreferenceLabelFr;
  final String userPreferenceLabelEn;
  final bool Function(List<MenuWine> pool) isEligible;
  final List<MenuWine> Function(List<MenuWine> pool, bool answerYes) filter;

  String title(bool isFr) => trSi(isFr, titleFr, titleEn);
  String subtitle(bool isFr) => trSi(isFr, subtitleFr, subtitleEn);
  String userPreferenceLabel(bool isFr) => trSi(isFr, userPreferenceLabelFr, userPreferenceLabelEn);

  const _MatchmakerQuestion({
    required this.id,
    required this.titleFr,
    required this.titleEn,
    required this.subtitleFr,
    required this.subtitleEn,
    required this.icon,
    required this.iconColor,
    required this.userPreferenceLabelFr,
    required this.userPreferenceLabelEn,
    required this.isEligible,
    required this.filter,
  });
}

class _MenuMatchmakerSheetState extends State<MenuMatchmakerSheet> {
  late List<MenuWine> _currentPool;
  final Set<String> _askedQuestionIds = {};
  final List<String> _recordedChoices = [];

  /// Chaque réponse donnée, oui comme non, par question : c'est d'elles que part le
  /// « pourquoi ce choix ». `_recordedChoices` ne gardait que les « oui », en libellés
  /// français — rien ne correspondait en anglais, et un « non » ne disait rien.
  final Map<String, bool> _reponses = {};

  /// Devise de la carte, portée par ses vins (nulle pour une carte scannée avant le 28/09).
  String? get _devise => widget.allWines.map((w) => w.devise).whereType<String>().firstOrNull;

  /// Un prix dans la devise de la carte, avec ses centimes s'il en a.
  String _prix(double v) => CurrencyHelper.formatPrice(v, currency: _devise, decimals: v % 1 == 0 ? 0 : 2);
  bool _isFinished = false;
  _MatchmakerQuestion? _activeQuestion;
  int _lastEliminatedDelta = 0;

  // Swipe offset for interactive card dragging
  double _dragOffset = 0.0;

  // Budget slider state
  bool _isGlassSelected = false;
  double? _selectedBudgetLimit;
  bool _noPriceLimit = false;

  double get _minPrice {
    final prices = _currentPool
        .map((w) => _isGlassSelected ? (w.primaryGlassPrice ?? w.bottlePrice) : w.bottlePrice)
        .whereType<double>()
        .where((p) => p > 0)
        .toList();
    if (prices.isEmpty) return _isGlassSelected ? 4.0 : 15.0;
    return prices.reduce((a, b) => a < b ? a : b);
  }

  double get _maxPrice {
    final prices = _currentPool
        .map((w) => _isGlassSelected ? (w.primaryGlassPrice ?? w.bottlePrice) : w.bottlePrice)
        .whereType<double>()
        .where((p) => p > 0)
        .toList();
    if (prices.isEmpty) return _isGlassSelected ? 25.0 : 150.0;
    final max = prices.reduce((a, b) => a > b ? a : b);
    return max <= _minPrice ? _minPrice + 20.0 : max;
  }

  _MatchmakerQuestion get _priceSliderQuestion => _MatchmakerQuestion(
        id: 'price_slider',
        titleFr: 'Quel est votre budget maximum ?',
        titleEn: 'What is your maximum budget?',
        subtitleFr: _isGlassSelected
            ? 'Ajustez le curseur pour fixer votre limite de prix par verre.'
            : 'Ajustez le curseur pour fixer votre limite de prix par bouteille.',
        subtitleEn: _isGlassSelected
            ? 'Adjust the slider to set your price limit per glass.'
            : 'Adjust the slider to set your price limit per bottle.',
        icon: Icons.price_change_outlined,
        iconColor: const Color(0xFF2E7D32),
        userPreferenceLabelFr: 'Budget maîtrisé',
        userPreferenceLabelEn: 'Budget set',
        isEligible: (pool) => true,
        filter: (pool, answerYes) => pool,
      );

  late final List<_MatchmakerQuestion> _allQuestionCatalog;

  @override
  void initState() {
    super.initState();
    _currentPool = List<MenuWine>.from(widget.allWines);
    _buildQuestionCatalog();
    _activeQuestion = _selectNextQuestion(_currentPool, _askedQuestionIds);
    if (_activeQuestion == null || _currentPool.length <= 2) {
      _isFinished = true;
    }
  }

  void _buildQuestionCatalog() {
    _allQuestionCatalog = [
      // 1. Rouge ou Autre
      _MatchmakerQuestion(
        id: 'color_red',
        titleFr: 'Envie de vin Rouge ce soir ?',
        titleEn: 'Craving Red wine tonight?',
        subtitleFr: 'Pour accompagner viandes, charcuteries ou plats généreux.',
        subtitleEn: 'To pair with meats, charcuterie, or hearty dishes.',
        icon: Icons.wine_bar,
        iconColor: const Color(0xFF8B1E3F),
        userPreferenceLabelFr: 'Vin Rouge',
        userPreferenceLabelEn: 'Red Wine',
        isEligible: (pool) => pool.any((w) => w.isRed) && pool.any((w) => !w.isRed),
        filter: (pool, answerYes) {
          final filtered = answerYes ? pool.where((w) => w.isRed).toList() : pool.where((w) => !w.isRed).toList();
          return filtered.isNotEmpty ? filtered : pool;
        },
      ),

      // 2. Bulles / Champagne
      _MatchmakerQuestion(
        id: 'sparkling',
        titleFr: 'Plutôt Bulles festives / Champagne ?',
        titleEn: 'In the mood for Bubbles / Champagne?',
        subtitleFr: 'Pour l\'apéritif, les célébrations ou la fraîcheur pétillante.',
        subtitleEn: 'For aperitifs, celebrations, or crisp effervescence.',
        icon: Icons.celebration,
        iconColor: const Color(0xFFD4AF37),
        userPreferenceLabelFr: 'Bulles / Champagne',
        userPreferenceLabelEn: 'Bubbles / Champagne',
        isEligible: (pool) => pool.any((w) => w.isSparkling) && pool.any((w) => !w.isSparkling),
        filter: (pool, answerYes) {
          final filtered =
              answerYes ? pool.where((w) => w.isSparkling).toList() : pool.where((w) => !w.isSparkling).toList();
          return filtered.isNotEmpty ? filtered : pool;
        },
      ),

      // 3. Rosé estival
      _MatchmakerQuestion(
        id: 'rose',
        titleFr: 'Une envie de Rosé frais & convivial ?',
        titleEn: 'Fancy a fresh & crisp Rosé?',
        subtitleFr: 'Idéal pour la détente, cuisine méditerranéenne ou grillades légères.',
        subtitleEn: 'Ideal for relaxing, Mediterranean cuisine, or light grills.',
        icon: Icons.wb_sunny_outlined,
        iconColor: const Color(0xFFE91E63),
        userPreferenceLabelFr: 'Vin Rosé',
        userPreferenceLabelEn: 'Rosé Wine',
        isEligible: (pool) => pool.any((w) => w.isRose) && pool.any((w) => !w.isRose),
        filter: (pool, answerYes) {
          final filtered =
              answerYes ? pool.where((w) => w.isRose).toList() : pool.where((w) => !w.isRose).toList();
          return filtered.isNotEmpty ? filtered : pool;
        },
      ),

      // 4. Tannique & Structuré (STRICTEMENT réservé s'il y a des rouges en lice !)
      _MatchmakerQuestion(
        id: 'tannins',
        titleFr: 'Amateur de Tannins & Structure ?',
        titleEn: 'Looking for Tannins & Structure?',
        subtitleFr: 'Vins charpentés, corsés, matière dense (ex: Bordeaux, Cahors, Syrah).',
        subtitleEn: 'Full-bodied, bold wines with firm structure (e.g. Bordeaux, Cahors, Syrah).',
        icon: Icons.fitness_center,
        iconColor: const Color(0xFF5D4037),
        userPreferenceLabelFr: 'Tannique & Structuré',
        userPreferenceLabelEn: 'Tannic & Structured',
        isEligible: (pool) =>
            pool.any((w) => w.isRed && (w.metrics.tannins >= 5.0 || w.aLeGout('tannique'))) &&
            pool.any((w) => w.metrics.tannins < 5.0),
        filter: (pool, answerYes) {
          final filtered = answerYes
              ? pool
                  .where((w) =>
                      w.metrics.tannins >= 5.0 ||
                      w.aLeGout('tannique') ||
                      w.metrics.body >= 6.0)
                  .toList()
              : pool
                  .where((w) =>
                      w.metrics.tannins < 5.0 ||
                      w.aLeGout('léger') ||
                      w.aLeGout('fruité'))
                  .toList();
          return filtered.isNotEmpty ? filtered : pool;
        },
      ),

      // 5. Minéralité & Tension (Très pertinent pour les blancs et rosés ciselés)
      _MatchmakerQuestion(
        id: 'minerality',
        titleFr: 'Recherche de Minéralité & Vivacité ?',
        titleEn: 'Seeking Minerality & Crisp Vivacity?',
        subtitleFr: 'Vins tendus, ciselés, salins (ex: Chablis, Sancerre, Muscadet, Riesling sec).',
        subtitleEn: 'Taut, saline, chiseled wines (e.g. Chablis, Sancerre, Muscadet, dry Riesling).',
        icon: Icons.landscape,
        iconColor: const Color(0xFF00897B),
        userPreferenceLabelFr: 'Minéral & Vif',
        userPreferenceLabelEn: 'Mineral & Crisp',
        isEligible: (pool) =>
            pool.any((w) => w.metrics.minerality >= 5.5 || w.aLeGout('minéral') || w.metrics.acidity >= 6.5) &&
            pool.any((w) => w.metrics.minerality < 5.5 && !w.aLeGout('minéral')),
        filter: (pool, answerYes) {
          final filtered = answerYes
              ? pool
                  .where((w) =>
                      w.metrics.minerality >= 5.5 ||
                      w.aLeGout('minéral') ||
                      w.metrics.acidity >= 6.0)
                  .toList()
              : pool
                  .where((w) =>
                      w.metrics.minerality < 6.0 &&
                      !w.aLeGout('minéral'))
                  .toList();
          return filtered.isNotEmpty ? filtered : pool;
        },
      ),

      // 6. Beurré & Rondeur (STRICTEMENT réservé aux blancs opulents)
      _MatchmakerQuestion(
        id: 'butteriness',
        titleFr: 'Caractère Beurré, Brioché & Gourmand ?',
        titleEn: 'Rich Butteriness & Brioche Notes?',
        subtitleFr: 'Vins opulents avec élevage soigné (ex: Meursault, grands Chardonnay, Viognier).',
        subtitleEn: 'Opulent wines with gentle oak aging (e.g. Meursault, fine Chardonnay, Viognier).',
        icon: Icons.bakery_dining,
        iconColor: const Color(0xFFF57F17),
        userPreferenceLabelFr: 'Beurré & Rond',
        userPreferenceLabelEn: 'Buttery & Round',
        isEligible: (pool) =>
            pool.any((w) => w.isWhite && (w.metrics.butteriness >= 4.0 || w.aLeGout('beurré') || w.aLeGout('rond'))) &&
            pool.any((w) => w.metrics.butteriness < 4.0),
        filter: (pool, answerYes) {
          final filtered = answerYes
              ? pool
                  .where((w) =>
                      w.metrics.butteriness >= 4.0 ||
                      w.aLeGout('beurré') ||
                      w.aLeGout('rond'))
                  .toList()
              : pool
                  .where((w) =>
                      w.metrics.butteriness < 4.5 &&
                      !w.aLeGout('beurré'))
                  .toList();
          return filtered.isNotEmpty ? filtered : pool;
        },
      ),

      // 7. Légèreté & Fruit Frais Croquant
      _MatchmakerQuestion(
        id: 'light_fruity',
        titleFr: 'Fruit Frais, Légèreté & Digestibilité ?',
        titleEn: 'Fresh Fruit, Lightness & Easy Drinking?',
        subtitleFr: 'Vins gouleyants et aériens, faciles à boire (ex: Pinot Noir léger, Gamay, Loire).',
        subtitleEn: 'Glou-glou, delicate wines with buoyant fruit (e.g. light Pinot Noir, Gamay, Loire).',
        icon: Icons.eco_outlined,
        iconColor: const Color(0xFF43A047),
        userPreferenceLabelFr: 'Léger & Fruité',
        userPreferenceLabelEn: 'Light & Fruity',
        isEligible: (pool) =>
            pool.any((w) => w.aLeGout('léger') || w.aLeGout('fruité') || (w.metrics.body <= 5.0 && w.metrics.fruit >= 5.5)) &&
            pool.any((w) => w.metrics.body > 5.5),
        filter: (pool, answerYes) {
          final filtered = answerYes
              ? pool.where((w) => w.aLeGout('léger') || w.aLeGout('fruité') || w.metrics.body <= 5.0).toList()
              : pool.where((w) => w.metrics.body >= 5.0).toList();
          return filtered.isNotEmpty ? filtered : pool;
        },
      ),

      // 8. Notes Boisées & Fût de Chêne
      _MatchmakerQuestion(
        id: 'oak',
        titleFr: 'Notes Boisées, Toastées & Vanillées ?',
        titleEn: 'Oaked, Toasty & Vanilla Notes?',
        subtitleFr: 'Élevage en barrique de chêne apportant complexité et rondeur.',
        subtitleEn: 'Oak barrel aging delivering depth and spicy warmth.',
        icon: Icons.forest,
        iconColor: const Color(0xFF8D6E63),
        userPreferenceLabelFr: 'Boisé & Fût',
        userPreferenceLabelEn: 'Oaked & Barrel-Aged',
        isEligible: (pool) =>
            pool.any((w) => w.metrics.oak >= 5.0 || w.aLeGout('boisé')) &&
            pool.any((w) => w.metrics.oak < 4.5),
        filter: (pool, answerYes) {
          final filtered = answerYes
              ? pool.where((w) => w.metrics.oak >= 4.5 || w.aLeGout('boisé')).toList()
              : pool.where((w) => w.metrics.oak < 5.0).toList();
          return filtered.isNotEmpty ? filtered : pool;
        },
      ),

      // 9. Format au Verre
      _MatchmakerQuestion(
        id: 'by_the_glass',
        titleFr: 'Dégustation au Verre privilégiée ?',
        titleEn: 'Prefer Wine by the Glass?',
        subtitleFr: 'Pour profiter d\'un cru sélectionné sans commander une bouteille.',
        subtitleEn: 'To enjoy a fine pour without committing to a full bottle.',
        icon: Icons.local_bar_outlined,
        iconColor: const Color(0xFF00ACC1),
        userPreferenceLabelFr: 'Au Verre',
        userPreferenceLabelEn: 'By the Glass',
        isEligible: (pool) =>
            pool.any((w) => w.hasGlassPrice) && pool.any((w) => !w.hasGlassPrice),
        filter: (pool, answerYes) {
          if (answerYes) {
            final filtered = pool.where((w) => w.hasGlassPrice).toList();
            return filtered.isNotEmpty ? filtered : pool;
          }
          return pool;
        },
      ),
    ];
  }

  _MatchmakerQuestion? _selectNextQuestion(List<MenuWine> pool, Set<String> askedIds) {
    if (pool.length <= 2 || askedIds.length >= 6) return null;

    final hasGlassOption = pool.any((w) => w.hasGlassPrice);

    // If budget slider hasn't been asked yet:
    // Ask it immediately after by_the_glass has been answered, or after first question if no glass option exists
    if (!askedIds.contains('price_slider')) {
      if (askedIds.contains('by_the_glass') || (!hasGlassOption && askedIds.isNotEmpty)) {
        return _priceSliderQuestion;
      }
    }

    final candidates = _allQuestionCatalog.where((q) {
      if (askedIds.contains(q.id)) return false;
      if (!q.isEligible(pool)) return false;

      final yesCount = q.filter(pool, true).length;
      final noCount = q.filter(pool, false).length;

      // Ensure question meaningfully separates the remaining pool
      if (yesCount == 0 || noCount == 0) return false;
      if (yesCount == pool.length && noCount == pool.length) return false;
      return true;
    }).toList();

    if (candidates.isEmpty) return null;

    // Prioritize color/category question first if mixed
    candidates.sort((a, b) {
      final aIsCategory = a.id == 'color_red' || a.id == 'sparkling' || a.id == 'rose';
      final bIsCategory = b.id == 'color_red' || b.id == 'sparkling' || b.id == 'rose';
      if (aIsCategory && !bIsCategory && askedIds.length < 2) return -1;
      if (!aIsCategory && bIsCategory && askedIds.length < 2) return 1;

      // Prioritize format question (by the glass) right after category question
      final aIsGlass = a.id == 'by_the_glass';
      final bIsGlass = b.id == 'by_the_glass';
      if (aIsGlass && !bIsGlass && askedIds.isNotEmpty && !askedIds.contains('by_the_glass')) return -1;
      if (!aIsGlass && bIsGlass && askedIds.isNotEmpty && !askedIds.contains('by_the_glass')) return 1;

      // Balance of split: choose question whose yes/no split is closest to 50/50
      final aYes = a.filter(pool, true).length;
      final aNo = a.filter(pool, false).length;
      final bYes = b.filter(pool, true).length;
      final bNo = b.filter(pool, false).length;

      final aDiff = (aYes - aNo).abs();
      final bDiff = (bYes - bNo).abs();
      return aDiff.compareTo(bDiff);
    });

    return candidates.first;
  }

  void _answer(bool answerYes) {
    if (_isFinished || _activeQuestion == null) return;

    final currentQ = _activeQuestion!;
    final prevCount = _currentPool.length;
    final nextPool = currentQ.filter(_currentPool, answerYes);
    final eliminated = prevCount - nextPool.length;

    _askedQuestionIds.add(currentQ.id);
    _reponses[currentQ.id] = answerYes;

    if (answerYes) {
      _recordedChoices.add(currentQ.userPreferenceLabelFr);
    }
    if (currentQ.id == 'by_the_glass') {
      _isGlassSelected = answerYes;
    }

    final nextQ = _selectNextQuestion(nextPool, _askedQuestionIds);

    setState(() {
      _dragOffset = 0.0;
      _currentPool = nextPool;
      _lastEliminatedDelta = eliminated;
      _activeQuestion = nextQ;

      if (_currentPool.length <= 2 || nextQ == null || _askedQuestionIds.length >= 5) {
        _isFinished = true;
      }
    });
  }

  void _reset() {
    setState(() {
      _currentPool = List<MenuWine>.from(widget.allWines);
      _askedQuestionIds.clear();
      _recordedChoices.clear();
      _reponses.clear();
      _isGlassSelected = false;
      _selectedBudgetLimit = null;
      _noPriceLimit = false;
      _isFinished = false;
      _dragOffset = 0.0;
      _lastEliminatedDelta = 0;
      _activeQuestion = _selectNextQuestion(_currentPool, _askedQuestionIds);
      if (_activeQuestion == null || _currentPool.length <= 2) {
        _isFinished = true;
      }
    });
  }

  /// Pourquoi ce vin : ce que VOUS avez répondu, avec ses chiffres ; ce qui le distingue
  /// des autres finalistes ; sa place en prix, dans la devise de la carte.
  ///
  /// L'ancienne version ne couvrait que quatre « oui », en libellés français : pour Caro
  /// (26/09), il ne restait que « pour un tarif de … € » — en Écosse.
  String _buildJustification(MenuWine wine, List<MenuWine> finalistes, bool isFr) {
    final m = wine.metrics;
    String n(double v) => '${v.round()}/10';
    final raisons = <String>[];
    for (final MapEntry(key: id, value: oui) in _reponses.entries) {
      switch (id) {
        case 'color_red':
          if (oui && wine.isRed) raisons.add(trSi(isFr, 'vous vouliez du rouge', 'you wanted red'));
          if (!oui && !wine.isRed) raisons.add(trSi(isFr, 'pas de rouge, comme demandé', 'no red, as asked'));
        case 'sparkling':
          if (oui && wine.isSparkling) raisons.add(trSi(isFr, 'des bulles, comme demandé', 'bubbles, as asked'));
        case 'rose':
          if (oui && wine.isRose) raisons.add(trSi(isFr, 'le rosé que vous vouliez', 'the rosé you wanted'));
        case 'tannins':
          if (wine.isRed) {
            raisons.add(oui
                ? (trSi(isFr, 'de la structure (tanins {v1})', 'structure (tannins {v1})', {'v1': n(m.tannins)}))
                : (trSi(isFr, 'tout en souplesse (tanins {v1})', 'supple (tannins {v1})', {'v1': n(m.tannins)})));
          }
        case 'minerality':
          if (oui) {
            raisons.add(trSi(isFr, 'la minéralité que vous cherchiez ({v1})', 'the minerality you were after ({v1})', {'v1': n(m.minerality)}));
          }
        case 'butteriness':
          if (oui) {
            raisons.add(trSi(isFr, 'du gras et du beurré ({v1})', 'rich and buttery ({v1})', {'v1': n(m.butteriness)}));
          }
        case 'light_fruity':
          if (oui) {
            raisons.add(trSi(isFr, 'léger et fruité (corps {v1}, fruit {v2})', 'light and fruity (body {v1}, fruit {v2})', {'v1': n(m.body), 'v2': n(m.fruit)}));
          }
        case 'oak':
          raisons.add(oui
              ? (trSi(isFr, 'l\'élevage sous bois que vous aimez ({v1})', 'the oak you like ({v1})', {'v1': n(m.oak)}))
              : (trSi(isFr, 'peu de bois, comme vous préférez ({v1})', 'little oak, as you prefer ({v1})', {'v1': n(m.oak)})));
        case 'by_the_glass':
          if (oui && wine.primaryGlassPrice != null) {
            raisons.add(trSi(isFr, 'servi au verre ({v1})', 'served by the glass ({v1})', {'v1': _prix(wine.primaryGlassPrice!)}));
          }
      }
    }
    final limite = _selectedBudgetLimit;
    final prixRetenu = _isGlassSelected ? (wine.primaryGlassPrice ?? wine.bottlePrice) : wine.bottlePrice;
    if (limite != null && !_noPriceLimit && prixRetenu != null && prixRetenu <= limite) {
      raisons.add(trSi(isFr, 'dans votre budget', 'within your budget'));
    }

    final autres = [for (final w in finalistes) if (!identical(w, wine)) w];
    final seconde = [
      RedactionDesRaisons.ceQuiLeDistingue(wine, autres, isFr),
      RedactionDesRaisons.placeEnPrix(wine, finalistes, isFr),
    ].where((e) => e.isNotEmpty).join(', ');

    final phrases = [
      if (raisons.isNotEmpty) '${trSi(isFr, 'Pourquoi ce choix', 'Why this choice')}${deuxPoints(isFr)}${raisons.join(', ')}.',
      if (seconde.isNotEmpty) '${seconde[0].toUpperCase()}${seconde.substring(1)}.',
    ];
    if (phrases.isEmpty) {
      return trSi(isFr, 'Ce cru se distingue sur cette carte par son équilibre et son profil aromatique harmonieux.', 'This wine stands out on this list for its balance and harmonious aromatic profile.');
    }
    return phrases.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B1622) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.style_outlined, color: Color(0xFF8B1E3F), size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trSi(isFr, 'Aide au choix', 'Help me choose'),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                      ),
                      Text(
                        _isFinished
                            ? (trSi(isFr, '🎉 Les bouteilles faites pour vous !', '🎉 The bottles made for you!'))
                            : (trSi(isFr, 'Swiper pour trouver votre vin idéal en 4 questions', 'Swipe to find your ideal wine in 4 questions')),
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(tooltip: tr('Fermer', 'Close'), 
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),

          const Divider(height: 1),

          // Body: Card Swiper or Winning Podium
          Expanded(
            child: _isFinished ? _buildPodiumView(theme, isDark, isFr) : _buildSwiperView(theme, isDark, isFr),
          ),
        ],
      ),
    );
  }

  Widget _buildSwiperView(ThemeData theme, bool isDark, bool isFr) {
    if (_activeQuestion == null) {
      return _buildPodiumView(theme, isDark, isFr);
    }
    final q = _activeQuestion!;
    final totalCount = widget.allWines.length;
    final remainingCount = _currentPool.length;

    if (q.id == 'price_slider') {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
        child: Column(
          children: [
            _buildRemainingBadgeCounter(totalCount, remainingCount, isDark, isFr),
            const SizedBox(height: 20),
            _buildPriceSliderCard(theme, isDark, q, isFr),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
      child: Column(
        children: [
          // Remaining Badge Counter (X en lice sur Y au total)
          _buildRemainingBadgeCounter(totalCount, remainingCount, isDark, isFr),
          const SizedBox(height: 16),

          // Interactive Swipeable Card with gesture detector
          GestureDetector(
            onHorizontalDragUpdate: (details) {
              setState(() => _dragOffset += details.delta.dx);
            },
            onHorizontalDragEnd: (details) {
              if (_dragOffset > 70) {
                _answer(true);
              } else if (_dragOffset < -70) {
                _answer(false);
              } else {
                setState(() => _dragOffset = 0.0);
              }
            },
            child: Transform.translate(
              offset: Offset(_dragOffset, 0),
              child: Transform.rotate(
                angle: _dragOffset * 0.0012,
                child: Container(
                  width: double.infinity,
                  height: 310,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF251F2E) : Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                    border: Border.all(
                      color: _dragOffset > 30
                          ? Colors.green.shade400
                          : (_dragOffset < -30 ? Colors.red.shade400 : Colors.grey.withValues(alpha: 0.2)),
                      width: 2.0,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Swipe Overlay Indicators
                      if (_dragOffset > 30)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.green.shade600,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(trSi(isFr, 'OUI ✅', 'YES ✅'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        )
                      else if (_dragOffset < -30)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.red.shade600,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(trSi(isFr, 'NON ❌', 'NO ❌'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        )
                      else
                        const SizedBox(height: 24),

                      const SizedBox(height: 12),

                      // Question Icon
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: q.iconColor.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(q.icon, size: 48, color: q.iconColor),
                      ),
                      const SizedBox(height: 18),

                      // Title
                      Text(
                        q.title(isFr),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
                      ),
                      const SizedBox(height: 10),

                      // Subtitle
                      Text(
                        q.subtitle(isFr),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: isDark ? Colors.white70 : Colors.black54),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 24),

          // Swipe Instructions and Quick Buttons
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // NO Button
              SizedBox(
                width: 140,
                height: 52,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accentLisible(context, Colors.red.shade700),
                    side: BorderSide(color: Colors.red.shade400),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () => _answer(false),
                  icon: const Icon(Icons.close),
                  label: Text(trSi(isFr, 'NON', 'NO'), style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),

              // YES Button
              SizedBox(
                width: 140,
                height: 52,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2E7D32),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () => _answer(true),
                  icon: const Icon(Icons.check),
                  label: Text(trSi(isFr, 'OUI', 'YES'), style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),
          Text(
            trSi(isFr, 'Glissez vers la gauche pour NON • Glissez vers la droite pour OUI', 'Swipe left for NO • Swipe right for YES'),
            style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildRemainingBadgeCounter(int totalCount, int remainingCount, bool isDark, bool isFr) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFD4AF37).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.wine_bar, size: 18, color: Color(0xFFD4AF37)),
                  const SizedBox(width: 8),
                  Text(
                    trSi(isFr, '{remainingCount} vins en lice sur {totalCount} au total', '{remainingCount} wines remaining out of {totalCount} total', {'remainingCount': remainingCount, 'totalCount': totalCount}),
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accentLisible(context, const Color(0xFFD4AF37))),
                  ),
                ],
              ),
            ),
            if (_lastEliminatedDelta > 0) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
                ),
                child: Text(
                  '-$_lastEliminatedDelta',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: accentLisible(context, Colors.redAccent)),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            width: 220,
            height: 4,
            child: LinearProgressIndicator(
              value: totalCount > 0 ? (remainingCount / totalCount).clamp(0.0, 1.0) : 1.0,
              backgroundColor: isDark ? Colors.white12 : Colors.grey.shade300,
              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFD4AF37)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPriceSliderCard(ThemeData theme, bool isDark, _MatchmakerQuestion q, bool isFr) {
    final min = _minPrice;
    final max = _maxPrice;
    final currentVal = (_selectedBudgetLimit ?? ((min + max) / 2)).clamp(min, max);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF251F2E) : Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
        border: Border.all(
          color: const Color(0xFF2E7D32).withValues(alpha: 0.4),
          width: 2.0,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF2E7D32).withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.price_change_outlined, size: 42, color: Color(0xFF2E7D32)),
          ),
          const SizedBox(height: 14),
          Text(
            q.title(isFr),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const SizedBox(height: 6),
          Text(
            q.subtitle(isFr),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white70 : Colors.black54),
          ),
          const SizedBox(height: 18),

          // Price display
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: _noPriceLimit
                  ? Colors.grey.withValues(alpha: 0.15)
                  : const Color(0xFF2E7D32).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _noPriceLimit ? Colors.grey : const Color(0xFF2E7D32),
                width: 1.5,
              ),
            ),
            child: Text(
              _noPriceLimit
                  ? (trSi(isFr, '✨ Pas de limite de budget', '✨ No budget limit'))
                  : '${trSi(isFr, 'Budget max : ', 'Max budget: ')}${_prix(currentVal)}',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: _noPriceLimit
                    ? (isDark ? Colors.white70 : Colors.black87)
                    : const Color(0xFF2E7D32),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Slider
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: const Color(0xFF2E7D32),
              inactiveTrackColor: isDark ? Colors.white12 : Colors.grey.shade300,
              thumbColor: const Color(0xFF2E7D32),
              overlayColor: const Color(0xFF2E7D32).withValues(alpha: 0.2),
            ),
            child: Slider(
              value: currentVal,
              min: min,
              max: max,
              divisions: (max - min) > 1 ? math.min(50, (max - min).round()) : 1,
              onChanged: _noPriceLimit
                  ? null
                  : (val) {
                      setState(() {
                        _selectedBudgetLimit = val.roundToDouble();
                      });
                    },
            ),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _prix(min),
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                ),
                ChoiceChip(
                  label: Text(trSi(isFr, 'Pas de limite', 'No limit')),
                  selected: _noPriceLimit,
                  onSelected: (val) {
                    setState(() {
                      _noPriceLimit = val;
                    });
                  },
                ),
                Text(
                  _prix(max),
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Action Button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.check, size: 20),
              label: Text(
                _noPriceLimit
                    ? (trSi(isFr, 'Continuer sans limite de prix', 'Continue without price limit'))
                    : (trSi(isFr, 'Valider ce budget', 'Confirm budget')),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              onPressed: () => _applyBudgetLimit(currentVal),
            ),
          ),
        ],
      ),
    );
  }

  void _applyBudgetLimit(double limit) {
    final prevCount = _currentPool.length;
    List<MenuWine> nextPool;

    if (_noPriceLimit) {
      nextPool = _currentPool;
      _recordedChoices.add('Budget libre');
    } else {
      nextPool = _currentPool.where((w) {
        final p = _isGlassSelected ? (w.primaryGlassPrice ?? w.bottlePrice) : w.bottlePrice;
        return p == null || p <= limit;
      }).toList();
      if (nextPool.isEmpty) nextPool = _currentPool;
      _recordedChoices.add('Budget max : ${_prix(limit)}');
    }

    final eliminated = prevCount - nextPool.length;
    _askedQuestionIds.add('price_slider');

    final nextQ = _selectNextQuestion(nextPool, _askedQuestionIds);

    setState(() {
      _currentPool = nextPool;
      _lastEliminatedDelta = eliminated;
      _activeQuestion = nextQ;
      if (_currentPool.length <= 2 || nextQ == null || _askedQuestionIds.length >= 5) {
        _isFinished = true;
      }
    });
  }

  Widget _buildPodiumView(ThemeData theme, bool isDark, bool isFr) {
    final classe = List<MenuWine>.from(_currentPool);
    // Priorité au score déjà calculé par Palais V3 sur la carte (`userMatchScore`), repli V2 sinon.
    double scorePourPodium(MenuWine w) =>
        w.userMatchScore ?? ExplicationDuScore.expliquer(w, widget.profile)?.score ?? 0.0;
    if (widget.profile != null || classe.any((w) => w.userMatchScore != null)) {
      classe.sort((a, b) => scorePourPodium(b).compareTo(scorePourPodium(a)));
    }
    final winners = classe.take(3).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          // Winner Banner
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFFD4AF37).withValues(alpha: 0.25),
                  const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                const Text('🏆', style: TextStyle(fontSize: 34)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trSi(isFr, 'Vos {winners_length} Vins Idéaux', 'Your {winners_length} Ideal Wines', {'winners_length': winners.length}),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      Text(
                        trSi(isFr, 'Sélectionnés sur-mesure parmi la carte du restaurant.', 'Custom-selected from the venue\'s wine list.'),
                        style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : Colors.black87),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // Winners Cards with Sommelier Justification
          ...winners.map((wine) {
            final justification = _buildJustification(wine, winners, isFr);

            return Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF251F2E) : Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
                border: Border.all(color: wine.colorIndicator.withValues(alpha: 0.4), width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Wine Info & Price
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: wine.colorIndicator.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.wine_bar, color: wine.colorIndicator, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              wine.name,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            Text(
                              '${wine.producer} • ${wine.vintage ?? (trSi(isFr, 'NM', 'NV'))} • ${wine.appellation ?? wine.region ?? ""}',
                              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (wine.aUnPrix)
                            Text(
                              wine.prixAffiche(isFr),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                          if (wine.userMatchScore != null)
                            Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2E7D32).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${wine.userMatchScore!.round()}% Match',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: accentLisible(context, const Color(0xFF2E7D32)),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // Sommelier Justification Box
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white10 : Colors.amber.shade50.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.chat_bubble_outline, size: 16, color: Color(0xFFD4AF37)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            justification,
                            style: const TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.carte case final carte?) ...[
                    const SizedBox(height: 10),
                    JePrendsCeluiCi(vin: wine, carte: carte),
                  ],
                ],
              ),
            );
          }),

          const SizedBox(height: 12),

          // Ce qui les distingue, sur un même radar.
          if (winners.length >= 2) ...[
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => MenuWineCompareSheet.show(context, winners, carte: widget.carte),
              icon: const Icon(Icons.compare_arrows),
              label: Text(trSi(isFr, 'Comparer les {winners_length} finalistes', 'Compare the {winners_length} finalists', {'winners_length': winners.length})),
            ),
            const SizedBox(height: 10),
          ],

          // Restart Button
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _reset,
            icon: const Icon(Icons.refresh),
            label: Text(trSi(isFr, 'Recommencer', 'Start again')),
          ),
        ],
      ),
    );
  }
}
