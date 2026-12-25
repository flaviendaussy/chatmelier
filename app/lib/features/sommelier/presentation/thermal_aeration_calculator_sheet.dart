import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../notifications/data/active_aeration_timer.dart';
import '../../notifications/presentation/active_aeration_timer_banner.dart';
import '../../cellar/domain/cellar.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/bottle.dart';
import '../domain/wine_thermal_engine.dart';
import '../../../shared/utils/langue.dart';

class ThermalAerationCalculatorSheet extends ConsumerStatefulWidget {
  final Wine? wine;
  final Bottle? bottle;
  final Cellar? cellar;

  const ThermalAerationCalculatorSheet({
    super.key,
    this.wine,
    this.bottle,
    this.cellar,
  });

  static Future<void> show(BuildContext context, {Wine? wine, Bottle? bottle, Cellar? cellar}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ThermalAerationCalculatorSheet(
        wine: wine ?? bottle?.wine,
        bottle: bottle,
        cellar: cellar,
      ),
    );
  }

  @override
  ConsumerState<ThermalAerationCalculatorSheet> createState() => _ThermalAerationCalculatorSheetState();
}

class _ThermalAerationCalculatorSheetState extends ConsumerState<ThermalAerationCalculatorSheet> {
  late double _bottleTemp;
  double _fridgeTemp = WineThermalEngine.defaultFridgeTemp;
  double _roomTemp = WineThermalEngine.defaultRoomTemp;
  bool _useIceBucket = false;
  bool _showAdvancedSettings = false;

  // Le minuteur est celui de l'app : il continue feuille fermée et téléphone endormi (24/12). Ici, seul l'affichage bat.
  Timer? _battement;

  Wine? get _effectiveWine => widget.wine ?? widget.bottle?.wine;

  String get _nomDuVin => _effectiveWine?.name ?? tr('Bouteille sélectionnée', 'Selected bottle');

  /// Le minuteur en cours, s'il est à ce vin.
  ActiveAerationTimer? _leMien(ActiveAerationTimer? t) =>
      t != null && !t.isStale() && t.concerne(bottleId: widget.bottle?.id, wineName: _nomDuVin, vintage: _effectiveWine?.vintage) ? t : null;

