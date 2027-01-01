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

/// Couche visuelle 60 fps de la Loupe AR Live (V5–V8) :
/// - Projection exacte `BoxFit.cover` (`ProjectionPreviewAr`) : plus aucun décalage sur Android 20:9 ;
/// - Une étiquette vue a sa marque avant d'avoir son nom : anneau pendant la lecture, cercle creux si elle est trop loin ;
/// - Chaque bulle surplombe sa propre bouteille ([BullesDuRayon]) + animation pop-in 220 ms ;
/// - Pastilles couleur cave (`PastilleDeCouleur` R/B/Ro/Bu) + étiquettes sombres verre fumé sobres ;
/// - Mode ✨ Halo continu + accord mets-vins + budget max + Duel 1-tap en direct ;
/// - Clic direct sur la **pastille ronde** (`36×36`), l'**étiquette**, OU la **bouteille** → isolation
///   pure + carte flottante anti-masquage (placée en haut si la bouteille est en bas) ;
/// - Bouton admin `REC` Boîte noire AR optionnel.
class LoupeArRayonOverlay extends StatefulWidget {
  final EtatSuiviAr etat;
  final List<AncreBouteilleAr> ancresFiltrees;
  final double? ratioPreview;

  /// L'appareil photo se déclenche : c'est le seul moment où il ne faut pas bouger.
  final bool photoEnCours;

  /// Une photo est en cours de lecture, sur le téléphone ou par l'IA.
  final bool lit;

  /// Les photos déjà prises ne sont pas toutes lues : la suivante attend.
  final bool enRetard;
  final bool plafondAtteint;
  final bool sansReseau;

  /// Étiquettes qui attendent le retour du réseau.
  final int nbEnAttente;

  /// L'IA ne répond plus aujourd'hui : seuls les vins que le téléphone connaît s'affichent.
  final bool telephoneSeul;
  final bool modeHalo;
  final FiltreLoupeAr filtre;
  final AncreBouteilleAr? selection;
  final TasteProfile? palais;
  final String? platActif;
  final double? budgetMax;
  final String? devise;
  final AncreBouteilleAr? duelGauche;
  final bool domainesIndependantsSeulement;
  final int nbConvives;
  final bool afficherBoutonRec;
  final bool enregistrementActif;
  final int dureeRecSecondes;
  final int panierCount;
  final VoidCallback? onOuvrirPanier;
  final ValueChanged<AncreBouteilleAr>? onAjouterPanier;
  final bool Function(AncreBouteilleAr)? estAncreAuPanier;
  final ({AncreBouteilleAr ancre, bool aGauche})? ancreHorsChamp;
  final bool conseillerTorche;
  final VoidCallback onFermer;
  final ValueChanged<FiltreLoupeAr> onChangerFiltre;
  final ValueChanged<AncreBouteilleAr> onSelectionner;
  final ValueChanged<AncreBouteilleAr> onOuvrirFiche;
  final VoidCallback onFermerSelection;
  final VoidCallback? onBasculerHalo;
  final VoidCallback? onChoisirPlat;
  final VoidCallback? onChangerBudget;
  final VoidCallback? onBasculerDomainesIndependants;
  final VoidCallback? onChoisirConvives;
  final VoidCallback? onLancerDuel;
  final VoidCallback? onAnnulerDuel;
  final VoidCallback? onDuelContreTop;
  final VoidCallback? onBasculerRec;
  final VoidCallback? onReinitialiserRayon;
  final VoidCallback? onActiverTorche;

