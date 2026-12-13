import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/langue.dart';
import '../data/badge_preferences.dart';
import '../domain/badge.dart';
import 'widgets/badge_medallion.dart';

/// Fenêtre de célébration 60 fps au déblocage d'un badge :
/// - rotation 3D + rebond élastique du médaillon métallique (Bronze · Argent · Or · Diamant) ;
/// - balayage lumineux et pluie de particules légères (dorées ou violettes/comiques en autodérision) ;
/// - bouton franc « Ne plus voir les badges » permettant de couper la fonctionnalité d'un geste.
class BadgeUnlockCelebrationDialog extends ConsumerStatefulWidget {
  final BadgeProgress progress;
  final int extraUnlockedCount;

  const BadgeUnlockCelebrationDialog({
    super.key,
    required this.progress,
    this.extraUnlockedCount = 0,
  });

  static Future<void> show(
    BuildContext context,
    BadgeProgress progress, {
    int extraUnlockedCount = 0,
  }) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('Fermer', 'Close'),
      barrierColor: Colors.black.withValues(alpha: 0.72),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (ctx, _, __) => BadgeUnlockCelebrationDialog(
        progress: progress,
        extraUnlockedCount: extraUnlockedCount,
      ),
      transitionBuilder: (ctx, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      ),
    );
  }

  @override
  ConsumerState<BadgeUnlockCelebrationDialog> createState() => _BadgeUnlockCelebrationDialogState();
}

