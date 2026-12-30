import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../config/navigator_keys.dart';
import '../../../../shared/utils/langue.dart';

/// Asset WebP animé du Chatmelier qui fait un dab sur une dégustation parfaite (100 % d'acuité).
const String chatmelierDabAsset = 'assets/animations/chatmelier_dab_square.webp';

/// Une dégustation est dite « parfaite » quand l'acuité sensorielle atteint 100 % sur un vin sans défaut :
/// c'est le dégustateur qu'on félicite, jamais le vin (Flavien, 30/12 : « le dab ne doit pas sortir sur le
/// 10/10 de note donné à un vin »). Aimer un vin n'a rien d'un exploit ; le décrire sans faute, si.
bool estDegustationParfaite({required int? acuite, String? defaut}) =>
    acuite != null && acuite >= 100 && (defaut == null || defaut.trim().isEmpty);

/// Célébration dédiée à une dégustation parfaite (100 % d'acuité) : le Chatmelier exécute un dab
/// entouré d'étoiles dorées. Se coordonne avec `BadgeUnlockTracker` pour ne jamais
/// superposer deux fenêtres si la dégustation débloque aussi un badge.
class PerfectTastingDabDialog extends StatefulWidget {
  final String? nomDuVin;

  const PerfectTastingDabDialog({super.key, this.nomDuVin});

  static Future<void>? _enCours;

  /// Attend la fermeture de la célébration en cours avant d'afficher une autre fenêtre
  /// (par exemple le médaillon `degust_perfection_diamant`).
  static Future<void> attendreFinSiEnCours() async {
    final active = _enCours;
    if (active == null) return;
    await active;
    await Future<void>.delayed(const Duration(milliseconds: 220));
  }

  /// Planifie la célébration à la fin de l'image courante tout en réservant le verrou
  /// immédiatement : ainsi `BadgeUnlockTracker` attend toujours le dab même après un
  /// `Navigator.pop` ou `context.go('/')`. [apres] laisse le temps de voir le compteur arriver à 100 %.
  static void planifierSiParfaite(
    BuildContext? context, {
    required int? acuite,
    String? defaut,
    String? nomDuVin,
    Duration apres = Duration.zero,
  }) {
    if (!estDegustationParfaite(acuite: acuite, defaut: defaut)) return;
    if (_enCours != null) return;
    final fin = Completer<void>();
    _enCours = fin.future;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (apres > Duration.zero) await Future<void>.delayed(apres);
        final rootCtx = rootNavigatorKey.currentContext;
        final cible = (rootCtx != null && rootCtx.mounted)
            ? rootCtx
            : (context != null && context.mounted ? context : null);
        if (cible != null && cible.mounted) {
          await _ouvrirDialogue(cible, nomDuVin: nomDuVin);
        }
      } finally {
        _enCours = null;
        if (!fin.isCompleted) fin.complete();
      }
    });
  }

  /// Ouvre la célébration si et seulement si la dégustation est parfaite (100 % d'acuité, vin sain).
  /// Utilise le navigateur racine quand il est monté afin de survivre à la fermeture de la
  /// feuille ou de l'écran qui vient d'enregistrer la note.
  static Future<void> celebrerSiParfaite(
    BuildContext? context, {
    required int? acuite,
    String? defaut,
    String? nomDuVin,
  }) async {
    if (!estDegustationParfaite(acuite: acuite, defaut: defaut)) return;
    if (_enCours != null) return;
    final rootCtx = rootNavigatorKey.currentContext;
    final cible = (rootCtx != null && rootCtx.mounted)
        ? rootCtx
        : (context != null && context.mounted ? context : null);
    if (cible == null) return;
    await show(cible, nomDuVin: nomDuVin);
  }

  static Future<void> show(BuildContext context, {String? nomDuVin}) async {
    if (_enCours != null) return;
    final fin = Completer<void>();
    _enCours = fin.future;
    try {
      await _ouvrirDialogue(context, nomDuVin: nomDuVin);
    } finally {
      _enCours = null;
      if (!fin.isCompleted) fin.complete();
    }
  }

  static Future<void> _ouvrirDialogue(BuildContext context, {String? nomDuVin}) async {
    HapticFeedback.mediumImpact();
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('Fermer', 'Close'),
      barrierColor: Colors.black.withValues(alpha: 0.74),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, __) => PerfectTastingDabDialog(nomDuVin: nomDuVin),
      transitionBuilder: (ctx, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      ),
    );
  }

  @override
  State<PerfectTastingDabDialog> createState() => _PerfectTastingDabDialogState();
}

class _PerfectTastingDabDialogState extends State<PerfectTastingDabDialog> with TickerProviderStateMixin {
  static const _or = Color(0xFFD4AF37);
  static const _bordeaux = Color(0xFF8B1E3F);

  late final AnimationController _revealCtrl;
  late final AnimationController _particlesCtrl;
  late final Animation<double> _scaleAnim;
  bool _animationsLancees = false;

