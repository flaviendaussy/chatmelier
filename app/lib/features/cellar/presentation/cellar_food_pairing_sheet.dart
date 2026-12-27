import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/taste_profile.dart';
import '../../rayon_scan/domain/moteur_accords_plats.dart';
import '../domain/bottle.dart';
import '../domain/wine_food_matcher.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/services/fonctions_ia.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/widgets/wine_type_badge.dart';
import '../domain/wine_food_matcher_en.dart';
import '../../../shared/utils/usage.dart';

class CellarFoodPairingSheet extends StatefulWidget {
  final List<Bottle> bottles;
  final String cellarName;
  final TasteProfile? profile;

  const CellarFoodPairingSheet({
    super.key,
    required this.bottles,
    required this.cellarName,
    this.profile,
  });

  static Future<void> show(
    BuildContext context, {
    required List<Bottle> bottles,
    required String cellarName,
    TasteProfile? profile,
  }) {
    HapticFeedback.mediumImpact();
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => CellarFoodPairingSheet(
        bottles: bottles,
        cellarName: cellarName,
        profile: profile,
      ),
    );
  }

  @override
  State<CellarFoodPairingSheet> createState() => _CellarFoodPairingSheetState();
}

class _CellarFoodPairingSheetState extends State<CellarFoodPairingSheet> {
  TasteProfile? _profile;

  @override
  void initState() {
    super.initState();
    _profile = widget.profile;
    unawaited(MoteurAccordsPlats.charger());
    Usage.trace('accord_plat_cave');
  }

  final _searchController = TextEditingController();
  String? _selectedCategory;
  List<FoodPairingMatch> _matches = [];
  List<String> _suggestionsDico = const [];
  bool _rechercheIaEnCours = false;
  bool _initialized = false;

  String get _langCode => Localizations.maybeLocaleOf(context)?.languageCode ?? 'fr';