  const LoupeArRayonOverlay({
    super.key,
    required this.etat,
    required this.ancresFiltrees,
    this.ratioPreview,
    this.photoEnCours = false,
    this.lit = false,
    this.enRetard = false,
    this.plafondAtteint = false,
    this.sansReseau = false,
    this.nbEnAttente = 0,
    this.telephoneSeul = false,
    this.modeHalo = false,
    required this.filtre,
    required this.selection,
    this.palais,
    this.platActif,
    this.budgetMax,
    this.devise,
    this.duelGauche,
    this.domainesIndependantsSeulement = false,
    this.nbConvives = 0,
    this.afficherBoutonRec = false,
    this.enregistrementActif = false,
    this.dureeRecSecondes = 0,
    this.panierCount = 0,
    this.onOuvrirPanier,
    this.onAjouterPanier,
    this.estAncreAuPanier,
    this.ancreHorsChamp,
    this.conseillerTorche = false,
    required this.onFermer,
    required this.onChangerFiltre,
    required this.onSelectionner,
    required this.onOuvrirFiche,
    required this.onFermerSelection,
    this.onBasculerHalo,
    this.onChoisirPlat,
    this.onChangerBudget,
    this.onBasculerDomainesIndependants,
    this.onChoisirConvives,
    this.onLancerDuel,
    this.onAnnulerDuel,
    this.onDuelContreTop,
    this.onBasculerRec,
    this.onReinitialiserRayon,
    this.onActiverTorche,
  });

  @override
  State<LoupeArRayonOverlay> createState() => _LoupeArRayonOverlayState();
}

class _LoupeArRayonOverlayState extends State<LoupeArRayonOverlay> {
  /// La main tremble : au ras d'un bord, une bouteille entre et sort dix fois. Celle qui est déjà montrée garde sa place
  /// un peu plus loin, sinon son étiquette clignote.
  static const _margeDejaMontree = 22.0;
  Set<String> _montrees = const {}, _etiquetees = const {};

  /// Une bouteille garde son étiquette flottante tant qu'il en dépasse de quoi la porter, entre le bandeau ([haut]) et les
  /// boutons ([bas]). Deux étagères à l'écran, et celle du bas a son milieu sous les boutons : elle y perdait ses noms.
  bool _aSonEtiquette(String id, Rect bouteille, double milieu, {required double haut, required double bas}) {
    final m = _etiquetees.contains(id) ? _margeDejaMontree : 0.0;
    final depasse = math.min(bouteille.bottom, bas) - math.max(bouteille.top, haut);
    return depasse >= 80 - m || milieu >= haut - m && milieu <= bas + m;
  }

  static const _or = Color(0xFFC9A84C);
  static const _emeraude = Color(0xFF26D0A8);


  /// La main est posée. Une fois dite telle, il lui faut un vrai mouvement pour ne plus l'être.
  bool _posee = true;

  /// Que faire maintenant ? Avancer, s'approcher si presque rien ne se lit d'ici, ralentir ou attendre si l'on va plus
  /// vite que la lecture. Quand tout va bien et qu'on avance, rien.
  String? _suite() {
    final etat = widget.etat;
    _posee = etat.vitesse < (_posee ? 0.18 : 0.08);
    if (!etat.zoneCouranteCouverte) {
      return etat.tropVite
          ? tr('Ralentissez un peu pour lire', 'Slow down a little to read')
          : widget.enRetard
              ? tr('Un instant, lecture en cours…', 'One moment, still reading…')
              : null;
    }
    if (!_posee) return null;
    bool aLecran(Offset c) => c.dx > 0.08 && c.dx < 0.92 && c.dy > 0.03 && c.dy < 0.97;
    final lus = etat.ancres.where((a) => a.estVisible && aLecran(a.centre)).length;
    final marques = [for (final m in etat.aLire) if (m.estVisible && aLecran(m.centre)) m];
    final tropLoin = marques.where((m) => !m.enLecture).length;
    if (lus + marques.length == 0) {
      return widget.lit ? tr('Lecture… vous pouvez avancer →', 'Reading… you can move along →') : null;
    }
    return tropLoin > lus + marques.length - tropLoin
        ? tr('Approchez-vous pour lire le reste', 'Step closer to read the rest')
        : tr('→ Avancez pour lire la suite', '→ Move along to read more');
  }

