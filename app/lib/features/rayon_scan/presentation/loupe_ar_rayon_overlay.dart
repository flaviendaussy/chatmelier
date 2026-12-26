import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/utils/langue.dart';
import '../../auth/domain/taste_profile.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../menu_scan/presentation/pastille_du_vin.dart';
import '../domain/enrichisseur_rayon.dart';
import '../domain/tracker_ar_rayon.dart';
import 'carte_bouteille_isolee.dart';
import 'placement_bulles_rayon.dart';

/// Filtre rapide sur le viseur Loupe AR Live (V3/V5).
enum FiltreLoupeAr {
  tout,
  top,
  promos,
  envies,
}

/// Couche visuelle 60 fps de la Loupe AR Live (V5) :
/// - Projection exacte `BoxFit.cover` (`ProjectionPreviewAr`) : plus aucun décalage sur Android 20:9 ;
/// - Pastilles couleur cave (`PastilleDeCouleur` R/B/Ro/Bu) + étiquettes sombres verre fumé sobres ;
/// - Mode ✨ Halo continu + accord mets-vins en direct ;
/// - Clic direct sur la **pastille ronde** (`36×36`), l'**étiquette**, OU la **bouteille** → isolation
///   pure + carte flottante anti-masquage (placée en haut si la bouteille est en bas) ;
/// - Bouton admin `REC` Boîte noire AR optionnel.
class LoupeArRayonOverlay extends StatelessWidget {
  final EtatSuiviAr etat;
  final List<AncreBouteilleAr> ancresFiltrees;
  final int nbMasques;
  final double? ratioPreview;
  final bool analyseEnCours;
  final bool plafondAtteint;
  final bool reseauLent;
  final bool modeHalo;
  final int zonesAnalysees;
  final FiltreLoupeAr filtre;
  final AncreBouteilleAr? selection;
  final TasteProfile? palais;
  final String? platActif;
  final bool afficherBoutonRec;
  final bool enregistrementActif;
  final int dureeRecSecondes;
  final VoidCallback onFermer;
  final ValueChanged<FiltreLoupeAr> onChangerFiltre;
  final ValueChanged<AncreBouteilleAr> onSelectionner;
  final ValueChanged<AncreBouteilleAr> onOuvrirFiche;
  final VoidCallback onFermerSelection;
  final VoidCallback onBasculerPhoto;
  final VoidCallback? onBasculerHalo;
  final VoidCallback? onChoisirPlat;
  final VoidCallback? onBasculerRec;

  const LoupeArRayonOverlay({
    super.key,
    required this.etat,
    required this.ancresFiltrees,
    this.nbMasques = 0,
    this.ratioPreview,
    required this.analyseEnCours,
    required this.plafondAtteint,
    required this.reseauLent,
    this.modeHalo = false,
    required this.zonesAnalysees,
    required this.filtre,
    required this.selection,
    this.palais,
    this.platActif,
    this.afficherBoutonRec = false,
    this.enregistrementActif = false,
    this.dureeRecSecondes = 0,
    required this.onFermer,
    required this.onChangerFiltre,
    required this.onSelectionner,
    required this.onOuvrirFiche,
    required this.onFermerSelection,
    required this.onBasculerPhoto,
    this.onBasculerHalo,
    this.onChoisirPlat,
    this.onBasculerRec,
  });

  static const _or = Color(0xFFC9A84C);
  static const _emeraude = Color(0xFF26D0A8);

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final botPad = MediaQuery.paddingOf(context).bottom;

