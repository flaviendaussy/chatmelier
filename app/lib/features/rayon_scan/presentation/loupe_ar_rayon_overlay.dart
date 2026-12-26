import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../domain/enrichisseur_rayon.dart';
import '../domain/rayon_scanne.dart';
import '../domain/tracker_ar_rayon.dart';
import 'placement_bulles_rayon.dart';

/// Filtre rapide sur le viseur Loupe AR Live (V3).
enum FiltreLoupeAr {
  tout,
  top,
  promos,
  envies,
}

/// Couche visuelle 60 fps de la V3 « Loupe AR Live » :
/// - Crochets dorés verrouillés autour des bouteilles suivies (couronne dorée sur le #1 visible) ;
/// - Filets de liaison + bulles flottantes anti-collision 2D (max 6 à l'écran) ;
/// - Cadre de détection avec balayage radar doré animé pendant la lecture IA ;
/// - Mini-carte 1 tap en bas (score, prix, promo, apogée) → ouvre `FicheBouteilleRayonSheet`.
class LoupeArRayonOverlay extends StatelessWidget {
  final EtatSuiviAr etat;
  final List<AncreBouteilleAr> ancresFiltrees;
  final bool analyseEnCours;
  final bool plafondAtteint;
  final bool reseauLent;
  final int zonesAnalysees;
  final FiltreLoupeAr filtre;
  final AncreBouteilleAr? selection;
  final VoidCallback onFermer;
  final ValueChanged<FiltreLoupeAr> onChangerFiltre;
  final ValueChanged<AncreBouteilleAr> onSelectionner;
  final ValueChanged<AncreBouteilleAr> onOuvrirFiche;
  final VoidCallback onFermerSelection;
  final VoidCallback onBasculerPhoto;

