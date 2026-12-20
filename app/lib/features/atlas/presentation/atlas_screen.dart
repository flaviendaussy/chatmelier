import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../../shared/utils/langue.dart';
import '../data/atlas_geometries.dart';
import '../data/atlas_providers.dart';
import '../domain/atlas_models.dart';
import '../domain/atlas_projection.dart';
import 'atlas_painter.dart';

/// Écran plein écran « Mon Atlas » : planisphère à gratter vectoriel de la cave et des
/// dégustations, avec zoom sémantique `Continent → Pays → Région → AOP → Domaine` et
/// verrou manuel en 1 tap.
class AtlasScreen extends ConsumerStatefulWidget {
  const AtlasScreen({super.key});

  @override
  ConsumerState<AtlasScreen> createState() => _AtlasScreenState();
}

class _AtlasScreenState extends ConsumerState<AtlasScreen> with SingleTickerProviderStateMixin {
  final TransformationController _transformCtrl = TransformationController();
  final GlobalKey _captureKey = GlobalKey();
  late final AnimationController _animCtrl;
  Animation<Matrix4>? _matrixAnim;

  double _zoom = 1.0;
  AtlasGranularite _autoNiveau = AtlasGranularite.pays;
  AtlasGranularite? _niveauVerrouille; // null = Auto ✦ selon le zoom
  AtlasStatut? _filtreStatut;
  AtlasSelection? _selection;
  bool _afficherFiltreCouleur = false;
  bool _partageEnCours = false;
  Size _viewportSize = Size.zero;
  double _mapWidth = 0;
  double _mapHeight = 0;
  bool _cadrageInitialFait = false;

