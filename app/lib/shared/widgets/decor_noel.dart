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
      vitesse: 0.40 + rng.nextDouble() * 0.48,
      rayon: 4.5 + rng.nextDouble() * 4.5,
      amplitudeX: 0.014 + rng.nextDouble() * 0.022,
      estDore: i % 3 == 0,
      opacite: 0.28 + rng.nextDouble() * 0.30,
      angleInit: rng.nextDouble() * math.pi * 2,
      vitesseRot: (rng.nextBool() ? 1.0 : -1.0) * (0.4 + rng.nextDouble() * 0.8),
      doubleRameau: i.isEven,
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
          height: 175,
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
  final double angleInit;
  final double vitesseRot;
  final bool doubleRameau;

  const _Flocon({
    required this.xBase,
    required this.phaseY,
    required this.vitesse,
    required this.rayon,
    required this.amplitudeX,
    required this.estDore,
    required this.opacite,
    required this.angleInit,
    required this.vitesseRot,
    required this.doubleRameau,
  });
}

class _FloconsPainter extends CustomPainter {
  final List<_Flocon> flocons;
  final double t;
  final bool isDark;

  const _FloconsPainter({required this.flocons, required this.t, required this.isDark});

  static const double _step60 = math.pi / 3.0;
  static const double _chevronAngle = 0.72; // ~41°, cristaux hexagonaux naturels

  void _dessinerCristal(Canvas canvas, Offset centre, double r, double rotation, bool doubleRameau, Paint trait) {
    final cx = centre.dx;
    final cy = centre.dy;

    for (var i = 0; i < 6; i++) {
      final a = rotation + i * _step60;
      final ca = math.cos(a);
      final sa = math.sin(a);

      // Branche principale
      canvas.drawLine(
        Offset(cx, cy),
        Offset(cx + ca * r, cy + sa * r),
        trait,
      );

      // Rameau extérieur (V cristallin à 62 % du rayon)
      final bx1 = cx + ca * (r * 0.62);
      final by1 = cy + sa * (r * 0.62);
      final len1 = r * 0.34;
      canvas.drawLine(
        Offset(bx1, by1),
        Offset(bx1 + math.cos(a + _chevronAngle) * len1, by1 + math.sin(a + _chevronAngle) * len1),
        trait,
      );
      canvas.drawLine(
        Offset(bx1, by1),
        Offset(bx1 + math.cos(a - _chevronAngle) * len1, by1 + math.sin(a - _chevronAngle) * len1),
        trait,
      );

      // Second rameau intérieur pour les cristaux dendritiques plus grands
      if (doubleRameau && r >= 5.6) {
        final bx2 = cx + ca * (r * 0.34);
        final by2 = cy + sa * (r * 0.34);
        final len2 = r * 0.24;
        canvas.drawLine(
          Offset(bx2, by2),
          Offset(bx2 + math.cos(a + _chevronAngle) * len2, by2 + math.sin(a + _chevronAngle) * len2),
          trait,
        );
        canvas.drawLine(
          Offset(bx2, by2),
          Offset(bx2 + math.cos(a - _chevronAngle) * len2, by2 + math.sin(a - _chevronAngle) * len2),
          trait,
        );
      }
    }

    // Petit cœur hexagonal pour les flocons étoiles
    if (!doubleRameau && r >= 5.2) {
      final hr = r * 0.28;
      final hex = Path();
      for (var i = 0; i < 6; i++) {
        final a = rotation + i * _step60;
        final pt = Offset(cx + math.cos(a) * hr, cy + math.sin(a) * hr);
        if (i == 0) {
          hex.moveTo(pt.dx, pt.dy);
        } else {
          hex.lineTo(pt.dx, pt.dy);
        }
      }
      hex.close();
      canvas.drawPath(hex, trait);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final trait = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    for (final f in flocons) {
      final yNorm = (f.phaseY + t * f.vitesse) % 1.0;
      // Fondu progressif vers le bas pour ne jamais gêner la lecture du contenu.
      final fadeBas = (1.0 - yNorm).clamp(0.0, 1.0);
      final alpha = f.opacite * fadeBas;
      if (alpha <= 0.025) continue;

      final x = (f.xBase + math.sin((yNorm * 2.0 * math.pi) + f.phaseY * 6.0) * f.amplitudeX) * size.width;
      final y = yNorm * size.height;

      final couleur = f.estDore
          ? (isDark ? const Color(0xFFE6C35C) : const Color(0xFFC59B27))
          : (isDark ? const Color(0xFFFFF8EE) : const Color(0xFFA86475));

      trait
        ..color = couleur.withValues(alpha: alpha)
        ..strokeWidth = math.max(0.85, f.rayon * 0.14);

      final rotation = f.angleInit + t * math.pi * 2.0 * f.vitesseRot;
      _dessinerCristal(canvas, Offset(x, y), f.rayon, rotation, f.doubleRameau, trait);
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
