import 'dart:async';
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
import '../../friends/data/friends_repository.dart' show palaisDesAmisProvider;
import '../../friends/data/groupes_convives_store.dart';
import '../../friends/presentation/dialog_nom_groupe_convives.dart';
import '../../menu_scan/data/cellar_context_provider.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../menu_scan/presentation/pastille_du_vin.dart';
import '../data/panier_rayon_provider.dart';
import '../data/rayon_scan_service.dart';
import '../data/rayons_recents_store.dart';
import 'panier_rayon_sheet.dart';
import '../domain/enrichisseur_rayon.dart';
import '../domain/moteur_accords_plats.dart';
import '../domain/rayon_scanne.dart';
import 'carte_bouteille_isolee.dart';
import 'duel_rayon_sheet.dart';
import 'feuille_choix_plat_rayon.dart';
import 'fiche_bouteille_rayon_sheet.dart';
import 'loupe_ar_rayon_overlay.dart';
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

  /// Flux SSE progressif optionnel (Rayon WOW V4) : complète le rayon en direct pendant
  /// que l'utilisateur parcourt déjà les premières bouteilles.
  final Stream<EvenementFluxRayon>? fluxEnCours;

  /// Vrai si le scan s'est terminé sur les données locales (réseau absent ou coupé).
  final bool initialHorsLigne;

  const RayonAugmenteScreen({
    super.key,
    required this.rayon,
    this.fluxEnCours,
    this.initialHorsLigne = false,
  });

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
  bool _modeThermique = false;
  bool _masquerMdd = false;
  bool _modeDuel = false;
  BouteilleEnRayon? _duelGauche;
  final Set<String> _idsConvives = {};
  int _photoCourante = 0;
  List<double> _panoramaOffsetsX = const [];
  double _panoramaHauteur = 0.0;
  FiltreRayon _filtre = FiltreRayon.tous;
  TriRayon _tri = TriRayon.pourVous;
  String _couleur = 'all';
  String _recherche = '';
  String? _bouteilleFocaliseeId;
  late RayonScanne _rayon = widget.rayon;
  late double? _budgetMax = widget.rayon.budgetMaxInitial;
  late String? _plat = widget.rayon.platInitial;

  StreamSubscription<EvenementFluxRayon>? _fluxSub;
  bool _fluxEnCours = false;
  late bool _horsLigne = widget.initialHorsLigne;
  int _bandesLues = 0;
  int _bandesTotales = 0;

  // Mémoïsation de l'enrichissement local : 0 ms lors des taps, filtres et zooms.
  RayonScanne? _cacheEnrichi;
  Object? _cacheCle;
  Size _taillePhotoCanvas = Size.zero;

  @override
  void initState() {
    super.initState();
    Usage.trace('rayon_lu');
    unawaited(MoteurAccordsPlats.charger());
    if (_plat != null && _plat!.trim().isNotEmpty) {
      _filtre = FiltreRayon.plat;
    }
    _zoomAnim.addListener(() {
      final m = _matrixAnim?.value;
      if (m != null) _zoomCtrl.value = m;
    });
    // Retient ce rayon localement pour le rouvrir en 1 tap depuis « Ce soir ».
    ref.read(rayonsRecentsProvider.notifier).retenir(_rayon).catchError((_) {});

    if (widget.fluxEnCours case final flux?) {
      _fluxEnCours = true;
      _fluxSub = flux.listen(
        (evt) {
          if (!mounted) return;
          HapticFeedback.selectionClick();
          setState(() {
            _rayon = evt.rayonPartiel;
            _bandesLues = evt.bandesLues;
            _bandesTotales = evt.bandesTotales;
            _fluxEnCours = !evt.termine;
            _horsLigne = _horsLigne || evt.horsLigne;
            _cacheCle = null;
          });
          if (evt.termine) {
            ref.read(rayonsRecentsProvider.notifier).retenir(evt.rayonPartiel).catchError((_) {});
          }
        },
        onError: (_) {
          if (mounted) setState(() => _fluxEnCours = false);
        },
        onDone: () {
          if (mounted) setState(() => _fluxEnCours = false);
        },
      );
    }
  }

  @override
  void dispose() {
    _fluxSub?.cancel();
    _zoomAnim.dispose();
    _zoomCtrl.dispose();
    _rechercheCtrl.dispose();
    super.dispose();
  }

  RayonScanne _enrichiMemoise({
    required TasteProfile? palais,
    required ModelePalaisV3? modeleV3,
    required List<TasteProfile> convives,
    required ContexteDeCave contexteCave,
    required List<EnvieVin> envies,
    required bool isFr,
  }) {
    final cleConvives = Object.hashAll([for (final c in convives) c.id]);
    final cle = Object.hash(_rayon, palais, modeleV3, cleConvives, contexteCave, envies.length, _plat, isFr);
    if (_cacheEnrichi != null && _cacheCle == cle) return _cacheEnrichi!;
    final res = EnrichisseurRayon.enrichir(
      _rayon,
      palais: palais,
      modeleV3: modeleV3,
      convives: convives,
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
      final vw = MediaQuery.sizeOf(context).width;
      final vh = MediaQuery.sizeOf(context).height;
      if (nbPhotos >= 2 &&
          ciblePhoto < _panoramaOffsetsX.length &&
          _panoramaHauteur > 0) {
        final offsetTile = _panoramaOffsetsX[ciblePhoto];
        final suivant = ciblePhoto + 1 < _panoramaOffsetsX.length
            ? _panoramaOffsetsX[ciblePhoto + 1]
            : _taillePhotoCanvas.width;
        final tileW = (suivant - offsetTile).clamp(1.0, 10000.0);
        const zoom = 1.6;
        final cx = offsetTile + box.centre.dx * tileW;
        final cy = box.centre.dy * _panoramaHauteur;
        final maxTx = math.max(0.0, _taillePhotoCanvas.width * zoom - vw);
        final tx = (vw / 2 - cx * zoom).clamp(-maxTx, 0.0);
        final ty = (vh / 2 - cy * zoom).clamp(-_panoramaHauteur * (zoom - 1), vh * 0.25);
        final cible = Matrix4.identity()
          ..translateByDouble(tx, ty, 0.0, 1.0)
          ..scaleByDouble(zoom, zoom, 1.0, 1.0);
        _matrixAnim = Matrix4Tween(begin: _zoomCtrl.value.clone(), end: cible).animate(
          CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic),
        );
        _zoomAnim.forward(from: 0);
        return;
      }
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

  void _centrerSectionPanorama(int index) {
    if (index < 0 || index >= _panoramaOffsetsX.length || _panoramaHauteur <= 0) return;
    final vw = MediaQuery.sizeOf(context).width;
    final offsetTile = _panoramaOffsetsX[index];
    final suivant = index + 1 < _panoramaOffsetsX.length
        ? _panoramaOffsetsX[index + 1]
        : _taillePhotoCanvas.width;
    final tileW = (suivant - offsetTile).clamp(1.0, 10000.0);
    final maxTx = math.max(0.0, _taillePhotoCanvas.width - vw);
    final tx = (vw / 2 - (offsetTile + tileW / 2)).clamp(-maxTx, 0.0);
    final cible = Matrix4.identity()..translateByDouble(tx, 0.0, 0.0, 1.0);
    _matrixAnim = Matrix4Tween(begin: _zoomCtrl.value.clone(), end: cible).animate(
      CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic),
    );
    _zoomAnim.forward(from: 0);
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
    final amisPalais = ref.watch(palaisDesAmisProvider).valueOrNull ?? const <TasteProfile>[];
    final candidatsConvives = <TasteProfile>[
      for (final p in (profils ?? const <TasteProfile>[]))
        if (palais == null || p.id != palais.id) p,
      for (final a in amisPalais)
        if ((palais == null || a.id != palais.id) &&
            !(profils ?? const <TasteProfile>[]).any((p) => p.id == a.id))
          a,
    ];
    final convivesActifs = [
      for (final c in candidatsConvives)
        if (_idsConvives.contains(c.id)) c,
    ];
    final modeleV3 = ref.watch(modelePalaisV3Provider);
    final contexteCave = ref.watch(cellarContextProvider).valueOrNull ?? const ContexteDeCave();
    final envies = ref.watch(enviesProvider).valueOrNull ?? const <EnvieVin>[];

    final enrichi = _enrichiMemoise(
      palais: palais,
      modeleV3: modeleV3,
      convives: convivesActifs,
      contexteCave: contexteCave,
      envies: envies,
      isFr: isFr,
    );

    final filtreesBase = EnrichisseurRayon.filtrerEtTrier(
      enrichi.bouteilles,
      filtre: _filtre,
      budgetMax: _budgetMax,
      couleur: _couleur,
      masquerMdd: _masquerMdd,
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
    final modePanorama = enrichi.photos.length >= 2 &&
        enrichi.photos.where((p) => _providerPhoto(p) != null).length >= 2;
    final aUnePhotoAffichable = modePanorama || _providerPhoto(photo) != null;
    final afficherListe = _modeListe || !aUnePhotoAffichable;

    final bulles = photo == null
        ? const <BulleRayon>[]
        : EnrichisseurRayon.selectionnerBullesVisibles(filtrees, photoIndex: photo.index);

    final nbEnvies = enrichi.bouteilles.where((b) => b.envie != null).length;
    final nbPromos = enrichi.bouteilles.where((b) => b.aUnePromo || b.estSousPrixConstate || b.vin.isDeal).length;
    final nbMdd = enrichi.bouteilles.where((b) => b.estMarqueDistributeur).length;
    final bouteilleIsolee = (!afficherListe && !_modeDuel && _bouteilleFocaliseeId != null)
        ? filtrees
            .where((b) => b.vin.id == _bouteilleFocaliseeId && (modePanorama || photo == null || b.photoIndex == photo.index))
            .firstOrNull
        : null;
    final topPad = MediaQuery.paddingOf(context).top;
    final botPad = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: afficherListe ? theme.colorScheme.surface : const Color(0xFF120E10),
      body: Stack(
        children: [
          if (afficherListe)
            _vueListeComplete(theme, isDark, enrichi, filtrees)
          else ...[
            // Panorama horizontal assemblé (multi-photos / Balayage) OU Photo unique zoomable
            Positioned.fill(
              child: modePanorama
                  ? _VuePanoramaAssemblee(
                      key: const Key('rayon_panorama_assemble'),
                      photos: enrichi.photos,
                      providers: {
                        for (final p in enrichi.photos)
                          if (_providerPhoto(p) case final prov?) p.index: prov,
                      },
                      bouteilles: filtrees,
                      zoomController: _zoomCtrl,
                      idFocalise: _duelGauche?.vin.id ?? _bouteilleFocaliseeId,
                      masquerBullesPendantFocus: bouteilleIsolee != null,
                      modeThermique: _modeThermique,
                      onGeometrie: (tailleTotale, offsetsX, hauteurTile) {
                        _taillePhotoCanvas = tailleTotale;
                        _panoramaOffsetsX = offsetsX;
                        _panoramaHauteur = hauteurTile;
                      },
                      onTapBouteille: (b) {
                        final ph = enrichi.photos.where((p) => p.index == b.photoIndex).firstOrNull ?? photo;
                        _gererInteractionBouteille(b, enrichi, ph, depuisPhoto: true);
                      },
                      onTapVide: () {
                        if (_bouteilleFocaliseeId != null) {
                          setState(() => _bouteilleFocaliseeId = null);
                        }
                      },
                      onLongPressBouteille: (b) => _demarrerDuelAvec(b, enrichi),
                    )
                  : _VuePhotoAugmentee(
                      photo: photo!,
                      provider: _providerPhoto(photo)!,
                      bulles: bulles,
                      bouteillesDeLaPhoto: [
                        for (final b in filtrees)
                          if (b.photoIndex == photo.index) b,
                      ],
                      zoomController: _zoomCtrl,
                      idFocalise: _duelGauche?.vin.id ?? _bouteilleFocaliseeId,
                      masquerBullesPendantFocus: bouteilleIsolee != null,
                      modeThermique: _modeThermique,
                      onTailleCanvas: (s) => _taillePhotoCanvas = s,
                      onTapBouteille: (b) => _gererInteractionBouteille(b, enrichi, photo, depuisPhoto: true),
                      onTapVide: () {
                        if (_bouteilleFocaliseeId != null) {
                          setState(() => _bouteilleFocaliseeId = null);
                        }
                      },
                      onLongPressBouteille: (b) => _demarrerDuelAvec(b, enrichi),
                    ),
            ),
            // Carte flottante anti-masquage (placée EN HAUT si la bouteille isolée est dans la moitié basse !)
            if (bouteilleIsolee != null)
              Positioned(
                left: 12,
                right: 12,
                top: (bouteilleIsolee.boite?.centre.dy ?? 0.35) > 0.48
                    ? topPad + (enrichi.photos.length >= 2 ? 168 : 108)
                    : null,
                bottom: (bouteilleIsolee.boite?.centre.dy ?? 0.35) <= 0.48 ? botPad + 22 : null,
                child: CarteBouteilleIsolee(
                  bouteille: bouteilleIsolee,
                  ancreNormY: bouteilleIsolee.boite?.centre.dy ?? 0.35,
                  palais: palais,
                  platActif: _filtre == FiltreRayon.plat ? _plat : null,
                  onOuvrirFiche: () => _ouvrirFiche(bouteilleIsolee, photo),
                  onComparer: enrichi.bouteilles.length >= 2 ? () => _demarrerDuelAvec(bouteilleIsolee, enrichi) : null,
                  estAuPanier: ref.watch(panierRayonProvider).any(
                        (a) => a.id == PanierRayonNotifier.cleArticle(bouteilleIsolee),
                      ),
                  onAjouterPanier: () {
                    ref.read(panierRayonProvider.notifier).ajouter(
                          bouteilleIsolee,
                          nomMagasin: _rayon.nomMagasin,
                        );
                    HapticFeedback.selectionClick();
                  },
                  onFermer: () => setState(() => _bouteilleFocaliseeId = null),
                ),
              )
            else
              // Tiroir bas repliable « Top 3 du rayon » / « Top 5 de l'allée »
              _tiroirBas(theme, isDark, enrichi, filtrees, photo),
          ],

          // Barre flottante supérieure (Fermer · Photo/Liste · Ruban sections V2 · Filtres V4)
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
              nbMdd: nbMdd,
              candidatsConvives: candidatsConvives,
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
    required int nbMdd,
    required List<TasteProfile> candidatsConvives,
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
                  _rayon.nomMagasin ?? tr('Rayon analysé', 'Scanned shelf'),
                  style: TextStyle(color: texte, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              const Spacer(),
              Consumer(
                builder: (_, pRef, __) {
                  final articles = pRef.watch(panierRayonProvider);
                  if (articles.isEmpty) return const SizedBox.shrink();
                  final n = pRef.read(panierRayonProvider.notifier);
                  return Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: GestureDetector(
                      key: const Key('rayon_ouvrir_panier'),
                      onTap: () => PanierRayonSheet.montrer(
                        context,
                        nomMagasinInitial: _rayon.nomMagasin,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: _or,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          n.aDesPrix
                              ? '🛒 ${n.totalBouteilles} · ${n.formaterMontant(n.totalPrix)}'
                              : '🛒 ${n.totalBouteilles}',
                          style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 11.5),
                        ),
                      ),
                    ),
                  );
                },
              ),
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
                      if (_panoramaOffsetsX.length >= 2) {
                        _centrerSectionPanorama(idx);
                      } else {
                        _reinitialiserZoom();
                      }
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
                  actif: _filtre == FiltreRayon.tous && _budgetMax == null && _couleur == 'all' && !_masquerMdd,
                  surPhoto: surPhoto,
                  onTap: () => setState(() {
                    _filtre = FiltreRayon.tous;
                    _budgetMax = null;
                    _couleur = 'all';
                    _masquerMdd = false;
                  }),
                ),
                const SizedBox(width: 6),
                _puceFiltre(
                  cle: const Key('filtre_convives'),
                  label: _idsConvives.isNotEmpty
                      ? tr('👥 Avec +{n}', '👥 With +{n}', {'n': _idsConvives.length})
                      : tr('👥 Avec qui ?', '👥 With whom?'),
                  actif: _idsConvives.isNotEmpty,
                  surPhoto: surPhoto,
                  accent: const Color(0xFF6A1B9A),
                  onTap: () => _choisirConvives(candidatsConvives),
                ),
                const SizedBox(width: 6),
                if (nbMdd > 0 || _masquerMdd) ...[
                  _puceFiltre(
                    cle: const Key('filtre_sans_mdd'),
                    label: tr('Domaines indépendants', 'Independent estates'),
                    actif: _masquerMdd,
                    surPhoto: surPhoto,
                    accent: const Color(0xFF455A64),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _masquerMdd = !_masquerMdd);
                    },
                  ),
                  const SizedBox(width: 6),
                ],
                if (surPhoto) ...[
                  _puceFiltre(
                    cle: const Key('rayon_mode_thermique'),
                    label: tr('✨ Halo', '✨ Glow'),
                    actif: _modeThermique,
                    surPhoto: surPhoto,
                    accent: const Color(0xFF00897B),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _modeThermique = !_modeThermique);
                    },
                  ),
                  const SizedBox(width: 6),
                ],
                if (enrichi.bouteilles.length >= 2) ...[
                  _puceFiltre(
                    cle: const Key('rayon_mode_duel'),
                    label: _modeDuel ? tr('⚔️ Duel actif', '⚔️ Duel on') : tr('⚔️ Duel', '⚔️ Duel'),
                    actif: _modeDuel,
                    surPhoto: surPhoto,
                    accent: _or,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _modeDuel = !_modeDuel;
                        _duelGauche = null;
                      });
                    },
                  ),
                  const SizedBox(width: 6),
                ],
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
          if (_fluxEnCours) ...[
            const SizedBox(height: 6),
            Container(
              key: const Key('rayon_bandeau_flux_live'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _or.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _or.withValues(alpha: 0.55)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 11,
                    height: 11,
                    child: CircularProgressIndicator(strokeWidth: 2, color: _or),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    _bandesTotales > 0
                        ? tr('Lecture en direct · {k}/{n} zones', 'Live reading · {k}/{n} zones', {
                            'k': _bandesLues,
                            'n': _bandesTotales,
                          })
                        : tr('Lecture des autres étagères en direct…', 'Reading remaining shelves live…'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: surPhoto ? const Color(0xFFFFE7A3) : accentLisible(context, _or),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (!_fluxEnCours && _horsLigne) ...[
            const SizedBox(height: 6),
            Container(
              key: const Key('rayon_bandeau_hors_ligne'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _or.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _or.withValues(alpha: 0.45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 13,
                    color: surPhoto ? const Color(0xFFFFE7A3) : accentLisible(context, _or),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr('Mode hors-ligne · reconnu localement', 'Offline mode · recognized locally'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: surPhoto ? const Color(0xFFFFE7A3) : accentLisible(context, _or),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_modeDuel) ...[
            const SizedBox(height: 6),
            Container(
              key: const Key('rayon_bandeau_duel'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: _or.withValues(alpha: 0.90),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _duelGauche == null
                    ? tr('Mode Duel · touchez la 1re bouteille à comparer', 'Duel mode · tap the 1st bottle to compare')
                    : tr('Face à {n} · touchez la 2e bouteille', 'Vs {n} · tap the 2nd bottle', {'n': _duelGauche!.vin.name}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.black, fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ),
          ],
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
                          _gererInteractionBouteille(b, enrichi, ph);
                        },
                        onLongPress: () => _demarrerDuelAvec(b, enrichi),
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
              onTap: () => _gererInteractionBouteille(
                filtrees[i],
                enrichi,
                enrichi.photos.length > filtrees[i].photoIndex ? enrichi.photos[filtrees[i].photoIndex] : null,
              ),
              onLongPress: () => _demarrerDuelAvec(filtrees[i], enrichi),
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
    VoidCallback? onLongPress,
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
      onLongPress: onLongPress,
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
                      if ((b.badgePromoCourt ?? b.badgePrixConstateCourt) case final promo?)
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

  void _gererInteractionBouteille(
    BouteilleEnRayon b,
    RayonScanne enrichi,
    PhotoDuRayon? photo, {
    bool depuisPhoto = false,
  }) {
    HapticFeedback.lightImpact();
    if (!_modeDuel) {
      if (depuisPhoto && _bouteilleFocaliseeId != b.vin.id) {
        // Sur la photo : 1er tap isole la bouteille et affiche sa carte anti-masquage ;
        // un 2e tap sur la même bouteille (ou « Fiche complète → ») ouvre la fiche complète.
        setState(() => _bouteilleFocaliseeId = b.vin.id);
        return;
      }
      setState(() => _bouteilleFocaliseeId = b.vin.id);
      _ouvrirFiche(b, photo);
      return;
    }
    if (_duelGauche == null || _duelGauche!.vin.id == b.vin.id) {
      setState(() => _duelGauche = b);
      return;
    }
    final gauche = _duelGauche!;
    setState(() {
      _modeDuel = false;
      _duelGauche = null;
    });
    unawaited(_ouvrirDuel(gauche, b, enrichi));
  }

  void _demarrerDuelAvec(BouteilleEnRayon b, RayonScanne enrichi) {
    if (enrichi.bouteilles.length < 2) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _modeDuel = true;
      _duelGauche = b;
      _bouteilleFocaliseeId = b.vin.id;
    });
  }

  Future<void> _ouvrirDuel(BouteilleEnRayon gauche, BouteilleEnRayon droite, RayonScanne enrichi) async {
    final phG = enrichi.photos.length > gauche.photoIndex ? enrichi.photos[gauche.photoIndex] : null;
    final phD = enrichi.photos.length > droite.photoIndex ? enrichi.photos[droite.photoIndex] : null;
    final choisie = await DuelRayonSheet.montrer(
      context,
      gauche: gauche,
      droite: droite,
      photoGauche: phG,
      photoDroite: phD,
      platActif: _filtre == FiltreRayon.plat ? _plat : null,
    );
    if (!mounted || choisie == null) return;
    final ph = enrichi.photos.length > choisie.photoIndex ? enrichi.photos[choisie.photoIndex] : null;
    _ouvrirFiche(choisie, ph);
  }

  Future<void> _choisirConvives(List<TasteProfile> candidats) async {
    final selection = Set<String>.from(_idsConvives);
    final groupesInit = ref.read(groupesConvivesProvider);
    final res = await showModalBottomSheet<Set<String>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setModal) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('Avec qui buvez-vous ce soir ?', 'Who are you drinking with tonight?'),
                  style: Theme.of(c).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  tr(
                    'Les scores du rayon s\'adaptent en temps réel pour plaire à tout le groupe (0 crédit IA).',
                    'Shelf scores adapt instantly to please everyone in the group (0 AI credit).',
                  ),
                  style: TextStyle(fontSize: 12.5, color: Theme.of(c).colorScheme.onSurfaceVariant),
                ),
                if (groupesInit.isNotEmpty && candidats.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final g in groupesInit)
                        ActionChip(
                          label: Text('👥 ${g.nom}', style: const TextStyle(fontSize: 12)),
                          onPressed: () => setModal(() {
                            for (final p in candidats) {
                              if (g.membresIds.contains(p.id) ||
                                  g.nomsMembres.any((n) => n.trim().toLowerCase() == p.name.trim().toLowerCase())) {
                                selection.add(p.id);
                              }
                            }
                          }),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                if (candidats.isEmpty)
                  Text(
                    tr(
                      'Ajoutez un proche dans « Mon palais » ou un ami sur Chatmelier pour activer le consensus en rayon.',
                      'Add a guest palate in "My Palate" or connect a friend on Chatmelier to unlock group consensus.',
                    ),
                    style: TextStyle(fontSize: 13, color: Theme.of(c).colorScheme.onSurfaceVariant),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in candidats)
                        FilterChip(
                          key: Key('convive_chip_${p.id}'),
                          label: Text(p.name.trim().isNotEmpty ? p.name.trim() : tr('Invité', 'Guest')),
                          selected: selection.contains(p.id),
                          onSelected: (v) => setModal(() {
                            if (v) {
                              selection.add(p.id);
                            } else {
                              selection.remove(p.id);
                            }
                          }),
                        ),
                    ],
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (selection.length >= 2)
                      TextButton.icon(
                        onPressed: () async {
                          final nom = await DialogNomGroupeConvives.montrer(c);
                          if (nom == null) return;
                          final choisis = [for (final p in candidats) if (selection.contains(p.id)) p];
                          await ref.read(groupesConvivesProvider.notifier).enregistrerGroupe(
                                nom: nom,
                                membresIds: [for (final p in choisis) p.id],
                                nomsMembres: [for (final p in choisis) p.name],
                              );
                        },
                        icon: const Icon(Icons.bookmark_add_outlined, size: 15),
                        label: Text(tr('Enregistrer le groupe', 'Save group'), style: const TextStyle(fontSize: 12)),
                      ),
                    const Spacer(),
                    if (selection.isNotEmpty)
                      TextButton(
                        onPressed: () => Navigator.pop(c, <String>{}),
                        child: Text(tr('Juste moi', 'Just me')),
                      ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const Key('convives_appliquer'),
                      onPressed: () => Navigator.pop(c, selection),
                      child: Text(tr('Appliquer', 'Apply')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || res == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _idsConvives
        ..clear()
        ..addAll(res);
      _cacheCle = null;
    });
  }

  void _ouvrirFiche(BouteilleEnRayon b, PhotoDuRayon? photo) {
    FicheBouteilleRayonSheet.montrer(
      context,
      bouteille: b,
      photo: photo,
      platActif: _filtre == FiltreRayon.plat ? _plat : null,
      nomMagasin: _rayon.nomMagasin,
      onCorriger: (corrigee) {
        setState(() {
          _rayon = _rayon.copyWith(
            bouteilles: [
              for (final x in _rayon.bouteilles)
                if (x.vin.id == b.vin.id) corrigee else x,
            ],
          );
          _cacheCle = null;
        });
        unawaited(ref.read(rayonsRecentsProvider.notifier).retenir(_rayon).catchError((_) {}));
      },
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
    final res = await FeuilleChoixPlatRayon.ouvrir(context, platInitial: _plat, isFr: isFr);
    if (!mounted || res == null) return;
    setState(() {
      _plat = res.isEmpty ? null : res;
      _filtre = res.isEmpty ? FiltreRayon.tous : FiltreRayon.plat;
      _cacheCle = null;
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

  String _symboleDevise() => switch (_rayon.devise) {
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

/// Canvas interactif photo + voile projecteur / ✨ Halo continu + pastilles rondes cliquables + étiquettes sobres.
class _VuePhotoAugmentee extends StatelessWidget {
  final PhotoDuRayon photo;
  final ImageProvider provider;
  final List<BulleRayon> bulles;
  final List<BouteilleEnRayon> bouteillesDeLaPhoto;
  final TransformationController zoomController;
  final String? idFocalise;
  final bool masquerBullesPendantFocus;
  final bool modeThermique;
  final ValueChanged<Size> onTailleCanvas;
  final ValueChanged<BouteilleEnRayon> onTapBouteille;
  final VoidCallback? onTapVide;
  final ValueChanged<BouteilleEnRayon>? onLongPressBouteille;

  const _VuePhotoAugmentee({
    required this.photo,
    required this.provider,
    required this.bulles,
    required this.bouteillesDeLaPhoto,
    required this.zoomController,
    required this.idFocalise,
    this.masquerBullesPendantFocus = false,
    this.modeThermique = false,
    required this.onTailleCanvas,
    required this.onTapBouteille,
    this.onTapVide,
    this.onLongPressBouteille,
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

              // Lorsque la carte détaillée anti-masquage est ouverte, on masque la petite bulle
              // flottante redondante pour ne pas recouvrir les bouteilles voisines.
              final bullesVisibles = masquerBullesPendantFocus
                  ? const <BulleRayon>[]
                  : (idFocalise == null
                      ? bulles
                      : [for (final b in bulles) if (b.bouteille.vin.id == idFocalise) b]);
              final placements = SolveurBullesRayon.resoudre(
                cibles: [
                  for (final b in bullesVisibles)
                    if (b.bouteille.boite != null)
                      CibleBulleRayon(
                        id: b.bouteille.vin.id,
                        ancre: Offset(b.bouteille.boite!.centre.dx * w, b.bouteille.boite!.centre.dy * h),
                        deuxLignes: true,
                        miseEnAvant: b.rang == 1 || b.bouteille.envie != null || b.bouteille.vin.id == idFocalise,
                      ),
                ],
                largeur: w,
                hauteur: h,
                margeHaut: 14,
                margeBas: 14,
                largeurBulle: 164,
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
                    // Voile projecteur classique OU ✨ Halo continu (colormap 5 paliers)
                    if (modeThermique && bouteillesDeLaPhoto.isNotEmpty)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            key: const Key('rayon_carte_thermique_canvas'),
                            painter: _CarteThermiquePalaisPainter(
                              bouteilles: [
                                for (final b in bouteillesDeLaPhoto)
                                  if (b.boite != null)
                                    (
                                      rect: b.boite!.versRect(w, h),
                                      score: b.scoreAccordPlat ?? b.vin.userMatchScore ?? 65.0,
                                    ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else if (bullesVisibles.isNotEmpty || focusBouteille?.boite != null)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _VoileProjecteurPainter(
                              boites: [
                                if (focusBouteille?.boite != null)
                                  focusBouteille!.boite!.versRect(w, h)
                                else
                                  for (final b in bullesVisibles)
                                    if (b.bouteille.boite != null) b.bouteille.boite!.versRect(w, h),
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
                    // Pastilles rondes couleur directement cliquables (36×36, zéro IgnorePointer !) sur TOUTES les bouteilles
                    for (final b in bouteillesDeLaPhoto)
                      if (b.boite != null)
                        _pastilleRondeCliquable(
                          b,
                          Offset(b.boite!.centre.dx * w, b.boite!.centre.dy * h),
                          estVedette: idsBulles.contains(b.vin.id),
                          estFocus: b.vin.id == idFocalise,
                        ),
                    // Étiquettes flottantes sobres anti-collision (entrée fluide)
                    for (final bulle in bullesVisibles)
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
    if (plusProche != null) {
      onTapBouteille(plusProche);
    } else {
      onTapVide?.call();
    }
  }

  Widget _pastilleRondeCliquable(
    BouteilleEnRayon b,
    Offset pos, {
    required bool estVedette,
    required bool estFocus,
  }) {
    final v = b.vin;
    final couleur = v.isRed
        ? const Color(0xFF9E1F3F)
        : (v.isWhite
            ? const Color(0xFFE6C873)
            : (v.isRose ? const Color(0xFFF2969B) : const Color(0xFFD9BA52)));
    final diam = estFocus ? 16.0 : (estVedette ? 13.0 : 10.0);
    return Positioned(
      left: pos.dx - 18,
      top: pos.dy - 18,
      width: 36,
      height: 36,
      child: GestureDetector(
        key: Key('rayon_pastille_${v.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onTapBouteille(b),
        onLongPress: onLongPressBouteille != null ? () => onLongPressBouteille!(b) : null,
        child: Center(
          child: Container(
            width: diam,
            height: diam,
            decoration: BoxDecoration(
              color: couleur,
              shape: BoxShape.circle,
              border: Border.all(
                color: (estFocus || b.envie != null) ? const Color(0xFFC9A84C) : Colors.white,
                width: estFocus ? 2.4 : 1.7,
              ),
              boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 5)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _positionnerBulle(BuildContext context, BulleRayon bulle, PlacementBulle placement) {
    final b = bulle.bouteille;
    final estFocus = b.vin.id == idFocalise;

    return Positioned(
      left: placement.rect.left,
      top: placement.rect.top,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.88, end: 1.0),
        duration: Duration(milliseconds: 200 + (bulle.rang * 40).clamp(0, 220)),
        curve: Curves.easeOutBack,
        builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
        child: GestureDetector(
          key: Key('rayon_bulle_${b.vin.id}'),
          onTap: () => onTapBouteille(b),
          onLongPress: onLongPressBouteille != null ? () => onLongPressBouteille!(b) : null,
          child: _PiluleBulleRayon(bulle: bulle, estFocalisee: estFocus),
        ),
      ),
    );
  }
}

/// Panorama horizontal assemblé côte à côte pour le mode Balayage / multi-photos :
/// permet de glisser librement de gauche à droite sur tout le rayon et de pincer pour zoomer.
class _VuePanoramaAssemblee extends StatelessWidget {
  final List<PhotoDuRayon> photos;
  final Map<int, ImageProvider> providers;
  final List<BouteilleEnRayon> bouteilles;
  final TransformationController zoomController;
  final String? idFocalise;
  final bool masquerBullesPendantFocus;
  final bool modeThermique;
  final void Function(Size tailleTotale, List<double> offsetsX, double hauteurTile) onGeometrie;
  final ValueChanged<BouteilleEnRayon> onTapBouteille;
  final VoidCallback? onTapVide;
  final ValueChanged<BouteilleEnRayon>? onLongPressBouteille;

  const _VuePanoramaAssemblee({
    super.key,
    required this.photos,
    required this.providers,
    required this.bouteilles,
    required this.zoomController,
    required this.idFocalise,
    this.masquerBullesPendantFocus = false,
    this.modeThermique = false,
    required this.onGeometrie,
    required this.onTapBouteille,
    this.onTapVide,
    this.onLongPressBouteille,
  });

  @override
  Widget build(BuildContext context) {
    final valides = [
      for (final p in photos)
        if (providers.containsKey(p.index)) p,
    ];
    if (valides.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final vh = constraints.maxHeight;
        final tileH = (vh * 0.72).clamp(240.0, 760.0);
        final offsetsX = <double>[];
        final tileWidths = <double>[];
        var cursorX = 0.0;
        const sepW = 2.0;
        for (var i = 0; i < valides.length; i++) {
          offsetsX.add(cursorX);
          final w = tileH * valides[i].ratio.clamp(0.45, 1.8);
          tileWidths.add(w);
          cursorX += w + (i + 1 < valides.length ? sepW : 0.0);
        }
        onGeometrie(Size(cursorX, tileH), offsetsX, tileH);
        final topPad = (vh - tileH) * 0.44;

        return InteractiveViewer(
          transformationController: zoomController,
          constrained: false,
          minScale: 0.75,
          maxScale: 3.8,
          boundaryMargin: const EdgeInsets.symmetric(horizontal: 60, vertical: 80),
          child: Padding(
            padding: EdgeInsets.only(top: math.max(0.0, topPad), bottom: math.max(0.0, vh - tileH - topPad)),
            child: SizedBox(
              width: cursorX,
              height: tileH,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < valides.length; i++) ...[
                    if (i > 0)
                      Container(
                        width: sepW,
                        color: const Color(0xFFC9A84C).withValues(alpha: 0.42),
                      ),
                    SizedBox(
                      key: Key('rayon_panorama_section_${valides[i].index + 1}'),
                      width: tileWidths[i],
                      height: tileH,
                      child: _tuileSection(
                        context,
                        valides[i],
                        providers[valides[i].index]!,
                        tileWidths[i],
                        tileH,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _tuileSection(
    BuildContext context,
    PhotoDuRayon photo,
    ImageProvider provider,
    double w,
    double h,
  ) {
    final bouteillesTile = [
      for (final b in bouteilles)
        if (b.photoIndex == photo.index) b,
    ];
    final bulles = EnrichisseurRayon.selectionnerBullesVisibles(bouteilles, photoIndex: photo.index);
    final idsBulles = {for (final b in bulles) b.bouteille.vin.id};
    final focusBouteille = idFocalise == null
        ? null
        : bouteillesTile.where((b) => b.vin.id == idFocalise).firstOrNull;
    final bullesVisibles = masquerBullesPendantFocus
        ? const <BulleRayon>[]
        : (idFocalise == null
            ? bulles
            : [for (final b in bulles) if (b.bouteille.vin.id == idFocalise) b]);
    final placements = SolveurBullesRayon.resoudre(
      cibles: [
        for (final b in bullesVisibles)
          if (b.bouteille.boite != null)
            CibleBulleRayon(
              id: b.bouteille.vin.id,
              ancre: Offset(b.bouteille.boite!.centre.dx * w, b.bouteille.boite!.centre.dy * h),
              deuxLignes: true,
              miseEnAvant: b.rang == 1 || b.bouteille.envie != null || b.bouteille.vin.id == idFocalise,
            ),
      ],
      largeur: w,
      hauteur: h,
      margeHaut: 14,
      margeBas: 14,
      largeurBulle: 158,
    );
    final parId = {for (final p in placements) p.id: p};

    return GestureDetector(
      onTapUp: (details) {
        final nx = (details.localPosition.dx / w).clamp(0.0, 1.0);
        final ny = (details.localPosition.dy / h).clamp(0.0, 1.0);
        BouteilleEnRayon? plusProche;
        double distMin = 0.08;
        for (final b in bouteillesTile) {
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
        if (plusProche != null) {
          onTapBouteille(plusProche);
        } else {
          onTapVide?.call();
        }
      },
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fill(child: Image(image: provider, fit: BoxFit.fill)),
          if (modeThermique && bouteillesTile.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _CarteThermiquePalaisPainter(
                    bouteilles: [
                      for (final b in bouteillesTile)
                        if (b.boite != null)
                          (
                            rect: b.boite!.versRect(w, h),
                            score: b.scoreAccordPlat ?? b.vin.userMatchScore ?? 65.0,
                          ),
                    ],
                  ),
                ),
              ),
            )
          else if (bullesVisibles.isNotEmpty || focusBouteille?.boite != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _VoileProjecteurPainter(
                    boites: [
                      if (focusBouteille?.boite != null)
                        focusBouteille!.boite!.versRect(w, h)
                      else
                        for (final b in bullesVisibles)
                          if (b.bouteille.boite != null) b.bouteille.boite!.versRect(w, h),
                    ],
                    boiteFocalisee: focusBouteille?.boite?.versRect(w, h),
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
                    idFocalise: idFocalise,
                  ),
                ),
              ),
            ),
          for (final b in bouteillesTile)
            if (b.boite != null)
              Positioned(
                left: b.boite!.centre.dx * w - 18,
                top: b.boite!.centre.dy * h - 18,
                width: 36,
                height: 36,
                child: GestureDetector(
                  key: Key('rayon_pastille_${b.vin.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTapBouteille(b),
                  onLongPress: onLongPressBouteille != null ? () => onLongPressBouteille!(b) : null,
                  child: Center(
                    child: Container(
                      width: b.vin.id == idFocalise ? 16.0 : (idsBulles.contains(b.vin.id) ? 13.0 : 10.0),
                      height: b.vin.id == idFocalise ? 16.0 : (idsBulles.contains(b.vin.id) ? 13.0 : 10.0),
                      decoration: BoxDecoration(
                        color: b.vin.isRed
                            ? const Color(0xFF9E1F3F)
                            : (b.vin.isWhite
                                ? const Color(0xFFE6C873)
                                : (b.vin.isRose ? const Color(0xFFF2969B) : const Color(0xFFD9BA52))),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: (b.vin.id == idFocalise || b.envie != null) ? const Color(0xFFC9A84C) : Colors.white,
                          width: b.vin.id == idFocalise ? 2.4 : 1.7,
                        ),
                        boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 5)],
                      ),
                    ),
                  ),
                ),
              ),
          for (final bulle in bullesVisibles)
            if (parId[bulle.bouteille.vin.id] case final pl?)
              Positioned(
                left: pl.rect.left,
                top: pl.rect.top,
                child: GestureDetector(
                  key: Key('rayon_bulle_${bulle.bouteille.vin.id}'),
                  onTap: () => onTapBouteille(bulle.bouteille),
                  onLongPress: onLongPressBouteille != null ? () => onLongPressBouteille!(bulle.bouteille) : null,
                  child: _PiluleBulleRayon(bulle: bulle, estFocalisee: bulle.bouteille.vin.id == idFocalise),
                ),
              ),
          // Repère discret S1 / S2 / ... en haut à gauche de chaque photo assemblée
          Positioned(
            left: 8,
            top: 8,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                ),
                child: Text(
                  'S${photo.index + 1}',
                  style: const TextStyle(color: Color(0xFFF7DC8B), fontSize: 10.5, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Étiquette flottante sobre verre fumé (V5) + pastille couleur cave (`PastilleDeCouleur` R/B/Ro/Bu).
class _PiluleBulleRayon extends StatelessWidget {
  final BulleRayon bulle;
  final bool estFocalisee;
  const _PiluleBulleRayon({required this.bulle, this.estFocalisee = false});

  @override
  Widget build(BuildContext context) {
    final b = bulle.bouteille;
    final v = b.vin;
    final estEnCave = v.pontDeCave?.type == TypeDeLien.enCave;
    final estTop1 = bulle.rang == 1;
    final estAccentOr = b.envie != null || estTop1 || estFocalisee;
    final score = b.scoreAccordPlat ?? v.userMatchScore;

    String? ecoMonnaie;
    if (b.prixBarre != null && (v.bottlePrice ?? 0) > 0 && b.prixBarre! > v.bottlePrice! + 0.05) {
      ecoMonnaie = '-${v.formaterPrix(b.prixBarre! - v.bottlePrice!)}';
    } else {
      ecoMonnaie = b.badgePromoCourt ?? b.badgePrixConstateCourt;
    }

    final meta = <String>[
      if (score != null) '${score.round()} %',
      if ((v.bottlePrice ?? 0) > 0) v.formaterPrix(v.bottlePrice!),
      if (ecoMonnaie != null) ecoMonnaie,
      if (estEnCave) tr('En cave', 'In cellar'),
    ];
    final sousTexte = meta.isNotEmpty
        ? meta.join(' · ')
        : ((v.appellation ?? '').trim().isNotEmpty
            ? v.appellation!.trim()
            : (b.apogee?.estPretPourCeSoir == true ? tr('Prêt ce soir', 'Ready tonight') : ''));

    return Container(
      constraints: const BoxConstraints(maxWidth: 168),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF161218).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: estAccentOr ? const Color(0xFFC9A84C) : Colors.white.withValues(alpha: 0.24),
          width: estAccentOr ? 1.6 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: estAccentOr ? const Color(0xFFC9A84C).withValues(alpha: 0.36) : Colors.black54,
            blurRadius: estAccentOr ? 12 : 7,
            offset: const Offset(0, 2),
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
                  child: Icon(Icons.star_rounded, size: 12, color: Color(0xFFC9A84C)),
                ),
            ],
          ),
          if (sousTexte.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              sousTexte,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: estTop1 ? const Color(0xFFF7DC8B) : Colors.white.withValues(alpha: 0.78),
                fontWeight: FontWeight.w700,
                fontSize: 10.5,
              ),
            ),
          ],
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

/// Mode ✨ Halo (V5) : assombrit légèrement le rayon et allume chaque bouteille avec une
/// colormap continue 5 paliers daltonien-friendly (ardoise → prune → cuivre → or → émeraude).
class _CarteThermiquePalaisPainter extends CustomPainter {
  final List<({Rect rect, double score})> bouteilles;

  const _CarteThermiquePalaisPainter({required this.bouteilles});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black.withValues(alpha: 0.56));
    for (final item in bouteilles) {
      final s = item.score;
      final couleur = MeubleVirtuelRayonSheetStateHelper.couleurHalo(s);
      final intensite = ((s - 42) / 56).clamp(0.22, 0.88);
      final rr = RRect.fromRectAndRadius(item.rect.inflate(3.5), const Radius.circular(10));
      canvas.drawRRect(
        rr,
        Paint()
          ..color = couleur.withValues(alpha: intensite * 0.44)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..color = couleur.withValues(alpha: (intensite + 0.14).clamp(0.40, 1.0))
          ..style = PaintingStyle.stroke
          ..strokeWidth = s >= 85 ? 2.4 : 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CarteThermiquePalaisPainter old) => old.bouteilles != bouteilles;
}