  const LoupeArRayonOverlay({
    super.key,
    required this.etat,
    required this.ancresFiltrees,
    required this.analyseEnCours,
    required this.plafondAtteint,
    required this.reseauLent,
    required this.zonesAnalysees,
    required this.filtre,
    required this.selection,
    required this.onFermer,
    required this.onChangerFiltre,
    required this.onSelectionner,
    required this.onOuvrirFiche,
    required this.onFermerSelection,
    required this.onBasculerPhoto,
  });

  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFC9A84C);
  static const _emeraude = Color(0xFF00897B);

  @override
  Widget build(BuildContext context) {
    final visibles = _selectionnerNonChevauchantes(ancresFiltrees);
    final meilleurId = visibles.isNotEmpty ? visibles.first.bouteille.vin.id : null;
    final topPad = MediaQuery.paddingOf(context).top;
    final botPad = MediaQuery.paddingOf(context).bottom;

    return Stack(
      children: [
        // 1. Crochets dorés + filets + bulles ancrées 60 fps sans collision
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth;
              final h = c.maxHeight;
              final placements = SolveurBullesRayon.resoudre(
                cibles: [
                  for (final a in visibles)
                    CibleBulleRayon(
                      id: a.bouteille.vin.id,
                      ancre: Offset(a.centre.dx * w, a.centre.dy * h),
                      deuxLignes: a.bouteille.envie != null || a.bouteille.vin.id == meilleurId,
                      miseEnAvant: a.bouteille.envie != null || a.bouteille.vin.id == meilleurId,
                    ),
                ],
                largeur: w,
                hauteur: h,
                margeHaut: topPad + 114,
                margeBas: botPad + (selection != null ? 228 : 162),
                largeurBulle: 152,
              );
              final parId = {for (final p in placements) p.id: p};

              return AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: etat.suiviValide ? 1.0 : 0.25,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (visibles.isNotEmpty)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _CrochetsArPainter(
                              items: [
                                for (final a in visibles)
                                  (
                                    rect: Rect.fromLTRB(a.xmin * w, a.ymin * h, a.xmax * w, a.ymax * h),
                                    vedette: a.bouteille.vin.id == meilleurId || a.bouteille.envie != null,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (placements.isNotEmpty)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: LignesAncrageRayonPainter(
                              placements: placements,
                              idFocalise: selection?.bouteille.vin.id,
                            ),
                          ),
                        ),
                      ),
                    for (final ancre in visibles)
                      if (parId[ancre.bouteille.vin.id] case final pl?)
                        _bulleAncree(
                          context,
                          ancre,
                          pl,
                          estMeilleur: ancre.bouteille.vin.id == meilleurId,
                          estSelectionne: selection?.bouteille.vin.id == ancre.bouteille.vin.id,
                        ),
                  ],
                ),
              );
            },
          ),
        ),

        // 2. Cadre central de stabilisation (0,4 s) + faisceau radar doré pendant la lecture IA
        if (!plafondAtteint && (!etat.zoneCouranteCouverte || analyseEnCours))
          Center(
            child: IgnorePointer(
              child: _CadreScanArAnime(
                analyseEnCours: analyseEnCours,
                progressionStabilite: etat.progressionStabilite,
              ),
            ),
          ),

        // 3. Indice discret de décalage quand la zone courante est déjà lue
        if (etat.zoneCouranteCouverte && !analyseEnCours && !plafondAtteint && selection == null)
          Positioned(
            right: 14,
            top: MediaQuery.sizeOf(context).height * 0.46,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _or.withValues(alpha: 0.55)),
                ),
                child: Text(
                  tr('→ Décalez pour scanner la suite', '→ Pan to scan next'),
                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),

        // 4. HUD supérieur : Fermer · INTERNE · compteur zones · Tout/Top/Promos/Envies + alerte réseau lent
        Positioned(
          top: topPad + 10,
          left: 12,
          right: 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                          tooltip: tr('Fermer', 'Close'),
                          icon: const Icon(Icons.close, color: Colors.white, size: 22),
                          onPressed: onFermer,
                        ),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: _or,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  tr('INTERNE', 'INTERNAL'),
                                  style: const TextStyle(
                                    color: Colors.black,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.7,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                etat.ancres.isNotEmpty
                                    ? tr('{n} vins ancrés · {z}/{max} zones', '{n} wines anchored · {z}/{max} zones', {
                                        'n': etat.ancres.length,
                                        'z': zonesAnalysees,
                                        'max': TrackerArRayon.maxZonesParSession,
                                      })
                                    : tr('Loupe AR · visez 8 à 12 bouteilles', 'AR Loupe · aim at 8–12 bottles'),
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 32),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _chipFiltre(tr('Tout', 'All'), FiltreLoupeAr.tout),
                          const SizedBox(width: 6),
                          _chipFiltre(tr('Top', 'Top'), FiltreLoupeAr.top),
                          const SizedBox(width: 6),
                          _chipFiltre(tr('Promos', 'Deals'), FiltreLoupeAr.promos, accent: _emeraude),
                          const SizedBox(width: 6),
                          _chipFiltre(tr('Envies', 'Wishlist'), FiltreLoupeAr.envies, accent: _or),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (reseauLent) ...[
                const SizedBox(height: 8),
                GestureDetector(
                  key: const Key('ar_bascule_photo'),
                  onTap: onBasculerPhoto,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE65100).withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      tr('Réseau lent en magasin — toucher pour passer en mode Photo',
                          'Slow store network — tap to switch to Photo mode'),
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        // 5. Mini-carte 1 tap en bas au-dessus de la barre de mode
        if (selection case final sel?)
          Positioned(
            left: 14,
            right: 14,
            bottom: botPad + 148,
            child: _miniCarteSelection(context, sel),
          ),
      ],
    );
  }

  Widget _chipFiltre(String label, FiltreLoupeAr valeur, {Color accent = _bordeaux}) {
    final actif = filtre == valeur;
    return GestureDetector(
      key: Key('ar_filtre_${valeur.name}'),
      onTap: () {
        HapticFeedback.selectionClick();
        onChangerFiltre(valeur);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
        decoration: BoxDecoration(
          color: actif ? accent : Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: actif ? (accent == _or ? Colors.black : Colors.white) : Colors.white70,
            fontSize: 11.5,
            fontWeight: actif ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _bulleAncree(
    BuildContext context,
    AncreBouteilleAr ancre,
    PlacementBulle placement, {
    required bool estMeilleur,
    required bool estSelectionne,
  }) {
    final b = ancre.bouteille;
    final v = b.vin;
    final estEnCave = v.pontDeCave?.type == TypeDeLien.enCave;
    final estPromo = b.aUnePromo && b.envie == null;
    final fond = estEnCave
        ? const Color(0xFF3E444D).withValues(alpha: 0.94)
        : estPromo
            ? _emeraude.withValues(alpha: 0.95)
            : _bordeaux.withValues(alpha: 0.95);

    final parts = <String>[
      if (v.userMatchScore != null) '${v.userMatchScore!.round()} %',
      if (b.badgePromoCourt case final p?) p,
      if ((v.bottlePrice ?? 0) > 0) v.formaterPrix(v.bottlePrice!),
    ];
    final texte = estEnCave && parts.isEmpty
        ? tr('En cave', 'In cellar')
        : (parts.isNotEmpty ? parts.join(' · ') : v.name);

    return Stack(
      children: [
        Positioned(
          left: placement.ancre.dx - 5.5,
          top: placement.ancre.dy - 5.5,
          child: IgnorePointer(
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: (b.envie != null || estMeilleur) ? _or : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: _bordeaux, width: 2),
              ),
            ),
          ),
        ),
        Positioned(
          left: placement.rect.left,
          top: placement.rect.top,
          child: GestureDetector(
            key: Key('ar_bulle_${v.id}'),
            onTap: () {
              HapticFeedback.lightImpact();
              onSelectionner(ancre);
            },
            child: AnimatedScale(
              duration: const Duration(milliseconds: 160),
              scale: estSelectionne ? 1.06 : 1.0,
              child: Container(
                constraints: BoxConstraints(maxWidth: placement.rect.width + 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: fond,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: (b.envie != null || estMeilleur || estSelectionne)
                        ? _or
                        : Colors.white.withValues(alpha: 0.5),
                    width: (b.envie != null || estMeilleur || estSelectionne) ? 1.8 : 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (estMeilleur || estSelectionne)
                          ? _or.withValues(alpha: 0.42)
                          : Colors.black54,
                      blurRadius: (estMeilleur || estSelectionne) ? 12 : 8,
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      texte,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                    if (b.envie != null)
                      Text(
                        '★ ${tr('Envie', 'Wishlist')}',
                        style: const TextStyle(color: Color(0xFFF7DC8B), fontWeight: FontWeight.w700, fontSize: 10.5),
                      )
                    else if (estMeilleur)
                      Text(
                        '★ #1 ${v.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFF7DC8B), fontWeight: FontWeight.w700, fontSize: 10),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _miniCarteSelection(BuildContext context, AncreBouteilleAr ancre) {
    final b = ancre.bouteille;
    final v = b.vin;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final resume = <String>[
      if (v.userMatchScore != null) '${v.userMatchScore!.round()} %',
      if ((v.bottlePrice ?? 0) > 0) v.formaterPrix(v.bottlePrice!),
      if (b.badgePromoCourt case final p?) p,
      if (b.apogee?.statut == StatutApogeeRayon.apogee)
        tr('Apogée', 'Peak')
      else if (b.apogee?.estPretPourCeSoir == true)
        tr('Prêt ce soir', 'Ready tonight')
      else if (b.apogee?.statut == StatutApogeeRayon.aEncaver)
        tr('À encaver', 'Cellar'),
      if (b.envie != null) tr('Liste d\'envies', 'Wishlist'),
    ].join(' · ');

    return Material(
      key: const Key('ar_mini_carte'),
      color: isDark ? const Color(0xFF1F1A22) : const Color(0xFFFAF7F2),
      borderRadius: BorderRadius.circular(18),
      elevation: 12,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _or.withValues(alpha: 0.45)),
        ),
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${v.name}${v.vintage != null ? ' ${v.vintage}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  if (v.producer.trim().isNotEmpty &&
                      !v.name.toLowerCase().contains(v.producer.trim().toLowerCase()))
                    Text(
                      v.producer.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: isDark ? Colors.white60 : Colors.black54),
                    ),
                  if (resume.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        resume,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: accentLisible(context, _bordeaux)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const Key('ar_ouvrir_fiche'),
              style: FilledButton.styleFrom(
                backgroundColor: _bordeaux,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: Size.zero,
              ),
              onPressed: () => onOuvrirFiche(ancre),
              child: Text(tr('Fiche →', 'Details →'), style: const TextStyle(fontSize: 12.5)),
            ),
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: const Icon(Icons.close, size: 18),
              onPressed: onFermerSelection,
            ),
          ],
        ),
      ),
    );
  }

  static List<AncreBouteilleAr> _selectionnerNonChevauchantes(List<AncreBouteilleAr> toutes) {
    final visibles = [for (final a in toutes) if (a.estVisible) a]
      ..sort((a, b) => EnrichisseurRayon.scoreComposite(b.bouteille)
          .compareTo(EnrichisseurRayon.scoreComposite(a.bouteille)));
    final retenues = <AncreBouteilleAr>[];
    for (final cand in visibles) {
      if (retenues.length >= 6) break;
      final tropProche = retenues.any((r) =>
          (cand.centre.dx - r.centre.dx).abs() < 0.14 && (cand.centre.dy - r.centre.dy).abs() < 0.08);
      if (!tropProche) retenues.add(cand);
    }
    return retenues;
  }
}

/// Cadre central animé avec faisceau radar doré pendant l'analyse IA en direct.
class _CadreScanArAnime extends StatefulWidget {
  final bool analyseEnCours;
  final double progressionStabilite;

  const _CadreScanArAnime({
    required this.analyseEnCours,
    required this.progressionStabilite,
  });

  @override
  State<_CadreScanArAnime> createState() => _CadreScanArAnimeState();
}

class _CadreScanArAnimeState extends State<_CadreScanArAnime> with SingleTickerProviderStateMixin {
  static const _or = Color(0xFFC9A84C);
  late final AnimationController _radar = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
  );

  @override
  void initState() {
    super.initState();
    if (widget.analyseEnCours) _radar.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _CadreScanArAnime oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.analyseEnCours && !oldWidget.analyseEnCours) {
      _radar.repeat(reverse: true);
    } else if (!widget.analyseEnCours && oldWidget.analyseEnCours) {
      _radar.stop();
      _radar.reset();
    }
  }

  @override
  void dispose() {
    _radar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: 248,
        height: 280,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _or.withValues(alpha: widget.analyseEnCours ? 0.95 : 0.62),
            width: widget.analyseEnCours ? 2.2 : 1.4,
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (widget.analyseEnCours)
              AnimatedBuilder(
                animation: _radar,
                builder: (_, __) {
                  final y = 14 + _radar.value * (280 - 28);
                  return Positioned(
                    top: y,
                    left: 8,
                    right: 8,
                    child: Container(
                      height: 3,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            _or.withValues(alpha: 0.0),
                            _or,
                            const Color(0xFFFFE7A3),
                            _or,
                            _or.withValues(alpha: 0.0),
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(color: _or.withValues(alpha: 0.75), blurRadius: 12, spreadRadius: 2),
                        ],
                      ),
                    ),
                  );
                },
              ),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!widget.analyseEnCours && widget.progressionStabilite > 0.05)
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: CircularProgressIndicator(
                      value: widget.progressionStabilite,
                      color: _or,
                      backgroundColor: Colors.white24,
                      strokeWidth: 3.0,
                    ),
                  ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    widget.analyseEnCours
                        ? tr('Zone stabilisée · lecture en direct…', 'Zone locked · live reading…')
                        : tr('Ralentissez 0,4 s pour lire cette zone', 'Hold steady 0.4s to read this zone'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CrochetsArPainter extends CustomPainter {
  final List<({Rect rect, bool vedette})> items;
  const _CrochetsArPainter({required this.items});

  @override
  void paint(Canvas canvas, Size size) {
    for (final item in items) {
      final r = item.rect.inflate(3);
      final len = math.min(18.0, math.min(r.width, r.height) * 0.34);
      final paint = Paint()
        ..color = item.vedette
            ? const Color(0xFFFFD86B)
            : const Color(0xFFC9A84C).withValues(alpha: 0.78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = item.vedette ? 2.6 : 1.9
        ..strokeCap = StrokeCap.round;

      if (item.vedette) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(8)),
          Paint()..color = const Color(0xFFC9A84C).withValues(alpha: 0.11),
        );
      }

      canvas.drawLine(r.topLeft, r.topLeft + Offset(len, 0), paint);
      canvas.drawLine(r.topLeft, r.topLeft + Offset(0, len), paint);
      canvas.drawLine(r.topRight, r.topRight + Offset(-len, 0), paint);
      canvas.drawLine(r.topRight, r.topRight + Offset(0, len), paint);
      canvas.drawLine(r.bottomLeft, r.bottomLeft + Offset(len, 0), paint);
      canvas.drawLine(r.bottomLeft, r.bottomLeft + Offset(0, -len), paint);
      canvas.drawLine(r.bottomRight, r.bottomRight + Offset(-len, 0), paint);
      canvas.drawLine(r.bottomRight, r.bottomRight + Offset(0, -len), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CrochetsArPainter old) => old.items != items;
}
