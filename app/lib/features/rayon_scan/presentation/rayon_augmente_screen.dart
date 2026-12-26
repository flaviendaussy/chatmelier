import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../../shared/utils/usage.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/taste_profile.dart';
import '../../auth/domain/v3/modele_palais_v3.dart';
import '../../envies/data/envies_repository.dart';
import '../../envies/domain/envie_vin.dart';
import '../../menu_scan/data/cellar_context_provider.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../menu_scan/domain/food_pairing_engine.dart';
import '../../menu_scan/presentation/pastille_du_vin.dart';
import '../data/rayon_scan_service.dart';
import '../data/rayons_recents_store.dart';
import '../domain/enrichisseur_rayon.dart';
import '../domain/rayon_scanne.dart';
import 'fiche_bouteille_rayon_sheet.dart';
import 'placement_bulles_rayon.dart';
import 'rayon_capture_screen.dart';

/// Rouvre le dernier rayon scanné si `/scan/rayon/result` est ouvert sans `extra`.
class DernierRayonOuScan extends ConsumerWidget {
  const DernierRayonOuScan({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recents = ref.watch(rayonsRecentsProvider);
    return recents.when(
      data: (rayons) => rayons.isNotEmpty
          ? RayonAugmenteScreen(rayon: rayons.first)
          : const RayonCaptureScreen(),
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, __) => const RayonCaptureScreen(),
    );
  }
}

/// Écran 2 — Vue « Rayon Augmenté » (Photo haute-res zoomable + bulles flottantes + tiroir Top 3 & Liste).
///
/// L'overlay `VueRayonAugmente` est piloté uniquement par des coordonnées normalisées `[0..1]` :
/// il servira tel quel pour V2 (keyframes vidéo) et V3 (homographie AR live à 30 Hz).
class RayonAugmenteScreen extends ConsumerStatefulWidget {
  final RayonScanne rayon;

  const RayonAugmenteScreen({super.key, required this.rayon});

  @override
  ConsumerState<RayonAugmenteScreen> createState() => _RayonAugmenteScreenState();
}

