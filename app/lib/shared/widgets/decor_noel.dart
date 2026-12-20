import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/saison_festive.dart';

/// Voile de neige dorée ultra-léger en haut de l'écran pendant la période de Noël.
/// Totalement non-bloquant (`IgnorePointer`), et figé en douceur si les animations sont réduites.
class DecorNoelOverlay extends ConsumerStatefulWidget {
  final Widget child;

  const DecorNoelOverlay({super.key, required this.child});

  @override
  ConsumerState<DecorNoelOverlay> createState() => _DecorNoelOverlayState();
}

class _DecorNoelOverlayState extends ConsumerState<DecorNoelOverlay> with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  static final List<_Flocon> _flocons = List.generate(18, (i) {
    final rng = math.Random(20261225 + i * 37);
    return _Flocon(
      xBase: rng.nextDouble(),
      phaseY: rng.nextDouble(),
      vitesse: 0.45 + rng.nextDouble() * 0.55,
      rayon: 1.4 + rng.nextDouble() * 2.1,
      amplitudeX: 0.015 + rng.nextDouble() * 0.025,
      estDore: i % 3 == 0,
      opacite: 0.22 + rng.nextDouble() * 0.30,
    );
  });

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  void _assurerControleur(bool animer) {
    if (animer) {
      _ctrl ??= AnimationController(vsync: this, duration: const Duration(seconds: 16))..repeat();
      if (!_ctrl!.isAnimating) _ctrl!.repeat();
    } else {
      _ctrl?.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final noelActif = ref.watch(estNoelActifProvider);
    if (!noelActif) {
      _ctrl?.stop();
      return widget.child;
    }

    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    // Dans les tests widget (TestWidgetsFlutterBinding), on fige les flocons pour ne pas
    // bloquer `pumpAndSettle()` avec une boucle infinie.
    final enTest = WidgetsBinding.instance is! WidgetsFlutterBinding;
    final figer = reduceMotion || enTest;
    _assurerControleur(!figer);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      children: [
        widget.child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 150,
          child: IgnorePointer(
            child: figer || _ctrl == null
                ? CustomPaint(
                    painter: _FloconsPainter(flocons: _flocons, t: 0.25, isDark: isDark),
                    size: Size.infinite,
                  )
                : AnimatedBuilder(
                    animation: _ctrl!,
                    builder: (_, __) => CustomPaint(
                      painter: _FloconsPainter(flocons: _flocons, t: _ctrl!.value, isDark: isDark),
                      size: Size.infinite,
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

class _Flocon {
  final double xBase;
  final double phaseY;
  final double vitesse;
  final double rayon;
  final double amplitudeX;
  final bool estDore;
  final double opacite;

  const _Flocon({
    required this.xBase,
    required this.phaseY,
    required this.vitesse,
    required this.rayon,
    required this.amplitudeX,
    required this.estDore,
    required this.opacite,
  });
}

class _FloconsPainter extends CustomPainter {
  final List<_Flocon> flocons;
  final double t;
  final bool isDark;

  const _FloconsPainter({required this.flocons, required this.t, required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    for (final f in flocons) {
      final yNorm = (f.phaseY + t * f.vitesse) % 1.0;
      // Fondu progressif vers le bas pour ne jamais gêner la lecture du contenu.
      final fadeBas = (1.0 - yNorm).clamp(0.0, 1.0);
      final alpha = f.opacite * fadeBas;
      if (alpha <= 0.02) continue;

      final x = (f.xBase + math.sin((yNorm * 2.0 * math.pi) + f.phaseY * 6.0) * f.amplitudeX) * size.width;
      final y = yNorm * size.height;

      final couleur = f.estDore
          ? const Color(0xFFD4AF37)
          : (isDark ? const Color(0xFFFFF8EE) : const Color(0xFF9E2A4A));
      canvas.drawCircle(
        Offset(x, y),
        f.rayon,
        Paint()..color = couleur.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FloconsPainter old) => old.t != t || old.isDark != isDark;
}

/// Logo Chatmelier adaptatif : affiche automatiquement le chameau de Noël (bonnet + barbe)
/// du 15 décembre au 6 janvier lorsque le thème saisonnier est actif.
class ChatmelierSeasonalLogo extends StatelessWidget {
  final double size;
  final bool squareIcon;
  final BoxFit fit;

  const ChatmelierSeasonalLogo({
    super.key,
    required this.size,
    this.squareIcon = false,
    this.fit = BoxFit.contain,
  });

  static bool _aUnProviderScope(BuildContext context) {
    try {
      ProviderScope.containerOf(context, listen: false);
      return true;
    } catch (_) {
      return false;
    }
  }

  Widget _image(bool noel) {
    final path = squareIcon
        ? SaisonFestive.iconeApp(noel: noel)
        : SaisonFestive.logoTransparent(noel: noel, taille: size.ceil());
    return Image.asset(
      path,
      width: size,
      height: size,
      fit: fit,
      errorBuilder: (_, __, ___) => Image.asset(
        squareIcon ? 'assets/icons/app_icon_512.png' : 'assets/images/logo_transparent_128.png',
        width: size,
        height: size,
        fit: fit,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_aUnProviderScope(context)) {
      return _image(SaisonFestive.estPeriodeNoel());
    }
    return Consumer(
      builder: (_, ref, __) => _image(ref.watch(estNoelActifProvider)),
    );
  }
}
