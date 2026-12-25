import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/langue.dart';
import '../data/badge_preferences.dart';
import '../data/badges_provider.dart';
import '../domain/badge.dart';
import '../../../shared/utils/usage.dart';
import 'widgets/badge_medallion.dart';

/// Galerie complète des 25 familles / 64 paliers de badges, filtrable par catégorie,
/// avec fiche détaillée de chaque médaillon et option de masquage immédiat.
class BadgesGallerySheet extends ConsumerStatefulWidget {
  const BadgesGallerySheet({super.key});

  static Future<void> show(BuildContext context) {
    Usage.trace('badges');
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const BadgesGallerySheet(),
    );
  }

  @override
  ConsumerState<BadgesGallerySheet> createState() => _BadgesGallerySheetState();
}

class _BadgesGallerySheetState extends ConsumerState<BadgesGallerySheet> {
  BadgeCategory? _selectedCategory;

  Future<void> _masquerLesBadges() async {
    final confirmer = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Masquer les badges ?', 'Hide badges?')),
        content: Text(
          tr(
            'La carte sous vos courbes de goût et les fenêtres de déblocage ne s\'afficheront plus. Vous pourrez les réactiver à tout moment dans Profil → Paramètres.',
            'The card below your taste curves and unlock popups will no longer appear. You can re-enable them anytime in Profile → Settings.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Annuler', 'Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Ne plus voir les badges', 'Hide badges from now on')),
          ),
        ],
      ),
    );
    if (confirmer != true || !mounted) return;
    final messager = ScaffoldMessenger.maybeOf(context);
    await ref.read(badgesVisiblesProvider.notifier).definir(false);
    if (mounted) Navigator.of(context).pop();
    messager?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        content: Text(
          tr(
            'Les badges sont masqués. Vous pouvez les réactiver dans Profil → Paramètres.',
            'Badges are now hidden. You can re-enable them anytime in Profile → Settings.',
          ),
        ),
      ),
    );
  }

  List<BadgeFamilyProgress> _sortedFamilies(List<BadgeFamilyProgress> source) {
    final filtered = _selectedCategory == null
        ? List<BadgeFamilyProgress>.of(source)
        : [for (final f in source) if (f.category == _selectedCategory) f];

    filtered.sort((a, b) {
      if (a.hasAnyUnlocked != b.hasAnyUnlocked) {
        return a.hasAnyUnlocked ? -1 : 1;
      }
      if (a.hasAnyUnlocked && b.hasAnyUnlocked) {
        final tierCmp = (b.highestUnlocked?.badge.tier.index ?? -1)
            .compareTo(a.highestUnlocked?.badge.tier.index ?? -1);
        if (tierCmp != 0) return tierCmp;
        final countCmp = b.unlockedCount.compareTo(a.unlockedCount);
        if (countCmp != 0) return countCmp;
      }
      return b.nextTierProgress.compareTo(a.nextTierProgress);
    });
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final families = ref.watch(userBadgeFamiliesProvider);
    final counts = ref.watch(unlockedBadgesCountProvider);
    final visible = _sortedFamilies(families);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      expand: false,
      builder: (ctx, scrollController) => Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF17141C) : const Color(0xFFFAF7F2),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // En-tête : titre + compteur global + opt-out discret + fermer
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
              child: Row(
                children: [
                  const Icon(Icons.workspace_premium, color: Color(0xFFD4AF37), size: 24),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              tr('Mes Badges', 'My Badges'),
                              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD4AF37).withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
                              ),
                              child: Text(
                                '${counts.unlocked} / ${counts.total}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: isDark ? const Color(0xFFFFE082) : const Color(0xFF8A6500),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          tr(
                            'Paliers Bronze, Argent, Or et Diamant',
                            'Bronze, Silver, Gold & Diamond tiers',
                          ),
                          style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Ne plus voir les badges', 'Hide badges from now on'),
                    icon: Icon(
                      Icons.visibility_off_outlined,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    onPressed: _masquerLesBadges,
                  ),
                  IconButton(
                    tooltip: tr('Fermer', 'Close'),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Filtres par famille
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  _CategoryChip(
                    label: tr('Tous', 'All'),
                    selected: _selectedCategory == null,
                    accentColor: const Color(0xFF8B1E3F),
                    onSelected: () => setState(() => _selectedCategory = null),
                  ),
                  for (final cat in BadgeCategory.values) ...[
                    const SizedBox(width: 8),
                    _CategoryChip(
                      label: cat.label,
                      icon: cat.icon,
                      selected: _selectedCategory == cat,
                      accentColor: cat.accentColor,
                      onSelected: () => setState(() => _selectedCategory = cat),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Grille des médaillons
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final crossAxisCount = constraints.maxWidth >= 840
                      ? 5
                      : constraints.maxWidth >= 560
                          ? 4
                          : 3;
                  return GridView.builder(
                    controller: scrollController,
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.74,
                    ),
                    itemCount: visible.length,
                    itemBuilder: (ctx, index) {
                      final family = visible[index];
                      return _BadgeFamilyTile(
                        family: family,
                        onTap: () => _BadgeFamilyDetailSheet.show(context, family),
                      );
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
}

class _CategoryChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final Color accentColor;
  final VoidCallback onSelected;

  const _CategoryChip({
    required this.label,
    this.icon,
    required this.selected,
    required this.accentColor,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => onSelected(),
      showCheckmark: false,
      avatar: icon == null
          ? null
          : Icon(
              icon,
              size: 15,
              color: selected ? Colors.white : accentColor,
            ),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
        ),
      ),
      selectedColor: accentColor,
      backgroundColor: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.04),
      side: BorderSide(
        color: selected ? accentColor : accentColor.withValues(alpha: 0.25),
      ),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _BadgeFamilyTile extends StatelessWidget {
  final BadgeFamilyProgress family;
  final VoidCallback onTap;

  const _BadgeFamilyTile({
    required this.family,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final rep = family.representative;
    final borderColor = family.hasAnyUnlocked
        ? (family.isNegative ? const Color(0xFF7B52AB) : rep.tier.primaryColor).withValues(alpha: 0.45)
        : theme.dividerColor.withValues(alpha: 0.25);

    return Material(
      color: isDark ? const Color(0xFF211C28) : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor, width: family.hasAnyUnlocked ? 1.2 : 0.8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              BadgeMedallion(
                assetPath: family.assetPath,
                tier: rep.tier,
                unlocked: family.hasAnyUnlocked,
                isNegative: family.isNegative,
                size: 64,
                showTierBadge: family.hasAnyUnlocked,
              ),
              const SizedBox(height: 6),
              Text(
                family.familyTitle.texte,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.15,
                  fontWeight: family.hasAnyUnlocked ? FontWeight.w700 : FontWeight.w500,
                  color: family.hasAnyUnlocked
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
              // Pastilles de paliers (Bronze → Diamant)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final t in family.tiers)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: t.isUnlocked ? t.badge.tier.primaryColor : Colors.transparent,
                        border: Border.all(
                          color: t.isUnlocked
                              ? t.badge.tier.primaryColor
                              : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                          width: 1.2,
                        ),
                      ),
                    ),
                ],
              ),
              // Avancement chiffré ou pastille Max
              if (family.isMaxed)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4AF37).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    tr('Max', 'Max'),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: isDark ? const Color(0xFFFFE082) : const Color(0xFF8A6500),
                    ),
                  ),
                )
              else
                Text(
                  '${family.currentCount}/${family.nextLocked!.badge.requiredCount}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BadgeFamilyDetailSheet extends StatelessWidget {
  final BadgeFamilyProgress family;

  const _BadgeFamilyDetailSheet({required this.family});

  static Future<void> show(BuildContext context, BadgeFamilyProgress family) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BadgeFamilyDetailSheet(family: family),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final rep = family.representative;
    final accent = family.isNegative ? const Color(0xFF7B52AB) : family.category.accentColor;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B1721) : const Color(0xFFFFFCF7),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            BadgeMedallion(
              assetPath: family.assetPath,
              tier: rep.tier,
              unlocked: family.hasAnyUnlocked,
              isNegative: family.isNegative,
              size: 112,
              showTierBadge: family.hasAnyUnlocked,
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withValues(alpha: 0.4)),
              ),
              child: Text(
                family.category.label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: isDark ? accent : Color.lerp(accent, Colors.black, 0.25),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              family.familyTitle.texte,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            if (family.highestUnlocked != null) ...[
              const SizedBox(height: 6),
              Text(
                family.highestUnlocked!.badge.lore.texte,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontStyle: FontStyle.italic,
                  height: 1.35,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 18),

            // Liste des paliers (Bronze → Diamant)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                tr('Paliers', 'Tiers'),
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 8),
            for (final tierProgress in family.tiers)
              _TierMilestoneRow(
                tierProgress: tierProgress,
                isNextTarget: family.nextLocked?.badge.id == tierProgress.badge.id,
              ),

            // Vins ou dégustations qui ont déclenché ce badge
            if (family.contributors.isNotEmpty) ...[
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  tr('Vins qui y contribuent', 'Contributing wines'),
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 8),
              for (final item in family.contributors.take(10))
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF4EFE8),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        item.isTasting ? Icons.wine_bar : Icons.inventory_2_outlined,
                        size: 16,
                        color: const Color(0xFF8B1E3F),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.vintage != null ? '${item.name} ${item.vintage}' : item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                            if ((item.subtitle ?? item.producer ?? '').isNotEmpty)
                              Text(
                                item.subtitle ?? item.producer!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                              ),
                          ],
                        ),
                      ),
                      if (item.rating != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD4AF37).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${auPlusUneDecimale(item.rating!)}/10',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TierMilestoneRow extends StatelessWidget {
  final BadgeProgress tierProgress;
  final bool isNextTarget;

  const _TierMilestoneRow({
    required this.tierProgress,
    required this.isNextTarget,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final badge = tierProgress.badge;
    final unlocked = tierProgress.isUnlocked;
    final shownCount = tierProgress.currentCount.clamp(0, badge.requiredCount);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: unlocked
            ? badge.tier.primaryColor.withValues(alpha: isDark ? 0.13 : 0.1)
            : (isDark ? Colors.white.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.03)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: unlocked
              ? badge.tier.primaryColor.withValues(alpha: 0.5)
              : isNextTarget
                  ? const Color(0xFF8B1E3F).withValues(alpha: 0.35)
                  : Colors.transparent,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: unlocked
                      ? badge.tier.primaryColor
                      : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badge.tier.label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: unlocked ? const Color(0xFF1A1412) : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  badge.title.texte,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: unlocked ? theme.colorScheme.onSurface : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (unlocked)
                Icon(Icons.check_circle, size: 18, color: badge.tier.primaryColor)
              else
                Text(
                  '$shownCount / ${badge.requiredCount}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            badge.description.texte,
            style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
          ),
          if (!unlocked && isNextTarget) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: tierProgress.progress,
                minHeight: 5,
                backgroundColor: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.16),
                valueColor: AlwaysStoppedAnimation<Color>(badge.tier.primaryColor),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