class _RayonAugmenteScreenState extends ConsumerState<RayonAugmenteScreen>
    with SingleTickerProviderStateMixin {
  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFC9A84C);
  static const _emeraude = Color(0xFF00897B);

  final TransformationController _zoomCtrl = TransformationController();
  final TextEditingController _rechercheCtrl = TextEditingController();
  late final AnimationController _zoomAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  Animation<Matrix4>? _matrixAnim;

  bool _modeListe = false;
  int _photoCourante = 0;
  FiltreRayon _filtre = FiltreRayon.tous;
  TriRayon _tri = TriRayon.pourVous;
  String _couleur = 'all';
  String _recherche = '';
  String? _bouteilleFocaliseeId;
  late double? _budgetMax = widget.rayon.budgetMaxInitial;
  late String? _plat = widget.rayon.platInitial;

  // Mémoïsation de l'enrichissement local : 0 ms lors des taps, filtres et zooms.
  RayonScanne? _cacheEnrichi;
  Object? _cacheCle;
  Size _taillePhotoCanvas = Size.zero;

  @override
  void initState() {
    super.initState();
    Usage.trace('rayon_lu');
    if (_plat != null && _plat!.trim().isNotEmpty) {
      _filtre = FiltreRayon.plat;
    }
    _zoomAnim.addListener(() {
      final m = _matrixAnim?.value;
      if (m != null) _zoomCtrl.value = m;
    });
    // Retient ce rayon localement pour le rouvrir en 1 tap depuis « Ce soir ».
    ref.read(rayonsRecentsProvider.notifier).retenir(widget.rayon).catchError((_) {});
  }

  @override
  void dispose() {
    _zoomAnim.dispose();
    _zoomCtrl.dispose();
    _rechercheCtrl.dispose();
    super.dispose();
  }

  RayonScanne _enrichiMemoise({
    required TasteProfile? palais,
    required ModelePalaisV3? modeleV3,
    required ContexteDeCave contexteCave,
    required List<EnvieVin> envies,
    required bool isFr,
  }) {
    final cle = Object.hash(widget.rayon, palais, modeleV3, contexteCave, envies.length, _plat, isFr);
    if (_cacheEnrichi != null && _cacheCle == cle) return _cacheEnrichi!;
    final res = EnrichisseurRayon.enrichir(
      widget.rayon,
      palais: palais,
      modeleV3: modeleV3,
      contexteCave: contexteCave,
      envies: envies,
      plat: _plat,
      isFr: isFr,
    );
    _cacheCle = cle;
    _cacheEnrichi = res;
    return res;
  }

  void _localiserSurLaPhoto(BouteilleEnRayon b, int nbPhotos) {
    HapticFeedback.lightImpact();
    final ciblePhoto = b.photoIndex.clamp(0, math.max(0, nbPhotos - 1)).toInt();
    setState(() {
      _modeListe = false;
      _photoCourante = ciblePhoto;
      _bouteilleFocaliseeId = b.vin.id;
    });
    final box = b.boite;
    if (box == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = _taillePhotoCanvas;
      if (s.width <= 0 || s.height <= 0) return;
      const zoom = 2.15;
      final cx = box.centre.dx * s.width;
      final cy = box.centre.dy * s.height;
      final tx = (s.width / 2 - cx * zoom).clamp(-s.width * (zoom - 1), 0.0);
      final ty = (s.height / 2 - cy * zoom).clamp(-s.height * (zoom - 1), 0.0);
      final cible = Matrix4.identity()
        ..translateByDouble(tx, ty, 0.0, 1.0)
        ..scaleByDouble(zoom, zoom, 1.0, 1.0);
      _matrixAnim = Matrix4Tween(begin: _zoomCtrl.value.clone(), end: cible).animate(
        CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic),
      );
      _zoomAnim.forward(from: 0);
    });
  }

  void _reinitialiserZoom() {
    _matrixAnim = Matrix4Tween(begin: _zoomCtrl.value.clone(), end: Matrix4.identity()).animate(
      CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic),
    );
    _zoomAnim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';

    final profils = ref.watch(tasteProfilesListProvider).valueOrNull;
    final palais = (profils != null && profils.isNotEmpty)
        ? profils.firstWhere((p) => p.isPrimary, orElse: () => profils.first)
        : null;
    final modeleV3 = ref.watch(modelePalaisV3Provider);
    final contexteCave = ref.watch(cellarContextProvider).valueOrNull ?? const ContexteDeCave();
    final envies = ref.watch(enviesProvider).valueOrNull ?? const <EnvieVin>[];

    final enrichi = _enrichiMemoise(
      palais: palais,
      modeleV3: modeleV3,
      contexteCave: contexteCave,
      envies: envies,
      isFr: isFr,
    );

    final filtreesBase = EnrichisseurRayon.filtrerEtTrier(
      enrichi.bouteilles,
      filtre: _filtre,
      budgetMax: _budgetMax,
      couleur: _couleur,
      tri: _tri,
    );
    final qNorm = sansAccents(_recherche).toLowerCase().trim();
    final filtrees = qNorm.isEmpty
        ? filtreesBase
        : [
            for (final b in filtreesBase)
              if (sansAccents('${b.vin.name} ${b.vin.producer} ${b.vin.appellation ?? ''} ${b.vin.region ?? ''}')
                  .toLowerCase()
                  .contains(qNorm))
                b,
          ];

    final photo = enrichi.photos.isNotEmpty
        ? enrichi.photos[_photoCourante.clamp(0, enrichi.photos.length - 1)]
        : null;
    final aUnePhotoAffichable = _providerPhoto(photo) != null;
    final afficherListe = _modeListe || !aUnePhotoAffichable;

    final bulles = photo == null
        ? const <BulleRayon>[]
        : EnrichisseurRayon.selectionnerBullesVisibles(filtrees, photoIndex: photo.index);

    final nbEnvies = enrichi.bouteilles.where((b) => b.envie != null).length;
    final nbPromos = enrichi.bouteilles.where((b) => b.aUnePromo || b.vin.isDeal).length;

    return Scaffold(
      backgroundColor: afficherListe ? theme.colorScheme.surface : const Color(0xFF120E10),
      body: Stack(
        children: [
          if (afficherListe)
            _vueListeComplete(theme, isDark, enrichi, filtrees)
          else ...[
            // Photo zoomable + voile projecteur + filets + bulles anti-collision 2D
            Positioned.fill(
              child: _VuePhotoAugmentee(
                photo: photo!,
                provider: _providerPhoto(photo)!,
                bulles: bulles,
                bouteillesDeLaPhoto: [
                  for (final b in filtrees)
                    if (b.photoIndex == photo.index) b,
                ],
                zoomController: _zoomCtrl,
                idFocalise: _bouteilleFocaliseeId,
                onTailleCanvas: (s) => _taillePhotoCanvas = s,
                onTapBouteille: (b) {
                  HapticFeedback.lightImpact();
                  setState(() => _bouteilleFocaliseeId = b.vin.id);
                  _ouvrirFiche(b, photo);
                },
              ),
            ),
            // Tiroir bas repliable « Top 3 du rayon » / « Top 5 de l'allée »
            _tiroirBas(theme, isDark, enrichi, filtrees, photo),
          ],

          // Barre flottante supérieure (Fermer · Photo/Liste · Ruban sections V2 · Filtres)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _barreSuperieure(
              theme,
              isDark,
              enrichi: enrichi,
              filtrees: filtrees,
              afficherListe: afficherListe,
              aUnePhoto: aUnePhotoAffichable,
              nbEnvies: nbEnvies,
              nbPromos: nbPromos,
            ),
          ),
        ],
      ),
    );
  }

  Widget _barreSuperieure(
    ThemeData theme,
    bool isDark, {
    required RayonScanne enrichi,
    required List<BouteilleEnRayon> filtrees,
    required bool afficherListe,
    required bool aUnePhoto,
    required int nbEnvies,
    required int nbPromos,
  }) {
    final surPhoto = !afficherListe;
    final nbPhotos = enrichi.photos.length;
    final fond = surPhoto
        ? Colors.black.withValues(alpha: 0.62)
        : theme.colorScheme.surface.withValues(alpha: 0.96);
    final texte = surPhoto ? Colors.white : theme.colorScheme.onSurface;
    final top3Ids = {for (final b in filtrees.take(3)) b.vin.id};

    return Container(
      padding: EdgeInsets.fromLTRB(12, MediaQuery.paddingOf(context).top + 8, 12, 10),
      decoration: BoxDecoration(
        color: fond,
        border: surPhoto ? null : Border(bottom: BorderSide(color: Colors.grey.withValues(alpha: 0.16))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                key: const Key('rayon_fermer'),
                tooltip: tr('Fermer', 'Close'),
                icon: Icon(Icons.close, color: texte),
                onPressed: () => context.canPop() ? context.pop() : context.go('/ce-soir'),
              ),
              const Spacer(),
              if (aUnePhoto)
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: surPhoto ? Colors.white.withValues(alpha: 0.14) : Colors.grey.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _segmentMode(
                        cle: const Key('rayon_mode_photo'),
                        label: tr('Photo', 'Photo'),
                        actif: !_modeListe,
                        surPhoto: surPhoto,
                        onTap: () => setState(() => _modeListe = false),
                      ),
                      _segmentMode(
                        cle: const Key('rayon_mode_liste'),
                        label: tr('Liste', 'List'),
                        actif: _modeListe,
                        surPhoto: surPhoto,
                        onTap: () => setState(() => _modeListe = true),
                      ),
                    ],
                  ),
                )
              else
                Text(
                  widget.rayon.nomMagasin ?? tr('Rayon analysé', 'Scanned shelf'),
                  style: TextStyle(color: texte, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              const Spacer(),
              IconButton(
                tooltip: tr('Nouveau rayon', 'Scan another shelf'),
                icon: Icon(Icons.add_a_photo_outlined, color: texte, size: 20),
                onPressed: () => context.pushReplacement('/scan/rayon'),
              ),
            ],
          ),
          if (nbPhotos >= 2 && !afficherListe) ...[
            const SizedBox(height: 6),
            SizedBox(
              key: const Key('rayon_ruban_sections'),
              height: 54,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: nbPhotos,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final ph = enrichi.photos[idx];
                  final prov = _providerPhoto(ph);
                  final actives = _photoCourante == idx;
                  final vinsSection = enrichi.bouteilles.where((b) => b.photoIndex == ph.index).toList();
                  final aVedette = vinsSection.any((b) => b.envie != null || top3Ids.contains(b.vin.id));
                  return GestureDetector(
                    key: Key('rayon_section_${idx + 1}'),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _photoCourante = idx;
                        _bouteilleFocaliseeId = null;
                      });
                      _reinitialiserZoom();
                    },
                    child: Container(
                      width: 78,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: actives ? _or : Colors.white.withValues(alpha: 0.30),
                          width: actives ? 2.0 : 1.0,
                        ),
                        color: Colors.black54,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (prov != null) Image(image: prov, fit: BoxFit.cover),
                          Container(color: Colors.black.withValues(alpha: actives ? 0.25 : 0.48)),
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                              color: Colors.black.withValues(alpha: 0.72),
                              child: Text(
                                'S${idx + 1}${aVedette ? ' ★' : ''} · ${vinsSection.length}',
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: aVedette ? const Color(0xFFF7DC8B) : Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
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
          const SizedBox(height: 6),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _puceFiltre(
                  label: tr('Tous', 'All'),
                  actif: _filtre == FiltreRayon.tous && _budgetMax == null && _couleur == 'all',
                  surPhoto: surPhoto,
                  onTap: () => setState(() {
                    _filtre = FiltreRayon.tous;
                    _budgetMax = null;
                    _couleur = 'all';
                  }),
                ),
                const SizedBox(width: 6),
                _puceFiltre(
                  cle: const Key('filtre_pour_ce_soir'),
                  label: tr('Pour ce soir', 'Ready tonight'),
                  actif: _filtre == FiltreRayon.pourCeSoir,
                  surPhoto: surPhoto,
                  onTap: () => setState(() => _filtre =
                      _filtre == FiltreRayon.pourCeSoir ? FiltreRayon.tous : FiltreRayon.pourCeSoir),
                ),
                const SizedBox(width: 6),
                _puceFiltre(
                  cle: const Key('filtre_promos'),
                  label: nbPromos > 0 ? '${tr('Promos', 'Deals')} ($nbPromos)' : tr('Promos', 'Deals'),
                  actif: _filtre == FiltreRayon.promos,
                  surPhoto: surPhoto,
                  accent: _emeraude,
                  onTap: () => setState(
                      () => _filtre = _filtre == FiltreRayon.promos ? FiltreRayon.tous : FiltreRayon.promos),
                ),
                const SizedBox(width: 6),
                _puceFiltre(
                  cle: const Key('filtre_budget'),
                  label: _budgetMax != null
                      ? '< ${_budgetMax!.round()} ${_symboleDevise()}'
                      : tr('Budget', 'Budget'),
                  actif: _budgetMax != null,
                  surPhoto: surPhoto,
                  onTap: _choisirBudget,
                ),
                const SizedBox(width: 6),
                _puceFiltre(
                  cle: const Key('filtre_envies'),
                  label: nbEnvies > 0 ? '★ ${tr('Envies', 'Wishlist')} ($nbEnvies)' : tr('Envies', 'Wishlist'),
                  actif: _filtre == FiltreRayon.envies,
                  surPhoto: surPhoto,
                  accent: _or,
                  onTap: () => setState(
                      () => _filtre = _filtre == FiltreRayon.envies ? FiltreRayon.tous : FiltreRayon.envies),
                ),
                const SizedBox(width: 6),
                _puceFiltre(
                  cle: const Key('filtre_couleur'),
                  label: _libelleFiltreCouleur(),
                  actif: _couleur != 'all',
                  surPhoto: surPhoto,
                  onTap: _choisirCouleur,
                ),
                const SizedBox(width: 6),
                _puceFiltre(
                  cle: const Key('filtre_plat'),
                  label: _plat != null && _plat!.isNotEmpty ? '🍽 ${_plat!}' : tr('Mon plat', 'My dish'),
                  actif: _filtre == FiltreRayon.plat && (_plat ?? '').isNotEmpty,
                  surPhoto: surPhoto,
                  onTap: _choisirPlat,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _segmentMode({
    required Key cle,
    required String label,
    required bool actif,
    required bool surPhoto,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: cle,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          color: actif ? (surPhoto ? Colors.white : _bordeaux) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: actif
                ? (surPhoto ? Colors.black87 : Colors.white)
                : (surPhoto ? Colors.white70 : Colors.black54),
          ),
        ),
      ),
    );
  }

  Widget _puceFiltre({
    Key? cle,
    required String label,
    required bool actif,
    required bool surPhoto,
    Color accent = _bordeaux,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: cle,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: actif
              ? accent
              : (surPhoto ? Colors.white.withValues(alpha: 0.14) : Colors.grey.withValues(alpha: 0.14)),
          borderRadius: BorderRadius.circular(18),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: actif ? FontWeight.w700 : FontWeight.w500,
            color: actif ? Colors.white : (surPhoto ? Colors.white : Theme.of(context).colorScheme.onSurface),
          ),
        ),
      ),
    );
  }

  Widget _tiroirBas(
    ThemeData theme,
    bool isDark,
    RayonScanne enrichi,
    List<BouteilleEnRayon> filtrees,
    PhotoDuRayon? photo,
  ) {
    return DraggableScrollableSheet(
      initialChildSize: 0.22,
      minChildSize: 0.14,
      maxChildSize: 0.78,
      snap: true,
      snapSizes: const [0.22, 0.55, 0.78],
      builder: (context, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1C1720) : const Color(0xFFFAF7F2),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 14, offset: Offset(0, -3))],
          ),
          child: CustomScrollView(
            controller: scrollCtrl,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              (enrichi.estBalayage || enrichi.photos.length >= 2)
                                  ? tr(
                                      'Top 5 de l\'allée · {n} vins lus',
                                      'Aisle Top 5 · {n} wines read',
                                      {'n': enrichi.bouteilles.length},
                                    )
                                  : tr(
                                      'Top 3 du rayon · {n} vins lus',
                                      'Top 3 on shelf · {n} wines read',
                                      {'n': enrichi.bouteilles.length},
                                    ),
                              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                          if (filtrees.length != enrichi.bouteilles.length)
                            Text(
                              tr('{n} filtrés', '{n} shown', {'n': filtrees.length}),
                              style: TextStyle(fontSize: 12, color: accentLisible(context, _bordeaux)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (filtrees.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        tr('Aucune bouteille ne correspond à ce filtre.', 'No bottle matches this filter.'),
                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
                      final b = filtrees[i];
                      final ph = enrichi.photos.length > b.photoIndex ? enrichi.photos[b.photoIndex] : photo;
                      return _ligneBouteille(
                        b,
                        rang: i + 1,
                        nbSections: enrichi.photos.length,
                        photo: ph,
                        isDark: isDark,
                        onTap: () {
                          if (b.photoIndex >= 0 && b.photoIndex < enrichi.photos.length && b.photoIndex != _photoCourante) {
                            setState(() => _photoCourante = b.photoIndex);
                          }
                          _ouvrirFiche(b, ph);
                        },
                        onLocaliser: b.boite != null
                            ? () => _localiserSurLaPhoto(b, enrichi.photos.length)
                            : null,
                      );
                    },
                    childCount: filtrees.length,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _vueListeComplete(
    ThemeData theme,
    bool isDark,
    RayonScanne enrichi,
    List<BouteilleEnRayon> filtrees,
  ) {
    final topInset = MediaQuery.paddingOf(context).top + 106;
    return ListView(
      padding: EdgeInsets.fromLTRB(12, topInset, 12, 28),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
          child: TextField(
            key: const Key('rayon_recherche_liste'),
            controller: _rechercheCtrl,
            onChanged: (v) => setState(() => _recherche = v),
            decoration: InputDecoration(
              hintText: tr('Rechercher un domaine, appellation, cuvée…', 'Search producer, appellation, wine…'),
              prefixIcon: const Icon(Icons.search, size: 19),
              suffixIcon: _recherche.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _rechercheCtrl.clear();
                        setState(() => _recherche = '');
                      },
                    )
                  : null,
              isDense: true,
              filled: true,
              fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.04),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 9),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr('{n} bouteilles dans ce rayon', '{n} bottles on this shelf', {'n': filtrees.length}),
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              DropdownButton<TriRayon>(
                value: _tri,
                underline: const SizedBox.shrink(),
                isDense: true,
                onChanged: (v) {
                  if (v != null) setState(() => _tri = v);
                },
                items: [
                  DropdownMenuItem(value: TriRayon.pourVous, child: Text(tr('Pour vous', 'For you'))),
                  DropdownMenuItem(value: TriRayon.prixCroissant, child: Text(tr('Prix croissant', 'Lowest price'))),
                  DropdownMenuItem(value: TriRayon.promosDabord, child: Text(tr('Promos d\'abord', 'Deals first'))),
                ],
              ),
            ],
          ),
        ),
        if (filtrees.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: Text(
                tr('Aucune bouteille ne correspond à ce filtre.', 'No bottle matches this filter.'),
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          )
        else
          for (var i = 0; i < filtrees.length; i++)
            _ligneBouteille(
              filtrees[i],
              rang: i + 1,
              nbSections: enrichi.photos.length,
              photo: enrichi.photos.length > filtrees[i].photoIndex ? enrichi.photos[filtrees[i].photoIndex] : null,
              isDark: isDark,
              onTap: () => _ouvrirFiche(
                filtrees[i],
                enrichi.photos.length > filtrees[i].photoIndex ? enrichi.photos[filtrees[i].photoIndex] : null,
              ),
              onLocaliser: filtrees[i].boite != null && _providerPhoto(
                      enrichi.photos.length > filtrees[i].photoIndex ? enrichi.photos[filtrees[i].photoIndex] : null) != null
                  ? () => _localiserSurLaPhoto(filtrees[i], enrichi.photos.length)
                  : null,
            ),
      ],
    );
  }

  Widget _ligneBouteille(
    BouteilleEnRayon b, {
    required int rang,
    required int nbSections,
    PhotoDuRayon? photo,
    required bool isDark,
    required VoidCallback onTap,
    VoidCallback? onLocaliser,
  }) {
    final v = b.vin;
    final repere = b.repereDansLeRayon(nbSections: nbSections);
    final details = <String>[
      if (v.userMatchScore != null) '${v.userMatchScore!.round()} %',
      if ((v.bottlePrice ?? 0) > 0) v.formaterPrix(v.bottlePrice!),
      if (b.prixBarre != null && (v.bottlePrice ?? 0) > 0 && b.prixBarre! > v.bottlePrice!)
        tr('(au lieu de {p})', '(was {p})', {'p': v.formaterPrix(b.prixBarre!)}),
      if (repere != null) repere,
      if (repere == null && b.apogee?.statut == StatutApogeeRayon.apogee)
        tr('Apogée', 'Peak')
      else if (repere == null && b.apogee?.statut == StatutApogeeRayon.pretCeSoir)
        tr('Prêt ce soir', 'Ready tonight')
      else if (repere == null && b.apogee?.statut == StatutApogeeRayon.aEncaver)
        tr('À encaver', 'Cellar'),
    ];
    final prov = _providerPhoto(photo);
    final box = b.boite;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '#$rang',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  color: rang <= 3 ? accentLisible(context, _or) : Colors.grey,
                ),
              ),
            ),
            if (prov != null && box != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: 28,
                  height: 40,
                  child: Transform.scale(
                    scale: (0.75 / box.hauteur.clamp(0.14, 0.85)).clamp(1.4, 4.0),
                    alignment: Alignment(
                      ((box.xmin + box.xmax) / 2).clamp(0.05, 0.95) * 2 - 1,
                      ((box.ymin + box.ymax) / 2).clamp(0.05, 0.95) * 2 - 1,
                    ),
                    child: Image(image: prov, fit: BoxFit.cover),
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ] else ...[
              pastilleDuVin(v),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${v.name}${v.vintage != null ? ' ${v.vintage}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                        ),
                      ),
                      if (b.envie != null)
                        const Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Icon(Icons.star_rounded, size: 16, color: _or),
                        ),
                      if (b.badgePromoCourt case final promo?)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: _emeraude.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            promo,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _emeraude),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    details.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                  if (v.pontDeCave != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '${v.pontDeCave!.emoji} ${v.pontDeCave!.libelle}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: accentLisible(context, _bordeaux),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (onLocaliser != null)
              IconButton(
                key: Key('rayon_localiser_${v.id}'),
                tooltip: tr('Localiser sur la photo', 'Locate on photo'),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                icon: Icon(Icons.my_location_rounded, size: 18, color: accentLisible(context, _or)),
                onPressed: onLocaliser,
              ),
            const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  void _ouvrirFiche(BouteilleEnRayon b, PhotoDuRayon? photo) {
    FicheBouteilleRayonSheet.montrer(
      context,
      bouteille: b,
      photo: photo,
      platActif: _filtre == FiltreRayon.plat ? _plat : null,
    );
  }

  Future<void> _choisirBudget() async {
    final choix = await showModalBottomSheet<double?>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: Text(tr('Sans limite', 'No limit')),
                selected: _budgetMax == null,
                onSelected: (_) => Navigator.pop(c, -1.0),
              ),
              for (final b in [10.0, 15.0, 20.0, 30.0, 50.0])
                ChoiceChip(
                  label: Text('< ${b.round()} ${_symboleDevise()}'),
                  selected: _budgetMax == b,
                  onSelected: (_) => Navigator.pop(c, b),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choix == null) return;
    setState(() => _budgetMax = choix < 0 ? null : choix);
  }

  Future<void> _choisirPlat() async {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final res = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FeuilleChoixPlatRayon(platInitial: _plat, isFr: isFr),
    );
    if (!mounted || res == null) return;
    setState(() {
      _plat = res.isEmpty ? null : res;
      _filtre = res.isEmpty ? FiltreRayon.tous : FiltreRayon.plat;
    });
  }

  String _libelleFiltreCouleur() => switch (_couleur) {
        'red' => tr('Rouge', 'Red'),
        'white' => tr('Blanc', 'White'),
        'rose' => tr('Rosé', 'Rosé'),
        'sparkling' => tr('Bulles', 'Sparkling'),
        _ => tr('Couleur', 'Color'),
      };

  Future<void> _choisirCouleur() async {
    final choix = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in [
                ('all', tr('Toutes', 'All')),
                ('red', tr('Rouge', 'Red')),
                ('white', tr('Blanc', 'White')),
                ('rose', tr('Rosé', 'Rosé')),
                ('sparkling', tr('Bulles', 'Sparkling')),
              ])
                ChoiceChip(
                  label: Text(item.$2),
                  selected: _couleur == item.$1,
                  onSelected: (_) => Navigator.pop(c, item.$1),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choix == null) return;
    HapticFeedback.selectionClick();
    setState(() => _couleur = choix);
  }

  String _symboleDevise() => switch (widget.rayon.devise) {
        'GBP' => '£',
        'USD' => '\$',
        'CHF' => 'CHF',
        _ => '€',
      };

  static ImageProvider? _providerPhoto(PhotoDuRayon? photo) {
    if (photo == null || photo.cheminLocal.isEmpty) return null;
    if (photo.cheminLocal.startsWith('mem://')) {
      final bytes = RayonScanService.apercuEnMemoire(photo.cheminLocal);
      return bytes != null ? MemoryImage(bytes) : null;
    }
    if (kIsWeb) return null;
    final f = File(photo.cheminLocal);
    return f.existsSync() ? FileImage(f) : null;
  }
}