  void _chargerProfil() {
    if (_profile != null) return;
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      final cached = container.read(tasteProfilesListProvider).value;
      if (cached != null && cached.isNotEmpty) {
        _profile = cached.where((p) => p.isPrimary).firstOrNull ?? cached.first;
        return;
      }
      container.read(tasteProfilesListProvider.future).then((profiles) {
        if (!mounted || profiles.isEmpty) return;
        final principal = profiles.where((p) => p.isPrimary).firstOrNull ?? profiles.first;
        setState(() {
          _profile = principal;
          if (_searchController.text.trim().isNotEmpty) {
            _matches = WineFoodMatcher.findMatches(
              bottles: widget.bottles,
              dishQuery: _searchController.text,
              lang: _langCode,
              profile: _profile,
            );
          }
        });
      }).catchError((_) {});
    } catch (_) {
      // Hors ProviderScope (ex. test widget isolé) : fonctionne sans profil.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _chargerProfil();
      _selectCategory(WineFoodMatcher.categories.first);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _selectCategory(FoodPairingCategory cat) {
    HapticFeedback.selectionClick();
    final firstDish = cat.getSampleDishes(_langCode).first;
    setState(() {
      _selectedCategory = cat.id;
      _searchController.text = firstDish;
      _matches = WineFoodMatcher.findMatches(
        bottles: widget.bottles,
        dishQuery: firstDish,
        lang: _langCode,
        profile: _profile,
      );
    });
  }

  void _selectDish(String dish) {
    HapticFeedback.selectionClick();
    setState(() {
      _searchController.text = dish;
      _matches = WineFoodMatcher.findMatches(
        bottles: widget.bottles,
        dishQuery: dish,
        lang: _langCode,
        profile: _profile,
      );
    });
  }

  void _onSearchChanged(String query) {
    final q = query.trim();
    setState(() {
      _selectedCategory = null;
      _suggestionsDico = q.length >= 2
          ? MoteurAccordsPlats.rechercherSuggestions(q, isFr: _langCode == 'fr', limite: 6)
          : const [];
      _matches = WineFoodMatcher.findMatches(
        bottles: widget.bottles,
        dishQuery: query,
        lang: _langCode,
        profile: _profile,
      );
    });
  }

  Future<void> _soumettreRecherche(String query) async {
    final q = query.trim();
    if (q.isEmpty || _rechercheIaEnCours) return;
    _onSearchChanged(q);
    if (_matches.isNotEmpty) return;
    setState(() => _rechercheIaEnCours = true);
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      final client = container.read(supabaseProvider);
      final profil = await MoteurAccordsPlats.resoudreAvecRepliIa(
        q,
        client: client,
        ia: FonctionsIa(client),
        isFr: _langCode == 'fr',
      );
      if (mounted && profil != null && _searchController.text.trim() == q) {
        setState(() {
          _matches = WineFoodMatcher.findMatches(
            bottles: widget.bottles,
            dishQuery: q,
            lang: _langCode,
            profile: _profile,
          );
        });
      }
    } catch (_) {
      // Hors ProviderScope / hors-ligne : reste silencieux.
    } finally {
      if (mounted) setState(() => _rechercheIaEnCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final inCellarBottles = widget.bottles.where((b) => b.status == 'in_cellar' && b.quantity > 0).toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1A1B) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : Colors.black12,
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
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4AF37).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Text('🍽️', style: TextStyle(fontSize: 22)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Quel vin pour votre plat ?', 'What wine for your dish?'),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Playfair Display',
                        ),
                      ),
                      Text(
                        tr('Recherche intelligente dans « {cave} » ({n} en stock)', 'Smart cellar search in “{cave}” ({n} in stock)',
                            {'cave': widget.cellarName, 'n': inCellarBottles.length}),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(tooltip: tr('Fermer', 'Close'), 
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),

          // Search Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              onSubmitted: _soumettreRecherche,
              decoration: InputDecoration(
                hintText: tr('Ex: Bar de ligne, Magret de canard, Risotto...', 'e.g. Ribeye steak, Duck breast, Risotto, Salmon...'),
                prefixIcon: const Icon(Icons.search, color: Color(0xFFD4AF37)),
                suffixIcon: _rechercheIaEnCours
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : (_searchController.text.isNotEmpty
                        ? IconButton(
                            tooltip: tr('Effacer', 'Clear'),
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              _onSearchChanged('');
                            },
                          )
                        : null),
                filled: true,
                fillColor: isDark ? const Color(0xFF2A2426) : const Color(0xFFF3EFE9),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          // Autocomplétion sur les 3 042 plats du moteur culinaire unifié
          if (_suggestionsDico.isNotEmpty)
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: _suggestionsDico.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final plat = _suggestionsDico[i];
                  return ActionChip(
                    label: Text(plat, style: const TextStyle(fontSize: 11.5)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() => _suggestionsDico = const []);
                      _selectDish(plat);
                    },
                  );
                },
              ),
            ),

          // Category Pills
          SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              itemCount: WineFoodMatcher.categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final cat = WineFoodMatcher.categories[idx];
                final isSelected = _selectedCategory == cat.id;

                return ChoiceChip(
                  avatar: Text(cat.icon, style: const TextStyle(fontSize: 14)),
                  label: Text(cat.localizedLabel(_langCode)),
                  selected: isSelected,
                  onSelected: (selected) {
                    if (selected) _selectCategory(cat);
                  },
                  selectedColor: const Color(0xFF722F37),
                  backgroundColor: isDark ? const Color(0xFF2A2426) : const Color(0xFFF0EBE3),
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    color: isSelected
                        ? Colors.white
                        : (isDark ? Colors.white70 : Colors.black87),
                  ),
                  side: BorderSide(
                    color: isSelected ? const Color(0xFFD4AF37) : Colors.transparent,
                    width: 1.2,
                  ),
                );
              },
            ),
          ),

          // Quick Clickable Dish Suggestions (Chips)
          Builder(
            builder: (context) {
              final activeCategory = WineFoodMatcher.categories.firstWhere(
                (c) => c.id == _selectedCategory,
                orElse: () => WineFoodMatcher.categories.first,
              );

              return Container(
                height: 38,
                margin: const EdgeInsets.only(top: 2, bottom: 6),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: activeCategory.getSampleDishes(_langCode).length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (context, idx) {
                    final dish = activeCategory.getSampleDishes(_langCode)[idx];
                    final isCurrentDish = _searchController.text.trim().toLowerCase() == dish.toLowerCase();

                    return ActionChip(
                      label: Text(dish),
                      onPressed: () => _selectDish(dish),
                      backgroundColor: isCurrentDish
                          ? const Color(0xFFD4AF37).withValues(alpha: 0.2)
                          : (isDark ? const Color(0xFF2A2426) : const Color(0xFFF7F4F0)),
                      labelStyle: TextStyle(
                        fontSize: 11,
                        fontWeight: isCurrentDish ? FontWeight.bold : FontWeight.w500,
                        color: isCurrentDish
                            ? const Color(0xFFD4AF37)
                            : (isDark ? Colors.white70 : Colors.black87),
                      ),
                      side: BorderSide(
                        color: isCurrentDish ? const Color(0xFFD4AF37) : (isDark ? Colors.white12 : Colors.black12),
                        width: isCurrentDish ? 1.2 : 0.8,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    );
                  },
                ),
              );
            },
          ),

          const SizedBox(height: 4),

          // Matches list
          Expanded(
            child: _matches.isEmpty
                ? SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD4AF37).withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.shield_outlined, size: 36, color: Color(0xFFD4AF37)),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          tr('Aucune bouteille de la cave ne convient', 'No bottle in cellar matches'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Playfair Display',
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr('Exigence sommelière (Seuil ≥ 60%) : mieux vaut ne rien ouvrir plutôt qu\'une bouteille inadaptée qui dénaturerait votre mets.', 'Sommelier requirement (Threshold ≥ 60%): better to open nothing than an unsuitable bottle that would spoil your dish.'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isDark ? Colors.white70 : Colors.black87,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 14),
                        // Sommelier Advice Card
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF2A2325) : const Color(0xFFF9F6F0),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFFD4AF37).withValues(alpha: 0.4),
                              width: 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Text('💡', style: TextStyle(fontSize: 18)),
                                  const SizedBox(width: 8),
                                  Text(
                                    tr("Conseil du Chatmelier", "Chatmelier's Advice"),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: Color(0xFFD4AF37),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                WineFoodMatcher.getSommelierAdviceForDish(_searchController.text, _langCode),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontStyle: FontStyle.italic,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          tr('Essayez une autre recherche ou sélectionnez une catégorie ci-dessus.', 'Try another search or select a category above.'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isDark ? Colors.white38 : Colors.black38,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    itemCount: _matches.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, idx) {
                      final match = _matches[idx];
                      final bottle = match.bottle;
                      final wine = bottle.wine;
                      if (wine == null) return const SizedBox.shrink();

                      return InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          Navigator.of(context).pop();
                          context.push('/cellar/${bottle.id}');
                        },
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF262022) : const Color(0xFFFAF7F2),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Color(match.matchLevel.colorValue).withValues(alpha: 0.5),
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Top Row: Match Score + Wine Type + Qty
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Color(match.matchLevel.colorValue).withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: Color(match.matchLevel.colorValue),
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.star, size: 13, color: Color(match.matchLevel.colorValue)),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${match.score}% • ${match.matchLevel.localizedLabel(_langCode)}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Color(match.matchLevel.colorValue),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: isDark ? Colors.white12 : Colors.black12,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      WineTypeBadge.getLabel(wine.type, _langCode),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? Colors.white70 : Colors.black87,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF8B1E3F).withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      tr('{quantity} en cave', '{quantity} in the cellar', {'quantity': bottle.quantity}),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFFD4AF37),
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 10),

                              // Wine Name & Appellation
                              Text(
                                wine.name,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${wine.vintage != null ? "${wine.vintage} • " : ""}${wine.appellation ?? wine.region}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isDark ? Colors.white70 : Colors.black54,
                                ),
                              ),

                              const SizedBox(height: 10),

                              // Sommelier Match Note
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Color(match.matchLevel.colorValue).withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: Color(match.matchLevel.colorValue).withValues(alpha: 0.2),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.chat_bubble_outline, size: 14, color: Color(0xFFD4AF37)),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        match.palateScore != null
                                            ? '${trDonnee(match.sommelierComment, accordsEnAnglais)} ${tr('Et dans vos goûts ({p} %).', 'And right in your taste ({p}%).', {'p': match.palateScore})}'
                                            : trDonnee(match.sommelierComment, accordsEnAnglais),
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 1.35,
                                          fontStyle: FontStyle.italic,
                                          color: isDark ? Colors.white.withValues(alpha: 0.9) : const Color(0xFF2C2523),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: 8),

                              // Service Tip and Action
                              Row(
                                children: [
                                  Expanded(
                                    child: Row(
                                      children: [
                                        const Icon(Icons.thermostat, size: 14, color: Color(0xFFD4AF37)),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            trDonnee(match.servingAdvice, accordsEnAnglais),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: isDark ? Colors.white60 : Colors.black54,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  TextButton.icon(
                                    icon: const Icon(Icons.arrow_forward, size: 14),
                                    label: Text(tr('Voir fiche', 'View wine')),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFFD4AF37),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    onPressed: () {
                                      Navigator.of(context).pop();
                                      context.push('/cellar/${bottle.id}');
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ).animate().fadeIn(duration: 250.ms, delay: (idx * 50).ms).slideY(begin: 0.08, end: 0);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
