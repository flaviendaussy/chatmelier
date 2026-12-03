import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/utils/app_motion.dart';

/// Le viseur du scan (03/12) : quatre coins dorés et un discret faisceau qui descend, plutôt qu'un cadre
/// blanc fermé. Mouvement réduit : les coins seuls.
class ViseurDore extends StatefulWidget {
  final double largeur;
  final double hauteur;
  final Widget? child;

  const ViseurDore({super.key, required this.largeur, required this.hauteur, this.child});

  @override
  State<ViseurDore> createState() => _ViseurDoreState();
}

class _ViseurDoreState extends State<ViseurDore> with SingleTickerProviderStateMixin {
  late final AnimationController _faisceau = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduit(context)) {
      _faisceau.stop();
    } else if (!_faisceau.isAnimating) {
      _faisceau.repeat();
    }
  }

  @override
  void dispose() {
    _faisceau.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduit = AppMotion.reduit(context);
    return SizedBox(
      width: widget.largeur,
      height: widget.hauteur,
      child: AnimatedBuilder(
        animation: _faisceau,
        builder: (context, enfant) => CustomPaint(
          painter: _CoinsEtFaisceau(position: reduit ? null : _faisceau.value),
          child: enfant,
        ),
        child: widget.child,
      ),
    );
  }
}

class _CoinsEtFaisceau extends CustomPainter {
  static const or = Color(0xFFD4AF37);

  /// De 0 (en haut) à 1 (en bas) ; nul : pas de faisceau.
  final double? position;
  const _CoinsEtFaisceau({this.position});

  @override
  void paint(Canvas canvas, Size size) {
    const longueur = 34.0;
    const rayon = 20.0;
    final trait = Paint()
      ..color = or
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    void coin(Offset o, double sx, double sy) {
      final chemin = Path()
        ..moveTo(o.dx, o.dy + sy * longueur)
        ..lineTo(o.dx, o.dy + sy * rayon)
        ..quadraticBezierTo(o.dx, o.dy, o.dx + sx * rayon, o.dy)
        ..lineTo(o.dx + sx * longueur, o.dy);
      canvas.drawPath(chemin, trait);
    }

    coin(Offset.zero, 1, 1);
    coin(Offset(size.width, 0), -1, 1);
    coin(Offset(0, size.height), 1, -1);
    coin(Offset(size.width, size.height), -1, -1);

    final p = position;
    if (p == null) return;
    // Un aller-retour doux, plus lent aux bords.
    final t = 0.5 - 0.5 * math.cos(p * 2 * math.pi);
    final y = 16 + t * (size.height - 32);
    final faisceau = Paint()
      ..shader = LinearGradient(colors: [or.withValues(alpha: 0), or.withValues(alpha: 0.55), or.withValues(alpha: 0)])
          .createShader(Rect.fromLTWH(12, y - 1, size.width - 24, 2));
    canvas.drawRect(Rect.fromLTWH(12, y - 1, size.width - 24, 2), faisceau);
  }

  @override
  bool shouldRepaint(_CoinsEtFaisceau old) => old.position != position;
}
