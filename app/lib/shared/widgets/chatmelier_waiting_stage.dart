import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../utils/app_motion.dart';
import '../utils/langue.dart';

/// Les trois mascottes animées de l'app (WebP déjà livrés) : le détective (une étiquette, une recherche),
/// le sommelier (une réponse, une histoire), la carte (une carte de restaurant, un import).
enum Mascotte {
  detective('assets/animations/loader_detective_square.webp'),
  sommelier('assets/animations/loader_sommelier_square.webp'),
  carte('assets/animations/loader_menu_scan_square.webp');

  final String chemin;
  const Mascotte(this.chemin);
}

/// Scène : au centre d'un écran ou d'une feuille, la mascotte en grand. Compact : dans un bandeau, une ligne.
enum FormatDAttente { scene, compact }

/// L'attente de Chatmelier, la même partout (03/12) : une mascotte qui travaille, une phrase qui dit quoi
/// (une nouvelle toutes les 2,6 s), une fine barre dorée, trois points dorés. Plus un rond gris nu pendant
/// 3 à 45 secondes. Mouvement réduit : le logo fixe, la première phrase, rien ne bouge.
class ChatmelierWaitingStage extends StatefulWidget {
  final Mascotte mascotte;
  final FormatDAttente format;

  /// Les phrases qui tournent ; une seule, elle reste.
  final List<Phrase> phrases;

  /// Une progression connue (0 à 1), sinon la barre file sans fin. Sans barre : [barre] faux.
  final double? progression;
  final bool barre;

  /// Une ligne fixe sous les phrases (un compteur, « 12 / 40 bouteilles »).
  final String? detail;

  /// La couleur de la barre (or par défaut).
  final Color? couleurDeBarre;

  const ChatmelierWaitingStage({
    super.key,
    required this.mascotte,
    required this.phrases,
    this.format = FormatDAttente.scene,
    this.progression,
    this.barre = true,
    this.detail,
    this.couleurDeBarre,
  });

  const ChatmelierWaitingStage.compact({
    super.key,
    required this.mascotte,
    required this.phrases,
    this.progression,
    this.barre = false,
    this.detail,
    this.couleurDeBarre,
  }) : format = FormatDAttente.compact;

  static const or = Color(0xFFD4AF37);

  @override
  State<ChatmelierWaitingStage> createState() => _ChatmelierWaitingStageState();
}