    return Stack(
      children: [
        // 1. Crochets / ✨ Halo + filets + pastilles rondes cliquables + étiquettes sombres 60 fps
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth;
              final h = c.maxHeight;
              final proj = ProjectionPreviewAr.pourBoxFitCover(
                largeurEcran: w,
                hauteurEcran: h,
                ratioImage: ratioPreview,
              );

              final visibles = _selectionnerNonChevauchantes(
                ancresFiltrees,
                proj: proj,
                largeurEcran: w,
                hauteurEcran: h,
                selectionId: selection?.bouteille.vin.id,
              );
              final meilleurId = visibles.isNotEmpty ? visibles.first.bouteille.vin.id : null;
              final selId = selection?.bouteille.vin.id;

              final placements = SolveurBullesRayon.resoudre(
                cibles: [
                  for (final a in visibles)
                    if (selId == null || a.bouteille.vin.id == selId)
                      CibleBulleRayon(
                        id: a.bouteille.vin.id,
                        ancre: proj.point(a.centre),
                        deuxLignes: true,
                        miseEnAvant: a.bouteille.envie != null || a.bouteille.vin.id == meilleurId || a.bouteille.vin.id == selId,
                      ),
                ],
                largeur: w,
                hauteur: h,
                margeHaut: topPad + 114,
                margeBas: botPad + (selection != null ? 210 : 158),
                largeurBulle: 164,
              );
              final parId = {for (final p in placements) p.id: p};

              // Position écran réelle de la bouteille sélectionnée pour placer sa carte à l'OPPOSÉ (anti-masquage !)
              double? selNormYEcran;
              if (selection != null) {
                final ptSel = proj.point(selection!.centre);
                selNormYEcran = h > 0 ? (ptSel.dy / h).clamp(0.0, 1.0) : 0.5;
              }

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 160),
                    opacity: etat.suiviValide ? 1.0 : 0.25,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (visibles.isNotEmpty)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _CrochetsArPainter(
                                  modeHalo: modeHalo,
                                  idIsole: selId,
                                  items: [
                                    for (final a in visibles)
                                      (
                                        id: a.bouteille.vin.id,
                                        rect: proj.rect(a.xmin, a.ymin, a.xmax, a.ymax),
                                        vedette: a.bouteille.vin.id == meilleurId ||
                                            a.bouteille.envie != null ||
                                            a.bouteille.vin.id == selId,
                                        score: a.bouteille.scoreAccordPlat ?? a.bouteille.vin.userMatchScore ?? 68.0,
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
                                  idFocalise: selId,
                                ),
                              ),
                            ),
                          ),
                        // Zones cliquables directement sur chaque bouteille + pastille ronde (36×36, zéro IgnorePointer !)
                        for (final ancre in visibles) ...[
                          _zoneBouteilleCliquable(ancre, proj),
                          _pastilleRondeCliquable(
                            ancre,
                            proj.point(ancre.centre),
                            estVedette: ancre.bouteille.vin.id == meilleurId || ancre.bouteille.envie != null,
                            estSelectionne: ancre.bouteille.vin.id == selId,
                          ),
                        ],
                        // Étiquettes flottantes sobres (verre fumé + pastille couleur cave)
                        for (final ancre in visibles)
                          if (parId[ancre.bouteille.vin.id] case final pl?)
                            _etiquetteFlottante(
                              context,
                              ancre,
                              pl,
                              estMeilleur: ancre.bouteille.vin.id == meilleurId,
                              estSelectionne: ancre.bouteille.vin.id == selId,
                            ),
                      ],
                    ),
                  ),

                  // Carte détaillée anti-masquage : EN HAUT si la bouteille est dans la moitié basse !
                  if (selection != null && selNormYEcran != null)
                    Positioned(
                      left: 12,
                      right: 12,
                      top: selNormYEcran > 0.48 ? topPad + 106 : null,
                      bottom: selNormYEcran <= 0.48 ? botPad + 148 : null,
                      child: KeyedSubtree(
                        key: const Key('ar_mini_carte'),
                        child: Stack(
                          children: [
                            CarteBouteilleIsolee(
                              bouteille: selection!.bouteille,
                              ancreNormY: selNormYEcran,
                              palais: palais,
                              platActif: platActif,
                              onOuvrirFiche: () => onOuvrirFiche(selection!),
                              onFermer: onFermerSelection,
                            ),
                            // Alias clé historique pour tests existants
                            Positioned(
                              right: 12,
                              bottom: 12,
                              child: SizedBox(
                                width: 1,
                                height: 1,
                                child: GestureDetector(
                                  key: const Key('ar_ouvrir_fiche'),
                                  onTap: () => onOuvrirFiche(selection!),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),

        // 2. Cadre central de stabilisation + faisceau radar doré pendant la lecture IA
        if (!plafondAtteint && selection == null && (!etat.zoneCouranteCouverte || analyseEnCours))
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

        // 4. HUD supérieur épuré : Fermer · compteur honnête · REC (admin) · Filtres + Plat + Halo
        Positioned(
          top: topPad + 10,
          left: 12,
          right: 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFF141117).withValues(alpha: 0.80),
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
                                    ? (nbMasques > 0
                                        ? tr(
                                            '{n}/{t} vins · {z}/{max} zones',
                                            '{n}/{t} wines · {z}/{max} zones',
                                            {
                                              'n': etat.ancres.length,
                                              't': etat.ancres.length + nbMasques,
                                              'z': zonesAnalysees,
                                              'max': TrackerArRayon.maxZonesParSession,
                                            },
                                          )
                                        : tr('{n} vins ancrés · {z}/{max} zones', '{n} wines anchored · {z}/{max} zones', {
                                            'n': etat.ancres.length,
                                            'z': zonesAnalysees,
                                            'max': TrackerArRayon.maxZonesParSession,
                                          }))
                                    : tr('Loupe AR · visez le rayon', 'AR Loupe · aim at the shelf'),
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        if (afficherBoutonRec && onBasculerRec != null)
                          GestureDetector(
                            key: const Key('ar_rec_boite_noire'),
                            onTap: () {
                              HapticFeedback.mediumImpact();
                              onBasculerRec!();
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: enregistrementActif
                                    ? const Color(0xFFD32F2F)
                                    : Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: enregistrementActif ? Colors.white70 : Colors.redAccent.withValues(alpha: 0.7),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    enregistrementActif ? Icons.stop_rounded : Icons.fiber_manual_record,
                                    size: 12,
                                    color: enregistrementActif ? Colors.white : Colors.redAccent,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    enregistrementActif ? '${dureeRecSecondes}s' : 'REC',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          const SizedBox(width: 32),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (onChoisirPlat != null) ...[
                            _chipAction(
                              cle: const Key('ar_choisir_plat'),
                              label: (platActif ?? '').isNotEmpty ? '🍽 ${platActif!}' : '🍽 ${tr('Plat ?', 'Dish?')}',
                              actif: (platActif ?? '').isNotEmpty,
                              accent: _or,
                              onTap: onChoisirPlat!,
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (onBasculerHalo != null) ...[
                            _chipAction(
                              cle: const Key('ar_mode_halo'),
                              label: '✨ ${tr('Halo', 'Glow')}',
                              actif: modeHalo,
                              accent: _emeraude,
                              onTap: onBasculerHalo!,
                            ),
                            const SizedBox(width: 6),
                          ],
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
      ],
    );
  }

  Widget _zoneBouteilleCliquable(AncreBouteilleAr ancre, ProjectionPreviewAr proj) {
    final r = proj.rect(ancre.xmin, ancre.ymin, ancre.xmax, ancre.ymax);
    return Positioned(
      left: r.left,
      top: r.top,
      width: math.max(32.0, r.width),
      height: math.max(44.0, r.height),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          HapticFeedback.lightImpact();
          onSelectionner(ancre);
        },
        child: const SizedBox.expand(),
      ),
    );
  }

  Widget _pastilleRondeCliquable(
    AncreBouteilleAr ancre,
    Offset pos, {
    required bool estVedette,
    required bool estSelectionne,
  }) {
    final v = ancre.bouteille.vin;
    final couleurVin = _couleurRondeVin(v);
    return Positioned(
      left: pos.dx - 18,
      top: pos.dy - 18,
      width: 36,
      height: 36,
      child: GestureDetector(
        key: Key('ar_pastille_${v.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          onSelectionner(ancre);
        },
        child: Center(
          child: Container(
            width: estSelectionne ? 17 : 14,
            height: estSelectionne ? 17 : 14,
            decoration: BoxDecoration(
              color: couleurVin,
              shape: BoxShape.circle,
              border: Border.all(
                color: (estSelectionne || estVedette) ? _or : Colors.white,
                width: (estSelectionne || estVedette) ? 2.4 : 1.8,
              ),
              boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 5)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _etiquetteFlottante(
    BuildContext context,
    AncreBouteilleAr ancre,
    PlacementBulle placement, {
    required bool estMeilleur,
    required bool estSelectionne,
  }) {
    final b = ancre.bouteille;
    final v = b.vin;
    final estEnCave = v.pontDeCave?.type == TypeDeLien.enCave;
    final score = b.scoreAccordPlat ?? v.userMatchScore;
    final estAccentOr = b.envie != null || estMeilleur || estSelectionne;

    final meta = <String>[
      if (score != null) '${score.round()} %',
      if ((v.bottlePrice ?? 0) > 0) v.formaterPrix(v.bottlePrice!),
      if (b.prixBarre != null && (v.bottlePrice ?? 0) > 0 && b.prixBarre! > v.bottlePrice!)
        '-${v.formaterPrix(b.prixBarre! - v.bottlePrice!)}'
      else if (b.badgePromoCourt case final p?)
        p,
      if (estEnCave) tr('En cave', 'In cellar'),
    ];
    final sousLigne = [
      if (v.producer.trim().isNotEmpty && !v.name.toLowerCase().contains(v.producer.trim().toLowerCase()))
        v.producer.trim(),
      if ((v.appellation ?? '').trim().isNotEmpty) v.appellation!.trim(),
    ].join(' · ');

    return Positioned(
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
          scale: estSelectionne ? 1.05 : 1.0,
          child: Container(
            constraints: BoxConstraints(maxWidth: placement.rect.width + 8),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF161218).withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: estAccentOr ? _or : Colors.white.withValues(alpha: 0.24),
                width: estAccentOr ? 1.6 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: estAccentOr ? _or.withValues(alpha: 0.34) : Colors.black54,
                  blurRadius: estAccentOr ? 12 : 7,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    pastilleDuVin(v),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        v.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11.5),
                      ),
                    ),
                    if (b.envie != null)
                      const Padding(
                        padding: EdgeInsets.only(left: 3),
                        child: Icon(Icons.star_rounded, size: 12, color: _or),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  meta.isNotEmpty ? meta.join(' · ') : sousLigne,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: estMeilleur ? const Color(0xFFF7DC8B) : Colors.white.withValues(alpha: 0.78),
                    fontWeight: FontWeight.w700,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _chipFiltre(String label, FiltreLoupeAr valeur, {Color accent = const Color(0xFF8B1E3F)}) =>
      _chipAction(
        cle: Key('ar_filtre_${valeur.name}'),
        label: label,
        actif: filtre == valeur,
        accent: accent,
        onTap: () => onChangerFiltre(valeur),
      );

  Widget _chipAction({
    Key? cle,
    required String label,
    required bool actif,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final texteFonce = accent == _or || accent == _emeraude;
    return GestureDetector(
      key: cle,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: actif ? accent : Colors.white.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: actif ? (texteFonce ? Colors.black : Colors.white) : Colors.white70,
            fontSize: 11.5,
            fontWeight: actif ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  static Color _couleurRondeVin(dynamic v) {
    if (v.isRed == true) return const Color(0xFF9E1F3F);
    if (v.isWhite == true) return const Color(0xFFE6C873);
    if (v.isRose == true) return const Color(0xFFF2969B);
    if (v.isSparkling == true) return const Color(0xFFD9BA52);
    return const Color(0xFFC88A3B);
  }

  static List<AncreBouteilleAr> _selectionnerNonChevauchantes(
    List<AncreBouteilleAr> toutes, {
    required ProjectionPreviewAr proj,
    required double largeurEcran,
    required double hauteurEcran,
    String? selectionId,
  }) {
    final visibles = [
      for (final a in toutes)
        if (proj.pointVisible(a.centre, largeurEcran, hauteurEcran)) a,
    ]..sort((a, b) {
        if (a.bouteille.vin.id == selectionId) return -1;
        if (b.bouteille.vin.id == selectionId) return 1;
        return EnrichisseurRayon.scoreComposite(b.bouteille)
            .compareTo(EnrichisseurRayon.scoreComposite(a.bouteille));
      });
    final retenues = <AncreBouteilleAr>[];
    for (final cand in visibles) {
      if (retenues.length >= 6) break;
      final pCand = proj.point(cand.centre);
      final tropProche = retenues.any((r) {
        final pR = proj.point(r.centre);
        return (pCand.dx - pR.dx).abs() < largeurEcran * 0.12 &&
            (pCand.dy - pR.dy).abs() < hauteurEcran * 0.07;
      });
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
    duration: const Duration(milliseconds: 1200),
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
        height: 276,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _or.withValues(alpha: widget.analyseEnCours ? 0.92 : 0.52),
            width: widget.analyseEnCours ? 2.0 : 1.2,
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (widget.analyseEnCours)
              AnimatedBuilder(
                animation: _radar,
                builder: (_, __) {
                  final y = 14 + _radar.value * (276 - 28);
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
                    width: 44,
                    height: 44,
                    child: CircularProgressIndicator(
                      value: widget.progressionStabilite,
                      color: _or,
                      backgroundColor: Colors.white24,
                      strokeWidth: 2.8,
                    ),
                  ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    widget.analyseEnCours
                        ? tr('Lecture en direct…', 'Reading live…')
                        : tr('Visez calmement une fraction de seconde', 'Hold steady briefly to read'),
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
  final List<({String id, Rect rect, bool vedette, double score})> items;
  final bool modeHalo;
  final String? idIsole;

  const _CrochetsArPainter({
    required this.items,
    this.modeHalo = false,
    this.idIsole,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (modeHalo) {
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black.withValues(alpha: 0.34));
    }
    for (final item in items) {
      final estAttenue = idIsole != null && item.id != idIsole;
      final alpha = estAttenue ? 0.25 : 1.0;
      final r = item.rect.inflate(2.5);
      final len = math.min(16.0, math.min(r.width, r.height) * 0.32);

      final couleur = modeHalo
          ? MeubleVirtuelRayonSheetStateHelper.couleurHalo(item.score)
          : (item.vedette ? const Color(0xFFFFD86B) : const Color(0xFFC9A84C).withValues(alpha: 0.80));

      if (modeHalo || item.id == idIsole || item.vedette) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(8)),
          Paint()..color = couleur.withValues(alpha: (modeHalo ? 0.32 : 0.11) * alpha),
        );
      }

      final paint = Paint()
        ..color = couleur.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (item.vedette || item.id == idIsole) ? 2.4 : 1.7
        ..strokeCap = StrokeCap.round;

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
  bool shouldRepaint(covariant _CrochetsArPainter old) =>
      old.items != items || old.modeHalo != modeHalo || old.idIsole != idIsole;
}

/// Expose la fonction de colormap continue `✨ Halo` partagée entre Photo, Loupe AR et Meuble Virtuel.
class MeubleVirtuelRayonSheetStateHelper {
  MeubleVirtuelRayonSheetStateHelper._();

  static Color couleurHalo(double score) {
    final s = score.clamp(40.0, 98.0);
    const stops = [
      (40.0, Color(0xFF4B5563)),
      (60.0, Color(0xFF7B2D5F)),
      (74.0, Color(0xFFB86B35)),
      (84.0, Color(0xFFD4AF37)),
      (94.0, Color(0xFF26D0A8)),
    ];
    for (var i = 0; i < stops.length - 1; i++) {
      final (s0, c0) = stops[i];
      final (s1, c1) = stops[i + 1];
      if (s <= s1) {
        final t = ((s - s0) / (s1 - s0)).clamp(0.0, 1.0);
        return Color.lerp(c0, c1, t)!;
      }
    }
    return stops.last.$2;
  }
}
