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
import '../domain/rayon_scanne.dart';

/// Écran 1 — Capture guidée d'un rayon de supermarché / caviste (1 à 3 photos).
///
/// Prépare aussi le terrain pour V2 (balayage vidéo) et V3 (AR live) : contrôle
/// d'exposition légère (`-0.5 EV`) pour éviter que les étiquettes blanches ne brûlent
/// face au verre foncé des bouteilles.
class RayonCaptureScreen extends ConsumerStatefulWidget {
  const RayonCaptureScreen({super.key});

  @override
  ConsumerState<RayonCaptureScreen> createState() => _RayonCaptureScreenState();
}

class _RayonCaptureScreenState extends ConsumerState<RayonCaptureScreen> {
  static const _bordeaux = Color(0xFF8B1E3F);
  static const _maxPhotos = 3;

  final ImagePicker _picker = ImagePicker();
  final List<({String? chemin, Uint8List octets})> _photos = [];

  CameraController? _controller;
  bool _cameraPrete = false;
  bool _cameraIndisponible = false;
  bool _captureEnCours = false;
  bool _analyseEnCours = false;
  String _etapeAnalyse = '';

  String? _plat;
  double? _budgetMax;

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
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await ctrl.initialize();
      // Légère sous-exposition pour ne pas cramer les étiquettes blanches et les prix e-ink.
      try {
        final minEv = await ctrl.getMinExposureOffset();
        if (minEv <= -0.5) await ctrl.setExposureOffset(-0.5);
      } catch (_) {}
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

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _prendrePhoto() async {
    if (_captureEnCours || _photos.length >= _maxPhotos) return;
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
    if (_photos.length >= _maxPhotos) return;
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
    if (_photos.length >= _maxPhotos) return;
    try {
      final restant = _maxPhotos - _photos.length;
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

  Future<void> _analyser() async {
    if (_photos.isEmpty || _analyseEnCours) return;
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
                  tr('1 photo = jusqu\'à 40 bouteilles lues avec prix et promos',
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
            const Center(
              child: IgnorePointer(
                child: ViseurDore(
                  largeur: 310,
                  hauteur: 390,
                  child: SizedBox.expand(),
                ),
              ),
            ),

          // En-tête : fermer + consigne 2-3 étagères
          Positioned(
            top: MediaQuery.paddingOf(context).top + 10,
            left: 12,
            right: 12,
            child: Row(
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
            ),
          ),

          // Zone inférieure : pilule Repas & Budget + déclencheur + vignettes 1/3 + Analyser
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
                  colors: [Colors.transparent, Colors.black.withValues(alpha: 0.88)],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Pilule optionnelle Repas & Budget
                  GestureDetector(
                    key: const Key('rayon_repas_budget'),
                    onTap: _editerRepasEtBudget,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.restaurant_outlined, size: 15, color: Color(0xFFC9A84C)),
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
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        key: const Key('rayon_galerie'),
                        tooltip: tr('Choisir dans la galerie', 'Choose from gallery'),
                        icon: const Icon(Icons.photo_library_outlined, color: Colors.white, size: 28),
                        onPressed: _photos.length < _maxPhotos ? _choisirGalerie : null,
                      ),
                      GestureDetector(
                        key: const Key('rayon_declencheur'),
                        onTap: _photos.length < _maxPhotos ? _prendrePhoto : null,
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _photos.length < _maxPhotos ? _bordeaux : Colors.grey,
                            border: Border.all(color: const Color(0xFFC9A84C), width: 3.5),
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
                        onPressed: _photos.isNotEmpty ? _analyser : null,
                        child: Text(
                          _photos.isNotEmpty
                              ? '${tr('Analyser', 'Analyze')} (${_photos.length}/$_maxPhotos)'
                              : tr('Analyser', 'Analyze'),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fondSansCamera(List<RayonScanne> recents) {
    return Container(
      color: const Color(0xFF171216),
      padding: const EdgeInsets.fromLTRB(24, 110, 24, 180),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.storefront_outlined, size: 54, color: Color(0xFFC9A84C)),
              const SizedBox(height: 14),
              Text(
                tr('Photographiez le rayon de vin', 'Photograph the wine aisle'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                _cameraIndisponible
                    ? tr('Prenez 1 à 3 photos nettes (ou choisissez-les dans votre galerie) : Chatmelier repère les meilleures bouteilles, les promos et vos envies.',
                        'Take 1 to 3 crisp photos (or pick from your gallery): Chatmelier spots your best matches, deals and wishlist wines.')
                    : tr('Préparation de la caméra…', 'Preparing camera…'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 13.5, height: 1.4),
              ),
              if (recents.isNotEmpty) ...[
                const SizedBox(height: 22),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFC9A84C),
                    side: const BorderSide(color: Color(0xFFC9A84C)),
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