/// Canvas interactif photo + voile projecteur + points sur toutes les bouteilles + bulles anti-collision 2D.
class _VuePhotoAugmentee extends StatelessWidget {
  final PhotoDuRayon photo;
  final ImageProvider provider;
  final List<BulleRayon> bulles;
  final List<BouteilleEnRayon> bouteillesDeLaPhoto;
  final TransformationController zoomController;
  final String? idFocalise;
  final ValueChanged<Size> onTailleCanvas;
  final ValueChanged<BouteilleEnRayon> onTapBouteille;

  const _VuePhotoAugmentee({
    required this.photo,
    required this.provider,
    required this.bulles,
    required this.bouteillesDeLaPhoto,
    required this.zoomController,
    required this.idFocalise,
    required this.onTailleCanvas,
    required this.onTapBouteille,
  });

  @override
  Widget build(BuildContext context) {
    final idsBulles = {for (final b in bulles) b.bouteille.vin.id};
    BouteilleEnRayon? focusBouteille;
    if (idFocalise != null) {
      for (final b in bouteillesDeLaPhoto) {
        if (b.vin.id == idFocalise) {
          focusBouteille = b;
          break;
        }
      }
    }

    return InteractiveViewer(
      transformationController: zoomController,
      minScale: 1.0,
      maxScale: 4.5,
      boundaryMargin: const EdgeInsets.all(40),
      child: Center(
        child: AspectRatio(
          aspectRatio: photo.ratio.clamp(0.45, 2.2),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;
              onTailleCanvas(Size(w, h));

              final placements = SolveurBullesRayon.resoudre(
                cibles: [
                  for (final b in bulles)
                    if (b.bouteille.boite != null)
                      CibleBulleRayon(
                        id: b.bouteille.vin.id,
                        ancre: Offset(b.bouteille.boite!.centre.dx * w, b.bouteille.boite!.centre.dy * h),
                        deuxLignes: b.bouteille.envie != null || b.rang == 1 ||
                            b.bouteille.vin.pontDeCave?.type == TypeDeLien.enCave,
                        miseEnAvant: b.rang == 1 || b.bouteille.envie != null || b.bouteille.vin.id == idFocalise,
                      ),
                ],
                largeur: w,
                hauteur: h,
                margeHaut: 14,
                margeBas: 14,
                largeurBulle: 156,
              );
              final parId = {for (final p in placements) p.id: p};

              return GestureDetector(
                onTapUp: (details) => _gererTapPhoto(details.localPosition, w, h),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: Image(image: provider, fit: BoxFit.fill),
                    ),
                    // Voile doux qui laisse les meilleures bouteilles + la bouteille focalisée s'illuminer.
                    if (bulles.isNotEmpty || focusBouteille?.boite != null)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _VoileProjecteurPainter(
                              boites: [
                                for (final b in bulles)
                                  if (b.bouteille.boite != null) b.bouteille.boite!.versRect(w, h),
                                if (focusBouteille?.boite != null && !idsBulles.contains(focusBouteille!.vin.id))
                                  focusBouteille.boite!.versRect(w, h),
                              ],
                              boiteFocalisee: focusBouteille?.boite?.versRect(w, h),
                            ),
                          ),
                        ),
                      ),
                    // Filets de liaison fins vers chaque bulle (0 chevauchement)
                    if (placements.isNotEmpty)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: LignesAncrageRayonPainter(
                              placements: placements,
                              idFocalise: idFocalise,
                            ),
                          ),
                        ),
                      ),
                    // Micro-points translucides sur toutes les autres bouteilles détectées (1 tap pour ouvrir)
                    for (final b in bouteillesDeLaPhoto)
                      if (b.boite != null && !idsBulles.contains(b.vin.id))
                        Positioned(
                          left: b.boite!.centre.dx * w - 4,
                          top: b.boite!.centre.dy * h - 4,
                          child: IgnorePointer(
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: b.vin.id == idFocalise
                                    ? const Color(0xFFFFD86B)
                                    : Colors.white.withValues(alpha: 0.72),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: b.vin.id == idFocalise
                                      ? const Color(0xFF8B1E3F)
                                      : Colors.black54,
                                  width: 1.4,
                                ),
                              ),
                            ),
                          ),
                        ),
                    // Points d'ancrage + bulles flottantes anti-collision (entrée fluide)
                    for (final bulle in bulles)
                      if (parId[bulle.bouteille.vin.id] case final pl?)
                        _positionnerBulle(context, bulle, pl),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _gererTapPhoto(Offset pos, double w, double h) {
    final nx = (pos.dx / w).clamp(0.0, 1.0);
    final ny = (pos.dy / h).clamp(0.0, 1.0);
    BouteilleEnRayon? plusProche;
    double distMin = 0.08;
    for (final b in bouteillesDeLaPhoto) {
      final box = b.boite;
      if (box == null) continue;
      if (nx >= box.xmin && nx <= box.xmax && ny >= box.ymin && ny <= box.ymax) {
        onTapBouteille(b);
        return;
      }
      final d = (Offset(nx, ny) - box.centre).distance;
      if (d < distMin) {
        distMin = d;
        plusProche = b;
      }
    }
    if (plusProche != null) onTapBouteille(plusProche);
  }

  Widget _positionnerBulle(BuildContext context, BulleRayon bulle, PlacementBulle placement) {
    final b = bulle.bouteille;
    final estFocus = b.vin.id == idFocalise;

    return Stack(
      children: [
        // Point d'ancrage précis sur l'étiquette
        Positioned(
          left: placement.ancre.dx - 5.5,
          top: placement.ancre.dy - 5.5,
          child: IgnorePointer(
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: (b.envie != null || bulle.rang == 1 || estFocus) ? const Color(0xFFC9A84C) : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF8B1E3F), width: 2),
                boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
              ),
            ),
          ),
        ),
        Positioned(
          left: placement.rect.left,
          top: placement.rect.top,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.86, end: 1.0),
            duration: Duration(milliseconds: 220 + (bulle.rang * 45).clamp(0, 260)),
            curve: Curves.easeOutBack,
            builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
            child: GestureDetector(
              onTap: () => onTapBouteille(b),
              child: _PiluleBulleRayon(bulle: bulle, estFocalisee: estFocus),
            ),
          ),
        ),
      ],
    );
  }
}

