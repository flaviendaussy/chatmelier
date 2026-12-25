import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../data/dernier_meuble_utilise.dart';
import '../domain/bottle.dart';
import '../domain/cellar_furniture.dart';
import 'furniture_editor_dialog.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';

class ShelfGridViewSheet extends ConsumerStatefulWidget {
  final String cellarId;
  final String? initialFurnitureId;
  final String? highlightedSlot; // e.g. 'A7'
  final Bottle? bottleToPlace; // If non-null, user is selecting a slot for this bottle

  const ShelfGridViewSheet({
    super.key,
    required this.cellarId,
    this.initialFurnitureId,
    this.highlightedSlot,
    this.bottleToPlace,
  });

  static Future<String?> show(
    BuildContext context, {
    required String cellarId,
    String? initialFurnitureId,
    String? highlightedSlot,
    Bottle? bottleToPlace,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => ShelfGridViewSheet(
        cellarId: cellarId,
        initialFurnitureId: initialFurnitureId,
        highlightedSlot: highlightedSlot,
        bottleToPlace: bottleToPlace,
      ),
    );
  }

  @override
  ConsumerState<ShelfGridViewSheet> createState() => _ShelfGridViewSheetState();
}

class _ShelfGridViewSheetState extends ConsumerState<ShelfGridViewSheet> with SingleTickerProviderStateMixin {
  String? _selectedFurnitureId;
  String? _lastUsedFurnitureId;
  final List<String> _selectedSlots = [];
  final Map<String, Bottle> _pendingDisplacements = {};
  String? _slotsInitializedForFurnitureId;
  bool _savingMultiSlots = false;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    Usage.trace('vue_etageres');
    _selectedFurnitureId = widget.initialFurnitureId;
    _lastUsedFurnitureId = DernierMeubleUtilise.memoire(widget.cellarId);
    if (_selectedFurnitureId == null && _lastUsedFurnitureId == null) {
      unawaited(_chargerDernierMeuble());
    }
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    if (widget.highlightedSlot != null && widget.highlightedSlot!.trim().isNotEmpty) {
      _pulseController.repeat(reverse: true);
    }
    _pulseAnimation = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  Future<void> _chargerDernierMeuble() async {
    final dernier = await DernierMeubleUtilise.lire(widget.cellarId);
    if (!mounted || dernier == null || _selectedFurnitureId != null) return;
    setState(() {
      _lastUsedFurnitureId = dernier;
      _slotsInitializedForFurnitureId = null;
    });
  }

  void _memoriserMeuble(String furnitureId) {
    _lastUsedFurnitureId = furnitureId;
    unawaited(DernierMeubleUtilise.enregistrer(widget.cellarId, furnitureId));
  }

  bool _estModeMultiEmplacements(CellarFurniture furniture) =>
      widget.bottleToPlace != null && !furniture.isCupboard && widget.bottleToPlace!.quantity > 1;

  void _preparerSelectionMulti(CellarFurniture furniture) {
    if (!_estModeMultiEmplacements(furniture) || _slotsInitializedForFurnitureId == furniture.id) return;
    _slotsInitializedForFurnitureId = furniture.id;
    _selectedSlots.clear();
    _pendingDisplacements.clear();
    final target = widget.bottleToPlace!;
    if (target.furnitureId == furniture.id) {
      for (final s in target.furnitureSlots) {
        if (_selectedSlots.length >= target.quantity) break;
        final parsed = CellarFurniture.parseSlotCode(s);
        if (parsed != null && furniture.isSlotActive(parsed.col, parsed.row)) {
          _selectedSlots.add(s.toUpperCase());
        }
      }
    }
  }