  AtlasGranularite get _niveauActif => _niveauVerrouille ?? _autoNiveau;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 420))
      ..addListener(() {
        if (_matrixAnim != null) {
          _transformCtrl.value = _matrixAnim!.value;
          _synchroniserZoom();
        }
      });
    _transformCtrl.addListener(_synchroniserZoom);
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    _transformCtrl.removeListener(_synchroniserZoom);
    _transformCtrl.dispose();
    super.dispose();
  }

  void _synchroniserZoom() {
    final z = _transformCtrl.value.getMaxScaleOnAxis();
    if ((z - _zoom).abs() < 0.015) return;
    final prochainAuto = AtlasGranulariteX.pourZoom(z, precedent: _autoNiveau);
    setState(() {
      _zoom = z;
      _autoNiveau = prochainAuto;
    });
  }

  void _animerVers(Matrix4 cible) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion) {
      _transformCtrl.value = cible;
      _synchroniserZoom();
      return;
    }
    _matrixAnim = Matrix4Tween(begin: _transformCtrl.value.clone(), end: cible).animate(
      CurvedAnimation(parent: _animCtrl, curve: Curves.easeOutCubic),
    );
    _animCtrl.forward(from: 0);
  }

  /// Centre la caméra sur un point normalisé [norm] au facteur [zoomCible].
  void _centrerSur(Offset norm, double zoomCible) {
    if (_viewportSize.isEmpty || _mapWidth <= 0) return;
    final z = zoomCible.clamp(1.0, 28.0);
    final px = norm.dx * _mapWidth;
    final py = norm.dy * _mapWidth;
    final tx = _viewportSize.width / 2 - px * z;
    final ty = _viewportSize.height / 2 - py * z;
    final m = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(z, z, 1, 1);
    _animerVers(m);
  }

  void _reinitialiserVueMonde() {
    if (_viewportSize.isEmpty || _mapWidth <= 0) return;
    // Centrer légèrement sur l'Europe / Atlantique à l'ouverture (comme un planisphère classique).
    final tx = (_viewportSize.width - _mapWidth) / 2;
    final ty = (_viewportSize.height - _mapHeight) / 2;
    final m = Matrix4.identity()..translateByDouble(tx, ty, 0, 1);
    setState(() => _selection = null);
    _animerVers(m);
  }

  void _basculerAmbiance(bool appEstSombre) {
    final actuel = ref.read(atlasAmbianceProvider);
    final sombreActuel = actuel == AtlasAmbiance.auto ? appEstSombre : actuel == AtlasAmbiance.ardoise;
    ref.read(atlasAmbianceProvider.notifier).state = sombreActuel ? AtlasAmbiance.parchemin : AtlasAmbiance.ardoise;
  }

  void _gererTapCarte(TapUpDetails details, AtlasGeometries geom, AtlasSnapshot snapshot) {
    if (_mapWidth <= 0) return;
    final scenePoint = _transformCtrl.toScene(details.localPosition);
    final normPos = Offset(scenePoint.dx / _mapWidth, scenePoint.dy / _mapWidth);
    final hit = AtlasMapPainter.detecterToucher(
      normPos: normPos,
      geom: geom,
      snapshot: snapshot,
      niveau: _niveauActif,
      largeurCarte: _mapWidth,
      zoom: _zoom,
      filtreStatut: _filtreStatut,
    );
    if (hit is AtlasSelectionCluster) {
      // Toucher un cluster zoome en douceur sur son centre pour l'éclater.
      _centrerSur(hit.cluster.centre, (_zoom * 2.1).clamp(14.0, 26.0));
      setState(() => _selection = null);
      return;
    }
    setState(() => _selection = hit);
  }

  Future<void> _partagerAtlas(AtlasSnapshot snapshot) async {
    if (_partageEnCours) return;
    setState(() => _partageEnCours = true);
    try {
      final boundary = _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;
      final nPays = snapshot.compter(AtlasGranularite.pays);
      final nAop = snapshot.compter(AtlasGranularite.appellation);
      final texte = tr(
        'Mon Atlas Chatmelier : {p} pays · {a} appellations explorées 🍷',
        'My Chatmelier Atlas: {p} countries · {a} appellations explored 🍷',
        {'p': '$nPays', 'a': '$nAop'},
      );
      await Share.shareXFiles(
        [XFile.fromData(bytes.buffer.asUint8List(), mimeType: 'image/png', name: 'mon_atlas_chatmelier.png')],
        text: texte,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Impossible de préparer l\'image pour le moment.', 'Unable to prepare image right now.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _partageEnCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appEstSombre = Theme.of(context).brightness == Brightness.dark;
    final ambiance = ref.watch(atlasAmbianceProvider);
    final estSombre = ambiance == AtlasAmbiance.auto ? appEstSombre : ambiance == AtlasAmbiance.ardoise;
    final palette = estSombre ? AtlasPalette.ardoise : AtlasPalette.parchemin;

    final geomAsync = ref.watch(atlasGeometriesProvider);
    final snapshotAsync = ref.watch(atlasSnapshotProvider);
    final filtreCouleur = ref.watch(atlasCouleurFiltreProvider);

    return Scaffold(
      backgroundColor: palette.ocean,
      body: geomAsync.when(
        loading: () => Center(child: CircularProgressIndicator(color: palette.enCave)),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              tr('Impossible de charger l\'atlas : {err}', 'Could not load atlas: {err}', {'err': '$err'}),
              style: TextStyle(color: palette.texteLabel),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (geom) {
          final snapshot = snapshotAsync.valueOrNull ??
              const AtlasSnapshot(continents: {}, pays: {}, regions: {}, appellations: {}, domaines: []);
          final nPays = snapshot.compter(AtlasGranularite.pays);
          final nAop = snapshot.compter(AtlasGranularite.appellation);
          final nDom = snapshot.compter(AtlasGranularite.domaine);

          final selectionId = switch (_selection) {
            AtlasSelectionTerritoire(:final stats) => stats.id,
            AtlasSelectionDomaine(:final domaine) => domaine.id,
            _ => null,
          };

          return Stack(
            children: [
              // ─── 1. Planisphère vectoriel interactif (capturable pour Partager) ───────
              Positioned.fill(
                child: RepaintBoundary(
                  key: _captureKey,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      _viewportSize = constraints.biggest;
                      // Largeur de scène = max(largeur écran, hauteur * ratio * 0.72) pour un cadrage équilibré.
                      _mapWidth = constraints.maxWidth * 1.15;
                      _mapHeight = _mapWidth / AtlasProjection.aspectRatio;
                      if (!_cadrageInitialFait && _viewportSize.width > 0) {
                        _cadrageInitialFait = true;
                        final tx = (_viewportSize.width - _mapWidth) / 2;
                        final ty = (_viewportSize.height - _mapHeight) / 2;
                        // Démarre en vue Pays centrée sur le monde.
                        _transformCtrl.value = Matrix4.identity()..translateByDouble(tx, ty, 0, 1);
                        _autoNiveau = AtlasGranularite.pays;
                      }
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => _gererTapCarte(d, geom, snapshot),
                        child: InteractiveViewer(
                          transformationController: _transformCtrl,
                          minScale: 0.9,
                          maxScale: 28.0,
                          boundaryMargin: EdgeInsets.symmetric(
                            horizontal: _viewportSize.width * 0.65,
                            vertical: _viewportSize.height * 0.65,
                          ),
                          constrained: false,
                          child: SizedBox(
                            width: _mapWidth,
                            height: _mapHeight,
                            child: CustomPaint(
                              painter: AtlasMapPainter(
                                geom: geom,
                                snapshot: snapshot,
                                niveau: _niveauActif,
                                palette: palette,
                                zoom: _zoom,
                                filtreStatut: _filtreStatut,
                                selectionId: selectionId,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

              // ─── 2. En-tête éditorial flottant ───────────────────────────────────────
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            _boutonRond(
                              icon: Icons.arrow_back_ios_new_rounded,
                              tooltip: tr('Retour', 'Back'),
                              palette: palette,
                              onTap: () => Navigator.of(context).maybePop(),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    tr('Mon Atlas', 'My Atlas'),
                                    style: GoogleFonts.playfairDisplay().copyWith(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                      color: palette.texteLabel,
                                      height: 1.1,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    tr(
                                      '{p} pays · {a} appellations · {d} domaines',
                                      '{p} countries · {a} appellations · {d} estates',
                                      {'p': '$nPays', 'a': '$nAop', 'd': '$nDom'},
                                    ),
                                    style: TextStyle(fontSize: 12, color: palette.texteLabelDiscret),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            _boutonRond(
                              icon: Icons.wine_bar_outlined,
                              tooltip: tr('Filtrer par couleur', 'Filter by colour'),
                              palette: palette,
                              actif: filtreCouleur != null || _afficherFiltreCouleur,
                              onTap: () => setState(() => _afficherFiltreCouleur = !_afficherFiltreCouleur),
                            ),
                            const SizedBox(width: 6),
                            _boutonRond(
                              icon: estSombre ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                              tooltip: estSombre
                                  ? tr('Ambiance Parchemin', 'Parchment theme')
                                  : tr('Ambiance Ardoise & Or', 'Slate & Gold theme'),
                              palette: palette,
                              onTap: () => _basculerAmbiance(appEstSombre),
                            ),
                            const SizedBox(width: 6),
                            _boutonRond(
                              icon: Icons.explore_outlined,
                              tooltip: tr('Vue monde', 'World view'),
                              palette: palette,
                              onTap: _reinitialiserVueMonde,
                            ),
                            const SizedBox(width: 6),
                            _boutonRond(
                              icon: _partageEnCours ? Icons.hourglass_top_rounded : Icons.ios_share_rounded,
                              tooltip: tr('Partager mon Atlas', 'Share my Atlas'),
                              palette: palette,
                              onTap: () => _partagerAtlas(snapshot),
                            ),
                          ],
                        ),
                        if (_afficherFiltreCouleur) ...[
                          const SizedBox(height: 8),
                          _barreFiltreCouleur(palette, filtreCouleur),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              // ─── 3. Contrôles bas : barre de granularité + légende interactive / tiroir ─
              Positioned(
                left: 12,
                right: 12,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_selection != null) ...[
                          _tiroirSelection(_selection!, palette),
                          const SizedBox(height: 8),
                        ],
                        _barreGranularite(palette),
                        const SizedBox(height: 8),
                        _barreLegende(snapshot, palette),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _boutonRond({
    required IconData icon,
    required String tooltip,
    required AtlasPalette palette,
    required VoidCallback onTap,
    bool actif = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: actif ? palette.enCave.withValues(alpha: 0.25) : palette.surfaceChrome,
        shape: CircleBorder(
          side: BorderSide(color: actif ? palette.enCave : palette.bordureChrome, width: 1),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(icon, size: 18, color: actif ? palette.enCave : palette.texteLabel),
          ),
        ),
      ),
    );
  }

  Widget _barreFiltreCouleur(AtlasPalette palette, String? actif) {
    final options = <(String?, String)>[
      (null, tr('Tous', 'All')),
      ('red', tr('Rouge', 'Red')),
      ('white', tr('Blanc', 'White')),
      ('rose', tr('Rosé', 'Rosé')),
      ('sparkling', tr('Bulles', 'Sparkling')),
      ('sweet', tr('Doux', 'Sweet')),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (code, lib) in options)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => ref.read(atlasCouleurFiltreProvider.notifier).state = code,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: actif == code ? palette.goute : palette.surfaceChrome,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: actif == code ? palette.goute : palette.bordureChrome),
                  ),
                  child: Text(
                    lib,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: actif == code ? Colors.white : palette.texteLabel,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _barreGranularite(AtlasPalette palette) {
    final estAuto = _niveauVerrouille == null;
    final couleurActif = palette.estSombre ? palette.enCave : palette.goute;
    final texteActif = palette.estSombre ? const Color(0xFF1A1410) : Colors.white;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: palette.surfaceChrome,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: palette.bordureChrome),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _piluleNiveau(
              label: tr('Auto ✦', 'Auto ✦'),
              selectionne: estAuto,
              enSurbrillance: false,
              couleurActif: couleurActif,
              texteActif: texteActif,
              palette: palette,
              onTap: () => setState(() => _niveauVerrouille = null),
            ),
            for (final niv in AtlasGranularite.values)
              _piluleNiveau(
                label: niv.libelle,
                selectionne: _niveauVerrouille == niv,
                enSurbrillance: estAuto && _autoNiveau == niv,
                couleurActif: couleurActif,
                texteActif: texteActif,
                palette: palette,
                onTap: () => setState(() {
                  // Retoucher le niveau verrouillé libère le mode Auto.
                  _niveauVerrouille = _niveauVerrouille == niv ? null : niv;
                  _selection = null;
                }),
              ),
          ],
        ),
      ),
    );
  }

  Widget _piluleNiveau({
    required String label,
    required bool selectionne,
    required bool enSurbrillance,
    required Color couleurActif,
    required Color texteActif,
    required AtlasPalette palette,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selectionne
              ? couleurActif
              : (enSurbrillance ? couleurActif.withValues(alpha: 0.20) : Colors.transparent),
          borderRadius: BorderRadius.circular(18),
          border: enSurbrillance && !selectionne
              ? Border.all(color: couleurActif.withValues(alpha: 0.55), width: 0.9)
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selectionne || enSurbrillance ? FontWeight.w700 : FontWeight.w500,
            color: selectionne ? texteActif : (enSurbrillance ? couleurActif : palette.texteLabelDiscret),
          ),
        ),
      ),
    );
  }

  Widget _barreLegende(AtlasSnapshot snapshot, AtlasPalette palette) {
    final niv = _niveauActif;
    final nCave = snapshot.compter(niv, statut: AtlasStatut.enCave);
    final nGoute = snapshot.compter(niv, statut: AtlasStatut.goute);
    final nDeux = snapshot.compter(niv, statut: AtlasStatut.lesDeux);

    Widget item(AtlasStatut statut, Color couleur, int compte) {
      final actif = _filtreStatut == statut;
      final attenue = _filtreStatut != null && !actif;
      return GestureDetector(
        onTap: () => setState(() {
          _filtreStatut = actif ? null : statut;
          _selection = null;
        }),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: attenue ? 0.38 : 1.0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: actif ? couleur.withValues(alpha: 0.22) : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: actif ? Border.all(color: couleur, width: 1) : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: couleur,
                    shape: BoxShape.circle,
                    border: statut == AtlasStatut.lesDeux ? Border.all(color: palette.liseretLesDeux, width: 1.4) : null,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${statut.libelleCourt} ($compte)',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.texteLabel),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: palette.surfaceChrome,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.bordureChrome),
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 4,
        runSpacing: 2,
        children: [
          item(AtlasStatut.enCave, palette.enCave, nCave),
          item(AtlasStatut.goute, palette.goute, nGoute),
          item(AtlasStatut.lesDeux, palette.lesDeux, nDeux),
        ],
      ),
    );
  }

  Widget _tiroirSelection(AtlasSelection sel, AtlasPalette palette) {
    if (sel is AtlasSelectionDomaine) {
      return _tiroirDomaine(sel.domaine, palette);
    }
    if (sel is AtlasSelectionTerritoire) {
      return _tiroirTerritoire(sel.stats, palette);
    }
    return const SizedBox.shrink();
  }

  Widget _tiroirTerritoire(AtlasTerritoireStats s, AtlasPalette palette) {
    final badgeColor = palette.couleurPour(s.statut);
    final suivant = s.niveau.suivant;

    return Container(
      key: const Key('atlas_tiroir_territoire'),
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 14),
      decoration: BoxDecoration(
        color: palette.surfaceChrome,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.bordureChrome),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.nom,
                      style: GoogleFonts.playfairDisplay().copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: palette.texteLabel,
                      ),
                    ),
                    if (s.sousTitre != null)
                      Text(s.sousTitre!, style: TextStyle(fontSize: 12, color: palette.texteLabelDiscret)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: s.statut == AtlasStatut.lesDeux ? palette.liseretLesDeux : badgeColor,
                  ),
                ),
                child: Text(
                  s.statut.libelle,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: palette.texteLabel),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                onTap: () => setState(() => _selection = null),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.close_rounded, size: 18, color: palette.texteLabelDiscret),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (!s.statut.estExplore)
            Text(
              tr(
                'Aucun vin en cave ni goûté ici pour l\'instant — prêt à être gratté !',
                'No bottle in cellar or tasted here yet — ready to scratch off!',
              ),
              style: TextStyle(fontSize: 12.5, color: palette.texteLabelDiscret),
            )
          else ...[
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _statPastille(palette.enCave, tr('{n} en cave', '{n} in cellar', {'n': '${s.nbBouteillesCave}'}), palette),
                _statPastille(palette.goute, tr('{n} goûtés', '{n} tasted', {'n': '${s.nbDegustations}'}), palette),
                if (s.noteMoyenne != null)
                  _statPastille(
                    palette.liseretLesDeux,
                    tr('Moy. {n}/10', 'Avg. {n}/10', {'n': s.noteMoyenne!.toStringAsFixed(1)}),
                    palette,
                  ),
              ],
            ),
            if (s.nomsDomaines.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final dom in s.nomsDomaines.take(4))
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: palette.ocean.withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: palette.bordureChrome),
                              ),
                              child: Text(dom, style: TextStyle(fontSize: 11.5, color: palette.texteLabel)),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (suivant != null) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          _niveauVerrouille = null;
                          _selection = null;
                        });
                        _centrerSur(s.centre, suivant.zoomCible);
                      },
                      child: Text(
                        '${suivant.libelleLong} →',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: palette.estSombre ? palette.enCave : palette.goute,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _tiroirDomaine(AtlasDomainePoint d, AtlasPalette palette) {
    final badgeColor = palette.couleurPour(d.statut);
    final sousTitre = [if (d.appellation != null) d.appellation!, if (d.region != null) d.region!].join(' · ');

    return Container(
      key: const Key('atlas_tiroir_domaine'),
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 14),
      decoration: BoxDecoration(
        color: palette.surfaceChrome,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.bordureChrome),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.nom,
                      style: GoogleFonts.playfairDisplay().copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: palette.texteLabel,
                      ),
                    ),
                    if (sousTitre.isNotEmpty)
                      Text(sousTitre, style: TextStyle(fontSize: 12, color: palette.texteLabelDiscret)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: d.statut == AtlasStatut.lesDeux ? palette.liseretLesDeux : badgeColor,
                  ),
                ),
                child: Text(
                  d.statut.libelle,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: palette.texteLabel),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                onTap: () => setState(() => _selection = null),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.close_rounded, size: 18, color: palette.texteLabelDiscret),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (d.nbBouteillesCave > 0)
            Row(
              children: [
                Icon(Icons.inventory_2_outlined, size: 15, color: palette.enCave),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    d.millesimesCave.isEmpty
                        ? tr('{n} bouteille(s) en cave', '{n} bottle(s) in cellar', {'n': '${d.nbBouteillesCave}'})
                        : tr(
                            '{n} bouteille(s) en cave ({m})',
                            '{n} bottle(s) in cellar ({m})',
                            {'n': '${d.nbBouteillesCave}', 'm': d.millesimesCave.take(4).join(', ')},
                          ),
                    style: TextStyle(fontSize: 12.5, color: palette.texteLabel),
                  ),
                ),
              ],
            ),
          if (d.nbDegustations > 0) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.wine_bar_rounded, size: 15, color: palette.goute),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    d.noteMoyenne == null
                        ? tr('{n} dégustation(s)', '{n} tasting(s)', {'n': '${d.nbDegustations}'})
                        : tr(
                            '{n} dégustation(s) · Moy. {m}/10',
                            '{n} tasting(s) · Avg. {m}/10',
                            {'n': '${d.nbDegustations}', 'm': d.noteMoyenne!.toStringAsFixed(1)},
                          ),
                    style: TextStyle(fontSize: 12.5, color: palette.texteLabel),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _statPastille(Color point, String texte, AtlasPalette palette) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: point, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(texte, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: palette.texteLabel)),
      ],
    );
  }
}