class _BadgeUnlockCelebrationDialogState extends ConsumerState<BadgeUnlockCelebrationDialog>
    with TickerProviderStateMixin {
  late final AnimationController _revealCtrl;
  late final AnimationController _shimmerCtrl;
  late final AnimationController _particlesCtrl;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _flipAnim;

  @override
  void initState() {
    super.initState();
    _revealCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    _shimmerCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
    _particlesCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

    _scaleAnim = Tween<double>(begin: 0.25, end: 1.0).animate(
      CurvedAnimation(parent: _revealCtrl, curve: Curves.elasticOut),
    );
    _flipAnim = Tween<double>(begin: math.pi, end: 0.0).animate(
      CurvedAnimation(parent: _revealCtrl, curve: const Interval(0.0, 0.62, curve: Curves.easeOutCubic)),
    );

    _revealCtrl.forward();
    _particlesCtrl.forward();
    _shimmerCtrl.repeat();
  }

  @override
  void dispose() {
    _revealCtrl.dispose();
    _shimmerCtrl.dispose();
    _particlesCtrl.dispose();
    super.dispose();
  }

  Future<void> _desactiverLesBadges() async {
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

  @override
  Widget build(BuildContext context) {
    final badge = widget.progress.badge;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = badge.isNegative ? const Color(0xFF7B52AB) : badge.tier.primaryColor;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 360),
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 18),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1A22) : const Color(0xFFFFFCF7),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: accent.withValues(alpha: 0.65), width: 1.6),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.32),
                blurRadius: 30,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Étiquette catégorie + niveau métallique
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: Text(
                  badge.isNegative
                      ? tr('Badge autodérision • {tier}', 'Self-deprecation badge • {tier}', {'tier': badge.tier.label})
                      : tr('Nouveau badge • {tier}', 'New badge • {tier}', {'tier': badge.tier.label}),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: isDark ? accent : Color.lerp(accent, Colors.black, 0.35),
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Médaillon animé 3D + pluie de particules
              SizedBox(
                width: 210,
                height: 176,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AnimatedBuilder(
                      animation: _particlesCtrl,
                      builder: (_, __) => CustomPaint(
                        size: const Size(210, 176),
                        painter: _CelebrationParticlesPainter(
                          progress: _particlesCtrl.value,
                          isNegative: badge.isNegative,
                          tierColor: badge.tier.primaryColor,
                        ),
                      ),
                    ),
                    AnimatedBuilder(
                      animation: Listenable.merge([_revealCtrl, _shimmerCtrl]),
                      builder: (_, __) {
                        final matrix = Matrix4.identity()
                          ..setEntry(3, 2, 0.0018)
                          ..rotateY(_flipAnim.value);
                        return Transform.scale(
                          scale: _scaleAnim.value,
                          child: Transform(
                            alignment: Alignment.center,
                            transform: matrix,
                            child: BadgeMedallion(
                              assetPath: badge.assetPath,
                              tier: badge.tier,
                              unlocked: true,
                              isNegative: badge.isNegative,
                              size: 148,
                              shimmerProgress: _shimmerCtrl.value,
                              showTierBadge: true,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Titre du palier & nom de famille
              Text(
                badge.title.texte,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                badge.familyTitle.texte,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),

              // Mot du sommelier
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF6F1E9),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  badge.lore.texte,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    fontStyle: FontStyle.italic,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
              ),

              if (widget.extraUnlockedCount > 0) ...[
                const SizedBox(height: 8),
                Text(
                  widget.extraUnlockedCount > 1
                      ? tr('+{n} autres badges débloqués', '+{n} more badges unlocked', {'n': widget.extraUnlockedCount})
                      : tr('+1 autre badge débloqué', '+1 more badge unlocked'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ],
              const SizedBox(height: 18),

              // Action principale
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: badge.isNegative ? const Color(0xFF6A4C93) : const Color(0xFF8B1E3F),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    badge.isNegative ? tr('J\'assume !', 'I own it!') : tr('Super !', 'Awesome!'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
              ),
              const SizedBox(height: 4),

              // Opt-out explicite demandé le 12/12
              TextButton(
                onPressed: _desactiverLesBadges,
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.onSurfaceVariant,
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(
                  tr('Ne plus voir les badges', 'Hide badges from now on'),
                  style: const TextStyle(fontSize: 12, decoration: TextDecoration.underline),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CelebrationParticlesPainter extends CustomPainter {
  final double progress;
  final bool isNegative;
  final Color tierColor;

  const _CelebrationParticlesPainter({
    required this.progress,
    required this.isNegative,
    required this.tierColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final center = Offset(size.width / 2, size.height / 2);
    final colors = isNegative
        ? [const Color(0xFF9B6BFF), const Color(0xFFB5C454), const Color(0xFFD4AF37), const Color(0xFF8B1E3F)]
        : [tierColor, const Color(0xFFFFE082), const Color(0xFF8B1E3F), Colors.white];

    final fade = (1.0 - Curves.easeIn.transform(progress)).clamp(0.0, 1.0);
    const count = 20;
    for (var i = 0; i < count; i++) {
      final angle = (i / count) * math.pi * 2 + (i.isEven ? 0.14 : -0.09);
      final speed = 58.0 + (i % 4) * 16.0;
      final dist = Curves.easeOutCubic.transform(progress) * speed + 36.0;
      final gravity = progress * progress * 18.0;
      final pos = Offset(
        center.dx + math.cos(angle) * dist,
        center.dy + math.sin(angle) * dist + gravity,
      );
      final radius = (3.2 + (i % 3) * 1.4) * (0.4 + 0.6 * fade);
      final paint = Paint()..color = colors[i % colors.length].withValues(alpha: fade * 0.9);
      if (i % 3 == 0) {
        // Petite étoile à 4 branches
        final path = Path()
          ..moveTo(pos.dx, pos.dy - radius * 1.6)
          ..lineTo(pos.dx + radius * 0.55, pos.dy - radius * 0.55)
          ..lineTo(pos.dx + radius * 1.6, pos.dy)
          ..lineTo(pos.dx + radius * 0.55, pos.dy + radius * 0.55)
          ..lineTo(pos.dx, pos.dy + radius * 1.6)
          ..lineTo(pos.dx - radius * 0.55, pos.dy + radius * 0.55)
          ..lineTo(pos.dx - radius * 1.6, pos.dy)
          ..lineTo(pos.dx - radius * 0.55, pos.dy - radius * 0.55)
          ..close();
        canvas.drawPath(path, paint);
      } else {
        canvas.drawCircle(pos, radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CelebrationParticlesPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.isNegative != isNegative || oldDelegate.tierColor != tierColor;
}