  @override
  void initState() {
    super.initState();
    // Température initiale réaliste selon la condition de stockage de la cave (12 / 13 / 20 °C).
    _bottleTemp = WineThermalEngine.temperatureInitialePourCave(widget.cellar);
    _reprendre(ref.read(activeAerationTimerProvider));
    // Au premier accès, le minuteur se relit sur le téléphone juste après.
    ref.listenManual(activeAerationTimerProvider, (avant, t) {
      if (avant == null && t != null && mounted) setState(() => _reprendre(t));
    });
    _battement = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _leMien(ref.read(activeAerationTimerProvider)) != null) setState(() {});
    });
  }

  /// Rouverte pendant que la bouteille refroidit, la feuille repart de la température où elle en est.
  void _reprendre(ActiveAerationTimer? t) {
    final mien = _leMien(t);
    final maintenant = mien?.temperature();
    if (mien == null || maintenant == null) return;
    _bottleTemp = (maintenant * 2).round() / 2;
    _useIceBucket = mien.genre == GenreDeMinuteur.seau;
    if (mien.genre == GenreDeMinuteur.refrigerateur) _fridgeTemp = mien.milieu!;
    if (mien.genre == GenreDeMinuteur.piece) _roomTemp = mien.milieu!;
  }

  @override
  void dispose() {
    _battement?.cancel();
    super.dispose();
  }

  void _lancer(ThermalPlanResult plan) {
    HapticFeedback.mediumImpact();
    unawaited(ref.read(activeAerationTimerProvider.notifier).start(
          bottleId: widget.bottle?.id,
          wineName: _nomDuVin,
          vintage: _effectiveWine?.vintage,
          durationSeconds: plan.durationMinutes * 60,
          genre: switch (plan.action) {
            ThermalAction.putInFridge => GenreDeMinuteur.refrigerateur,
            ThermalAction.iceBucket => GenreDeMinuteur.seau,
            _ => GenreDeMinuteur.piece,
          },
          depart: plan.initialTemp,
          milieu: plan.envTemp,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final plan = WineThermalEngine.calculatePlan(
      wine: _effectiveWine,
      initialTemp: _bottleTemp,
      roomTemp: _roomTemp,
      fridgeTemp: _fridgeTemp,
      useIceBucket: _useIceBucket,
    );

    final wineTitle = _nomDuVin;
    final minuteur = _leMien(ref.watch(activeAerationTimerProvider));
    final vintage = _effectiveWine?.vintage != null ? '${_effectiveWine!.vintage}' : '';

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF16121C),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: Color(0xFFD4AF37), width: 1.5),
        ),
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
                color: Colors.white24,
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
                    color: const Color(0xFF8B1E3F).withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
                  ),
                  child: const Icon(Icons.thermostat_rounded, color: Color(0xFFD4AF37), size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Thermocourbe & Aération', 'Temperature & aeration'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.3,
                        ),
                      ),
                      Text(
                        '$wineTitle $vintage',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 13),
                      ),
                    ],
                  ),
                ),
                IconButton(tooltip: tr('Fermer', 'Close'), 
                  icon: const Icon(Icons.close, color: Colors.white60),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white10, height: 1),

          // Contenu déroulant
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // Carte Résumé Recommandation
                _buildRecommendationCard(plan, enCours: minuteur != null),
                if (plan.warmRoomWarning != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF331E20),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.6), width: 1.2),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.wb_sunny_rounded, color: Colors.orangeAccent, size: 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Alerte Température Ambiante (Rouge)', 'Warm room alert (red)'),
                                style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                plan.warmRoomWarning!,
                                style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.3),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),

                // Minuteur actif si lancé
                if (minuteur != null) ...[
                  _buildLiveTimerCard(minuteur),
                  const SizedBox(height: 18),
                ],

                // Réglage température bouteille
                _buildSectionHeader(tr('État actuel de la bouteille', 'Where the bottle is now'), Icons.wine_bar),
                const SizedBox(height: 10),
                _buildBottleSourceSelector(),
                const SizedBox(height: 12),
                _buildTemperatureSlider(
                  label: tr('Température actuelle de la bouteille', 'Bottle\'s current temperature'),
                  value: _bottleTemp,
                  min: 4.0,
                  max: 26.0,
                  unit: '°C',
                  color: const Color(0xFF8B1E3F),
                  onChanged: (val) => setState(() => _bottleTemp = val),
                ),
                const SizedBox(height: 16),

                // Option Seau à glace express si besoin de refroidir
                if (_bottleTemp > plan.targetTemp) ...[
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1926),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _useIceBucket ? Colors.cyanAccent.withValues(alpha: 0.6) : Colors.white10,
                      ),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile(
                        activeThumbColor: Colors.cyanAccent,
                        title: Row(
                          children: [
                            const Icon(Icons.ac_unit_rounded, color: Colors.cyanAccent, size: 20),
                            const SizedBox(width: 8),
                            Expanded(child: Text(tr('Option Seau à glace express', 'Quick ice bucket'), style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600))),
                          ],
                        ),
                        subtitle: Text(
                          tr('Eau et glaçons : environ quatre fois plus vite qu\'au réfrigérateur', 'Water and ice: about four times faster than the fridge'),
                          style: const TextStyle(color: Colors.white60, fontSize: 11),
                        ),
                        value: _useIceBucket,
                        onChanged: (val) => setState(() => _useIceBucket = val),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Paramètres Ambiance Réglables (Frigo & Pièce)
                _buildAdvancedSettingsSection(),
                const SizedBox(height: 18),

                // Courbe & Timeline thermique
                _buildSectionHeader(tr('Chronologie & Protocole Sommelier', 'Sommelier\'s timeline'), Icons.timeline_rounded),
                const SizedBox(height: 10),
                _buildTimelineList(plan),
                const SizedBox(height: 18),

                // Courbe de température projetée
                _buildSectionHeader(tr('Évolution thermique calculée', 'Predicted temperature curve'), Icons.show_chart_rounded),
                const SizedBox(height: 10),
                _buildThermalCurveChart(plan),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecommendationCard(ThermalPlanResult plan, {required bool enCours}) {
    IconData actionIcon;
    Color accentColor;

    switch (plan.action) {
      case ThermalAction.putInFridge:
        actionIcon = Icons.kitchen_rounded;
        accentColor = Colors.lightBlueAccent;
        break;
      case ThermalAction.iceBucket:
        actionIcon = Icons.ac_unit_rounded;
        accentColor = Colors.cyanAccent;
        break;
      case ThermalAction.leaveInRoom:
        actionIcon = Icons.wb_sunny_rounded;
        accentColor = Colors.orangeAccent;
        break;
      case ThermalAction.alreadyIdeal:
        actionIcon = Icons.check_circle_rounded;
        accentColor = Colors.greenAccent;
        break;
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF261D2F),
            accentColor.withValues(alpha: 0.12),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accentColor.withValues(alpha: 0.5), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(actionIcon, color: accentColor, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.actionTitle,
                      style: TextStyle(
                        color: accentColor,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      plan.actionDescription,
                      style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(color: Colors.white10),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildStatBadge(
                label: tr('Cible idéale', 'Ideal'),
                value: '${auPlusUneDecimale(plan.targetTemp)}°C',
                color: const Color(0xFFD4AF37),
              ),
              _buildStatBadge(
                label: tr('Temps requis', 'Time needed'),
                value: plan.durationMinutes == 0 ? tr('Immédiat', 'Now') : dureeEnClair(plan.durationMinutes),
                color: accentColor,
              ),
              _buildStatBadge(
                label: tr('Aération', 'Aeration'),
                value: plan.decantingMinutes == 0 ? tr('Sans', 'None') : dureeEnClair(plan.decantingMinutes),
                color: const Color(0xFFFF9DBB),
              ),
            ],
          ),
          if (plan.durationMinutes > 0 && !enCours) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF8B1E3F),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.timer_outlined, size: 20),
                label: Text(
                  tr('Lancer le minuteur ({duree})', 'Start the timer ({duree})', {'duree': dureeEnClair(plan.durationMinutes)}),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                onPressed: () => _lancer(plan),
              ),
            ),
            RemplaceLeMinuteur(
              bottleId: widget.bottle?.id,
              wineName: _nomDuVin,
              vintage: _effectiveWine?.vintage,
              couleur: Colors.white70,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatBadge({
    required String label,
    required String value,
    required Color color,
  }) {
    // Texte agrandi du téléphone : chaque valeur garde son tiers de ligne.
    return Expanded(
      child: Column(
        children: [
          Text(
            label.toUpperCase(),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white60, fontSize: 10, letterSpacing: 0.8),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            textAlign: TextAlign.center,
            style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveTimerCard(ActiveAerationTimer minuteur) {
    final fini = minuteur.isFinished();
    final temperature = minuteur.temperature();
    return Container(
      key: const ValueKey('minuteur-de-la-feuille'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF22162B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD4AF37), width: 1.5),
      ),
      child: Row(
        children: [
          Icon(fini ? Icons.check_circle_outline : Icons.hourglass_bottom_rounded, color: const Color(0xFFD4AF37), size: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fini ? minuteur.genre.fini : minuteur.genre.enCours,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                ),
                if (!fini)
                  Text(
                    minuteur.formattedRemaining(),
                    style: const TextStyle(
                      color: Color(0xFFD4AF37),
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                if (fini || temperature != null)
                  Text(
                    fini
                        ? minuteur.genre.consigne
                        : tr('Environ {t}°C maintenant. Vous pouvez fermer cette page.', 'About {t}°C now. You can close this page.', {'t': temperature!.round()}),
                    style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.3),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: fini ? tr('Fermer', 'Close') : tr('Arrêter', 'Stop'),
            icon: fini
                ? const Icon(Icons.close_rounded, color: Colors.white70)
                : const Icon(Icons.stop_circle_outlined, color: Colors.redAccent),
            onPressed: () => unawaited(ref.read(activeAerationTimerProvider.notifier).stop()),
          ),
        ],
      ),
    );
  }

  Widget _buildBottleSourceSelector() {
    final tempCave = widget.cellar?.temperatureStockageEffective ?? 12.0;
    return Row(
      children: [
        Expanded(
          child: _buildQuickChoiceChip(
            label: widget.cellar != null ? widget.cellar!.storageConditionLabel : tr('Cave à vin', 'Wine cellar'),
            sublabel: '${tempCave.toStringAsFixed(0)}°C',
            icon: Icons.inventory_2_outlined,
            selected: (_bottleTemp - tempCave).abs() < 0.5,
            onTap: () => setState(() => _bottleTemp = tempCave),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildQuickChoiceChip(
            label: tr('Pièce ambiante', 'Room'),
            sublabel: '${_roomTemp.toStringAsFixed(0)}°C',
            icon: Icons.home_outlined,
            selected: (_bottleTemp - _roomTemp).abs() < 0.5,
            onTap: () => setState(() => _bottleTemp = _roomTemp),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildQuickChoiceChip(
            label: tr('Frigo', 'Fridge'),
            sublabel: '${_fridgeTemp.toStringAsFixed(0)}°C',
            icon: Icons.kitchen_outlined,
            selected: (_bottleTemp - _fridgeTemp).abs() < 0.5,
            onTap: () => setState(() => _bottleTemp = _fridgeTemp),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickChoiceChip({
    required String label,
    required String sublabel,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF8B1E3F).withValues(alpha: 0.4) : const Color(0xFF1E1926),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? const Color(0xFFD4AF37) : Colors.white12,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(icon, size: 20, color: selected ? const Color(0xFFD4AF37) : Colors.white60),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
            Text(sublabel, style: TextStyle(color: selected ? const Color(0xFFD4AF37) : Colors.white60, fontSize: 10)),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvancedSettingsSection() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E1926),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          initiallyExpanded: _showAdvancedSettings,
          onExpansionChanged: (v) => setState(() => _showAdvancedSettings = v),
          leading: const Icon(Icons.tune_rounded, color: Color(0xFFD4AF37)),
          title: Text(
            tr('Ajuster mon frigo & ma pièce', 'Set my fridge & room'),
            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
          ),
          subtitle: Text(
            tr('Frigo: {v1}°C • Pièce: {v2}°C', 'Fridge: {v1}°C • Room: {v2}°C', {'v1': _fridgeTemp.toStringAsFixed(0), 'v2': _roomTemp.toStringAsFixed(0)}),
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            const Divider(color: Colors.white10),
            const SizedBox(height: 8),
            _buildTemperatureSlider(
              label: tr('Température de votre réfrigérateur', 'Your fridge temperature'),
              value: _fridgeTemp,
              min: 1.0,
              max: 10.0,
              unit: '°C',
              color: Colors.lightBlueAccent,
              onChanged: (val) => setState(() => _fridgeTemp = val),
            ),
            const SizedBox(height: 12),
            _buildTemperatureSlider(
              label: tr('Température ambiante de votre pièce', 'Your room temperature'),
              value: _roomTemp,
              min: 16.0,
              max: 28.0,
              unit: '°C',
              color: Colors.orangeAccent,
              onChanged: (val) => setState(() => _roomTemp = val),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTemperatureSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required String unit,
    required Color color,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: color.withValues(alpha: 0.4)),
              ),
              child: Text(
                '${auPlusUneDecimale(value)}$unit',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: color,
            inactiveTrackColor: Colors.white12,
            thumbColor: const Color(0xFFD4AF37),
            overlayColor: color.withValues(alpha: 0.2),
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: ((max - min) * 2).round(),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _buildTimelineList(ThermalPlanResult plan) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1926),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: plan.timelineSteps.asMap().entries.map((entry) {
          final idx = entry.key + 1;
          final step = entry.value;
          final isLast = entry.key == plan.timelineSteps.length - 1;

          return Padding(
            padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isLast ? const Color(0xFFD4AF37) : const Color(0xFF8B1E3F),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$idx',
                    style: TextStyle(
                      color: isLast ? const Color(0xFF1E1A24) : Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    step,
                    style: TextStyle(
                      color: isLast ? const Color(0xFFD4AF37) : Colors.white,
                      fontSize: 13,
                      height: 1.4,
                      fontWeight: isLast ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildThermalCurveChart(ThermalPlanResult plan) {
    final points = plan.temperatureCurve.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1926),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  tr('{v1}°C (Départ)', '{v1}°C (start)', {'v1': auPlusUneDecimale(plan.initialTemp)}),
                  style: const TextStyle(color: Colors.white60, fontSize: 11),
                ),
              ),
              Flexible(
                child: Text(
                  tr('{v1}°C (Idéal)', '{v1}°C (ideal)', {'v1': auPlusUneDecimale(plan.targetTemp)}),
                  style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Progression horizontale stylisée des points
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: points.map((pt) {
                return Container(
                  margin: const EdgeInsets.only(right: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF261D2F),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: pt.key == plan.durationMinutes
                          ? const Color(0xFFD4AF37)
                          : Colors.white10,
                    ),
                  ),
                  child: Column(
                    children: [
                      Text(
                        dureeEnClair(pt.key),
                        style: const TextStyle(color: Colors.white60, fontSize: 10),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${auPlusUneDecimale(pt.value)}°C',
                        style: TextStyle(
                          color: pt.key == plan.durationMinutes
                              ? const Color(0xFFD4AF37)
                              : Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: const Color(0xFFD4AF37), size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ],
    );
  }
}
