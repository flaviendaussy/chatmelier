import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../domain/bottle.dart';
import '../domain/wine_service_advisor.dart';
import '../../offline/domain/offline_action.dart';
import '../../offline/presentation/sync_provider.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../journal/presentation/widgets/perfect_tasting_dab_dialog.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../notifications/data/active_aeration_timer.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/utils/message_derreur.dart';

class SommelierTableModeSheet extends ConsumerStatefulWidget {
  final Bottle bottle;

  const SommelierTableModeSheet({super.key, required this.bottle});

  static Future<void> show(BuildContext context, {required Bottle bottle}) {
    HapticFeedback.mediumImpact();
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SommelierTableModeSheet(bottle: bottle),
    );
  }

  @override
  ConsumerState<SommelierTableModeSheet> createState() => _SommelierTableModeSheetState();
}

class _SommelierTableModeSheetState extends ConsumerState<SommelierTableModeSheet> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Timer State
  Timer? _timer;
  int _totalSeconds = 0;
  int _remainingSeconds = 0;
  bool _isTimerRunning = false;

  // Guided Tasting State
  String? _selectedAppearance;
  final Set<String> _selectedAromas = {};
  String? _selectedStructure;
  int _caudalies = 6;
  double _userRating = 8.5;
  // Plus de note inventée (V2.1 · 1.4, étendu ici le 08/10) : le curseur part de 8,5 pour
  // la main, mais tant qu'on n'y a pas touché la dégustation part sans note et n'apprend
  // rien au palais.
  bool _noteTouchee = false;
  double? get _noteSaisie => _noteTouchee ? _userRating : null;
  final _commentController = TextEditingController();
  bool _isSaving = false;

  final List<String> _appearanceOptions = [
    'Rubis brillant', 'Grenat profond', 'Pourpre intense', 'Tuilé / Évolué',
    'Doré éclatant', 'Or pâle', 'Paille', 'Robe ambrée', 'Rosé saumoné'
  ];

  final List<String> _aromaOptions = [
    '🍒 Fruits rouges', '🫐 Fruits noirs', '🪵 Boisé / Chêne', '🌲 Sous-bois / Humus',
    '🪨 Minéral / Craie', '🌸 Floral / Violette', '🌿 Végétal noble', '☕ Cacao / Torréfaction',
    '🍯 Miel / Cire', '🧈 Beurre / Brioche', '🌶️ Poivre / Épices', '🍋 Agrumes / Zeste'
  ];

  final List<String> _structureOptions = [
    'Tanins soyeux et fondus', 'Tanins fermes et structurés', 'Grande rondeur et gras',
    'Vivacité et fraîcheur saline', 'Équilibre parfait', 'Légèreté et fluidité'
  ];

  /// Les descripteurs de la dégustation (vue, nez, bouche) : français dans les données,
  /// anglais ici, les autres langues dans les catalogues (trDonnee).
  static final Map<String, String> _descripteursEn = {..._appearanceEn, ..._aromaEn, ..._structureEn};

  static const Map<String, String> _appearanceEn = {
    'Rubis brillant': 'Bright ruby',
    'Grenat profond': 'Deep garnet',
    'Pourpre intense': 'Intense purple',
    'Tuilé / Évolué': 'Tawny / Evolved',
    'Doré éclatant': 'Radiant gold',
    'Or pâle': 'Pale gold',
    'Paille': 'Straw yellow',
    'Robe ambrée': 'Amber hue',
    'Rosé saumoné': 'Salmon rosé',
  };

  static const Map<String, String> _aromaEn = {
    '🍒 Fruits rouges': '🍒 Red berries',
    '🫐 Fruits noirs': '🫐 Black fruit',
    '🪵 Boisé / Chêne': '🪵 Oak / Vanilla',
    '🌲 Sous-bois / Humus': '🌲 Forest floor / Earth',
    '🪨 Minéral / Craie': '🪨 Mineral / Chalk',
    '🌸 Floral / Violette': '🌸 Floral / Violet',
    '🌿 Végétal noble': '🌿 Noble herbaceous',
    '☕ Cacao / Torréfaction': '☕ Cocoa / Roasted',
    '🍯 Miel / Cire': '🍯 Honey / Beeswax',
    '🧈 Beurre / Brioche': '🧈 Butter / Brioche',
    '🌶️ Poivre / Épices': '🌶️ Pepper / Spice',
    '🍋 Agrumes / Zeste': '🍋 Citrus / Zest',
  };

  static const Map<String, String> _structureEn = {
    'Tanins soyeux et fondus': 'Silky, melted tannins',
    'Tanins fermes et structurés': 'Firm, structured tannins',
    'Grande rondeur et gras': 'Great roundness & richness',
    'Vivacité et fraîcheur saline': 'Vibrant acidity & saline finish',
    'Équilibre parfait': 'Perfect balance',
    'Légèreté et fluidité': 'Lightness & easy drinking',
  };


  @override
  void initState() {
    super.initState();
    Usage.trace('service_bouteille');
    _tabController = TabController(length: 2, vsync: this);

    final wine = widget.bottle.wine;
    if (wine != null) {
      final advice = WineServiceAdvisor.computeAdvice(
        wineType: wine.type,
        vintage: wine.vintage,
        region: wine.region,
        appellation: wine.appellation,
        producer: wine.producer,
        wineName: wine.name,
      );
      if (advice.carafeMinutes > 0) {
        _totalSeconds = advice.carafeMinutes * 60;
      } else {
        _totalSeconds = 20 * 60; // default 20 min chilling
      }
      _remainingSeconds = _totalSeconds;

      // Si un chrono tourne déjà pour cette bouteille (même après swipe de la notif), on le reprend tel quel.
      final active = ref.read(activeAerationTimerProvider);
      if (active != null && active.bottleId == widget.bottle.id && !active.isFinished()) {
        _totalSeconds = active.totalSeconds;
        _remainingSeconds = active.remaining().inSeconds;
        _isTimerRunning = true;
        _demarrerTickLocal();
      }
    }
  }

  void _demarrerTickLocal() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final active = ref.read(activeAerationTimerProvider);
      if (active != null && active.bottleId == widget.bottle.id) {
        final rem = active.remaining().inSeconds;
        if (rem > 0) {
          setState(() => _remainingSeconds = rem);
          return;
        }
      } else if (_remainingSeconds > 1) {
        setState(() => _remainingSeconds--);
        return;
      }
      _timer?.cancel();
      HapticFeedback.heavyImpact();
      setState(() {
        _remainingSeconds = 0;
        _isTimerRunning = false;
      });
      unawaited(ref.read(activeAerationTimerProvider.notifier).notifyFinishedIfNeeded());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('🔔 Le vin est parfaitement aéré et prêt pour la dégustation !', '🔔 The wine has breathed perfectly and is ready to taste!')),
            backgroundColor: const Color(0xFFD4AF37),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tabController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  void _toggleTimer() {
    HapticFeedback.selectionClick();
    final wine = widget.bottle.wine;
    final timerNotifier = ref.read(activeAerationTimerProvider.notifier);

    if (_isTimerRunning) {
      _timer?.cancel();
      unawaited(timerNotifier.stop());
      setState(() => _isTimerRunning = false);
    } else {
      setState(() => _isTimerRunning = true);
      if (wine != null) {
        unawaited(timerNotifier.start(
          wineName: wine.name,
          vintage: wine.vintage,
          durationSeconds: _remainingSeconds,
          bottleId: widget.bottle.id,
        ));
      }
      _demarrerTickLocal();
    }
  }

  void _resetTimer() {
    HapticFeedback.selectionClick();
    _timer?.cancel();
    unawaited(ref.read(activeAerationTimerProvider.notifier).stop());
    setState(() {
      _remainingSeconds = _totalSeconds;
      _isTimerRunning = false;
    });
  }

  Future<void> _saveTastingNote() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final wine = widget.bottle.wine;
    if (wine == null) return;

    setState(() => _isSaving = true);
    HapticFeedback.mediumImpact();

    try {
      final supabase = conteneur.read(supabaseProvider);
      final userId = supabase.auth.currentUser?.id;

      final notesSummary = StringBuffer();
      if (_selectedAppearance != null) {
        notesSummary.writeln(tr('Robe : {selectedAppearance}', 'Colour: {selectedAppearance}', {'selectedAppearance': _selectedAppearance}));
      }
      if (_selectedAromas.isNotEmpty) {
        notesSummary.writeln(tr('Nez : {v1}', 'Nose: {v1}', {'v1': _selectedAromas.join(', ')}));
      }
      if (_selectedStructure != null) {
        notesSummary.writeln(tr('Bouche : {selectedStructure} (Longueur : {caudalies} caudalies)', 'Palate: {selectedStructure} (length: {caudalies} seconds)', {'selectedStructure': _selectedStructure, 'caudalies': _caudalies}));
      }
      if (_commentController.text.trim().isNotEmpty) {
        notesSummary.writeln(tr('Impression : {v1}', 'Impression: {v1}', {'v1': _commentController.text.trim()}));
      }

      // Identité commune à la ligne distante et aux traces de goût : voir checkout_screen.
      final tastingId = const Uuid().v4();

      bool savedOnline = false;
      if (userId != null) {
        try {
          await supabase.from('tasting_log').insert({
            'id': tastingId,
            'wine_id': wine.id,
            'bottle_id': widget.bottle.id,
            'user_id': userId,
            'rating': _noteSaisie,
            'rating_scale': 10,
            'tasting_notes': notesSummary.toString(),
            'occasion': tr('Dégustation Sommelier à Table', 'Sommelier tasting at the table'),
            'consumed_at': DateTime.now().toIso8601String(),
          });
          savedOnline = true;
        } catch (_) {
          savedOnline = false;
        }
      }

      // Only queue offline action if remote insert failed
      if (!savedOnline) {
        final offlineStorage = conteneur.read(offlineStorageServiceProvider);
        await offlineStorage.queueAction(OfflineAction(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          type: OfflineActionType.consumeBottle,
          cellarId: widget.bottle.cellarId,
          status: OfflineActionStatus.pending,
          data: {
            'bottle_id': widget.bottle.id,
            'cellar_id': widget.bottle.cellarId,
            'wine_id': wine.id,
            'wine_name': wine.name,
            'vintage': wine.vintage,
            'region': wine.region,
            'country': wine.country,
            'appellation': wine.appellation,
            'rating': _noteSaisie,
            'rating_scale': 10,
            'tasting_notes': notesSummary.toString(),
            'occasion': tr('Dégustation Sommelier à Table', 'Sommelier tasting at the table'),
            'quantity': 0,
          },
          createdAt: DateTime.now(),
        ));
      }

      conteneur.invalidate(tastingLogProvider);

      // Une dégustation sans note n'apprend rien au palais.
      final note = _noteSaisie;
      if (note != null) {
        try {
          final tasteService = conteneur.read(tasteProfileServiceProvider);
          final primaryProfile = await tasteService.getPrimaryProfile();
          await tasteService.recordTastingExperience(
            nameOrId: primaryProfile.id,
            wine: wine,
            rating: note,
            tastingId: tastingId,
          );
          conteneur.invalidate(tasteProfilesListProvider);
        } catch (_) {}
      }

      if (mounted) {
        HapticFeedback.heavyImpact();
        Navigator.of(context).pop();
        if (estDegustationParfaite(note: note)) {
          PerfectTastingDabDialog.planifierSiParfaite(
            null,
            note: note,
            nomDuVin: '${wine.name}${wine.vintage != null ? ' ${wine.vintage}' : ''}',
          );
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('✨ Fiche de dégustation enregistrée dans votre Journal !', '✨ Tasting note saved in your journal!'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            backgroundColor: const Color(0xFF4CAF50),
          ),
        );
        // Le débriefing « moléculaire » qui s'ouvrait ici est retiré (Flavien, 03/12).
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Erreur lors de l\'enregistrement : {e}', 'Couldn\'t save: {e}', {'e': messageDErreur(e)}))),
        );
        setState(() => _isSaving = false);
      }
    }
  }

  String _formatTime(int seconds) {
    final minutes = seconds ~/ 60;
    final sec = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final wine = widget.bottle.wine;
    final advice = wine != null
        ? WineServiceAdvisor.computeAdvice(
            wineType: wine.type,
            vintage: wine.vintage,
            region: wine.region,
            appellation: wine.appellation,
            producer: wine.producer,
            wineName: wine.name,
            isFr: isFr,
          )
        : null;

    return Container(
      height: MediaQuery.of(context).size.height * 0.90,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B1718) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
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
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF722F37).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Text('🕯️', style: TextStyle(fontSize: 20)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trSi(isFr, 'Sommelier à Table', 'Table Sommelier'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Playfair Display',
                        ),
                      ),
                      Text(
                        wine != null ? '${wine.name} (${wine.vintage ?? 'N.V.'})' : (trSi(isFr, 'Service du vin', 'Wine service')),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: const Color(0xFFD4AF37),
                          fontWeight: FontWeight.w600,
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

          // Tabs
          TabBar(
            controller: _tabController,
            indicatorColor: const Color(0xFFD4AF37),
            labelColor: const Color(0xFFD4AF37),
            unselectedLabelColor: isDark ? Colors.white60 : Colors.black54,
            tabs: [
              Tab(icon: const Icon(Icons.timer_outlined, size: 18), text: trSi(isFr, 'Minuteur & Aération', 'Timer & Aeration')),
              Tab(icon: const Icon(Icons.rate_review_outlined, size: 18), text: trSi(isFr, 'Dégustation Guidée', 'Guided Tasting')),
            ],
          ),

          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // TAB 1: Minuteur & Préparation
                SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      // Circular Timer Ring
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 170,
                            height: 170,
                            child: CircularProgressIndicator(
                              value: _totalSeconds > 0 ? (_remainingSeconds / _totalSeconds) : 0,
                              strokeWidth: 8,
                              backgroundColor: isDark ? Colors.white12 : Colors.black12,
                              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFD4AF37)),
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _formatTime(_remainingSeconds),
                                style: const TextStyle(
                                  fontSize: 36,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              Text(
                                _isTimerRunning ? (trSi(isFr, 'En cours d\'aération', 'Aerating in progress')) : (trSi(isFr, 'En attente', 'Waiting')),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? Colors.white60 : Colors.black54,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),

                      const SizedBox(height: 20),

                      // Timer Action Controls
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton.filledTonal(tooltip: tr('Rejouer', 'Replay'), 
                            icon: const Icon(Icons.replay),
                            onPressed: _resetTimer,
                          ),
                          const SizedBox(width: 16),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF722F37),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                            ),
                            icon: Icon(_isTimerRunning ? Icons.pause : Icons.play_arrow),
                            label: Text(_isTimerRunning ? 'Pause' : (trSi(isFr, 'Démarrer Minuteur', 'Start Timer'))),
                            onPressed: _toggleTimer,
                          ),
                        ],
                      ),

                      if (_isTimerRunning) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD4AF37).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: const Color(0xFFD4AF37).withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.screen_lock_portrait_outlined, size: 16, color: Color(0xFFD4AF37)),
                              const SizedBox(width: 8),
                              Text(
                                trSi(isFr, 'Chrono actif en direct sur votre écran de verrouillage', 'Live timer active on your lock screen'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFD4AF37),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 24),

                      // Sommelier Guidelines Card
                      if (advice != null)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF262022) : const Color(0xFFFAF7F2),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFFD4AF37).withValues(alpha: 0.3),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Text('🍷', style: TextStyle(fontSize: 18)),
                                  const SizedBox(width: 8),
                                  Text(
                                    trSi(isFr, 'Conseils de Service Idéal', 'Ideal Service Advice'),
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: const Color(0xFFD4AF37),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              _buildAdviceBullet(Icons.thermostat, '${trSi(isFr, "Température", "Temperature")}${deuxPoints(isFr)}${advice.tempLabel}'),
                              _buildAdviceBullet(Icons.air, advice.decantingAdvice),
                              _buildAdviceBullet(Icons.wine_bar, '${trSi(isFr, "Verre conseillé", "Recommended glassware")}${deuxPoints(isFr)}${advice.glasswareType}'),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),

                // TAB 2: Fiche Express de Dégustation en 3 Étapes
                SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. L'ŒIL
                      _buildSectionTitle(trSi(isFr, '1. 👁️ L\'Œil (Robe & Reflets)', '1. 👁️ Sight (Appearance & Hue)')),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _appearanceOptions.map((opt) {
                          final isSelected = _selectedAppearance == opt;
                          return ChoiceChip(
                            label: Text(trDonnee(opt, _descripteursEn), style: const TextStyle(fontSize: 12)),
                            selected: isSelected,
                            onSelected: (selected) {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedAppearance = selected ? opt : null);
                            },
                            selectedColor: const Color(0xFF722F37),
                            labelStyle: TextStyle(
                              color: isSelected ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
                            ),
                          );
                        }).toList(),
                      ),

                      const SizedBox(height: 18),

                      // 2. LE NEZ
                      _buildSectionTitle(trSi(isFr, '2. 👃 Le Nez (Familles Aromatiques)', '2. 👃 Nose (Aroma Families)')),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _aromaOptions.map((opt) {
                          final isSelected = _selectedAromas.contains(opt);
                          return FilterChip(
                            label: Text(trDonnee(opt, _descripteursEn), style: const TextStyle(fontSize: 12)),
                            selected: isSelected,
                            onSelected: (selected) {
                              HapticFeedback.selectionClick();
                              setState(() {
                                if (selected) {
                                  _selectedAromas.add(opt);
                                } else {
                                  _selectedAromas.remove(opt);
                                }
                              });
                            },
                            selectedColor: const Color(0xFFD4AF37).withValues(alpha: 0.3),
                            checkmarkColor: const Color(0xFFD4AF37),
                          );
                        }).toList(),
                      ),

                      const SizedBox(height: 18),

                      // 3. LA BOUCHE
                      _buildSectionTitle(trSi(isFr, '3. 👄 La Bouche & Texture', '3. 👄 Palate & Texture')),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _structureOptions.map((opt) {
                          final isSelected = _selectedStructure == opt;
                          return ChoiceChip(
                            label: Text(trDonnee(opt, _descripteursEn), style: const TextStyle(fontSize: 12)),
                            selected: isSelected,
                            onSelected: (selected) {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedStructure = selected ? opt : null);
                            },
                            selectedColor: const Color(0xFF722F37),
                            labelStyle: TextStyle(
                              color: isSelected ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
                            ),
                          );
                        }).toList(),
                      ),

                      const SizedBox(height: 16),

                      // Caudalies (Longueur)
                      Row(
                        children: [
                          Text(trSi(isFr, 'Longueur en bouche : ', 'Palate length: '), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          Text('$_caudalies ${trSi(isFr, "caudalies (secondes)", "caudalies (seconds)")}', style: const TextStyle(fontSize: 13, color: Color(0xFFD4AF37), fontWeight: FontWeight.bold)),
                        ],
                      ),
                      Slider(
                        value: _caudalies.toDouble(),
                        min: 2,
                        max: 20,
                        divisions: 18,
                        activeColor: const Color(0xFFD4AF37),
                        onChanged: (val) {
                          HapticFeedback.selectionClick();
                          setState(() => _caudalies = val.round());
                        },
                      ),

                      const SizedBox(height: 12),

                      // Note Globale sur 10
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(trSi(isFr, 'Note globale :', 'Overall rating:'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD4AF37),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              _noteTouchee ? '${_userRating.toStringAsFixed(1)} / 10' : '— / 10',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: _userRating,
                        min: 1.0,
                        max: 10.0,
                        divisions: 18,
                        activeColor: const Color(0xFFD4AF37),
                        label: '${_userRating.toStringAsFixed(1)} / 10',
                        onChanged: (val) {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _userRating = val;
                            _noteTouchee = true;
                          });
                        },
                      ),

                      const SizedBox(height: 8),

                      // Commentaire libre
                      TextField(
                        controller: _commentController,
                        maxLines: 2,
                        decoration: InputDecoration(
                          hintText: trSi(isFr, 'Impression personnelle, accord du repas...', 'Personal impression, food pairing...'),
                          filled: true,
                          fillColor: isDark ? const Color(0xFF262022) : const Color(0xFFFAF7F2),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      // Save Button
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF722F37),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: _isSaving
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.bookmark_add),
                          label: Text(_isSaving ? (trSi(isFr, 'Enregistrement...', 'Saving...')) : (trSi(isFr, 'Enregistrer dans le Journal', 'Save to Journal'))),
                          onPressed: _isSaving ? null : _saveTastingNote,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: Color(0xFFD4AF37),
        ),
      ),
    );
  }

  Widget _buildAdviceBullet(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: const Color(0xFFD4AF37)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.9) : Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