class _PiluleBulleRayon extends StatelessWidget {
  final BulleRayon bulle;
  final bool estFocalisee;
  const _PiluleBulleRayon({required this.bulle, this.estFocalisee = false});

  @override
  Widget build(BuildContext context) {
    final b = bulle.bouteille;
    final v = b.vin;
    final estEnCave = v.pontDeCave?.type == TypeDeLien.enCave;
    final estPromo = b.aUnePromo && b.envie == null;
    final estTop1 = bulle.rang == 1;
    final fond = estEnCave
        ? const Color(0xFF3E444D).withValues(alpha: 0.94)
        : estPromo
            ? const Color(0xFF00897B).withValues(alpha: 0.95)
            : const Color(0xFF8B1E3F).withValues(alpha: 0.95);

    final ligne1 = <String>[
      if (v.userMatchScore != null) '${v.userMatchScore!.round()} %',
      if (b.badgePromoCourt case final p?) p,
      if ((v.bottlePrice ?? 0) > 0) v.formaterPrix(v.bottlePrice!),
    ];
    final textePrincipal = estEnCave && ligne1.isEmpty
        ? tr('En cave', 'In cellar')
        : (ligne1.isNotEmpty
            ? ligne1.join(' · ')
            : (b.apogee?.estPretPourCeSoir == true ? tr('Prêt ce soir', 'Ready tonight') : v.name));

    return Container(
      constraints: const BoxConstraints(maxWidth: 162),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: (b.envie != null || estTop1 || estFocalisee)
              ? const Color(0xFFC9A84C)
              : Colors.white.withValues(alpha: 0.45),
          width: (b.envie != null || estTop1 || estFocalisee) ? 1.8 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: (estTop1 || estFocalisee)
                ? const Color(0xFFC9A84C).withValues(alpha: 0.45)
                : Colors.black54,
            blurRadius: (estTop1 || estFocalisee) ? 12 : 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            textePrincipal,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
          ),
          if (b.envie != null)
            Text(
              '★ ${tr('Envie', 'Wishlist')}',
              style: const TextStyle(color: Color(0xFFF7DC8B), fontWeight: FontWeight.w700, fontSize: 10.5),
            )
          else if (estTop1)
            Text(
              '★ #1 ${v.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFF7DC8B), fontWeight: FontWeight.w700, fontSize: 10),
            )
          else if (estEnCave)
            Text(
              tr('En cave', 'In cellar'),
              style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 10.5),
            ),
        ],
      ),
    );
  }
}

