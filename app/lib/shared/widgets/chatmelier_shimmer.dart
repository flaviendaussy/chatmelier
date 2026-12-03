import 'package:flutter/material.dart';

import '../utils/app_motion.dart';

/// Les squelettes de chargement (03/12) : la forme de l'écran qui arrive, plutôt qu'un écran vide et un rond
/// gris. Un seul contrôleur d'animation par écran ([ChatmelierShimmer]) que tous les os partagent — jamais un
/// par carte ; immobiles quand le téléphone demande moins de mouvement.
class ChatmelierShimmer extends StatefulWidget {
  final Widget child;
  const ChatmelierShimmer({super.key, required this.child});

  /// La lueur partagée, de 0 à 1 ; nulle hors d'un [ChatmelierShimmer] (l'os reste alors immobile).
  static Animation<double>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LueurPartagee>()?.lueur;

  @override
  State<ChatmelierShimmer> createState() => _ChatmelierShimmerState();
}

class _ChatmelierShimmerState extends State<ChatmelierShimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduit(context)) {
      _c
        ..stop()
        ..value = 0.5;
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
  Widget build(BuildContext context) => _LueurPartagee(lueur: _c, child: widget.child);
}

class _LueurPartagee extends InheritedWidget {
  final Animation<double> lueur;
  const _LueurPartagee({required this.lueur, required super.child});

  @override
  bool updateShouldNotify(_LueurPartagee old) => old.lueur != lueur;
}

/// Un os : un rectangle arrondi que la lueur partagée traverse.
class OsDeSquelette extends StatelessWidget {
  final double? largeur;
  final double hauteur;
  final double rayon;

  const OsDeSquelette({super.key, this.largeur, this.hauteur = 14, this.rayon = 8});

  @override
  Widget build(BuildContext context) {
    final sombre = Theme.of(context).brightness == Brightness.dark;
    final base = sombre ? Colors.white.withValues(alpha: 0.07) : Colors.black.withValues(alpha: 0.06);
    final clair = sombre ? Colors.white.withValues(alpha: 0.14) : Colors.black.withValues(alpha: 0.11);
    final lueur = ChatmelierShimmer.of(context);
    Widget os(double t) => Container(
          width: largeur,
          height: hauteur,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(rayon),
            gradient: LinearGradient(
              begin: Alignment(-1.0 + 3 * t - 1, 0),
              end: Alignment(1.0 + 3 * t - 1, 0),
              colors: [base, clair, base],
            ),
          ),
        );
    if (lueur == null) return os(0.5);
    return AnimatedBuilder(animation: lueur, builder: (context, _) => os(lueur.value));
  }
}

/// Une liste qui arrive : [lignes] cartes (une vignette, deux lignes de texte), dans sa propre lueur.
class SqueletteDeListe extends StatelessWidget {
  final int lignes;
  final bool avecVignette;
  final EdgeInsets padding;

  const SqueletteDeListe({super.key, this.lignes = 6, this.avecVignette = true, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    return ChatmelierShimmer(
      child: Semantics(
        label: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
        child: ListView.separated(
          padding: padding,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: lignes,
          separatorBuilder: (_, __) => const SizedBox(height: 14),
          itemBuilder: (context, i) => Row(
            children: [
              if (avecVignette) ...[const OsDeSquelette(largeur: 52, hauteur: 64, rayon: 12), const SizedBox(width: 14)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FractionallySizedBox(widthFactor: i.isEven ? 0.8 : 0.65, child: const OsDeSquelette(hauteur: 15)),
                    const SizedBox(height: 8),
                    FractionallySizedBox(widthFactor: i.isEven ? 0.5 : 0.6, child: const OsDeSquelette(hauteur: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Une page qui arrive (fiche, profil, statistiques) : un grand bloc, puis des lignes.
class SqueletteDePage extends StatelessWidget {
  final double hauteurDuHaut;
  const SqueletteDePage({super.key, this.hauteurDuHaut = 200});

  @override
  Widget build(BuildContext context) {
    return ChatmelierShimmer(
      child: Semantics(
        label: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
        child: ListView(
          padding: const EdgeInsets.all(16),
          physics: const NeverScrollableScrollPhysics(),
          children: [
            OsDeSquelette(hauteur: hauteurDuHaut, rayon: 18),
            const SizedBox(height: 18),
            const FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: 0.6, child: OsDeSquelette(hauteur: 20)),
            const SizedBox(height: 12),
            for (var i = 0; i < 5; i++) ...[
              FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: i.isEven ? 0.95 : 0.8, child: const OsDeSquelette()),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 8),
            const Row(children: [
              Expanded(child: OsDeSquelette(hauteur: 72, rayon: 14)),
              SizedBox(width: 12),
              Expanded(child: OsDeSquelette(hauteur: 72, rayon: 14)),
            ]),
          ],
        ),
      ),
    );
  }
}