  static String _symboleDevise(String? code) => switch ((code ?? '').toUpperCase()) {
        'GBP' => '£',
        'USD' => r'$',
        'CHF' => 'CHF',
        _ => '€',
      };

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final botPad = MediaQuery.paddingOf(context).bottom;
    final etat = widget.etat;
    final ancresFiltrees = widget.ancresFiltrees;
    final nbEnLecture = etat.aLire.where((m) => m.enLecture).length;
    final nbTropLoin = etat.aLire.length - nbEnLecture;
    final ratioPreview = widget.ratioPreview;
    final photoEnCours = widget.photoEnCours;
    final plafondAtteint = widget.plafondAtteint;
    final rienEncore = etat.ancres.isEmpty && etat.aLire.isEmpty && (photoEnCours || !widget.lit);
    final modeHalo = widget.modeHalo;
    final selection = widget.selection;
    final palais = widget.palais;
    final platActif = widget.platActif;
    final afficherBoutonRec = widget.afficherBoutonRec;
    final enregistrementActif = widget.enregistrementActif;
    final dureeRecSecondes = widget.dureeRecSecondes;
    final ancreHorsChamp = widget.ancreHorsChamp;
    final conseillerTorche = widget.conseillerTorche;
    final onFermer = widget.onFermer;
    final onOuvrirFiche = widget.onOuvrirFiche;
    final onFermerSelection = widget.onFermerSelection;
    final onBasculerHalo = widget.onBasculerHalo;
    final onChoisirPlat = widget.onChoisirPlat;
    final onBasculerRec = widget.onBasculerRec;
    final onReinitialiserRayon = widget.onReinitialiserRayon;
    final onActiverTorche = widget.onActiverTorche;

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

              final aUnPlat = (platActif ?? '').isNotEmpty;
              final visibles = _selectionnerNonChevauchantes(
                ancresFiltrees,
                proj: proj,
                largeurEcran: w,
                hauteurEcran: h,
                selectionId: selection?.bouteille.vin.id,
                platActif: aUnPlat,
                montrees: _montrees,
              );
              _montrees = {for (final a in visibles) a.bouteille.vin.id};
              Rect rectDe(AncreBouteilleAr a) => proj.rect(a.xmin, a.ymin, a.xmax, a.ymax);
              final etiquetees = [
                for (final a in visibles)
                  if (_aSonEtiquette(
                    a.bouteille.vin.id,
                    rectDe(a),
                    proj.point(a.centreEtiquette).dy,
                    haut: topPad + 100,
                    bas: h - botPad - 150,
                  ))
                    a,
              ];
              _etiquetees = {for (final a in etiquetees) a.bouteille.vin.id};
              final meilleurId = visibles.isNotEmpty ? visibles.first.bouteille.vin.id : null;
              final selId = selection?.bouteille.vin.id;

