import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/utils/langue.dart';
import '../../data/badge_preferences.dart';
import '../../data/badges_provider.dart';
import '../../domain/badge.dart';
import '../badges_gallery_sheet.dart';
import 'badge_medallion.dart';
import '../../../../shared/utils/accent_lisible.dart';

/// Carte discrète placée juste sous le radar du palais dans le Profil.
/// Disparaît totalement (`SizedBox.shrink()`) dès que l'utilisateur a choisi « Ne plus voir les badges ».
class BadgesProfileCard extends ConsumerWidget {
  const BadgesProfileCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visibles = ref.watch(badgesVisiblesProvider);
    if (!visibles) return const SizedBox.shrink();

    final families = ref.watch(userBadgeFamiliesProvider);
    final counts = ref.watch(unlockedBadgesCountProvider);
    if (families.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    const or = Color(0xFFD4AF37);
    final bordeaux = accentLisible(context, const Color(0xFF8B1E3F));

    // 4 médaillons vitrine : les plus beaux paliers débloqués, complétés par les plus proches du déblocage.
    final vitrine = List<BadgeFamilyProgress>.of(families)
      ..sort((a, b) {
        if (a.hasAnyUnlocked != b.hasAnyUnlocked) {
          return a.hasAnyUnlocked ? -1 : 1;
        }
        if (a.hasAnyUnlocked && b.hasAnyUnlocked) {
          final tierCmp = (b.highestUnlocked?.badge.tier.index ?? -1)
              .compareTo(a.highestUnlocked?.badge.tier.index ?? -1);
          if (tierCmp != 0) return tierCmp;
        }
        return b.nextTierProgress.compareTo(a.nextTierProgress);
      });
    final preview = vitrine.take(4).toList();

    // Prochain palier le plus proche (hors familles déjà au max)
    final candidats = [for (final f in families) if (f.nextLocked != null) f]
      ..sort((a, b) => b.nextTierProgress.compareTo(a.nextTierProgress));
    final prochain = candidats.isNotEmpty ? candidats.first : null;

    return Card(
      elevation: 1.5,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: or.withValues(alpha: 0.4), width: 1.1),
      ),
      color: isDark ? const Color(0xFF1F1926) : const Color(0xFFFCF9F4),
      child: InkWell(
        onTap: () => BadgesGallerySheet.show(context),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // En-tête compacte
              Row(
                children: [
                  const Icon(Icons.workspace_premium, color: or, size: 19),
                  const SizedBox(width: 7),
                  Text(
                    tr('Badges', 'Badges'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: or.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${counts.unlocked} / ${counts.total}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: isDark ? const Color(0xFFFFE082) : const Color(0xFF8A6500),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    tr('Voir tout', 'View all'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: bordeaux,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right, size: 16, color: bordeaux),
                ],
              ),
              const SizedBox(height: 10),

              // 4 médaillons vitrine
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final family in preview)
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          BadgeMedallion(
                            assetPath: family.assetPath,
                            tier: family.representative.tier,
                            unlocked: family.hasAnyUnlocked,
                            isNegative: family.isNegative,
                            size: 48,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            family.familyTitle.texte,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: family.hasAnyUnlocked ? FontWeight.w600 : FontWeight.w400,
                              color: family.hasAnyUnlocked
                                  ? theme.colorScheme.onSurface
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),

              // Barre de progression discrète vers le prochain palier
              if (prochain != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(
                          'Prochain : {titre} ({actuel}/{requis})',
                          'Next: {titre} ({actuel}/{requis})',
                          {
                            'titre': prochain.nextLocked!.badge.title.texte,
                            'actuel': prochain.currentCount,
                            'requis': prochain.nextLocked!.badge.requiredCount,
                          },
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: prochain.nextTierProgress,
                    minHeight: 3.5,
                    backgroundColor: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.15),
                    valueColor: AlwaysStoppedAnimation<Color>(prochain.nextLocked!.badge.tier.primaryColor),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
