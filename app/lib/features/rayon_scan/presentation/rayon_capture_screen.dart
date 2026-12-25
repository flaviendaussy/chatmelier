import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/widgets/chatmelier_loader.dart';
import '../../menu_scan/domain/food_pairing_engine.dart';
import '../../scan/presentation/viseur_dore.dart';
import '../data/rayon_scan_service.dart';
import '../data/rayons_recents_store.dart';
import '../domain/detecteur_balayage_rayon.dart';
import '../domain/rayon_scanne.dart';

/// Mode de capture devant le rayon : V1 Photo (1–3 clichés) ou V2 Balayage continu (5–10 s).
enum ModeCaptureRayon {
  photo,
  balayage,
}

/// Écran 1 — Capture guidée d'un rayon de supermarché / caviste :
/// - V1 **Photo (1–3)** : 1 à 3 photos nettes ;
/// - V2 **Balayage** : tap *Démarrer*, marchez doucement le long de l'allée (2 à 5 sections
///   auto-capturées à `-0,7 EV` avec guide de vitesse temps réel), puis *Terminer*.
class RayonCaptureScreen extends ConsumerStatefulWidget {
  final ModeCaptureRayon modeInitial;

  const RayonCaptureScreen({super.key, this.modeInitial = ModeCaptureRayon.photo});

  @override
  ConsumerState<RayonCaptureScreen> createState() => _RayonCaptureScreenState();
}