              // Position écran réelle de la bouteille sélectionnée pour placer sa carte à l'OPPOSÉ (anti-masquage !)
              double? selNormYEcran;
              if (selection != null) {
                final ptSel = proj.point(selection.centre);
                selNormYEcran = h > 0 ? (ptSel.dy / h).clamp(0.0, 1.0) : 0.5;
              }

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // Tap sur le fond libre (derrière pastilles, bouteilles et carte) pour fermer instantanément la sélection.
                  if (selection != null)
                    Positioned.fill(
                      child: GestureDetector(
                        key: const Key('ar_fermer_selection_fond'),
                        behavior: HitTestBehavior.translucent,
                        onTap: onFermerSelection,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 160),
                    // Perdu, une bulle désignerait la mauvaise bouteille : mieux vaut l'éteindre.
                    opacity: etat.suiviValide ? 1.0 : 0.0,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Les étiquettes vues : un anneau qui bat pendant la lecture, un cercle creux s'il faut s'approcher.
                        if (selId == null && etat.aLire.isNotEmpty)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                key: const Key('ar_marques'),
                                painter: _MarquesPainter(
                                  marques: [
                                    for (final m in etat.aLire)
                                      if (m.estVisible) (centre: proj.point(m.centre), enLecture: m.enLecture),
                                  ],
                                  phase: DateTime.now().millisecondsSinceEpoch % 1400 / 1400,
                                ),
                              ),
                            ),
                          ),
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
                        // Zones cliquables directement sur chaque bouteille + pastille ronde (36×36, zéro IgnorePointer !)
                        for (final ancre in visibles) ...[
                          _zoneBouteilleCliquable(ancre, proj),
                          _pastilleRondeCliquable(
                            ancre,
                            proj.point(ancre.centreEtiquette),
                            estVedette: ancre.bouteille.vin.id == meilleurId || ancre.bouteille.envie != null,
                            estSelectionne: ancre.bouteille.vin.id == selId,
                          ),
                        ],
                        // Étiquettes flottantes sobres (verre fumé + pastille couleur cave). Carte détaillée ouverte, elles
                        // s'effacent : il ne reste que le cadre doré et les pastilles rondes.
                        if (selId == null)
                          Positioned.fill(
                            child: BullesDuRayon(
                              enDirect: true,
                              margeHaut: topPad + 114,
                              margeBas: botPad + 158,
                              bulles: [
                                for (final a in etiquetees)
                                  (
                                    id: a.bouteille.vin.id,
                                    ancre: proj.point(a.centreEtiquette),
                                    hauteurBouteille: rectDe(a).height,
                                    miseEnAvant: a.bouteille.envie != null || a.bouteille.vin.id == meilleurId,
                                    bulle: _etiquetteFlottante(a, estMeilleur: a.bouteille.vin.id == meilleurId),
                                  ),
                              ],
                            ),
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
                              bouteille: selection.bouteille,
                              ancreNormY: selNormYEcran,
                              palais: palais,
                              platActif: platActif,
                              onOuvrirFiche: () => onOuvrirFiche(selection),
                              onFermer: onFermerSelection,
                              onComparer: (widget.onLancerDuel != null && etat.ancres.length >= 2)
                                  ? widget.onLancerDuel
                                  : null,
                              estAuPanier: widget.estAncreAuPanier?.call(selection) ?? false,
                              onAjouterPanier: widget.onAjouterPanier != null
                                  ? () => widget.onAjouterPanier!(selection)
                                  : null,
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
                                  onTap: () => onOuvrirFiche(selection),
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

        // 2. Au centre, pour la toute première photo. Les suivantes partent seules, même en marchant.
        if (!plafondAtteint && selection == null && rienEncore && (!etat.zoneCouranteCouverte || photoEnCours))
          Center(
            child: IgnorePointer(
              child: _CadreDeVisee(photoEnCours: photoEnCours, progression: etat.progressionStabilite),
            ),
          ),

        // 3. La photo est faite : on peut avancer, même si tout n'est pas encore lu.
        if (!(rienEncore && !etat.zoneCouranteCouverte) && !photoEnCours && !plafondAtteint && selection == null)
          if (_suite() case final suite?)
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
                    suite,
                    key: const Key('ar_suite'),
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),

        // 3b. Boussole directionnelle vers la meilleure pépite / Envie sortie du champ (gauche ou droite)
        if (selection == null && ancreHorsChamp != null)
          Positioned(
            left: ancreHorsChamp.aGauche ? 10 : null,
            right: ancreHorsChamp.aGauche ? null : 10,
            top: MediaQuery.sizeOf(context).height * 0.56,
            child: GestureDetector(
              key: const Key('ar_boussole_hors_champ'),
              onTap: () {
                HapticFeedback.lightImpact();
                onOuvrirFiche(ancreHorsChamp.ancre);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF161218).withValues(alpha: 0.90),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _or, width: 1.4),
                  boxShadow: [BoxShadow(color: _or.withValues(alpha: 0.35), blurRadius: 10)],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (ancreHorsChamp.aGauche)
                      const Icon(Icons.chevron_left_rounded, size: 16, color: _or),
                    Icon(
                      ancreHorsChamp.ancre.bouteille.envie != null
                          ? Icons.star_rounded
                          : Icons.auto_awesome_rounded,
                      size: 13,
                      color: _or,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      ancreHorsChamp.ancre.bouteille.envie != null
                          ? tr('Envie', 'Wishlist')
                          : '${(ancreHorsChamp.ancre.bouteille.scoreAccordPlat ?? ancreHorsChamp.ancre.bouteille.vin.userMatchScore ?? 0).round()} %',
                      style: const TextStyle(
                        color: Color(0xFFF7DC8B),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (!ancreHorsChamp.aGauche)
                      const Icon(Icons.chevron_right_rounded, size: 16, color: _or),
                  ],
                ),
              ),
            ),
          ),

        // 3c. Pilule Champion #1 en direct (décision immédiate au milieu de l'allée)
        if (selection == null && widget.duelGauche == null && ancresFiltrees.length >= 2)
          Builder(builder: (_) {
            final aUnPlat = (platActif ?? '').isNotEmpty;
            final candidates = [
              for (final a in ancresFiltrees)
                if (a.bouteille.vin.pontDeCave?.etaitDecevant != true) a,
            ]..sort((a, b) => EnrichisseurRayon.scoreComposite(b.bouteille, platActif: aUnPlat)
                .compareTo(EnrichisseurRayon.scoreComposite(a.bouteille, platActif: aUnPlat)));
            if (candidates.isEmpty) return const SizedBox.shrink();
            final champ = candidates.first;
            final cb = champ.bouteille;
            final cv = cb.vin;
            final cScore = aUnPlat && cb.scoreAccordPlat != null ? cb.scoreAccordPlat : (cb.scoreAccordPlat ?? cv.userMatchScore);
            final parts = <String>[
              '#1 · ${cv.name}',
              if (cScore != null) '${cScore.round()} %',
              if (cb.prixAffiche case final p?) p,
            ];
            return Positioned(
              left: 12,
              right: 12,
              bottom: botPad + 124,
              child: Center(
                child: GestureDetector(
                  key: const Key('ar_champion_pill'),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    onOuvrirFiche(champ);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF161218).withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: _or, width: 1.3),
                      boxShadow: [BoxShadow(color: _or.withValues(alpha: 0.28), blurRadius: 10)],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.emoji_events_rounded, size: 14, color: _or),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            parts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFF7DC8B),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),

        // 4. HUD supérieur épuré : Fermer · compteur honnête (+ ⚡ cache) · Reset · REC (admin) · Filtres + Plat + Halo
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
                                etat.ancres.isEmpty && etat.aLire.isEmpty
                                    ? tr('Loupe AR · visez le rayon', 'AR Loupe · aim at the shelf')
                                    : [
                                        tr('Vins lus : {n}', 'Wines read: {n}', {'n': etat.ancres.length}),
                                        if (nbEnLecture > 0) tr('{n} en lecture', '{n} being read', {'n': nbEnLecture}),
                                      ].join(' · '),
                                key: const Key('ar_compte'),
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                              if (nbTropLoin > 0)
                                Text(
                                  tr('○ {n} à regarder de plus près', '○ {n} to look at more closely', {'n': nbTropLoin}),
                                  key: const Key('ar_trop_loin'),
                                  style: const TextStyle(color: Colors.white70, fontSize: 10.5),
                                ),
                            ],
                          ),
                        ),
                        if (onReinitialiserRayon != null && etat.ancres.isNotEmpty)
                          IconButton(
                            key: const Key('ar_reinitialiser'),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            tooltip: tr('Nouvelle allée', 'Reset aisle'),
                            icon: const Icon(Icons.refresh_rounded, color: Colors.white70, size: 19),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              onReinitialiserRayon();
                            },
                          ),
                        if (widget.panierCount > 0 && widget.onOuvrirPanier != null) ...[
                          GestureDetector(
                            key: const Key('ar_ouvrir_panier'),
                            onTap: widget.onOuvrirPanier,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              margin: const EdgeInsets.only(right: 4),
                              decoration: BoxDecoration(
                                color: _or,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.shopping_basket_rounded, size: 12, color: Colors.black),
                                  const SizedBox(width: 3),
                                  Text(
                                    '${widget.panierCount}',
                                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (afficherBoutonRec && onBasculerRec != null)
                          GestureDetector(
                            key: const Key('ar_rec_boite_noire'),
                            onTap: () {
                              HapticFeedback.mediumImpact();
                              onBasculerRec();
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
                              onTap: onChoisirPlat,
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (widget.onChangerBudget != null) ...[
                            _chipAction(
                              cle: const Key('ar_choisir_budget'),
                              label: widget.budgetMax != null
                                  ? '≤ ${widget.budgetMax!.round()} ${_symboleDevise(widget.devise)}'
                                  : tr('Budget ?', 'Budget?'),
                              actif: widget.budgetMax != null,
                              accent: _or,
                              onTap: widget.onChangerBudget!,
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (onBasculerHalo != null) ...[
                            _chipAction(
                              cle: const Key('ar_mode_halo'),
                              label: '✨ ${tr('Halo', 'Glow')}',
                              actif: modeHalo,
                              accent: _emeraude,
                              onTap: onBasculerHalo,
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (widget.onChoisirConvives != null) ...[
                            _chipAction(
                              cle: const Key('ar_choisir_convives'),
                              label: widget.nbConvives > 0
                                  ? tr('👥 +{n}', '👥 +{n}', {'n': widget.nbConvives})
                                  : tr('👥 Avec qui ?', '👥 With whom?'),
                              actif: widget.nbConvives > 0,
                              accent: const Color(0xFF6A1B9A),
                              onTap: widget.onChoisirConvives!,
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (widget.onBasculerDomainesIndependants != null) ...[
                            _chipAction(
                              cle: const Key('ar_domaines_independants'),
                              label: tr('Domaines indépendants', 'Independent estates'),
                              actif: widget.domainesIndependantsSeulement,
                              accent: _emeraude,
                              onTap: widget.onBasculerDomainesIndependants!,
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
              if (widget.duelGauche != null && selection == null) ...[
                const SizedBox(height: 8),
                Container(
                  key: const Key('ar_banniere_duel'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A151E).withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _or.withValues(alpha: 0.78)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.compare_arrows_rounded, size: 15, color: _or),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          tr(
                            'Duel : {n} — touchez une 2e bouteille',
                            'Duel: {n} — tap a 2nd bottle',
                            {'n': widget.duelGauche!.bouteille.vin.name},
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (widget.onDuelContreTop != null) ...[
                        const SizedBox(width: 6),
                        GestureDetector(
                          key: const Key('ar_duel_vs_top'),
                          onTap: () {
                            HapticFeedback.lightImpact();
                            widget.onDuelContreTop!();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: _or,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              tr('vs #1', 'vs #1'),
                              style: const TextStyle(color: Colors.black, fontSize: 10.5, fontWeight: FontWeight.w900),
                            ),
                          ),
                        ),
                      ],
                      if (widget.onAnnulerDuel != null) ...[
                        const SizedBox(width: 4),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                          icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white70),
                          onPressed: widget.onAnnulerDuel,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (conseillerTorche && onActiverTorche != null && !widget.sansReseau) ...[
                const SizedBox(height: 8),
                GestureDetector(
                  key: const Key('ar_conseil_torche'),
                  onTap: onActiverTorche,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A151E).withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _or.withValues(alpha: 0.65)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.flashlight_on_rounded, size: 14, color: _or),
                        const SizedBox(width: 6),
                        Text(
                          tr('Lumière faible · toucher pour la torche', 'Low light · tap for torch'),
                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (widget.sansReseau || widget.telephoneSeul) ...[
                const SizedBox(height: 8),
                Container(
                  key: const Key('ar_etat_lecture'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A151E).withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFF9800).withValues(alpha: 0.8)),
                  ),
                  child: Text(
                    widget.telephoneSeul
                        ? tr('Seuls les vins que le téléphone connaît s\'affichent', 'Only wines this phone already knows are shown')
                        : widget.nbEnAttente > 0
                            ? tr('Pas de réseau · étiquettes en attente : {n}', 'No connection · labels waiting: {n}',
                                {'n': widget.nbEnAttente})
                            : tr('Pas de réseau · nouvel essai…', 'No connection · retrying…'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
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
      key: ValueKey('ar_zone_${ancre.bouteille.vin.id}'),
      left: r.left,
      top: r.top,
      width: math.max(32.0, r.width),
      height: math.max(44.0, r.height),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          HapticFeedback.lightImpact();
          widget.onSelectionner(ancre);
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
      key: ValueKey('ar_point_${v.id}'),
      left: pos.dx - 18,
      top: pos.dy - 18,
      width: 36,
      height: 36,
      child: GestureDetector(
        key: Key('ar_pastille_${v.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          widget.onSelectionner(ancre);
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

  Widget _etiquetteFlottante(AncreBouteilleAr ancre, {required bool estMeilleur}) {
    final b = ancre.bouteille;
    final v = b.vin;
    final estEnCave = v.pontDeCave?.type == TypeDeLien.enCave;
    final score = b.scoreAccordPlat ?? v.userMatchScore;
    final pont = v.pontDeCave;
    final estDecevant = pont?.etaitDecevant == true && pont?.noteSur10 != null;
    final estAime = pont?.etaitAime == true && pont?.noteSur10 != null;
    final estAccentOr = b.envie != null || estMeilleur;
    final couleurBordure = estAccentOr
        ? _or
        : (estDecevant ? const Color(0xFFFF9800).withValues(alpha: 0.72) : Colors.white.withValues(alpha: 0.24));

    final meta = <String>[
      if (score != null) '${score.round()} %',
      if (b.prixAffiche case final p?) p,
      if (b.economieAffichee ?? b.badgePromoCourt case final p?) p,
      if (estDecevant || estAime)
        '${_fmtNote(pont!.noteSur10!)}/10'
      else if (estEnCave)
        tr('En cave', 'In cellar'),
    ];
    final sousLigne = [
      if (v.producer.trim().isNotEmpty && !v.name.toLowerCase().contains(v.producer.trim().toLowerCase()))
        v.producer.trim(),
      if ((v.appellation ?? '').trim().isNotEmpty) v.appellation!.trim(),
    ].join(' · ');

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      builder: (_, pop, child) => Opacity(
        opacity: pop.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.86 + 0.14 * pop, child: child),
      ),
      child: GestureDetector(
        key: Key('ar_bulle_${v.id}'),
        onTap: () {
          HapticFeedback.lightImpact();
          widget.onSelectionner(ancre);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF161218).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: couleurBordure,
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
                  if (ancre.depuisCache)
                    const Padding(
                      padding: EdgeInsets.only(left: 3),
                      child: Icon(Icons.bolt_rounded, size: 12, color: _emeraude),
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
    );
  }

  Widget _chipFiltre(String label, FiltreLoupeAr valeur, {Color accent = const Color(0xFF8B1E3F)}) =>
      _chipAction(
        cle: Key('ar_filtre_${valeur.name}'),
        label: label,
        actif: widget.filtre == valeur,
        accent: accent,
        onTap: () => widget.onChangerFiltre(valeur),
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

  static String _fmtNote(double n) => n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);

  static List<AncreBouteilleAr> _selectionnerNonChevauchantes(
    List<AncreBouteilleAr> toutes, {
    required ProjectionPreviewAr proj,
    required double largeurEcran,
    required double hauteurEcran,
    String? selectionId,
    bool platActif = false,
    Set<String> montrees = const {},
  }) {
    double marge(AncreBouteilleAr a) => montrees.contains(a.bouteille.vin.id) ? _margeDejaMontree : 0;
    final visibles = [
      for (final a in toutes)
        if (!a.horsCarte && proj.pointVisible(a.centreEtiquette, largeurEcran, hauteurEcran, marge: marge(a))) a,
    ]..sort((a, b) {
        if (a.bouteille.vin.id == selectionId) return -1;
        if (b.bouteille.vin.id == selectionId) return 1;
        return EnrichisseurRayon.scoreComposite(b.bouteille, platActif: platActif)
            .compareTo(EnrichisseurRayon.scoreComposite(a.bouteille, platActif: platActif));
      });
    final retenues = <AncreBouteilleAr>[];
    for (final cand in visibles) {
      if (retenues.length >= 6) break;
      final pCand = proj.point(cand.centreEtiquette);
      final k = marge(cand) > 0 ? 0.8 : 1.0;
      final tropProche = retenues.any((r) {
        final pR = proj.point(r.centreEtiquette);
        return (pCand.dx - pR.dx).abs() < largeurEcran * 0.12 * k &&
            (pCand.dy - pR.dy).abs() < hauteurEcran * 0.07 * k;
      });
      if (!tropProche) retenues.add(cand);
    }
    return retenues;
  }
}

/// La photo qu'on vient de figer, le temps qu'elle finisse d'être lue.
class PhotoFigeeAr extends StatelessWidget {
  static const Color _or = Color(0xFFC9A84C);

  final ImageProvider image;

  const PhotoFigeeAr({super.key, required this.image});

  @override
  Widget build(BuildContext context) {
    return AbsorbPointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image(image: image, fit: BoxFit.cover),
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF161218).withValues(alpha: 0.90),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _or.withValues(alpha: 0.55)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _or)),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      tr('Un instant, lecture en cours…', 'One moment, still reading…'),
                      style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Le cadre de visée : il se remplit pendant que la main se pose, et demande de ne pas bouger le temps de la photo.
class _CadreDeVisee extends StatelessWidget {
  static const _or = Color(0xFFC9A84C);
  final bool photoEnCours;
  final double progression;

  const _CadreDeVisee({required this.photoEnCours, required this.progression});

  @override
  Widget build(BuildContext context) => Container(
        width: 248,
        height: 276,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _or.withValues(alpha: photoEnCours ? 0.95 : 0.45 + 0.4 * progression.clamp(0, 1)),
            width: photoEnCours ? 2.6 : 1.3,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (photoEnCours || progression > 0.05)
              SizedBox(
                width: 44,
                height: 44,
                child: CircularProgressIndicator(
                  value: photoEnCours ? null : progression,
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
                photoEnCours
                    ? tr('Ne bougez plus…', 'Hold still…')
                    : tr('Visez le rayon, sans bouger un instant', 'Aim at the shelf and hold still a moment'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}

/// Les étiquettes vues mais pas encore nommées.
class _MarquesPainter extends CustomPainter {
  final List<({Offset centre, bool enLecture})> marques;
  final double phase;

  const _MarquesPainter({required this.marques, required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final trait = Paint()..style = PaintingStyle.stroke;
    final ombre = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.black.withValues(alpha: 0.45);
    final bat = 0.5 - 0.5 * math.cos(phase * 2 * math.pi);
    for (final m in marques) {
      if (m.enLecture) {
        final rayon = 8.0 + 5 * bat;
        canvas.drawCircle(m.centre, rayon, ombre..strokeWidth = 3.4);
        canvas.drawCircle(
          m.centre,
          rayon,
          trait
            ..color = const Color(0xFFFFD86B).withValues(alpha: 0.95 - 0.55 * bat)
            ..strokeWidth = 2,
        );
        canvas.drawCircle(m.centre, 2.6, Paint()..color = const Color(0xFFFFD86B));
      } else {
        canvas.drawCircle(m.centre, 6, ombre..strokeWidth = 3);
        canvas.drawCircle(
          m.centre,
          6,
          trait
            ..color = Colors.white.withValues(alpha: 0.85)
            ..strokeWidth = 1.5,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MarquesPainter old) => old.phase != phase || old.marques != marques;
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
