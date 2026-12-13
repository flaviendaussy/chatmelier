import 'package:flutter/material.dart';

import '../../domain/badge.dart';

/// Médaillon circulaire sculpté (Bronze · Argent · Or · Diamant) entourant l'illustration
/// chameau du badge d'un véritable cadre de médaille gravé (grappes et rinceaux de vigne).
/// Gère l'état verrouillé (médaille grisée + cadenas discret) et le reflet métallique 60 fps.
class BadgeMedallion extends StatelessWidget {
  final String assetPath;
  final BadgeTier tier;
  final bool unlocked;
  final bool isNegative;
  final double size;
  final double shimmerProgress;
  final bool showTierBadge;

  const BadgeMedallion({
    super.key,
    required this.assetPath,
    required this.tier,
    required this.unlocked,
    this.isNegative = false,
    this.size = 64,
    this.shimmerProgress = -1,
    this.showTierBadge = false,
  });

  static const _grayscaleArtMatrix = <double>[
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 0.45, 0,
  ];

  static const _grayscaleFrameMatrix = <double>[
    0.2126, 0.7152, 0.0722, 0, -18,
    0.2126, 0.7152, 0.0722, 0, -18,
    0.2126, 0.7152, 0.0722, 0, -14,
    0, 0, 0, 0.72, 0,
  ];

  @override
  Widget build(BuildContext context) {
    // Le centre transparent des cadres sculptés vaut ~63 % du diamètre ; 68 % assure
    // un léger recouvrement propre sous le biseau métallique sans jamais rogner le chameau.
    final artDiameter = size * 0.68;
    final medalDiameter = size * 0.96;
    final glowColor = isNegative && unlocked ? const Color(0xFF9B6BFF) : tier.glowColor;
    final framePath = unlocked ? tier.frameAssetPath : BadgeTier.argent.frameAssetPath;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // Halo doux circulaire derrière la médaille débloquée
          if (unlocked)
            Container(
              width: medalDiameter,
              height: medalDiameter,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: glowColor.withValues(alpha: size >= 110 ? 0.48 : 0.28),
                    blurRadius: size >= 110 ? 22 : 9,
                    spreadRadius: size >= 110 ? 2 : 0,
                  ),
                ],
              ),
            ),

          // Illustration chameau découpée en médaillon circulaire au centre
          ClipOval(
            child: Container(
              width: artDiameter,
              height: artDiameter,
              color: isNegative ? const Color(0xFF1D1B26) : const Color(0xFF1D2329),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColorFiltered(
                    colorFilter: unlocked
                        ? const ColorFilter.mode(Colors.transparent, BlendMode.dst)
                        : const ColorFilter.matrix(_grayscaleArtMatrix),
                    child: Image.asset(
                      assetPath,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Icon(
                        isNegative ? Icons.sentiment_very_dissatisfied : Icons.workspace_premium,
                        color: unlocked ? tier.primaryColor : Colors.white38,
                        size: artDiameter * 0.55,
                      ),
                    ),
                  ),
                  if (!unlocked)
                    Container(
                      color: Colors.black.withValues(alpha: 0.28),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.lock_outline,
                        color: Colors.white.withValues(alpha: 0.78),
                        size: (size * 0.24).clamp(13.0, 30.0),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Couronne métallique gravée (Bronze · Argent · Or · Diamant)
          IgnorePointer(
            child: ColorFiltered(
              colorFilter: unlocked
                  ? const ColorFilter.mode(Colors.transparent, BlendMode.dst)
                  : const ColorFilter.matrix(_grayscaleFrameMatrix),
              child: Image.asset(
                framePath,
                width: size,
                height: size,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Container(
                  width: medalDiameter,
                  height: medalDiameter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: unlocked ? tier.primaryColor : const Color(0xFF5A5E66),
                      width: (size * 0.08).clamp(3.0, 9.0),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Reflet métallique diagonal 60 fps traversant toute la médaille (chameau + couronne)
          if (unlocked && shimmerProgress >= 0 && shimmerProgress <= 1)
            IgnorePointer(
              child: ClipOval(
                child: SizedBox(
                  width: medalDiameter,
                  height: medalDiameter,
                  child: FractionalTranslation(
                    translation: Offset((shimmerProgress * 2.8) - 1.4, 0),
                    child: Transform.rotate(
                      angle: -0.45,
                      child: Container(
                        width: medalDiameter * 0.38,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0.0),
                              Colors.white.withValues(alpha: 0.36),
                              Colors.white.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Pastille de palier (Bronze / Argent / Or / Diamant) au pied de la médaille
          if (showTierBadge && unlocked)
            Positioned(
              bottom: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [tier.rimGradient.first, tier.primaryColor]),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.black.withValues(alpha: 0.35), width: 0.8),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.32),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Text(
                  tier.label,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1A1412),
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
