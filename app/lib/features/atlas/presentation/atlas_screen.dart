import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/decouverte_terroirs_service.dart';
import '../../auth/presentation/taste_profile_radar_screen.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/wine.dart';
import '../../envies/data/envies_repository.dart';
import '../../envies/domain/envie_vin.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../../terroir/domain/fiches_domaines_resolver.dart';
import '../../terroir/presentation/carnet_terroir_sheet.dart';
import '../data/atlas_geometries.dart';
import '../data/atlas_providers.dart';
import '../domain/atlas_aggregator.dart';
import '../domain/atlas_models.dart';
import '../domain/atlas_projection.dart';
import 'atlas_painter.dart';
import 'atlas_poster_renderer.dart';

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
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  late final AnimationController _animCtrl;
  Animation<Matrix4>? _matrixAnim;

  double _zoom = 1.0;
  AtlasGranularite _autoNiveau = AtlasGranularite.pays;
  AtlasGranularite? _niveauVerrouille; // null = Auto ✦ selon le zoom
  AtlasStatut? _filtreStatut;
  AtlasSelection? _selection;
  bool _afficherFiltreCouleur = false;
  bool _afficherRecherche = false;
  String _requeteRecherche = '';
  bool _partageEnCours = false;
  Size _viewportSize = Size.zero;
  double _mapWidth = 0;
  double _mapHeight = 0;
  bool _cadrageInitialFait = false;

  AtlasGranularite get _niveauActif => _niveauVerrouille ?? _autoNiveau;

  @override
  void initState() {
    super.initState();
    Usage.trace('atlas');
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
    _searchCtrl.dispose();
    _searchFocus.dispose();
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
    final z = zoomCible.clamp(0.85, 40.0);
    final px = norm.dx * _mapWidth;
    final py = norm.dy * _mapWidth;
    final tx = _viewportSize.width / 2 - px * z;
    final ty = _viewportSize.height / 2 - py * z;
    final m = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(z, z, 1, 1);
    _animerVers(m);
  }

  /// Centre normalisé actuellement au milieu de l'écran.
  Offset get _centreVueActuel {
    if (_viewportSize.isEmpty || _mapWidth <= 0) return AtlasProjection.project(5.0, 46.0);
    final scene = _transformCtrl.toScene(Offset(_viewportSize.width / 2, _viewportSize.height / 2));
    return Offset(scene.dx / _mapWidth, scene.dy / _mapWidth);
  }

  /// Verrouille (ou libère) une granularité et ajuste le zoom si nécessaire pour que les
  /// terroirs de ce niveau soient immédiatement lisibles à l'écran.
  void _selectionnerNiveau(AtlasGranularite niv, AtlasSnapshot snapshot) {
    final deverrouille = _niveauVerrouille == niv;
    setState(() {
      _niveauVerrouille = deverrouille ? null : niv;
      _selection = null;
    });
    if (deverrouille || _viewportSize.isEmpty || _mapWidth <= 0) return;

    final cibleTerroir = snapshot.centrePrincipalPour(niv, filtreStatut: _filtreStatut) ??
        snapshot.centrePrincipalPour(AtlasGranularite.pays, filtreStatut: _filtreStatut) ??
        AtlasProjection.project(4.5, 46.2);

    switch (niv) {
      case AtlasGranularite.continent:
        if (_zoom > 1.4) _reinitialiserVueMonde();
      case AtlasGranularite.pays:
        if (_zoom > 4.2) {
          _centrerSur(_centreVueActuel, 1.8);
        } else if (_zoom < 0.95) {
          _reinitialiserVueMonde();
        }
      case AtlasGranularite.region:
        if (_zoom < 3.2) {
          _centrerSur(cibleTerroir, 4.6);
        } else if (_zoom > 12.0) {
          _centrerSur(_centreVueActuel, 5.5);
        }
      case AtlasGranularite.appellation:
        if (_zoom < 6.5) {
          _centrerSur(cibleTerroir, 9.0);
        } else if (_zoom > 20.0) {
          _centrerSur(_centreVueActuel, 10.5);
        }
      case AtlasGranularite.domaine:
        if (_zoom < 10.5) {
          _centrerSur(cibleTerroir, 14.0);
        }
    }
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
      if (_zoom < 23.0) {
        // Toucher un cluster zoome en douceur sur son centre pour l'éclater.
        _centrerSur(hit.cluster.centre, (_zoom * 2.1).clamp(15.0, 28.0));
        setState(() => _selection = null);
      } else {
        // Déjà zoomé au maximum : ouvrir directement la liste des domaines du groupe.
        setState(() => _selection = hit);
      }
      return;
    }
    setState(() => _selection = hit);
  }

  String? _libelleFiltresActifs(String? couleur, double? noteMin, AtlasStatut? statut) {
    final parts = <String>[];
    if (statut != null) parts.add(statut.libelle);
    if (couleur != null) {
      parts.add(switch (couleur) {
        'red' => tr('Vins rouges', 'Red wines'),
        'white' => tr('Vins blancs', 'White wines'),
        'rose' => tr('Vins rosés', 'Rosé wines'),
        'sparkling' => tr('Bulles', 'Sparkling'),
        'sweet' => tr('Doux & liquoreux', 'Sweet & fortified'),
        _ => couleur,
      });
    }
    if (noteMin != null) {
      parts.add(tr('Coups de cœur ≥ {n}/10', 'Favourites ≥ {n}/10', {'n': noteMin.toStringAsFixed(0)}));
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  Future<void> _ouvrirApercuPoster(
    AtlasGeometries geom,
    AtlasSnapshot snapshot,
    AtlasPalette palette,
    String? filtreCouleur,
    double? noteMin,
  ) async {
    if (_partageEnCours) return;
    setState(() => _partageEnCours = true);
    Uint8List? posterBytes;
    try {
      posterBytes = await AtlasPosterRenderer.rendrePng(
        geom: geom,
        snapshot: snapshot,
        palette: palette,
        niveau: _niveauActif,
        filtreStatut: _filtreStatut,
        filtreLibelle: _libelleFiltresActifs(filtreCouleur, noteMin, _filtreStatut),
      );
    } finally {
      if (mounted) setState(() => _partageEnCours = false);
    }
    if (!mounted || posterBytes == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Impossible de préparer le poster pour le moment.', 'Unable to prepare poster right now.'))),
        );
      }
      return;
    }

    final bytes = posterBytes;
    final nPays = snapshot.compter(AtlasGranularite.pays);
    final nAop = snapshot.compter(AtlasGranularite.appellation);
    final texte = tr(
      'Mon Atlas Chatmelier : {p} pays · {a} appellations explorées 🍷',
      'My Chatmelier Atlas: {p} countries · {a} appellations explored 🍷',
      {'p': '$nPays', 'a': '$nAop'},
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
        decoration: BoxDecoration(
          color: palette.estSombre ? const Color(0xFF1A171C) : const Color(0xFFFAF5EC),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: palette.bordureChrome),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(color: palette.bordureChrome, borderRadius: BorderRadius.circular(2)),
              ),
              Text(
                tr('Poster HD de votre Atlas', 'HD Poster of your Atlas'),
                style: GoogleFonts.playfairDisplay().copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: palette.texteLabel,
                ),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.52),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await _partagerVueActuelle(snapshot);
                      },
                      icon: const Icon(Icons.crop_free_rounded, size: 17),
                      label: Text(tr('Vue zoomée', 'Zoomed view')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF8B1E3F),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await Share.shareXFiles(
                          [XFile.fromData(bytes, mimeType: 'image/png', name: 'mon_atlas_chatmelier_hd.png')],
                          text: texte,
                        );
                      },
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: Text(tr('Partager le poster HD', 'Share HD poster')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _partagerVueActuelle(AtlasSnapshot snapshot) async {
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

  void _allerSurResultat(AtlasRechercheResultat r) {
    FocusScope.of(context).unfocus();
    setState(() {
      _afficherRecherche = false;
      _requeteRecherche = '';
      _searchCtrl.clear();
      _niveauVerrouille = r.niveau;
      _selection = r.selection;
    });
    _centrerSur(r.centre, r.niveau.zoomCible);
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
    final noteMin = ref.watch(atlasNoteMinProvider);
    final filtresActifs = filtreCouleur != null || noteMin != null;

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
                          minScale: 0.75,
                          maxScale: 40.0,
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
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () {},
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
                                onTap: () {
                                  final router = GoRouter.maybeOf(context);
                                  if (router != null) {
                                    if (router.canPop()) {
                                      router.pop();
                                    } else {
                                      router.go('/');
                                    }
                                  } else {
                                    Navigator.of(context).maybePop();
                                  }
                                },
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  tr('Mon Atlas', 'My Atlas'),
                                  style: GoogleFonts.playfairDisplay().copyWith(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w700,
                                    color: palette.texteLabel,
                                    height: 1.1,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              _boutonRond(
                                icon: Icons.search_rounded,
                                tooltip: tr('Rechercher un terroir', 'Search a terroir'),
                                palette: palette,
                                actif: _afficherRecherche,
                                onTap: () {
                                  setState(() {
                                    _afficherRecherche = !_afficherRecherche;
                                    if (!_afficherRecherche) {
                                      _requeteRecherche = '';
                                      _searchCtrl.clear();
                                    }
                                  });
                                  if (_afficherRecherche) {
                                    Future.microtask(() => _searchFocus.requestFocus());
                                  }
                                },
                              ),
                              const SizedBox(width: 4),
                              _boutonRond(
                                icon: Icons.tune_rounded,
                                tooltip: tr('Filtrer (couleur & note)', 'Filter (colour & rating)'),
                                palette: palette,
                                actif: filtresActifs || _afficherFiltreCouleur,
                                onTap: () => setState(() => _afficherFiltreCouleur = !_afficherFiltreCouleur),
                              ),
                              const SizedBox(width: 4),
                              _boutonRond(
                                icon: estSombre ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                                tooltip: estSombre
                                    ? tr('Ambiance Parchemin', 'Parchment theme')
                                    : tr('Ambiance Ardoise & Or', 'Slate & Gold theme'),
                                palette: palette,
                                onTap: () => _basculerAmbiance(appEstSombre),
                              ),
                              const SizedBox(width: 4),
                              _boutonRond(
                                icon: Icons.explore_outlined,
                                tooltip: tr('Vue monde', 'World view'),
                                palette: palette,
                                onTap: _reinitialiserVueMonde,
                              ),
                              const SizedBox(width: 4),
                              _boutonRond(
                                icon: _partageEnCours ? Icons.hourglass_top_rounded : Icons.ios_share_rounded,
                                tooltip: tr('Partager mon Atlas', 'Share my Atlas'),
                                palette: palette,
                                onTap: () => _ouvrirApercuPoster(geom, snapshot, palette, filtreCouleur, noteMin),
                              ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 42, top: 2),
                            child: Text(
                              tr(
                                '{p} pays · {a} appellations · {d} domaines',
                                '{p} countries · {a} appellations · {d} estates',
                                {'p': '$nPays', 'a': '$nAop', 'd': '$nDom'},
                              ),
                              style: TextStyle(fontSize: 12, color: palette.texteLabelDiscret),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_afficherRecherche) ...[
                            const SizedBox(height: 8),
                            _panneauRecherche(geom, snapshot, palette),
                          ],
                          if (_afficherFiltreCouleur) ...[
                            const SizedBox(height: 8),
                            _barreFiltres(palette, filtreCouleur, noteMin),
                          ],
                        ],
                      ),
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
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {},
                            child: _tiroirSelection(_selection!, palette),
                          ),
                          const SizedBox(height: 8),
                        ] else if ((_filtreStatut != null || filtresActifs) &&
                            snapshot.compter(_niveauActif, statut: _filtreStatut) == 0) ...[
                          _bandeauFiltreVide(palette, filtresActifs),
                          const SizedBox(height: 8),
                        ],
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {},
                          child: _barreGranularite(snapshot, palette),
                        ),
                        const SizedBox(height: 8),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {},
                          child: _barreLegende(snapshot, palette),
                        ),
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
            width: 34,
            height: 34,
            child: Icon(icon, size: 17, color: actif ? palette.enCave : palette.texteLabel),
          ),
        ),
      ),
    );
  }

  Widget _panneauRecherche(AtlasGeometries geom, AtlasSnapshot snapshot, AtlasPalette palette) {
    final resultats = AtlasAggregator.rechercher(
      requete: _requeteRecherche,
      snapshot: snapshot,
      paysGeoms: geom.pays,
      aopEuGeoms: geom.aopEu,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            color: palette.surfaceChrome,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: palette.bordureChrome),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Icon(Icons.search_rounded, size: 18, color: palette.texteLabelDiscret),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const Key('atlas_search_field'),
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  style: TextStyle(fontSize: 13.5, color: palette.texteLabel),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: tr('Pays, région, appellation ou domaine…', 'Country, region, appellation or estate…'),
                    hintStyle: TextStyle(fontSize: 13, color: palette.texteLabelDiscret),
                  ),
                  onChanged: (v) => setState(() => _requeteRecherche = v),
                ),
              ),
              if (_requeteRecherche.isNotEmpty)
                GestureDetector(
                  onTap: () => setState(() {
                    _requeteRecherche = '';
                    _searchCtrl.clear();
                  }),
                  child: Icon(Icons.close_rounded, size: 18, color: palette.texteLabelDiscret),
                ),
            ],
          ),
        ),
        if (_requeteRecherche.trim().length >= 2)
          Container(
            margin: const EdgeInsets.only(top: 6),
            constraints: const BoxConstraints(maxHeight: 230),
            decoration: BoxDecoration(
              color: palette.surfaceChrome,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.bordureChrome),
            ),
            child: resultats.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      tr('Aucun terroir trouvé pour « {q} ».', 'No terroir found for "{q}".', {'q': _requeteRecherche.trim()}),
                      style: TextStyle(fontSize: 12.5, color: palette.texteLabelDiscret),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    shrinkWrap: true,
                    itemCount: resultats.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: palette.bordureChrome),
                    itemBuilder: (_, idx) {
                      final r = resultats[idx];
                      final dotCol = r.statut.estExplore ? palette.couleurPour(r.statut) : palette.bordureTerre;
                      return InkWell(
                        onTap: () => _allerSurResultat(r),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: dotCol,
                                  shape: BoxShape.circle,
                                  border: r.statut == AtlasStatut.lesDeux
                                      ? Border.all(color: palette.liseretLesDeux, width: 1.5)
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.nom,
                                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: palette.texteLabel),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      r.sousTitre,
                                      style: TextStyle(fontSize: 11, color: palette.texteLabelDiscret),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: palette.ocean.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  r.niveau.libelle,
                                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: palette.texteLabelDiscret),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
      ],
    );
  }

  Widget _barreFiltres(AtlasPalette palette, String? couleurActive, double? noteMin) {
    final couleurs = <(String?, String)>[
      (null, tr('Tous', 'All')),
      ('red', tr('Rouge', 'Red')),
      ('white', tr('Blanc', 'White')),
      ('rose', tr('Rosé', 'Rosé')),
      ('sparkling', tr('Bulles', 'Sparkling')),
      ('sweet', tr('Doux', 'Sweet')),
    ];
    final notes = <(double?, String)>[
      (null, tr('Toutes notes', 'All ratings')),
      (8.0, '★ ≥ 8/10'),
      (9.0, tr('Coups de cœur ≥ 9', 'Favourites ≥ 9')),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (code, lib) in couleurs)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    onTap: () {
                      ref.read(atlasCouleurFiltreProvider.notifier).state = code;
                      if (_selection != null) setState(() => _selection = null);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                      decoration: BoxDecoration(
                        color: couleurActive == code ? palette.goute : palette.surfaceChrome,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: couleurActive == code ? palette.goute : palette.bordureChrome),
                      ),
                      child: Text(
                        lib,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: couleurActive == code ? Colors.white : palette.texteLabel,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (seuil, lib) in notes)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    onTap: () {
                      ref.read(atlasNoteMinProvider.notifier).state = seuil;
                      if (_selection != null) setState(() => _selection = null);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                      decoration: BoxDecoration(
                        color: noteMin == seuil ? palette.enCave : palette.surfaceChrome,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: noteMin == seuil ? palette.enCave : palette.bordureChrome),
                      ),
                      child: Text(
                        lib,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: noteMin == seuil ? const Color(0xFF1A1410) : palette.texteLabel,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bandeauFiltreVide(AtlasPalette palette, bool filtresActifs) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        ref.read(atlasCouleurFiltreProvider.notifier).state = null;
        ref.read(atlasNoteMinProvider.notifier).state = null;
        setState(() => _filtreStatut = null);
      },
      child: Container(
        key: const Key('atlas_filtre_vide'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: palette.surfaceChrome,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: palette.enCave.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.filter_alt_off_rounded, size: 15, color: palette.enCave),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                tr(
                  'Aucun terroir pour ce filtre · Touchez pour réinitialiser',
                  'No terroir matches this filter · Tap to reset',
                ),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.texteLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _barreGranularite(AtlasSnapshot snapshot, AtlasPalette palette) {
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
              onTap: () => setState(() {
                _niveauVerrouille = null;
                _autoNiveau = AtlasGranulariteX.pourZoom(_zoom);
              }),
            ),
            for (final niv in AtlasGranularite.values)
              _piluleNiveau(
                label: niv.libelle,
                selectionne: _niveauVerrouille == niv,
                enSurbrillance: estAuto && _autoNiveau == niv,
                couleurActif: couleurActif,
                texteActif: texteActif,
                palette: palette,
                onTap: () => _selectionnerNiveau(niv, snapshot),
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
    if (sel is AtlasSelectionCluster) {
      return _tiroirCluster(sel.cluster, palette);
    }
    return const SizedBox.shrink();
  }

  Widget _tiroirCluster(AtlasDomaineCluster cluster, AtlasPalette palette) {
    return Container(
      key: const Key('atlas_tiroir_cluster'),
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      constraints: const BoxConstraints(maxHeight: 220),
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
                child: Text(
                  tr('{n} domaines ici', '{n} estates here', {'n': '${cluster.domaines.length}'}),
                  style: GoogleFonts.playfairDisplay().copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: palette.texteLabel,
                  ),
                ),
              ),
              InkWell(
                onTap: () => setState(() => _selection = null),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.close_rounded, size: 18, color: palette.texteLabelDiscret),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: cluster.domaines.length,
              separatorBuilder: (_, __) => Divider(height: 1, color: palette.bordureChrome),
              itemBuilder: (_, idx) {
                final d = cluster.domaines[idx];
                return InkWell(
                  onTap: () => setState(() => _selection = AtlasSelectionDomaine(d)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(color: palette.couleurPour(d.statut), shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            d.nom,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.texteLabel),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (d.nbBouteillesCave > 0)
                          Text(
                            '${d.nbBouteillesCave}×',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: palette.enCave),
                          ),
                        const SizedBox(width: 6),
                        Icon(Icons.chevron_right_rounded, size: 16, color: palette.texteLabelDiscret),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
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
            _blocInexplore(s, palette)
          else ...[
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _statPastille(palette.enCave, tr('{n} en cave', '{n} in cellar', {'n': '${s.nbBouteillesCave}'}), palette),
                _statPastille(
                  palette.goute,
                  s.nbDegustations <= 1
                      ? tr('{n} goûté', '{n} tasted', {'n': '${s.nbDegustations}'})
                      : tr('{n} goûtés', '{n} tasted', {'n': '${s.nbDegustations}'}),
                  palette,
                ),
                if (s.noteMoyenne != null)
                  _statPastille(
                    palette.liseretLesDeux,
                    tr('Moy. {n}/10', 'Avg. {n}/10', {'n': aUneDecimale(s.noteMoyenne!)}),
                    palette,
                  ),
              ],
            ),
            if (s.nomsDomaines.isNotEmpty || suivant != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: s.nomsDomaines.isEmpty
                        ? const SizedBox.shrink()
                        : SingleChildScrollView(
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
            if (s.niveau == AtlasGranularite.appellation || s.niveau == AtlasGranularite.region) ...[
              Builder(builder: (context) {
                final ficheTerroir = CarnetTerroirResolver.trouverFiche(
                  appellation: s.nom,
                  region: s.nom,
                  pays: s.sousTitre,
                );
                if (ficheTerroir == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('atlas_ouvrir_carnet_terroir'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => CarnetTerroirSheet.montrer(
                        context,
                        vin: Wine(
                          id: 'atlas_${ficheTerroir.id}',
                          name: ficheTerroir.nomOfficiel,
                          type: '',
                          country: ficheTerroir.pays,
                          region: ficheTerroir.region,
                          appellation: ficheTerroir.nomOfficiel,
                        ),
                      ),
                      icon: Icon(
                        Icons.auto_stories_outlined,
                        size: 16,
                        color: palette.estSombre ? palette.enCave : palette.goute,
                      ),
                      label: Text(
                        tr('Carnet Terroir →', 'Terroir Notebook →'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: palette.estSombre ? palette.enCave : palette.goute,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
          ],
        ],
      ),
    );
  }

  Widget _blocInexplore(AtlasTerritoireStats s, AtlasPalette palette) {
    final envies = ref.watch(enviesProvider).valueOrNull ?? const <EnvieVin>[];

    if (s.niveau == AtlasGranularite.pays) {
      final palais = ref.watch(tasteProfilesListProvider).valueOrNull?.where((p) => p.isPrimary).firstOrNull;
      final modeleV3 = ref.watch(modelePalaisV3Provider);
      final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
      final cave = ref.watch(bouteillesDeMesCavesProvider).valueOrNull ?? const <Bottle>[];
      final dec = DecouverteTerroirsService.calculer(
        palais: palais,
        modeleV3: modeleV3,
        journal: journal,
        cave: cave,
        envies: envies,
        filtrePays: s.nom,
        inclureDejaExplores: true,
        limite: 3,
      );
      if (dec.recommandations.isNotEmpty) {
        return Column(
          key: const Key('atlas_decouvertes_pays'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                'À découvrir ici selon votre palais',
                'Recommended to explore here for your palate',
              ),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: palette.estSombre ? const Color(0xFFD4AF37) : const Color(0xFF8B1E3F),
              ),
            ),
            const SizedBox(height: 6),
            for (final r in dec.recommandations)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    if (r.scoreAffiche != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD4AF37).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          r.scoreAffiche!,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: palette.texteLabel,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.fiche.nomOfficiel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: palette.texteLabel),
                          ),
                          if (r.phrasePont != null || r.domainesVerifies.isNotEmpty)
                            Text(
                              r.phrasePont ?? r.domainesVerifies.first.nomOfficiel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: palette.texteLabelDiscret),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: r.estDansEnvies
                          ? null
                          : () async {
                              final messager = ScaffoldMessenger.maybeOf(context);
                              await ref.read(enviesRepositoryProvider).ajouter(
                                    typeEnvie: TypeEnvie.appellation,
                                    terroirId: r.fiche.id,
                                    pays: r.fiche.pays,
                                    nomLibre: r.fiche.nomOfficiel,
                                    couleur: r.couleur,
                                    region: r.fiche.region,
                                    source: 'atlas',
                                    note: r.phrasePont,
                                  );
                              ref.invalidate(enviesProvider);
                              messager?.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    tr('« {a} » ajouté à vos envies.', '"{a}" added to your wishlist.',
                                        {'a': r.fiche.nomOfficiel}),
                                  ),
                                ),
                              );
                            },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: Text(
                          r.estDansEnvies ? '✓' : tr('+ Envie', '+ Save'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: palette.estSombre ? const Color(0xFFD4AF37) : const Color(0xFF8B1E3F),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => TasteProfileRadarScreen.show(
                  context,
                  initialMode: RadarViewMode.decouvrir,
                  initialPays: dec.recommandations.first.fiche.pays,
                ),
                child: Text(
                  tr('Voir tout {p} & Mémo Voyage →', 'See all {p} & Travel Memo →', {'p': s.nom}),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        );
      }
    }

    if (s.niveau == AtlasGranularite.appellation || s.niveau == AtlasGranularite.region) {
      final fiche = CarnetTerroirResolver.trouverFiche(appellation: s.nom, region: s.nom, pays: s.sousTitre);
      if (s.niveau == AtlasGranularite.region) {
        return Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              tr(
                'Aucun vin en cave ni goûté ici pour l\'instant — prêt à être gratté !',
                'No bottle in cellar or tasted here yet — ready to scratch off!',
              ),
              style: TextStyle(fontSize: 12, color: palette.texteLabelDiscret),
            ),
            if (fiche != null)
              TextButton.icon(
                key: const Key('atlas_ouvrir_carnet_terroir'),
                onPressed: () => CarnetTerroirSheet.montrer(
                  context,
                  vin: Wine(
                    id: 'atlas_${fiche.id}',
                    name: fiche.nomOfficiel,
                    type: '',
                    country: fiche.pays,
                    region: fiche.region,
                    appellation: fiche.nomOfficiel,
                  ),
                ),
                icon: const Icon(Icons.auto_stories_outlined, size: 16),
                label: Text(tr('Carnet Terroir →', 'Terroir Notebook →'), style: const TextStyle(fontSize: 12)),
              ),
          ],
        );
      }
      final deja = envies.any((e) =>
          !e.estAchete &&
          e.typeEnvie == TypeEnvie.appellation &&
          ((fiche != null && e.terroirId == fiche.id) || e.nomLibre.toLowerCase() == s.nom.toLowerCase()));
      return Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            tr(
              'Appellation pas encore grattée — ajoutez-la à vos envies.',
              'Appellation not scratched off yet — save it to your wishlist.',
            ),
            style: TextStyle(fontSize: 12, color: palette.texteLabelDiscret),
          ),
          if (fiche != null)
            TextButton.icon(
              key: const Key('atlas_ouvrir_carnet_terroir'),
              onPressed: () => CarnetTerroirSheet.montrer(
                context,
                vin: Wine(
                  id: 'atlas_${fiche.id}',
                  name: fiche.nomOfficiel,
                  type: '',
                  country: fiche.pays,
                  region: fiche.region,
                  appellation: fiche.nomOfficiel,
                ),
              ),
              icon: const Icon(Icons.auto_stories_outlined, size: 16),
              label: Text(tr('Carnet Terroir →', 'Terroir Notebook →'), style: const TextStyle(fontSize: 12)),
            ),
          TextButton.icon(
            onPressed: deja
                ? null
                : () async {
                    final messager = ScaffoldMessenger.maybeOf(context);
                    await ref.read(enviesRepositoryProvider).ajouter(
                          typeEnvie: TypeEnvie.appellation,
                          terroirId: fiche?.id,
                          pays: fiche?.pays ?? s.sousTitre,
                          nomLibre: fiche?.nomOfficiel ?? s.nom,
                          region: fiche?.region,
                          source: 'atlas',
                        );
                    ref.invalidate(enviesProvider);
                    messager?.showSnackBar(
                      SnackBar(
                        content: Text(
                          tr('« {a} » ajouté à vos envies.', '"{a}" added to your wishlist.', {'a': s.nom}),
                        ),
                      ),
                    );
                  },
            icon: Icon(deja ? Icons.bookmark_added : Icons.bookmark_add_outlined, size: 16),
            label: Text(deja ? tr('En envie', 'Saved') : tr('+ Envie', '+ Save'), style: const TextStyle(fontSize: 12)),
          ),
        ],
      );
    }

    return Text(
      tr(
        'Aucun vin en cave ni goûté ici pour l\'instant — prêt à être gratté !',
        'No bottle in cellar or tasted here yet — ready to scratch off!',
      ),
      style: TextStyle(fontSize: 12.5, color: palette.texteLabelDiscret),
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
                            {'n': '${d.nbDegustations}', 'm': aUneDecimale(d.noteMoyenne!)},
                          ),
                    style: TextStyle(fontSize: 12.5, color: palette.texteLabel),
                  ),
                ),
              ],
            ),
          ],
          Builder(builder: (context) {
            final ficheDom = FichesDomainesResolver.trouver(
              producteur: d.nom,
              nom: d.nom,
              appellation: d.appellation ?? d.region,
            );
            final envies = ref.watch(enviesProvider).valueOrNull ?? const <EnvieVin>[];
            final deja = envies.any((e) =>
                !e.estAchete &&
                e.typeEnvie == TypeEnvie.domaine &&
                ((ficheDom != null && e.domaineId == ficheDom.id) ||
                    e.nomLibre.toLowerCase() == d.nom.toLowerCase()));
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (ficheDom != null)
                    TextButton.icon(
                      key: const Key('atlas_ouvrir_fiche_domaine'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => CarnetTerroirSheet.montrerDomaine(context, ficheDom),
                      icon: const Icon(Icons.menu_book_outlined, size: 16),
                      label: Text(
                        tr('Fiche du domaine →', 'Estate profile →'),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  TextButton.icon(
                    key: const Key('atlas_domaine_ajouter_envie'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: deja
                        ? null
                        : () async {
                            final messager = ScaffoldMessenger.maybeOf(context);
                            await ref.read(enviesRepositoryProvider).ajouter(
                                  typeEnvie: TypeEnvie.domaine,
                                  domaineId: ficheDom?.id,
                                  pays: ficheDom?.pays,
                                  nomLibre: ficheDom?.nomOfficiel ?? d.nom,
                                  producteur: ficheDom?.nomOfficiel ?? d.nom,
                                  region: ficheDom?.region ?? d.region,
                                  source: 'atlas',
                                );
                            ref.invalidate(enviesProvider);
                            messager?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  tr('Domaine « {d} » ajouté à vos envies.', 'Estate "{d}" added to your wishlist.',
                                      {'d': d.nom}),
                                ),
                              ),
                            );
                          },
                    icon: Icon(deja ? Icons.bookmark_added : Icons.bookmark_add_outlined, size: 16),
                    label: Text(
                      deja ? tr('En envie', 'Saved') : tr('+ Envie', '+ Save'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            );
          }),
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
