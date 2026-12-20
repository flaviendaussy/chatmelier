import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';

/// Niveau métallique d'un badge : progression du bronze au diamant.
enum BadgeTier {
  bronze,
  argent,
  or,
  diamant,
}

extension BadgeTierX on BadgeTier {
  String get label => switch (this) {
        BadgeTier.bronze => tr('Bronze', 'Bronze'),
        BadgeTier.argent => tr('Argent', 'Silver'),
        BadgeTier.or => tr('Or', 'Gold'),
        BadgeTier.diamant => tr('Diamant', 'Diamond'),
      };

  Color get primaryColor => switch (this) {
        BadgeTier.bronze => const Color(0xFFCD7F32),
        BadgeTier.argent => const Color(0xFFB8C2CC),
        BadgeTier.or => const Color(0xFFD4AF37),
        BadgeTier.diamant => const Color(0xFF6DD5FA),
      };

  List<Color> get rimGradient => switch (this) {
        BadgeTier.bronze => const [Color(0xFFE6A56B), Color(0xFFB56727), Color(0xFF7D4415), Color(0xFFD98F4E)],
        BadgeTier.argent => const [Color(0xFFF2F5F8), Color(0xFFAAB4BE), Color(0xFF6F7A85), Color(0xFFDDE4EB)],
        BadgeTier.or => const [Color(0xFFFFF0A8), Color(0xFFD4AF37), Color(0xFF997316), Color(0xFFF6D86B)],
        BadgeTier.diamant => const [Color(0xFFE0F7FF), Color(0xFF74D6F7), Color(0xFF8B5CF6), Color(0xFFC4F0FF)],
      };

  Color get glowColor => switch (this) {
        BadgeTier.bronze => const Color(0xFFCD7F32),
        BadgeTier.argent => const Color(0xFFC5D0DC),
        BadgeTier.or => const Color(0xFFFFD54F),
        BadgeTier.diamant => const Color(0xFF80D8FF),
      };

  String get frameAssetPath => switch (this) {
        BadgeTier.bronze => 'assets/images/badges/frames/frame_bronze.webp',
        BadgeTier.argent => 'assets/images/badges/frames/frame_argent.webp',
        BadgeTier.or => 'assets/images/badges/frames/frame_or.webp',
        BadgeTier.diamant => 'assets/images/badges/frames/frame_diamant.webp',
      };
}

/// Catégorie affichée dans la galerie des badges.
enum BadgeCategory {
  cave,
  degustation,
  exploration,
  fetes,
  autoderision,
}

extension BadgeCategoryX on BadgeCategory {
  String get label => switch (this) {
        BadgeCategory.cave => tr('Cave & Scans', 'Cellar & Scans'),
        BadgeCategory.degustation => tr('Dégustation', 'Tasting'),
        BadgeCategory.exploration => tr('Terroirs & Garde', 'Terroirs & Aging'),
        BadgeCategory.fetes => tr('Fêtes & Saisons', 'Holidays & Seasons'),
        BadgeCategory.autoderision => tr('Autodérision', 'Self-Deprecation'),
      };

  IconData get icon => switch (this) {
        BadgeCategory.cave => Icons.shelves,
        BadgeCategory.degustation => Icons.wine_bar,
        BadgeCategory.exploration => Icons.public,
        BadgeCategory.fetes => Icons.celebration_rounded,
        BadgeCategory.autoderision => Icons.sentiment_very_dissatisfied,
      };

  Color get accentColor => switch (this) {
        BadgeCategory.cave => const Color(0xFF8B1E3F),
        BadgeCategory.degustation => const Color(0xFFD4AF37),
        BadgeCategory.exploration => const Color(0xFF2E7D32),
        BadgeCategory.fetes => const Color(0xFFB45309),
        BadgeCategory.autoderision => const Color(0xFF6A4C93),
      };
}

/// Un badge individuel (un palier précis d'une famille ou un badge unique).
class WineBadge {
  final String id;
  final String familyId;
  final BadgeCategory category;
  final BadgeTier tier;
  final bool isNegative;
  final String assetPath;
  final int requiredCount;
  final Phrase familyTitle;
  final Phrase title;
  final Phrase description;
  final Phrase lore;

  const WineBadge({
    required this.id,
    required this.familyId,
    required this.category,
    required this.tier,
    this.isNegative = false,
    required this.assetPath,
    required this.requiredCount,
    required this.familyTitle,
    required this.title,
    required this.description,
    required this.lore,
  });
}

/// Élément concret (bouteille ou dégustation) qui a contribué à débloquer un badge.
class BadgeContributor {
  final String id;
  final String name;
  final String? producer;
  final int? vintage;
  final String? subtitle;
  final double? rating;
  final bool isTasting;

  const BadgeContributor({
    required this.id,
    required this.name,
    this.producer,
    this.vintage,
    this.subtitle,
    this.rating,
    required this.isTasting,
  });
}

/// Avancement d'un badge individuel.
class BadgeProgress {
  final WineBadge badge;
  final int currentCount;
  final List<BadgeContributor> contributors;

  const BadgeProgress({
    required this.badge,
    required this.currentCount,
    this.contributors = const [],
  });

  bool get isUnlocked => currentCount >= badge.requiredCount;

  double get progress =>
      badge.requiredCount <= 0 ? (isUnlocked ? 1.0 : 0.0) : (currentCount / badge.requiredCount).clamp(0.0, 1.0);
}

/// Vue regroupée d'une famille de badges (1 médaillon → 1 à 4 paliers Bronze / Argent / Or / Diamant).
class BadgeFamilyProgress {
  final String familyId;
  final List<BadgeProgress> tiers;

  const BadgeFamilyProgress({
    required this.familyId,
    required this.tiers,
  });

  WineBadge get representative => highestUnlocked?.badge ?? tiers.first.badge;

  BadgeCategory get category => tiers.first.badge.category;
  bool get isNegative => tiers.first.badge.isNegative;
  String get assetPath => tiers.first.badge.assetPath;
  Phrase get familyTitle => tiers.first.badge.familyTitle;

  int get currentCount => tiers.first.currentCount;
  List<BadgeContributor> get contributors => tiers.first.contributors;

  int get unlockedCount => tiers.where((t) => t.isUnlocked).length;
  int get totalCount => tiers.length;
  bool get hasAnyUnlocked => unlockedCount > 0;
  bool get isMaxed => unlockedCount == totalCount;

  BadgeProgress? get highestUnlocked {
    BadgeProgress? best;
    for (final t in tiers) {
      if (t.isUnlocked) best = t;
    }
    return best;
  }

  BadgeProgress? get nextLocked {
    for (final t in tiers) {
      if (!t.isUnlocked) return t;
    }
    return null;
  }

  /// Progression vers le prochain palier à débloquer (1.0 si tout est déjà débloqué).
  double get nextTierProgress => nextLocked?.progress ?? 1.0;
}