class _VoileProjecteurPainter extends CustomPainter {
  final List<Rect> boites;
  final Rect? boiteFocalisee;
  const _VoileProjecteurPainter({required this.boites, this.boiteFocalisee});

  @override
  void paint(Canvas canvas, Size size) {
    final chemin = Path()..addRect(Offset.zero & size);
    for (final r in boites) {
      chemin.addRRect(RRect.fromRectAndRadius(r.inflate(4), const Radius.circular(10)));
    }
    chemin.fillType = PathFillType.evenOdd;
    canvas.drawPath(chemin, Paint()..color = Colors.black.withValues(alpha: 0.36));

    final contour = Paint()
      ..color = const Color(0xFFC9A84C).withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (final r in boites) {
      canvas.drawRRect(RRect.fromRectAndRadius(r.inflate(4), const Radius.circular(10)), contour);
    }

    if (boiteFocalisee case final f?) {
      final rr = RRect.fromRectAndRadius(f.inflate(7), const Radius.circular(12));
      canvas.drawRRect(
        rr,
        Paint()
          ..color = const Color(0xFFFFD86B).withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6.0,
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..color = const Color(0xFFFFD86B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VoileProjecteurPainter old) =>
      old.boites != boites || old.boiteFocalisee != boiteFocalisee;
}

class _FeuilleChoixPlatRayon extends StatefulWidget {
  final String? platInitial;
  final bool isFr;

  const _FeuilleChoixPlatRayon({required this.platInitial, required this.isFr});

  @override
  State<_FeuilleChoixPlatRayon> createState() => _FeuilleChoixPlatRayonState();
}

class _FeuilleChoixPlatRayonState extends State<_FeuilleChoixPlatRayon> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.platInitial ?? '');

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Quel repas ce soir ?', 'What\'s for dinner?'),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: tr('ex. Poulet rôti, raclette, saumon…', 'e.g. Roast chicken, steak, salmon…'),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              isDense: true,
            ),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final cat in FoodPairingEngine.categories)
                ActionChip(
                  label: Text(FoodPairingEngine.libelle(cat, isFr: widget.isFr), style: const TextStyle(fontSize: 12)),
                  onPressed: () => Navigator.pop(context, FoodPairingEngine.libelle(cat, isFr: widget.isFr)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if ((widget.platInitial ?? '').isNotEmpty)
                TextButton(
                  onPressed: () => Navigator.pop(context, ''),
                  child: Text(tr('Effacer', 'Clear')),
                ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
                child: Text(tr('Appliquer', 'Apply')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