  Future<void> _validerSelectionMulti(CellarFurniture furniture, bool isFr) async {
    final target = widget.bottleToPlace;
    if (target == null || _selectedSlots.isEmpty || _savingMultiSlots) return;
    setState(() => _savingMultiSlots = true);
    final repo = ref.read(cellarRepositoryProvider);
    final formatted = CellarFurniture.formatSlots(_selectedSlots);
    try {
      final slotsRemovedByBottleId = <String, List<String>>{};
      final displacedById = <String, Bottle>{};
      for (final entry in _pendingDisplacements.entries) {
        slotsRemovedByBottleId.putIfAbsent(entry.value.id, () => []).add(entry.key);
        displacedById[entry.value.id] = entry.value;
      }
      final displacedUpdates = <String, ({String? furnitureId, String? slot})>{};
      for (final entry in slotsRemovedByBottleId.entries) {
        final other = displacedById[entry.key]!;
        String? remaining = other.furnitureSlot;
        for (final code in entry.value) {
          remaining = CellarFurniture.removeSlot(remaining, code);
        }
        displacedUpdates[other.id] = (
          furnitureId: remaining != null ? other.furnitureId : null,
          slot: remaining,
        );
      }

      await repo.assignBottleToSlot(
        bottleId: target.id,
        furnitureId: furniture.id,
        slot: formatted,
        displacedBottles: displacedUpdates.isEmpty ? null : displacedUpdates,
      );
      _memoriserMeuble(furniture.id);
      notifyCellarChanged(ref, widget.cellarId);
      if (mounted) {
        Navigator.of(context).pop(formatted);
        final count = _selectedSlots.length;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              count > 1
                  ? trSi(isFr, '✅ {n} bouteilles rangées : {slots} ({furniture_name})',
                      '✅ {n} bottles placed: {slots} ({furniture_name})',
                      {'n': count, 'slots': formatted, 'furniture_name': furniture.name})
                  : trSi(isFr, '✅ Bouteille assignée en {slotCode} ({furniture_name})',
                      '✅ Bottle assigned to {slotCode} ({furniture_name})',
                      {'slotCode': formatted, 'furniture_name': furniture.name}),
            ),
            backgroundColor: const Color(0xFF2E7D32),
          ),
        );
      }
    } catch (e) {
      AppLogger.error('SHELF', 'Multi-slot assign failed', e);
    } finally {
      if (mounted) setState(() => _savingMultiSlots = false);
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Color _getWineCapColor(String? type) {
    final t = (type ?? '').toLowerCase();
    if (t.contains('red') || t.contains('rouge')) return const Color(0xFF8B1E3F);
    if (t.contains('white') || t.contains('blanc')) return const Color(0xFFE2C968);
    if (t.contains('ros')) return const Color(0xFFE88E9B);
    if (t.contains('spark') || t.contains('efferv') || t.contains('champ')) return const Color(0xFFD4AF37);
    if (t.contains('spirit') || t.contains('whisky') || t.contains('rhum') || t.contains('cognac')) {
      return const Color(0xFFC07028);
    }
    return const Color(0xFF7A4B92);
  }

  Future<void> _handleSlotTap({
    required CellarFurniture furniture,
    required String slotCode,
    required Bottle? occupantBottle,
    required List<Bottle> allBottles,
  }) async {
    final repo = ref.read(cellarRepositoryProvider);
    final isFr = Localizations.localeOf(context).languageCode == 'fr';

    // MODE 1: Bottle placement mode
    if (widget.bottleToPlace != null) {
      final target = widget.bottleToPlace!;

      if (furniture.isCupboard) {
        // Loose cupboard storage: bottles can coexist freely on the same shelf without collisions or swaps
        try {
          await repo.assignBottleToSlot(
            bottleId: target.id,
            furnitureId: furniture.id,
            slot: slotCode,
          );
          _memoriserMeuble(furniture.id);
          notifyCellarChanged(ref, widget.cellarId);
          if (mounted) {
            Navigator.of(context).pop(slotCode);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(trSi(isFr, '✅ Bouteille rangée dans {furniture_name} ({v1})', '✅ Bottle placed in {furniture_name} ({v1})', {'furniture_name': furniture.name, 'v1': CellarFurniture.describeSlotCode(slotCode, isFr)})),
                backgroundColor: const Color(0xFF2E7D32),
              ),
            );
          }
        } catch (e) {
          AppLogger.error('SHELF', 'Cupboard assign failed', e);
        }
        return;
      }

      // Multi-bottle placement in a grid rack: toggle up to `target.quantity` slots, then confirm
      if (target.quantity > 1) {
        if (_selectedSlots.contains(slotCode)) {
          setState(() {
            _selectedSlots.remove(slotCode);
            _pendingDisplacements.remove(slotCode);
          });
          return;
        }
        if (_selectedSlots.length >= target.quantity) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(trSi(
                  isFr,
                  'Vos {n} bouteilles ont déjà un casier. Touchez une case dorée pour la libérer.',
                  'All {n} bottles already have a slot. Tap a highlighted slot to free it.',
                  {'n': target.quantity},
                )),
              ),
            );
          return;
        }
        if (occupantBottle != null && occupantBottle.id != target.id) {
          final doDisplace = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  const Icon(Icons.swap_horiz, color: Color(0xFFD4AF37), size: 28),
                  const SizedBox(width: 8),
                  Expanded(child: Text(trSi(isFr, 'Emplacement {slotCode} occupé', 'Slot {slotCode} occupied', {'slotCode': slotCode}))),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trSi(isFr, 'Cet emplacement contient déjà :', 'This slot already contains:'),
                    style: Theme.of(ctx).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF8B1E3F).withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _getWineCapColor(occupantBottle.wine?.type),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                occupantBottle.wine?.name ?? (trSi(isFr, 'Bouteille en cave', 'Cellar bottle')),
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              if (occupantBottle.wine?.producer != null)
                                Text(
                                  occupantBottle.wine!.producer!,
                                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    trSi(isFr, 'Souhaitez-vous placer "{v1}" ici et déplacer l\'autre ?',
                        'Would you like to place "{v1}" here and relocate the other?',
                        {'v1': target.wine?.name ?? trSi(isFr, 'cette bouteille', 'this bottle')}),
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(trSi(isFr, 'Annuler', 'Cancel')),
                ),
                FilledButton.icon(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
                  icon: const Icon(Icons.check, size: 18),
                  label: Text(trSi(isFr, 'Placer ici', 'Place here')),
                ),
              ],
            ),
          );
          if (doDisplace == true && mounted) {
            setState(() {
              _pendingDisplacements[slotCode] = occupantBottle;
              _selectedSlots.add(slotCode);
            });
          }
          return;
        }

        setState(() => _selectedSlots.add(slotCode));
        return;
      }

      if (occupantBottle != null && occupantBottle.id != target.id) {
        // Clash detected! Propose Swap
        final doSwap = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                const Icon(Icons.swap_horiz, color: Color(0xFFD4AF37), size: 28),
                const SizedBox(width: 8),
                Expanded(child: Text(trSi(isFr, 'Emplacement {slotCode} occupé', 'Slot {slotCode} occupied', {'slotCode': slotCode}))),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trSi(isFr, 'Cet emplacement contient déjà :', 'This slot already contains:'),
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF8B1E3F).withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _getWineCapColor(occupantBottle.wine?.type),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              occupantBottle.wine?.name ?? (trSi(isFr, 'Bouteille en cave', 'Cellar bottle')),
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            if (occupantBottle.wine?.producer != null)
                              Text(
                                occupantBottle.wine!.producer!,
                                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  target.furnitureSlot != null
                      ? (trSi(isFr, 'Souhaitez-vous échanger les places entre ces deux bouteilles ?', 'Would you like to swap places between these two bottles?'))
                      : (trSi(isFr, 'Souhaitez-vous placer "{v1}" ici et déplacer l\'autre ?', 'Would you like to place "{v1}" here and relocate the other?', {'v1': target.wine?.name ?? trSi(isFr, 'cette bouteille', 'this bottle')})),
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(trSi(isFr, 'Annuler', 'Cancel')),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
                icon: const Icon(Icons.swap_horiz, size: 18),
                label: Text(trSi(isFr, 'Échanger', 'Swap')),
              ),
            ],
          ),
        );

        if (doSwap == true) {
          try {
            // Preserve the occupant's other slots if it occupies multiple slots in the rack
            final String? swappedOtherSlot;
            final String? swappedOtherFurnitureId;
            if (occupantBottle.furnitureSlots.length > 1) {
              final replacement = (target.furnitureId == occupantBottle.furnitureId && target.furnitureSlots.length == 1)
                  ? target.furnitureSlots.first
                  : null;
              swappedOtherSlot = CellarFurniture.replaceSlot(occupantBottle.furnitureSlot, slotCode, replacement);
              swappedOtherFurnitureId = swappedOtherSlot != null ? occupantBottle.furnitureId : null;
            } else {
              swappedOtherSlot = target.furnitureSlot;
              swappedOtherFurnitureId = target.furnitureId;
            }
            await repo.assignBottleToSlot(
              bottleId: target.id,
              furnitureId: furniture.id,
              slot: slotCode,
              previousFurnitureId: swappedOtherFurnitureId,
              previousSlot: swappedOtherSlot,
              existingOccupantBottleId: occupantBottle.id,
              allowSwap: true,
            );
            _memoriserMeuble(furniture.id);
            notifyCellarChanged(ref, widget.cellarId);
            if (mounted) {
              Navigator.of(context).pop(slotCode);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(trSi(isFr, '🔄 Bouteilles échangées : {slotCode}', '🔄 Bottles swapped: {slotCode}', {'slotCode': slotCode})),
                  backgroundColor: const Color(0xFF2E7D32),
                ),
              );
            }
          } catch (e) {
            AppLogger.error('SHELF', 'Swap failed', e);
          }
        }
        return;
      }

      // Slot is empty -> Assign directly!
      try {
        await repo.assignBottleToSlot(
          bottleId: target.id,
          furnitureId: furniture.id,
          slot: slotCode,
        );
        _memoriserMeuble(furniture.id);
        notifyCellarChanged(ref, widget.cellarId);
        if (mounted) {
          Navigator.of(context).pop(slotCode);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(trSi(isFr, '✅ Bouteille assignée en {slotCode} ({furniture_name})', '✅ Bottle assigned to {slotCode} ({furniture_name})', {'slotCode': slotCode, 'furniture_name': furniture.name})),
              backgroundColor: const Color(0xFF2E7D32),
            ),
          );
        }
      } catch (e) {
        AppLogger.error('SHELF', 'Slot assign failed', e);
      }
      return;
    }

    // MODE 2: Explore / view mode
    if (occupantBottle != null) {
      _showOccupantDetails(occupantBottle, slotCode, isFr);
    } else {
      // Empty slot -> Offer to place a bottle from cellar
      _showPickBottleForSlotSheet(furniture: furniture, slotCode: slotCode, allBottles: allBottles, isFr: isFr);
    }
  }

  void _showOccupantDetails(Bottle occupantBottle, String slotCode, bool isFr) {
    final repo = ref.read(cellarRepositoryProvider);
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD4AF37).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${trSi(isFr, "Emplacement", "Slot")} ${CellarFurniture.describeSlotCode(slotCode, isFr)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF9A7B1C)),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: _getWineCapColor(occupantBottle.wine?.type).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      occupantBottle.sizeBadgeLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: _getWineCapColor(occupantBottle.wine?.type),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                occupantBottle.wine?.name ?? (trSi(isFr, 'Vin en cave', 'Cellar wine')),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              if (occupantBottle.wine?.producer != null)
                Text(
                  occupantBottle.wine!.producer!,
                  style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              if (occupantBottle.furnitureSlots.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    trSi(isFr, 'Emplacements : {slots}', 'Slots: {slots}',
                        {'slots': occupantBottle.furnitureSlots.join(', ')}),
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.remove_circle_outline, size: 18),
                      label: Text(trSi(isFr, 'Libérer la place', 'Free slot')),
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        final remaining = CellarFurniture.removeSlot(occupantBottle.furnitureSlot, slotCode);
                        await repo.assignBottleToSlot(
                          bottleId: occupantBottle.id,
                          furnitureId: remaining != null ? occupantBottle.furnitureId : null,
                          slot: remaining,
                        );
                        notifyCellarChanged(ref, widget.cellarId);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.info_outline, size: 18),
                      label: Text(trSi(isFr, 'Voir la fiche', 'View details')),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        context.push('/cellar/bottle/${occupantBottle.id.trim()}');
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCupboardView(
    BuildContext context,
    CellarFurniture furniture,
    List<Bottle> allBottles,
    bool isDark,
    ThemeData theme,
    bool isFr,
  ) {
    final cupboardBottles = allBottles.where((b) => b.furnitureId == furniture.id).toList();

    final Map<int, List<Bottle>> bottlesByShelf = {};
    for (int r = 0; r < furniture.rows; r++) {
      bottlesByShelf[r] = [];
    }
    for (final b in cupboardBottles) {
      int r = 0;
      if (b.furnitureSlot != null && b.furnitureSlot!.isNotEmpty) {
        final match = RegExp(r'R(\d+)', caseSensitive: false).firstMatch(b.furnitureSlot!);
        if (match != null) {
          r = (int.tryParse(match.group(1)!) ?? 1) - 1;
        } else {
          final numMatch = RegExp(r'\d+').firstMatch(b.furnitureSlot!);
          if (numMatch != null) {
            r = (int.tryParse(numMatch.group(0)!) ?? 1) - 1;
          }
        }
      }
      if (r < 0) r = 0;
      if (r >= furniture.rows) r = furniture.rows - 1;
      bottlesByShelf[r]!.add(b);
    }

    return Container(
      constraints: const BoxConstraints(maxWidth: 600),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1C22) : const Color(0xFFFAF7F2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFD4AF37).withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF8B1E3F).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF8B1E3F).withValues(alpha: 0.2)),
            ),
            child: Row(
              children: [
                const Icon(Icons.kitchen_outlined, color: Color(0xFF8B1E3F), size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${furniture.name} • ${furniture.rows > 1 ? trSi(isFr, '{n} niveaux', '{n} levels', {'n': furniture.rows}) : trSi(isFr, '1 niveau', '1 level')}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      Text(
                        trSi(isFr, 'Rangement libre : déposez vos bouteilles sans contrainte d\'emplacement précis.', 'Free storage: place your bottles without rigid coordinate constraints.'),
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ...List.generate(furniture.rows, (r) {
            final shelfSlotCode = trSi(isFr, 'Étagère {v1}', 'Shelf {v1}', {'v1': r + 1});
            final shelfBottles = bottlesByShelf[r] ?? [];
            final shelfBottleCount = shelfBottles.fold<int>(0, (sum, b) => sum + b.quantity);
            final isHighlighted = widget.highlightedSlot != null &&
                (widget.highlightedSlot!.trim().toLowerCase() == shelfSlotCode.toLowerCase() ||
                    widget.highlightedSlot!.toUpperCase() == CellarFurniture.slotCode(0, r) ||
                    widget.highlightedSlot!.toUpperCase().contains('R${r + 1}') ||
                    RegExp(r'\d+').firstMatch(widget.highlightedSlot!)?.group(0) == '${r + 1}');

            return Container(
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF2A2830) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isHighlighted
                      ? const Color(0xFFD4AF37)
                      : theme.dividerColor.withValues(alpha: 0.4),
                  width: isHighlighted ? 2.2 : 1,
                ),
                boxShadow: isHighlighted
                    ? [
                        BoxShadow(
                          color: const Color(0xFFD4AF37).withValues(alpha: 0.4),
                          blurRadius: 8,
                        ),
                      ]
                    : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.table_rows_outlined, size: 16, color: Color(0xFFD4AF37)),
                        const SizedBox(width: 6),
                        Text(
                          trSi(isFr, 'Étagère / Niveau {v1}', 'Shelf / Level {v1}', {'v1': r + 1}),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD4AF37).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            shelfBottleCount > 1
                                ? trSi(isFr, '{n} bouteilles', '{n} bottles', {'n': shelfBottleCount})
                                : trSi(isFr, '{n} bouteille', '{n} bottle', {'n': shelfBottleCount}),
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF9A7B1C)),
                          ),
                        ),
                        const Spacer(),
                        if (widget.bottleToPlace != null)
                          FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              backgroundColor: const Color(0xFF8B1E3F),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.add, size: 16),
                            label: Text(trSi(isFr, 'Déposer ici', 'Place here'), style: const TextStyle(fontSize: 12)),
                            onPressed: () => _handleSlotTap(
                              furniture: furniture,
                              slotCode: shelfSlotCode,
                              occupantBottle: null,
                              allBottles: allBottles,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    height: 4,
                    width: double.infinity,
                    color: const Color(0xFFB08968),
                  ),
                  if (shelfBottles.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: Text(
                          trSi(isFr, 'Étagère vide', 'Empty shelf'),
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey.shade500,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: shelfBottles.map((b) {
                          final isTarget = widget.highlightedSlot != null && b.furnitureSlot == widget.highlightedSlot;
                          return InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              _showOccupantDetails(b, b.furnitureSlot ?? shelfSlotCode, isFr);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                              decoration: BoxDecoration(
                                color: isTarget
                                    ? const Color(0xFFD4AF37).withValues(alpha: 0.25)
                                    : (isDark ? Colors.white10 : Colors.grey.shade100),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isTarget
                                      ? const Color(0xFFD4AF37)
                                      : _getWineCapColor(b.wine?.type).withValues(alpha: 0.4),
                                  width: isTarget ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: _getWineCapColor(b.wine?.type),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 140),
                                    child: Text(
                                      b.wine?.name ?? (trSi(isFr, 'Bouteille', 'Bottle')),
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: isTarget ? FontWeight.bold : FontWeight.w500,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (b.wine?.vintage != null) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      '${b.wine!.vintage}',
                                      style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                    ),
                                  ],
                                  if (b.quantity > 1) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      '×${b.quantity}',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF8B1E3F),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  void _showPickBottleForSlotSheet({
    required CellarFurniture furniture,
    required String slotCode,
    required List<Bottle> allBottles,
    bool isFr = true,
  }) {
    final unassigned = allBottles.where((b) {
      if (b.furnitureSlots.isEmpty) return true;
      return !furniture.isCupboard && b.furnitureId == furniture.id && b.furnitureSlots.length < b.quantity;
    }).toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Text(
                    trSi(isFr, 'Ranger une bouteille en {slotCode}', 'Place a bottle in {slotCode}', {'slotCode': slotCode}),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  IconButton(tooltip: tr('Fermer', 'Close'), icon: const Icon(Icons.close), onPressed: () => Navigator.of(ctx).pop()),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: unassigned.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          trSi(isFr, 'Toutes vos bouteilles ont déjà un emplacement attitré.', 'All your bottles already have an assigned slot.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scrollCtrl,
                      itemCount: unassigned.length,
                      itemBuilder: (_, i) {
                        final b = unassigned[i];
                        final placedCount = b.furnitureSlots.length;
                        final producer = b.wine?.producer ?? '';
                        final subtitleText = placedCount > 0
                            ? [
                                if (producer.isNotEmpty) producer,
                                placedCount > 1
                                    ? trSi(isFr, '{placed}/{total} déjà rangées', '{placed}/{total} already placed',
                                        {'placed': placedCount, 'total': b.quantity})
                                    : trSi(isFr, '{placed}/{total} déjà rangée', '{placed}/{total} already placed',
                                        {'placed': placedCount, 'total': b.quantity}),
                              ].join(' • ')
                            : producer;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: _getWineCapColor(b.wine?.type),
                            radius: 14,
                            child: const Icon(Icons.wine_bar, size: 14, color: Colors.white),
                          ),
                          title: Text(b.wine?.name ?? (trSi(isFr, 'Bouteille', 'Bottle')), style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: subtitleText.isNotEmpty ? Text(subtitleText) : null,
                          trailing: Text(b.sizeBadgeLabel, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                          onTap: () async {
                            Navigator.of(ctx).pop();
                            final repo = ref.read(cellarRepositoryProvider);
                            final nextSlot = (b.furnitureId == furniture.id && b.furnitureSlots.isNotEmpty)
                                ? CellarFurniture.formatSlots([...b.furnitureSlots, slotCode])
                                : slotCode;
                            await repo.assignBottleToSlot(
                              bottleId: b.id,
                              furnitureId: furniture.id,
                              slot: nextSlot,
                            );
                            _memoriserMeuble(furniture.id);
                            notifyCellarChanged(ref, widget.cellarId);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';

    final furnitureAsync = ref.watch(cellarFurnitureProvider(widget.cellarId));
    final bottlesAsync = ref.watch(bottlesProvider(widget.cellarId));

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, scrollCtrl) => furnitureAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text(trSi(isFr, 'Erreur: {err}', 'Error: {err}', {'err': err}))),
        data: (furnitures) {
          if (furnitures.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.shelves, size: 64, color: Color(0xFFD4AF37)),
                    const SizedBox(height: 16),
                    Text(trSi(isFr, 'Aucun meuble de cave déclaré', 'No cellar furniture declared'), style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(
                      trSi(isFr, 'Déclarez vos casiers, étagères ou meubles pour modéliser précisément votre cave.', 'Declare your racks, shelves, or furniture to model your cellar layout.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
                      icon: const Icon(Icons.add),
                      label: Text(trSi(isFr, 'Ajouter un premier meuble', 'Add first furniture')),
                      onPressed: () async {
                        final created = await FurnitureEditorDialog.show(context, cellarId: widget.cellarId);
                        if (created != null && mounted) {
                          _memoriserMeuble(created.id);
                          setState(() {
                            _selectedFurnitureId = created.id;
                            _slotsInitializedForFurnitureId = null;
                          });
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          }

          // Active furniture (bottle's current furniture > last used furniture in this cellar > first)
          final chosenFurnitureId = DernierMeubleUtilise.choisir(
            initialFurnitureId: _selectedFurnitureId,
            dernierUtilise: _lastUsedFurnitureId,
            meubles: furnitures,
          );
          final currentFurniture = furnitures.firstWhere(
            (f) => f.id == chosenFurnitureId,
            orElse: () => furnitures.first,
          );
          final isMultiSlotMode = _estModeMultiEmplacements(currentFurniture);
          _preparerSelectionMulti(currentFurniture);

          // Une bouteille bue libère sa place : elle n'est plus sur l'étagère (Flavien, 11/10).
          final allBottles = [for (final b in bottlesAsync.value ?? <Bottle>[]) if (b.quantity > 0) b];
          // Build occupancy map for current furniture: slotCode -> Bottle (supports multi-slot bottles)
          final Map<String, Bottle> slotOccupants = {};
          for (final b in allBottles) {
            if (b.furnitureId == currentFurniture.id) {
              for (final s in b.furnitureSlots) {
                slotOccupants[s.toUpperCase()] = b;
              }
            }
          }
          final highlightedSlots =
              CellarFurniture.parseSlots(widget.highlightedSlot).map((s) => s.toUpperCase()).toSet();

          return Column(
            children: [
              // Drag Handle
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),

              // Header: Title & Furniture Switcher
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.shelves, color: Color(0xFF8B1E3F), size: 22),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: currentFurniture.id,
                          isExpanded: true,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                          items: furnitures.map((f) {
                            final label = f.isCupboard
                                ? (f.rows > 1
                                    ? trSi(isFr, '{f_name} ({rows} niveaux)', '{f_name} ({rows} shelf levels)', {'f_name': f.name, 'rows': f.rows})
                                    : trSi(isFr, '{f_name} ({rows} niveau)', '{f_name} ({rows} shelf level)', {'f_name': f.name, 'rows': f.rows}))
                                : '${f.name} (${f.columns}x${f.rows})';
                            return DropdownMenuItem(
                              value: f.id,
                              child: Text(
                                label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (id) {
                            if (id != null) {
                              _memoriserMeuble(id);
                              setState(() {
                                _selectedFurnitureId = id;
                                _slotsInitializedForFurnitureId = null;
                              });
                            }
                          },
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      tooltip: trSi(isFr, 'Modifier ce meuble', 'Edit this furniture'),
                      onPressed: () => FurnitureEditorDialog.show(
                        context,
                        initialFurniture: currentFurniture,
                        cellarId: widget.cellarId,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add, size: 22),
                      tooltip: trSi(isFr, 'Nouveau meuble', 'New furniture'),
                      onPressed: () async {
                        final created = await FurnitureEditorDialog.show(context, cellarId: widget.cellarId);
                        if (created != null && mounted) {
                          _memoriserMeuble(created.id);
                          setState(() {
                            _selectedFurnitureId = created.id;
                            _slotsInitializedForFurnitureId = null;
                          });
                        }
                      },
                    ),
                  ],
                ),
              ),

              // Highlight Banner if active
              if (widget.highlightedSlot != null)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4AF37).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.location_on, color: Color(0xFFD4AF37), size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          trSi(isFr, 'Emplacement : {highlightedSlot} ({currentFurniture_name})', 'Slot: {highlightedSlot} ({currentFurniture_name})', {'highlightedSlot': widget.highlightedSlot, 'currentFurniture_name': currentFurniture.name}),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),

              // Placement hint banner if user is placing a bottle
              if (widget.bottleToPlace != null)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: (isMultiSlotMode && _selectedSlots.length == widget.bottleToPlace!.quantity)
                        ? const Color(0xFF2E7D32).withValues(alpha: 0.14)
                        : const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        (isMultiSlotMode && _selectedSlots.length == widget.bottleToPlace!.quantity)
                            ? Icons.check_circle_outline
                            : Icons.touch_app,
                        color: (isMultiSlotMode && _selectedSlots.length == widget.bottleToPlace!.quantity)
                            ? const Color(0xFF2E7D32)
                            : const Color(0xFF8B1E3F),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isMultiSlotMode
                              ? trSi(
                                  isFr,
                                  'Touchez jusqu\'à {n} casiers pour "{v1}" ({sel}/{n})',
                                  'Tap up to {n} slots to place "{v1}" ({sel}/{n})',
                                  {
                                    'n': widget.bottleToPlace!.quantity,
                                    'v1': widget.bottleToPlace!.wine?.name ?? trSi(isFr, 'la bouteille', 'the bottle'),
                                    'sel': _selectedSlots.length,
                                  },
                                )
                              : trSi(isFr, 'Touchez un casier pour y ranger "{v1}"', 'Tap a slot to place "{v1}"',
                                  {'v1': widget.bottleToPlace!.wine?.name ?? trSi(isFr, 'la bouteille', 'the bottle')}),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),

              const Divider(height: 12),

              // 2D Block Matrix or Cupboard View
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: currentFurniture.isCupboard
                        ? _buildCupboardView(context, currentFurniture, allBottles, isDark, theme, isFr)
                        : Container(
                            constraints: const BoxConstraints(maxWidth: 600),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF7F5F0),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Column Headers (A, B, C...)
                          Row(
                            children: [
                              const SizedBox(width: 28), // Row label spacing
                              ...List.generate(currentFurniture.columns, (c) {
                                return Expanded(
                                  child: Text(
                                    String.fromCharCode(65 + c),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                );
                              }),
                            ],
                          ),
                          const SizedBox(height: 6),

                          // Grid of Slots
                          ...List.generate(currentFurniture.rows, (r) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                children: [
                                  // Row Header (1, 2, 3...)
                                  SizedBox(
                                    width: 28,
                                    child: Text(
                                      '${r + 1}',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  // Slots in row
                                  ...List.generate(currentFurniture.columns, (c) {
                                    final isActive = currentFurniture.isSlotActive(c, r);
                                    final slotCode = CellarFurniture.slotCode(c, r);
                                    final occupant = slotOccupants[slotCode];
                                    final isMultiSelected = isMultiSlotMode && _selectedSlots.contains(slotCode);
                                    final isHighlighted = highlightedSlots.contains(slotCode);
                                    // In multi-slot mode, reflect pending selections & deselections live on the grid
                                    final visibleOccupant = isMultiSlotMode
                                        ? (isMultiSelected
                                            ? widget.bottleToPlace
                                            : (occupant != null && occupant.id == widget.bottleToPlace!.id
                                                ? null
                                                : occupant))
                                        : occupant;

                                    if (!isActive) {
                                      // Void slot (e.g. Inactive corner in triangle or staggered)
                                      return Expanded(
                                        child: Container(
                                          height: 48,
                                          margin: const EdgeInsets.symmetric(horizontal: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.transparent,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                        ),
                                      );
                                    }

                                    Widget cellContent;
                                    if (isMultiSelected) {
                                      final capColor = _getWineCapColor(widget.bottleToPlace?.wine?.type);
                                      cellContent = Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            width: 18,
                                            height: 18,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: capColor,
                                              border: Border.all(color: Colors.white, width: 1.2),
                                            ),
                                            child: const Center(
                                              child: Icon(Icons.check, size: 11, color: Colors.white),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            slotCode,
                                            style: const TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF9A7B1C),
                                            ),
                                          ),
                                        ],
                                      );
                                    } else if (visibleOccupant != null) {
                                      final capColor = _getWineCapColor(visibleOccupant.wine?.type);
                                      cellContent = Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            width: 18,
                                            height: 18,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: capColor,
                                              boxShadow: [
                                                BoxShadow(
                                                  color: capColor.withValues(alpha: 0.4),
                                                  blurRadius: 4,
                                                ),
                                              ],
                                            ),
                                            child: const Center(
                                              child: Icon(Icons.circle, size: 6, color: Colors.white70),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            slotCode,
                                            style: TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.bold,
                                              color: isDark ? Colors.white70 : Colors.black87,
                                            ),
                                          ),
                                        ],
                                      );
                                    } else {
                                      cellContent = Text(
                                        slotCode,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Colors.grey.shade400,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      );
                                    }

                                    final showGoldHighlight = isHighlighted || isMultiSelected;
                                    return Expanded(
                                      child: GestureDetector(
                                        onTap: () => _handleSlotTap(
                                          furniture: currentFurniture,
                                          slotCode: slotCode,
                                          occupantBottle: occupant,
                                          allBottles: allBottles,
                                        ),
                                        child: AnimatedBuilder(
                                          animation: _pulseAnimation,
                                          builder: (context, child) {
                                            final scale = isHighlighted ? _pulseAnimation.value : 1.0;
                                            return Transform.scale(
                                              scale: scale,
                                              child: Container(
                                                height: 48,
                                                margin: const EdgeInsets.symmetric(horizontal: 2),
                                                decoration: BoxDecoration(
                                                  color: isMultiSelected
                                                      ? const Color(0xFFD4AF37).withValues(alpha: 0.22)
                                                      : visibleOccupant != null
                                                          ? (isDark ? const Color(0xFF2E2428) : const Color(0xFFF9F1F3))
                                                          : (isDark ? Colors.white10 : Colors.white),
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color: showGoldHighlight
                                                        ? const Color(0xFFD4AF37)
                                                        : (visibleOccupant != null
                                                            ? const Color(0xFF8B1E3F).withValues(alpha: 0.6)
                                                            : theme.dividerColor.withValues(alpha: 0.3)),
                                                    width: showGoldHighlight ? 2.5 : 1,
                                                  ),
                                                  boxShadow: showGoldHighlight
                                                      ? [
                                                          BoxShadow(
                                                            color: const Color(0xFFD4AF37).withValues(alpha: 0.5),
                                                            blurRadius: 8,
                                                            spreadRadius: 1,
                                                          ),
                                                        ]
                                                      : null,
                                                ),
                                                child: Center(child: child),
                                              ),
                                            );
                                          },
                                          child: cellContent,
                                        ),
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Multi-slot confirmation bar
              if (isMultiSlotMode)
                SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      border: Border(top: BorderSide(color: theme.dividerColor.withValues(alpha: 0.3))),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _selectedSlots.isEmpty
                                    ? trSi(isFr, 'Aucun casier sélectionné', 'No slot selected')
                                    : _selectedSlots.join(', '),
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                trSi(
                                  isFr,
                                  '{sel} sur {total} bouteilles placées',
                                  '{sel} of {total} bottles placed',
                                  {'sel': _selectedSlots.length, 'total': widget.bottleToPlace!.quantity},
                                ),
                                style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
                          icon: _savingMultiSlots
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.check, size: 18),
                          label: Text(
                            trSi(
                              isFr,
                              'Enregistrer ({sel}/{total})',
                              'Save ({sel}/{total})',
                              {'sel': _selectedSlots.length, 'total': widget.bottleToPlace!.quantity},
                            ),
                          ),
                          onPressed: (_selectedSlots.isEmpty || _savingMultiSlots)
                              ? null
                              : () => _validerSelectionMulti(currentFurniture, isFr),
                        ),
                      ],
                    ),
                  ),
                ),

              // Legend
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildLegendDot(const Color(0xFF8B1E3F), trSi(isFr, 'Rouge', 'Red')),
                    const SizedBox(width: 12),
                    _buildLegendDot(const Color(0xFFE2C968), trSi(isFr, 'Blanc', 'White')),
                    const SizedBox(width: 12),
                    _buildLegendDot(const Color(0xFFE88E9B), trSi(isFr, 'Rosé', 'Rosé')),
                    const SizedBox(width: 12),
                    _buildLegendDot(const Color(0xFFD4AF37), trSi(isFr, 'Bulles', 'Sparkling')),
                    const SizedBox(width: 12),
                    _buildLegendDot(const Color(0xFFC07028), trSi(isFr, 'Spiritueux', 'Spirits')),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLegendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
    );
  }
}