class _ChatmelierWaitingStageState extends State<ChatmelierWaitingStage> with SingleTickerProviderStateMixin {
  int _indice = 0;
  Timer? _rotation;
  late final AnimationController _points = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  bool _reduit = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimations();
  }

  /// Les phrases peuvent changer en route (une étape qui avance) : la rotation suit (03/12).
  @override
  void didUpdateWidget(covariant ChatmelierWaitingStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimations();
  }

  /// Points et rotation des phrases, selon le mouvement permis et le nombre de phrases ; jamais de division
  /// par zéro quand la liste se vide.
  void _syncAnimations() {
    final reduit = AppMotion.reduit(context);
    _reduit = reduit;
    final n = widget.phrases.length;
    _indice = n == 0 ? 0 : _indice % n;
    if (reduit) {
      _points
        ..stop()
        ..value = 1;
    } else if (!_points.isAnimating) {
      _points.repeat();
    }
    final tourner = !reduit && n > 1;
    if (!tourner) {
      _rotation?.cancel();
      _rotation = null;
    } else {
      _rotation ??= Timer.periodic(const Duration(milliseconds: 2600), (_) {
        final m = widget.phrases.length;
        if (mounted && m > 1) setState(() => _indice = (_indice + 1) % m);
      });
    }
  }

  @override
  void dispose() {
    _rotation?.cancel();
    _points.dispose();
    super.dispose();
  }

  Widget _image(double taille) {
    final logo = Image.asset('assets/images/logo_transparent_128.png', width: taille, height: taille, fit: BoxFit.contain);
    if (_reduit) return logo;
    return Image.asset(
      widget.mascotte.chemin,
      width: taille,
      height: taille,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => logo,
    );
  }

  Widget _phrase(TextStyle? style, TextAlign align, bool isFr) {
    final texte = widget.phrases.isEmpty ? '' : widget.phrases[_indice % widget.phrases.length].dans(isFr);
    return AnimatedSwitcher(
      duration: _reduit ? Duration.zero : const Duration(milliseconds: 400),
      transitionBuilder: (enfant, anim) => FadeTransition(opacity: anim, child: enfant),
      child: Text(texte, key: ValueKey('$_indice-$isFr'), textAlign: align, style: style),
    );
  }

  Widget _troisPoints() => AnimatedBuilder(
        animation: _points,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Opacity(
                  opacity: _reduit ? 0.8 : 0.35 + 0.65 * (((_points.value * 3 - i) % 3) < 1 ? 1 : 0),
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: const BoxDecoration(color: ChatmelierWaitingStage.or, shape: BoxShape.circle),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget? _laBarre(double? largeur) {
    if (!widget.barre) return null;
    // Sans mouvement, une barre qui file n'a pas de sens : on ne garde qu'une progression connue.
    if (_reduit && widget.progression == null) return null;
    return SizedBox(
      width: largeur,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: widget.progression,
          minHeight: 3,
          color: widget.couleurDeBarre ?? ChatmelierWaitingStage.or,
          backgroundColor: ChatmelierWaitingStage.or.withValues(alpha: widget.couleurDeBarre == null ? 0.15 : 0.35),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = Localizations.maybeLocaleOf(context);
    final appL10n = AppLocalizations.of(context);
    final isFr = appL10n != null ? (loc?.languageCode ?? appL10n.localeName) == 'fr' : Langue.estFr;
    final semantique = widget.phrases.isEmpty ? null : widget.phrases.first.dans(isFr);
    if (widget.format == FormatDAttente.compact) {
      final barre = _laBarre(null);
      return Semantics(
        liveRegion: true,
        label: semantique,
        child: Row(
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(14), child: _image(60)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _phrase(theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600), TextAlign.start, isFr),
                  if (widget.detail != null)
                    Text(widget.detail!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 6),
                  if (barre != null) barre else _troisPoints(),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final barre = _laBarre(176);
    return Semantics(
      liveRegion: true,
      label: semantique,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: DecoratedBox(
              // Devant l'image (03/12) : derrière, le WebP opaque la cachait.
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: Border.all(color: ChatmelierWaitingStage.or.withValues(alpha: 0.55), width: 1.5),
                borderRadius: BorderRadius.circular(24),
              ),
              child: _image(164),
            ),
          ),
          if (barre != null) ...[const SizedBox(height: 14), barre],
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _phrase(theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600, height: 1.3), TextAlign.center, isFr),
          ),
          if (widget.detail != null) ...[
            const SizedBox(height: 4),
            Text(widget.detail!, textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
          const SizedBox(height: 10),
          _troisPoints(),
        ],
      ),
    );
  }
}


/// Une pilule d'attente (03/12) : ce qui se termine pendant qu'on lit (« Finalisation des cépages et de la
/// garde… »), une phrase et trois points dorés. Mouvement réduit : immobile.
class PiluleDAttente extends StatefulWidget {
  final String texte;
  const PiluleDAttente(this.texte, {super.key});

  @override
  State<PiluleDAttente> createState() => _PiluleDAttenteState();
}

class _PiluleDAttenteState extends State<PiluleDAttente> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduit(context)) {
      _c
        ..stop()
        ..value = 1;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      label: widget.texte,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: ChatmelierWaitingStage.or.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: ChatmelierWaitingStage.or.withValues(alpha: 0.6)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _c,
              builder: (context, _) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 3; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: Opacity(
                        opacity: AppMotion.reduit(context) ? 0.8 : 0.35 + 0.65 * (((_c.value * 3 - i) % 3) < 1 ? 1 : 0),
                        child: Container(width: 5, height: 5, decoration: const BoxDecoration(color: ChatmelierWaitingStage.or, shape: BoxShape.circle)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(child: Text(widget.texte, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
          ],
        ),
      ),
    );
  }
}