class _RayonCaptureScreenState extends ConsumerState<RayonCaptureScreen> {
  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFC9A84C);
  static const _emeraude = Color(0xFF00897B);
  static const _maxPhotosModePhoto = 3;
  static const _maxSectionsBalayage = DetecteurBalayageRayon.maxSections;
  static const _dureeMaxBalayageSec = 15;

  final ImagePicker _picker = ImagePicker();
  final List<({String? chemin, Uint8List octets})> _photos = [];
  final DetecteurBalayageRayon _detecteur = DetecteurBalayageRayon();

  late ModeCaptureRayon _mode = widget.modeInitial;

  CameraController? _controller;
  bool _cameraPrete = false;
  bool _cameraIndisponible = false;
  bool _captureEnCours = false;
  bool _analyseEnCours = false;
  String _etapeAnalyse = '';

  // État du balayage continu (V2)
  bool _balayageActif = false;
  bool _fluxActif = false;
  int _secondesBalayage = 0;
  VitesseBalayage _vitesse = VitesseBalayage.immobile;
  DateTime _derniereTrameAnalysee = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _chronoBalayage;
  Timer? _secoursCapture;

  String? _plat;
  double? _budgetMax;

  int get _limitePhotos => _mode == ModeCaptureRayon.balayage ? _maxSectionsBalayage : _maxPhotosModePhoto;

  @override
  void initState() {
    super.initState();
    Usage.trace('scan_rayon');
    _demarrerCamera();
  }

  Future<void> _demarrerCamera() async {
    if (kIsWeb) {
      if (mounted) setState(() => _cameraIndisponible = true);
      return;
    }
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) setState(() => _cameraIndisponible = true);
        return;
      }
      final arriere = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final ctrl = CameraController(
        arriere,
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await ctrl.initialize();
      await _appliquerExposition(ctrl, _mode == ModeCaptureRayon.balayage ? -0.7 : -0.5);
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _controller = ctrl;
        _cameraPrete = true;
      });
    } catch (e) {
      AppLogger.info('RAYON_SCAN', 'Caméra directe indisponible : $e');
      if (mounted) setState(() => _cameraIndisponible = true);
    }
  }

  Future<void> _appliquerExposition(CameraController ctrl, double ev) async {
    try {
      final minEv = await ctrl.getMinExposureOffset();
      final maxEv = await ctrl.getMaxExposureOffset();
      final cible = ev.clamp(minEv, maxEv).toDouble();
      await ctrl.setExposureOffset(cible);
    } catch (_) {}
  }

  @override
  void dispose() {
    _chronoBalayage?.cancel();
    _secoursCapture?.cancel();
    if (_fluxActif) {
      _controller?.stopImageStream().catchError((_) {});
    }
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _changerMode(ModeCaptureRayon nouveau) async {
    if (_mode == nouveau) return;
    if (_balayageActif) await _arreterBalayage(lancerAnalyse: false);
    setState(() => _mode = nouveau);
    if (_controller != null && _controller!.value.isInitialized) {
      await _appliquerExposition(_controller!, nouveau == ModeCaptureRayon.balayage ? -0.7 : -0.5);
    }
  }

  // ─── Mode V2 : Balayage continu (Démarrer / Terminer) ────────────────────────

  Future<void> _basculerBalayage() async {
    if (_balayageActif) {
      await _arreterBalayage(lancerAnalyse: _photos.isNotEmpty);
    } else {
      await _demarrerBalayage();
    }
  }

  Future<void> _demarrerBalayage() async {
    if (!_cameraPrete || _controller == null) {
      await _choisirGalerie();
      return;
    }
    Usage.trace('scan_rayon_balayage');
    _detecteur.reinitialiser();
    setState(() {
      _photos.clear();
      _balayageActif = true;
      _secondesBalayage = 0;
      _vitesse = VitesseBalayage.immobile;
    });
    await _appliquerExposition(_controller!, -0.7);

    _chronoBalayage?.cancel();
    _chronoBalayage = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_balayageActif) return;
      setState(() => _secondesBalayage++);
      if (_secondesBalayage >= _dureeMaxBalayageSec) {
        unawaited(_arreterBalayage(lancerAnalyse: _photos.isNotEmpty));
      }
    });

    await _lancerFluxAnalyse();
  }

  Future<void> _lancerFluxAnalyse() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || !_balayageActif || _fluxActif) return;
    try {
      _fluxActif = true;
      await ctrl.startImageStream(_surTrameCamera);
    } catch (e) {
      _fluxActif = false;
      AppLogger.info('RAYON_SCAN', 'Flux image indisponible, capture cadencée de secours : $e');
      _secoursCapture?.cancel();
      _secoursCapture = Timer.periodic(const Duration(milliseconds: 2200), (_) {
        if (mounted && _balayageActif && !_captureEnCours) {
          unawaited(_capturerSectionBalayage());
        }
      });
    }
  }

  Future<void> _arreterFluxAnalyse() async {
    _secoursCapture?.cancel();
    if (!_fluxActif) return;
    _fluxActif = false;
    try {
      await _controller?.stopImageStream();
    } catch (_) {}
  }

  void _surTrameCamera(CameraImage image) {
    if (!_balayageActif || _captureEnCours || image.planes.isEmpty) return;
    final maintenant = DateTime.now();
    // Cadence ~5 Hz (200 ms) : < 2 ms CPU par trame, zéro chauffe.
    if (maintenant.difference(_derniereTrameAnalysee).inMilliseconds < 190) return;
    _derniereTrameAnalysee = maintenant;

    final plan0 = image.planes.first;
    final estBgra = image.format.group == ImageFormatGroup.bgra8888;
    final grille = DetecteurBalayageRayon.echantillonnerPlanY(
      plan0.bytes,
      largeur: image.width,
      hauteur: image.height,
      bytesPerRow: plan0.bytesPerRow,
      pixelStride: estBgra ? 4 : (plan0.bytesPerPixel ?? 1),
      offsetCanal: estBgra ? 1 : 0, // canal vert sur BGRA comme approximation luminance rapide
    );

    final decision = _detecteur.analyserTrame(grille, maintenant);
    if (mounted && decision.vitesse != _vitesse) {
      setState(() => _vitesse = decision.vitesse);
    }
    if (decision.declencherCapture) {
      unawaited(_capturerSectionBalayage());
    }
  }

  Future<void> _capturerSectionBalayage() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _captureEnCours || !_balayageActif) return;
    if (_photos.length >= _maxSectionsBalayage) {
      await _arreterBalayage(lancerAnalyse: true);
      return;
    }
    setState(() => _captureEnCours = true);
    try {
      // Arrête brièvement le flux avant takePicture() (évite les blocages CameraX / AVFoundation).
      await _arreterFluxAnalyse();
      final file = await ctrl.takePicture();
      final bytes = await file.readAsBytes();
      _detecteur.marquerCaptureEffectuee(DateTime.now());
      if (!mounted) return;
      setState(() => _photos.add((chemin: file.path, octets: bytes)));
      if (_photos.length >= _maxSectionsBalayage) {
        await _arreterBalayage(lancerAnalyse: true);
      } else if (_balayageActif) {
        await _lancerFluxAnalyse();
      }
    } catch (e) {
      AppLogger.warning('RAYON_SCAN', 'Capture de section interrompue : $e');
      if (mounted && _balayageActif) {
        await _lancerFluxAnalyse();
      }
    } finally {
      if (mounted) setState(() => _captureEnCours = false);
    }
  }

  Future<void> _arreterBalayage({required bool lancerAnalyse}) async {
    _chronoBalayage?.cancel();
    _secoursCapture?.cancel();
    await _arreterFluxAnalyse();
    if (!mounted) return;
    setState(() => _balayageActif = false);
    if (lancerAnalyse && _photos.isNotEmpty) {
      await _analyser(estBalayage: true);
    }
  }

  // ─── Mode V1 : Photo manuelle (1 à 3 clichés) ───────────────────────────────

  Future<void> _prendrePhoto() async {
    if (_captureEnCours || _photos.length >= _limitePhotos) return;
    if (_controller != null && _controller!.value.isInitialized) {
      setState(() => _captureEnCours = true);
      try {
        final file = await _controller!.takePicture();
        final bytes = await file.readAsBytes();
        if (mounted) {
          setState(() => _photos.add((chemin: file.path, octets: bytes)));
        }
      } catch (e) {
        AppLogger.warning('RAYON_SCAN', 'Capture échouée : $e');
      } finally {
        if (mounted) setState(() => _captureEnCours = false);
      }
      return;
    }
    await _choisirDepuisCameraNative();
  }

  Future<void> _choisirDepuisCameraNative() async {
    if (_photos.length >= _limitePhotos) return;
    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 92,
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => _photos.add((chemin: file.path, octets: bytes)));
    } catch (e) {
      AppLogger.warning('RAYON_SCAN', 'Appareil natif indisponible : $e');
    }
  }

  Future<void> _choisirGalerie() async {
    if (_photos.length >= _limitePhotos) return;
    try {
      final restant = _limitePhotos - _photos.length;
      final files = await _picker.pickMultiImage(limit: restant, imageQuality: 92);
      if (files.isEmpty || !mounted) return;
      for (final f in files.take(restant)) {
        final bytes = await f.readAsBytes();
        if (mounted) setState(() => _photos.add((chemin: f.path, octets: bytes)));
      }
    } catch (_) {
      try {
        final f = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 92);
        if (f == null || !mounted) return;
        final bytes = await f.readAsBytes();
        if (mounted) setState(() => _photos.add((chemin: f.path, octets: bytes)));
      } catch (e) {
        AppLogger.warning('RAYON_SCAN', 'Galerie indisponible : $e');
      }
    }
  }

  Future<void> _analyser({bool? estBalayage}) async {
    if (_photos.isEmpty || _analyseEnCours) return;
    final enBalayage = estBalayage ?? (_mode == ModeCaptureRayon.balayage);
    final lang = Localizations.localeOf(context).languageCode;
    setState(() {
      _analyseEnCours = true;
      _etapeAnalyse = tr('Découpage haute précision des étagères…', 'Preparing high-clarity shelf strips…');
    });
    try {
      final service = ref.read(rayonScanServiceProvider);
      final rayon = await service.analyserPhotos(
        sources: [for (final p in _photos) SourcePhotoRayon(chemin: p.chemin, octets: p.octets)],
        languageCode: lang,
        platInitial: _plat,
        budgetMaxInitial: _budgetMax,
        estBalayage: enBalayage,
        onEtape: (e) {
          if (mounted) setState(() => _etapeAnalyse = e);
        },
      );
      if (!mounted) return;
      if (rayon.bouteilles.isEmpty) {
        setState(() => _analyseEnCours = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr(
              'Aucune bouteille lisible sur ce cliché. Rapprochez-vous d\'un mètre pour cadrer 2 à 3 étagères.',
              'No readable bottles found. Step closer to frame 2 to 3 shelves clearly.',
            )),
          ),
        );
        return;
      }
      context.pushReplacement('/scan/rayon/result', extra: rayon);
    } catch (e) {
      if (!mounted) return;
      setState(() => _analyseEnCours = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(messageDErreur(e))),
      );
    }
  }

  Future<void> _editerRepasEtBudget() async {
    final ctrl = TextEditingController(text: _plat ?? '');
    double? budgetLocal = _budgetMax;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final res = await showModalBottomSheet<({String? plat, double? budget})>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setModal) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(c).bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Repas & budget (optionnel)', 'Meal & budget (optional)'),
                style: Theme.of(c).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: tr('Quel plat ce soir ?', 'What\'s for dinner?'),
                  hintText: tr('ex. Poulet rôti, côte de bœuf, raclette…', 'e.g. Roast chicken, steak, fish…'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final cat in FoodPairingEngine.categories)
                    ActionChip(
                      label: Text(FoodPairingEngine.libelle(cat, isFr: isFr), style: const TextStyle(fontSize: 12)),
                      onPressed: () => ctrl.text = FoodPairingEngine.libelle(cat, isFr: isFr),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                tr('Budget max par bouteille', 'Max budget per bottle'),
                style: Theme.of(c).textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    label: Text(tr('Tous', 'Any')),
                    selected: budgetLocal == null,
                    onSelected: (_) => setModal(() => budgetLocal = null),
                  ),
                  for (final b in [10.0, 15.0, 20.0, 30.0])
                    ChoiceChip(
                      label: Text('< ${b.round()} €'),
                      selected: budgetLocal == b,
                      onSelected: (_) => setModal(() => budgetLocal = b),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => Navigator.pop(c, (
                  plat: ctrl.text.trim().isEmpty ? null : ctrl.text.trim(),
                  budget: budgetLocal,
                )),
                child: Text(tr('Valider', 'Apply')),
              ),
            ],
          ),
        ),
      ),
    );
    ctrl.dispose();
    if (!mounted || res == null) return;
    setState(() {
      _plat = res.plat;
      _budgetMax = res.budget;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_analyseEnCours) {
      return Scaffold(
        backgroundColor: const Color(0xFF141013),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ChatmelierLoader.detective(size: 110),
                const SizedBox(height: 20),
                Text(
                  _etapeAnalyse,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  _photos.length >= 2
                      ? tr('{n} sections d\'allée analysées en parallèle pour votre Top 5 global',
                          '{n} aisle sections analyzed in parallel for your unified Top 5',
                          {'n': _photos.length})
                      : tr('1 photo = jusqu\'à 40 bouteilles lues avec prix et promos',
                          '1 photo = up to 40 bottles read with prices and promos'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 12.5),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final recents = ref.watch(rayonsRecentsProvider).valueOrNull ?? const <RayonScanne>[];
    final enBalayage = _mode == ModeCaptureRayon.balayage;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (_cameraPrete && _controller != null)
            Positioned.fill(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: _controller!.value.previewSize?.height ?? 1080,
                  height: _controller!.value.previewSize?.width ?? 1920,
                  child: CameraPreview(_controller!),
                ),
              ),
            )
          else
            Positioned.fill(
              child: _fondSansCamera(recents),
            ),

          if (_cameraPrete)
            Center(
              child: IgnorePointer(
                child: ViseurDore(
                  largeur: 310,
                  hauteur: 390,
                  child: enBalayage && _balayageActif
                      ? const Center(
                          child: Icon(Icons.arrow_forward_rounded, size: 54, color: Color(0xD9C9A84C)),
                        )
                      : const SizedBox.expand(),
                ),
              ),
            ),

          // En-tête : fermer + HUD Photo ou HUD Balayage (progression + guide de vitesse)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 10,
            left: 12,
            right: 12,
            child: enBalayage ? _hudBalayage() : _hudPhoto(),
          ),

          // Zone inférieure : Repas & Budget + switch Photo/Balayage + miniatures + déclencheur
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.paddingOf(context).bottom + 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black.withValues(alpha: 0.90)],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_balayageActif)
                    GestureDetector(
                      key: const Key('rayon_repas_budget'),
                      onTap: _editerRepasEtBudget,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.restaurant_outlined, size: 15, color: _or),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _resumeRepasBudget(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w500),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  // Sélecteur de mode Photo (1–3) | Balayage
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _piluleMode(
                          cle: const Key('rayon_toggle_photo'),
                          label: tr('Photo (1–3)', 'Photo (1–3)'),
                          actif: !enBalayage,
                          onTap: () => _changerMode(ModeCaptureRayon.photo),
                        ),
                        _piluleMode(
                          cle: const Key('rayon_toggle_balayage'),
                          label: tr('Balayage', 'Sweep'),
                          actif: enBalayage,
                          onTap: () => _changerMode(ModeCaptureRayon.balayage),
                        ),
                      ],
                    ),
                  ),
                  if (_photos.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 54,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _photos.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) => Stack(
                          clipBehavior: Clip.none,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.memory(_photos[i].octets, width: 42, height: 54, fit: BoxFit.cover),
                            ),
                            Positioned(
                              bottom: 2,
                              left: 2,
                              right: 2,
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'S${i + 1} ✓',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            if (!_balayageActif)
                              Positioned(
                                top: -6,
                                right: -6,
                                child: GestureDetector(
                                  onTap: () => setState(() => _photos.removeAt(i)),
                                  child: const CircleAvatar(
                                    radius: 10,
                                    backgroundColor: Colors.black87,
                                    child: Icon(Icons.close, size: 12, color: Colors.white),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (enBalayage) _barreActionsBalayage() else _barreActionsPhoto(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hudPhoto() {
    return Row(
      children: [
        CircleAvatar(
          backgroundColor: Colors.black54,
          child: IconButton(
            tooltip: tr('Fermer', 'Close'),
            icon: const Icon(Icons.close, color: Colors.white),
            onPressed: () => context.canPop() ? context.pop() : context.go('/ce-soir'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                tr('Cadrez 2 à 3 étagères · prix visibles', 'Frame 2–3 shelves · prices visible'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
        const SizedBox(width: 40),
      ],
    );
  }

  Widget _hudBalayage() {
    final (texteVitesse, couleurVitesse) = switch (_vitesse) {
      VitesseBalayage.ideale => (
          tr('Vitesse idéale · continuez doucement', 'Ideal pace · keep walking smoothly'),
          _emeraude,
        ),
      VitesseBalayage.tropVite => (
          tr('Un peu trop vite — ralentissez', 'A bit too fast — slow down'),
          const Color(0xFFE65100),
        ),
      VitesseBalayage.immobile => (
          _balayageActif
              ? tr('Avancez doucement le long du rayon', 'Walk slowly along the aisle')
              : tr('Filmez 5 à 10 s d\'allée pour le Top 5 global', 'Sweep 5–10s along the aisle for Top 5'),
          Colors.black.withValues(alpha: 0.68),
        ),
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.68),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: tr('Fermer', 'Close'),
                icon: const Icon(Icons.close, color: Colors.white, size: 22),
                onPressed: () async {
                  if (_balayageActif) await _arreterBalayage(lancerAnalyse: false);
                  if (mounted) context.canPop() ? context.pop() : context.go('/ce-soir');
                },
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < _maxSectionsBalayage; i++)
                          Container(
                            width: 10,
                            height: 10,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _photos.length
                                  ? _or
                                  : Colors.white.withValues(alpha: 0.28),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _balayageActif
                          ? tr('Section {k}/{max} capturée · {s} s', 'Section {k}/{max} captured · {s}s', {
                              'k': _photos.length,
                              'max': _maxSectionsBalayage,
                              's': _secondesBalayage,
                            })
                          : tr('Mode Balayage · jusqu\'à 5 sections', 'Sweep mode · up to 5 sections'),
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 32),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: couleurVitesse.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            texteVitesse,
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _piluleMode({
    required Key cle,
    required String label,
    required bool actif,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: cle,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: actif ? _bordeaux : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: actif ? Colors.white : Colors.white70,
            fontSize: 12.5,
            fontWeight: actif ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _barreActionsPhoto() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          key: const Key('rayon_galerie'),
          tooltip: tr('Choisir dans la galerie', 'Choose from gallery'),
          icon: const Icon(Icons.photo_library_outlined, color: Colors.white, size: 28),
          onPressed: _photos.length < _limitePhotos ? _choisirGalerie : null,
        ),
        GestureDetector(
          key: const Key('rayon_declencheur'),
          onTap: _photos.length < _limitePhotos ? _prendrePhoto : null,
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _photos.length < _limitePhotos ? _bordeaux : Colors.grey,
              border: Border.all(color: _or, width: 3.5),
            ),
            child: _captureEnCours
                ? const Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                  )
                : const Icon(Icons.camera_alt_outlined, color: Colors.white, size: 28),
          ),
        ),
        FilledButton(
          key: const Key('rayon_analyser'),
          style: FilledButton.styleFrom(
            backgroundColor: _photos.isNotEmpty ? _bordeaux : Colors.white24,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
          onPressed: _photos.isNotEmpty ? () => _analyser(estBalayage: false) : null,
          child: Text(
            _photos.isNotEmpty
                ? '${tr('Analyser', 'Analyze')} (${_photos.length}/$_limitePhotos)'
                : tr('Analyser', 'Analyze'),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  Widget _barreActionsBalayage() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (!_balayageActif)
          IconButton(
            key: const Key('rayon_galerie'),
            tooltip: tr('Importer des sections depuis la galerie', 'Import sections from gallery'),
            icon: const Icon(Icons.photo_library_outlined, color: Colors.white, size: 28),
            onPressed: _photos.length < _limitePhotos ? _choisirGalerie : null,
          )
        else
          const SizedBox(width: 48),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              key: const Key('rayon_balayage_toggle'),
              onTap: _basculerBalayage,
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _bordeaux,
                  border: Border.all(color: _or, width: 3.5),
                ),
                child: Center(
                  child: _balayageActif
                      ? Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        )
                      : const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _balayageActif ? tr('Terminer', 'Finish') : tr('Démarrer', 'Start'),
              style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        if (!_balayageActif && _photos.isNotEmpty)
          FilledButton(
            key: const Key('rayon_analyser'),
            style: FilledButton.styleFrom(
              backgroundColor: _bordeaux,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            onPressed: () => _analyser(estBalayage: true),
            child: Text('${tr('Analyser', 'Analyze')} (${_photos.length})'),
          )
        else
          const SizedBox(width: 48),
      ],
    );
  }

  Widget _fondSansCamera(List<RayonScanne> recents) {
    final enBalayage = _mode == ModeCaptureRayon.balayage;
    return Container(
      color: const Color(0xFF171216),
      padding: const EdgeInsets.fromLTRB(24, 110, 24, 210),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(enBalayage ? Icons.panorama_horizontal_outlined : Icons.storefront_outlined,
                  size: 54, color: _or),
              const SizedBox(height: 14),
              Text(
                enBalayage
                    ? tr('Balayez l\'allée en continu', 'Sweep along the wine aisle')
                    : tr('Photographiez le rayon de vin', 'Photograph the wine aisle'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                _cameraIndisponible
                    ? (enBalayage
                        ? tr('Sélectionnez jusqu\'à 5 photos d\'une même allée dans votre galerie pour obtenir le Top 5 global.',
                            'Pick up to 5 photos of the same aisle from your gallery to get your unified Top 5.')
                        : tr('Prenez 1 à 3 photos nettes (ou choisissez-les dans votre galerie) : Chatmelier repère les meilleures bouteilles, les promos et vos envies.',
                            'Take 1 to 3 crisp photos (or pick from your gallery): Chatmelier spots your best matches, deals and wishlist wines.'))
                    : tr('Préparation de la caméra…', 'Preparing camera…'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 13.5, height: 1.4),
              ),
              if (recents.isNotEmpty) ...[
                const SizedBox(height: 22),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _or,
                    side: const BorderSide(color: _or),
                  ),
                  onPressed: () => context.pushReplacement('/scan/rayon/result', extra: recents.first),
                  icon: const Icon(Icons.history, size: 18),
                  label: Text(
                    tr('Rouvrir le dernier rayon ({n} vins)', 'Reopen last shelf ({n} wines)',
                        {'n': recents.first.bouteilles.length}),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _resumeRepasBudget() {
    final parts = <String>[
      if ((_plat ?? '').isNotEmpty) _plat!,
      if (_budgetMax != null) '< ${_budgetMax!.round()} €',
    ];
    if (parts.isEmpty) {
      return tr('Repas & budget (optionnel) · toucher pour préciser', 'Meal & budget (optional) · tap to set');
    }
    return '${tr('Repas :', 'Meal:')} ${parts.join(' · ')}';
  }
}
