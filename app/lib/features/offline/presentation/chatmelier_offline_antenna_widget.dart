import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/widgets/chatmelier_loader.dart';

/// L'écran « pas de réseau » : le Chatmelier animé, ce qui se passe, et de quoi réessayer.
///
/// Le dessin d'un chat tendant sa bouteille comme une antenne a laissé place au Chatmelier
/// des autres écrans d'attente (16/10).
class ChatmelierOfflineAntennaWidget extends StatefulWidget {
  final String title;
  final String message;
  final VoidCallback? onRetry;
  final bool compact;

  const ChatmelierOfflineAntennaWidget({
    super.key,
    this.title = 'Recherche de réseau...',
    this.message = 'Chatmelier tend le goulot de sa bouteille façon antenne pour capter le signal !',
    this.onRetry,
    this.compact = false,
  });

  @override
  State<ChatmelierOfflineAntennaWidget> createState() => _ChatmelierOfflineAntennaWidgetState();
}

class _ChatmelierOfflineAntennaWidgetState extends State<ChatmelierOfflineAntennaWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ondes = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Qui a coupé les animations voit les ondes, immobiles.
    if (MediaQuery.disableAnimationsOf(context)) {
      _ondes
        ..stop()
        ..value = 0.7;
    } else if (!_ondes.isAnimating) {
      _ondes.repeat();
    }
  }

  @override
  void dispose() {
    _ondes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Center(
      child: Padding(
        padding: EdgeInsets.all(widget.compact ? 12 : 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Le Chatmelier animé, comme sur les autres écrans d'attente (16/10), à la place du
            // dessin du chat à l'antenne.
            // Des ondes partent de lui : il cherche du réseau (Flavien, 22/12).
            CustomPaint(
              foregroundPainter: _OndesDeRecherche(_ondes),
              child: Padding(
                padding: const EdgeInsets.only(top: 34),
                child: ChatmelierLoader(
                    type: ChatmelierLoaderType.reseau, size: widget.compact ? 120 : 170, title: null, subtitle: null),
              ),
            ),
            const SizedBox(height: 16),

            // Title
            Text(
              widget.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: accentLisible(context, const Color(0xFF8B1E3F)),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),

            // Description
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                widget.message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
            ),

            if (widget.onRetry != null) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: widget.onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF8B1E3F),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(tr('Tester la connexion', 'Test the connection'), style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Trois ondes qui montent du chameau, l'une après l'autre, puis s'effacent : le signe du Wi-Fi, qui cherche.
class _OndesDeRecherche extends CustomPainter {
  final Animation<double> avance;
  _OndesDeRecherche(this.avance) : super(repaint: avance);

  @override
  void paint(Canvas canvas, Size size) {
    final foyer = Offset(size.width / 2, 40);
    canvas.drawCircle(foyer, 3.5, Paint()..color = const Color(0xFFD4AF37));
    for (var i = 0; i < 3; i++) {
      final depuis = (avance.value - i * 0.2).clamp(0.0, 1.0);
      final force = depuis <= 0 ? 0.0 : (depuis < 0.2 ? depuis / 0.2 : 1 - ((depuis - 0.2) / 0.6).clamp(0.0, 1.0));
      if (force <= 0) continue;
      canvas.drawArc(
        Rect.fromCircle(center: foyer, radius: 12.0 + i * 10),
        -math.pi * 0.75,
        math.pi / 2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFD4AF37).withValues(alpha: force),
      );
    }
  }

  @override
  bool shouldRepaint(_OndesDeRecherche ancien) => false;
}