  @override
  void initState() {
    super.initState();
    _revealCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    _particlesCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700));
    _scaleAnim = Tween<double>(begin: 0.72, end: 1.0).animate(
      CurvedAnimation(parent: _revealCtrl, curve: Curves.elasticOut),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_animationsLancees) return;
    _animationsLancees = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _revealCtrl.value = 1.0;
      _particlesCtrl.value = 1.0;
    } else {
      _revealCtrl.forward();
      _particlesCtrl.forward();
    }
  }

  @override
  void dispose() {
    _revealCtrl.dispose();
    _particlesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final reduireMouvement = MediaQuery.disableAnimationsOf(context);
    final vin = (widget.nomDuVin ?? '').trim();

    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Material(
            color: Colors.transparent,
            child: ScaleTransition(
              scale: reduireMouvement ? const AlwaysStoppedAnimation<double>(1.0) : _scaleAnim,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 360),
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E1A22) : const Color(0xFFFFFCF7),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: _or.withValues(alpha: 0.78), width: 1.8),
                  boxShadow: [
                    BoxShadow(
                      color: _or.withValues(alpha: 0.34),
                      blurRadius: 32,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Étiquette dorée
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
                      decoration: BoxDecoration(
                        color: _or.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _or.withValues(alpha: 0.55)),
                      ),
                      child: Text(
                        tr('Dégustation parfaite • acuité 100 %', 'Perfect tasting • 100% acuity'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: isDark ? _or : const Color(0xFF8C6B0A),
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Animation du Chatmelier qui fait un dab + éclats dorés
                    SizedBox(
                      width: 232,
                      height: 214,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (!reduireMouvement)
                            AnimatedBuilder(
                              animation: _particlesCtrl,
                              builder: (_, __) => CustomPaint(
                                size: const Size(232, 214),
                                painter: _DabSparklesPainter(progress: _particlesCtrl.value),
                              ),
                            ),
                          Container(
                            width: 198,
                            height: 198,
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E1A22),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: _or.withValues(alpha: 0.65), width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: _or.withValues(alpha: 0.25),
                                  blurRadius: 20,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(22),
                              child: Image.asset(
                                chatmelierDabAsset,
                                width: 198,
                                height: 198,
                                fit: BoxFit.cover,
                                semanticLabel: tr('Le Chatmelier célèbre votre acuité de 100 % avec un dab',
                                    'The Chatmelier celebrates your 100% acuity with a dab'),
                                errorBuilder: (_, __, ___) => const Center(
                                  child: Icon(Icons.emoji_events_rounded, color: _or, size: 72),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Titre
                    Text(
                      tr('Coup de maître !', 'Pure perfection!'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                        height: 1.15,
                      ),
                    ),
                    if (vin.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        vin,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: isDark ? _or : _bordeaux,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),

                    // Clin d'œil du sommelier
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF6F1E9),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        tr(
                          'Nez et bouche sans une faute : le Chatmelier s\'incline et sort son plus beau dab.',
                          'Nose and palate, not one miss: the Chatmelier bows and pulls out his finest dab.',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          fontStyle: FontStyle.italic,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: _bordeaux,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(
                          tr('Santé !', 'Cheers!'),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DabSparklesPainter extends CustomPainter {
  final double progress;

  const _DabSparklesPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final center = Offset(size.width / 2, size.height / 2);
    const colors = [Color(0xFFD4AF37), Color(0xFFFFE082), Color(0xFF8B1E3F), Colors.white];
    final fade = (1.0 - Curves.easeIn.transform(progress)).clamp(0.0, 1.0);
    const count = 22;

    for (var i = 0; i < count; i++) {
      final angle = (i / count) * math.pi * 2 + (i.isEven ? 0.11 : -0.07);
      final dist = 84.0 + Curves.easeOutCubic.transform(progress) * (36.0 + (i % 4) * 10.0);
      final pos = Offset(
        center.dx + math.cos(angle) * dist,
        center.dy + math.sin(angle) * dist + progress * progress * 10.0,
      );
      final radius = (3.0 + (i % 3) * 1.4) * (0.4 + 0.6 * fade);
      final paint = Paint()..color = colors[i % colors.length].withValues(alpha: fade * 0.92);

      if (i % 2 == 0) {
        final path = Path()
          ..moveTo(pos.dx, pos.dy - radius * 1.7)
          ..lineTo(pos.dx + radius * 0.5, pos.dy - radius * 0.5)
          ..lineTo(pos.dx + radius * 1.7, pos.dy)
          ..lineTo(pos.dx + radius * 0.5, pos.dy + radius * 0.5)
          ..lineTo(pos.dx, pos.dy + radius * 1.7)
          ..lineTo(pos.dx - radius * 0.5, pos.dy + radius * 0.5)
          ..lineTo(pos.dx - radius * 1.7, pos.dy)
          ..lineTo(pos.dx - radius * 0.5, pos.dy - radius * 0.5)
          ..close();
        canvas.drawPath(path, paint);
      } else {
        canvas.drawCircle(pos, radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DabSparklesPainter oldDelegate) => oldDelegate.progress != progress;
}
