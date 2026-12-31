import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../../shared/utils/app_motion.dart';
import 'viseur_dore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:camera/camera.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../../shared/providers/auth_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../offline/presentation/sync_provider.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/utils/message_derreur.dart';
import '../data/historique_consultations.dart';
import '../domain/mode_de_scan.dart';
import 'etiquettes_en_attente_sheet.dart';

class ScanScreen extends ConsumerStatefulWidget {
  /// Le mode choisi en arrivant (`/scan?mode=…`, 05/12) ; il se change sur la caméra.
  final ModeDeScan modeInitial;
  const ScanScreen({super.key, this.modeInitial = ModeDeScan.ajouter});
  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  late ModeDeScan _mode = widget.modeInitial;
  List<CameraDescription> _cameras = [];
  int _selectedCameraIndex = 0;
  CameraController? _controller;
  bool _isInit = false;
  bool _hasCameraError = false;
  bool _isFlashOn = false;
  bool _isCapturing = false;
  bool _isPickingImage = false;

  /// L'éclair du déclenchement (03/12).
  bool _flash = false;

  /// La caméra met plus longtemps que d'habitude : on propose alors les autres chemins. Les
  /// montrer d'emblée faisait une page qui passe en un éclair (Axel, 29/11).
  bool _tarde = false;
  Timer? _attente;

  double _minZoom = 1.0;
  double _maxZoom = 1.0;
  double _currentZoom = 1.0;
  double _baseZoom = 1.0;

  @override
  void initState() {
    super.initState();
    Usage.trace('scan_etiquette');
    _attendreLaCamera();
    _initCamera();
  }

  void _attendreLaCamera() {
    _attente?.cancel();
    _tarde = false;
    _attente = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && !_isInit) setState(() => _tarde = true);
    });
  }

  Future<void> _initCamera() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isNotEmpty) {
        // Strictly prioritize REAR / BACK camera (prevents inverted selfie camera on iPhone / Safari Web)
        final backIndex = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
        final externalIndex = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.external);
        
        if (backIndex != -1) {
          _selectedCameraIndex = backIndex;
        } else if (externalIndex != -1) {
          _selectedCameraIndex = externalIndex;
        } else {
          _selectedCameraIndex = 0;
        }

        await _startCameraController(_cameras[_selectedCameraIndex]);
      } else {
        if (mounted) setState(() => _hasCameraError = true);
      }
    } catch (e) {
      AppLogger.warning('SCAN_SCREEN', 'Camera initialization error: $e');
      if (mounted) setState(() => _hasCameraError = true);
    }
  }

  Future<void> _startCameraController(CameraDescription camera) async {
    try {
      if (_controller != null) {
        await _controller!.dispose();
      }
      _controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await _controller!.initialize();

      try {
        _minZoom = await _controller!.getMinZoomLevel();
        _maxZoom = await _controller!.getMaxZoomLevel();
        _currentZoom = _minZoom;
      } catch (zoomErr) {
        _minZoom = 1.0;
        _maxZoom = 1.0;
        _currentZoom = 1.0;
      }

      if (mounted) {
        setState(() {
          _isInit = true;
          _hasCameraError = false;
          _isFlashOn = false;
        });
      }
    } catch (e) {
      AppLogger.warning('SCAN_SCREEN', 'Failed to start camera controller: $e');
      if (mounted) {
        setState(() {
          _isInit = false;
          _hasCameraError = true;
        });
      }
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length <= 1) return;
    setState(() => _isInit = false);
    _attendreLaCamera();
    _selectedCameraIndex = (_selectedCameraIndex + 1) % _cameras.length;
    await _startCameraController(_cameras[_selectedCameraIndex]);
  }

  Future<void> _setZoom(double zoom) async {
    if (_controller != null && _controller!.value.isInitialized) {
      try {
        final target = zoom.clamp(_minZoom, _maxZoom.clamp(_minZoom, 5.0));
        await _controller!.setZoomLevel(target);
        if (mounted) setState(() => _currentZoom = target);
      } catch (e) {
        AppLogger.warning('SCAN_SCREEN', 'Error setting zoom: $e');
      }
    }
  }

  Future<void> _toggleFlash() async {
    if (_controller != null && _controller!.value.isInitialized) {
      try {
        final newMode = _isFlashOn ? FlashMode.off : FlashMode.torch;
        await _controller!.setFlashMode(newMode);
        if (mounted) setState(() => _isFlashOn = !_isFlashOn);
      } catch (e) {
        AppLogger.warning('SCAN_SCREEN', 'Error toggling flash: $e');
      }
    }
  }

  @override
  void didUpdateWidget(covariant ScanScreen ancien) {
    super.didUpdateWidget(ancien);
    // `/scan?mode=…` rouvert sur un écran déjà monté : le mode suit l'adresse.
    if (ancien.modeInitial != widget.modeInitial) _mode = widget.modeInitial;
  }

  @override
  void dispose() {
    _attente?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _takePhoto() async {
    if (_controller != null && _controller!.value.isInitialized && !_isCapturing) {
      setState(() {
        _isCapturing = true;
        _flash = !AppMotion.reduit(context);
      });
      // Le diaphragme : un bref éclair (120 ms) dit que la photo est prise.
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (mounted && _flash) setState(() => _flash = false);
      });
      try {
        final file = await _controller!.takePicture();
        final bytes = await file.readAsBytes();
        if (mounted) {
          _ouvrir(file.path, bytes);
        }
      } catch (e) {
        AppLogger.error('SCAN_SCREEN', 'Error taking picture: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('La photo n\'a pas pu être prise : {e}', 'Couldn\'t take the photo: {e}', {'e': messageDErreur(e)}))),
          );
        }
      } finally {
        if (mounted) setState(() => _isCapturing = false);
      }
    }
  }

  Future<void> _pickNativeCamera() async {
    if (_isPickingImage) return;
    _isPickingImage = true;
    try {
      final picker = ImagePicker();
      final image = await picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        maxWidth: 1800,
        maxHeight: 1800,
        imageQuality: 88,
      );
      if (image != null && mounted) {
        final bytes = await image.readAsBytes();
        if (!mounted) return;
        _ouvrir(image.path, bytes);
      }
    } catch (e) {
      AppLogger.warning('SCAN_SCREEN', 'Error picking native camera: $e');
    } finally {
      _isPickingImage = false;
    }
  }

  Future<void> _pickGallery() async {
    if (_isPickingImage) return;
    _isPickingImage = true;
    try {
      final picker = ImagePicker();
      final image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        maxHeight: 1800,
        imageQuality: 88,
      );
      if (image != null && mounted) {
        final bytes = await image.readAsBytes();
        if (!mounted) return;
        _ouvrir(image.path, bytes);
      }
    } catch (e) {
      AppLogger.warning('SCAN_SCREEN', 'Error picking gallery image: $e');
    } finally {
      _isPickingImage = false;
    }
  }

  /// La photo part vers l'écran de son mode ; la caméra reste dessous, prête pour la suivante (03/12).
  void _ouvrir(String chemin, Uint8List bytes) {
    context.push(_mode.route, extra: {'path': chemin, 'bytes': bytes, 'depuisLeScan': true});
  }

  void _manualEntry() {
    // Déguster sans photo : nom, domaine, millésime, hors ligne aussi (05/12).
    if (_mode == ModeDeScan.deguster) {
      context.push(_mode.route, extra: {'depuisLeScan': true});
      return;
    }
    context.push('/review', extra: '');
  }

  /// Cave · Consulter · Déguster, au-dessus du déclencheur (et sur l'écran sans caméra).
  Widget _selecteurDeMode() => Container(
        key: const ValueKey('selecteur-de-mode'),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Colors.black.withAlpha(170), borderRadius: BorderRadius.circular(24)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in ModeDeScan.values)
              GestureDetector(
                key: ValueKey('mode-${m.code}'),
                onTap: () => setState(() => _mode = m),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: _mode == m ? m.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    m.libelle,
                    style: TextStyle(
                      color: _mode == m ? Colors.white : Colors.white70,
                      fontSize: 13,
                      fontWeight: _mode == m ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );

  /// Les vins consultés récemment : une fiche se rouvre sans nouvelle lecture.
  /// « Consultés récemment », filtrable par magasin (07/12 : au magasin, retrouver ce qu'il avait conseillé).
  Future<void> _consultesRecemment(List<FicheConsultee> fiches) {
    final magasins = HistoriqueConsultations.magasins(fiches);
    String? filtre;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setFiltre) {
          final montrees = filtre == null ? fiches : fiches.where((f) => f.magasin == filtre).toList();
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(tr('Consultés récemment', 'Recently looked up'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ),
                if (magasins.isNotEmpty)
                  SingleChildScrollView(
                    key: const ValueKey('filtre-magasins'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(children: [
                      ChoiceChip(
                        label: Text(tr('Tous', 'All')),
                        selected: filtre == null,
                        onSelected: (_) => setFiltre(() => filtre = null),
                      ),
                      for (final m in magasins) ...[
                        const SizedBox(width: 6),
                        ChoiceChip(
                          avatar: const Icon(Icons.storefront_outlined, size: 16),
                          label: Text(m),
                          selected: filtre == m,
                          onSelected: (_) => setFiltre(() => filtre = m),
                        ),
                      ],
                    ]),
                  ),
                for (final f in montrees)
                  ListTile(
                    leading: const Icon(Icons.wine_bar_outlined),
                    title: Text([f.vin.name, if (f.vin.vintage != null) '${f.vin.vintage}'].join(' ')),
                    subtitle: [f.vin.producer, if (filtre == null) f.magasin].whereType<String>().where((t) => t.trim().isNotEmpty).isEmpty
                        ? null
                        : Text([f.vin.producer, if (filtre == null && f.magasin != null) tr('chez {m}', 'at {m}', {'m': f.magasin})]
                            .whereType<String>()
                            .where((t) => t.trim().isNotEmpty)
                            .join(' · ')),
                    onTap: () {
                      Navigator.pop(c);
                      context.push(ModeDeScan.consulter.route, extra: {'scanResult': f.vin});
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    if (_hasCameraError) {
      return Scaffold(
        backgroundColor: const Color(0xFF1E1E1E),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(tooltip: tr('Retour', 'Back'), 
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => context.pop(),
          ),
          title: Text(trSi(isFr, 'Scanner une bouteille', 'Scan a bottle'), style: const TextStyle(color: Colors.white)),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _selecteurDeMode(),
                const Padding(padding: EdgeInsets.only(top: 8), child: PastilleEtiquettesEnAttente()),
                if (_mode == ModeDeScan.consulter &&
                    (ref.watch(historiqueConsultationsProvider).valueOrNull ?? const []).isNotEmpty)
                  TextButton.icon(
                    onPressed: () => _consultesRecemment(ref.read(historiqueConsultationsProvider).valueOrNull ?? const []),
                    icon: const Icon(Icons.history, color: Colors.white70, size: 18),
                    label: Text(tr('Consultés récemment', 'Recently looked up'), style: const TextStyle(color: Colors.white70)),
                  ),
                const SizedBox(height: 24),
                const Icon(Icons.photo_camera_outlined, size: 80, color: Colors.white70),
                const SizedBox(height: 20),
                Text(
                  switch (_mode) {
                    ModeDeScan.ajouter => trSi(isFr, 'Ajouter une bouteille', 'Add a bottle'),
                    ModeDeScan.consulter => tr('Consulter un vin', 'Look up a wine'),
                    ModeDeScan.deguster => tr('Déguster, noter plus tard', 'Taste now, rate later'),
                  },
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  trSi(isFr, 'Prenez une photo de votre étiquette ou choisissez une image depuis votre galerie pour l\'analyse automatique.', 'Take a photo of your wine label or choose an image from your gallery for automatic analysis.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _pickNativeCamera,
                    icon: const Icon(Icons.camera_alt),
                    label: Text(trSi(isFr, 'Prendre une photo', 'Take a photo'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _mode.accent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _pickGallery,
                    icon: const Icon(Icons.photo_library, color: Colors.white),
                    label: Text(trSi(isFr, 'Choisir dans la galerie', 'Choose from gallery'), style: const TextStyle(color: Colors.white)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.white38),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: () => context.push('/scan/menu'),
                    icon: const Icon(Icons.restaurant_menu, color: Color(0xFFC2185B)),
                    label: Text(trSi(isFr, 'Scanner une carte des vins (Restaurant)', 'Scan wine list (Restaurant)'), style: const TextStyle(color: Colors.white)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFC2185B)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                if (ref.watch(accesScanRayonProvider).value ?? false) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: () => context.push('/scan/rayon'),
                      icon: const Icon(Icons.storefront_outlined, color: Color(0xFFC9A84C)),
                      label: Text(trSi(isFr, 'Scanner un rayon (Supermarché)', 'Scan a wine aisle (Supermarket)'), style: const TextStyle(color: Colors.white)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFFC9A84C)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
                if (_mode == ModeDeScan.ajouter) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      key: const Key('scan_ouvrir_rafale'),
                      onPressed: () => context.push('/scan/rafale'),
                      icon: const Icon(Icons.burst_mode_outlined, color: Color(0xFFC9A84C)),
                      label: Text(tr('Scan en rafale (retour de courses)', 'Batch scan (wine run)'), style: const TextStyle(color: Colors.white)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFFC9A84C)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                if (_mode != ModeDeScan.consulter)
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: TextButton.icon(
                    onPressed: _manualEntry,
                    icon: const Icon(Icons.edit_note, color: Colors.white70),
                    label: Text(trSi(isFr, 'Saisie manuelle sans photo', 'Manual entry without photo'), style: const TextStyle(color: Colors.white70)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (!_isInit || _controller == null) {
      // Le noir de la caméra qui s'ouvre, et rien d'autre, tant qu'elle ne tarde pas.
      if (!_tarde) return const Scaffold(backgroundColor: Colors.black, body: SizedBox.expand());
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _selecteurDeMode(),
              const SizedBox(height: 24),
              const CircularProgressIndicator(color: Colors.white),
              const SizedBox(height: 20),
              Text(trSi(isFr, 'Préparation de la caméra...', 'Preparing camera...'), style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _pickNativeCamera,
                icon: const Icon(Icons.camera_alt),
                label: Text(trSi(isFr, 'Ouvrir l\'appareil photo', 'Open camera')),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _mode.accent,
                  foregroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              // Une caméra qui ne démarre pas (permission, appareil) ne doit pas fermer la porte
              // à une photo déjà prise : la galerie, comme sur l'écran d'erreur.
              TextButton.icon(
                onPressed: _pickGallery,
                icon: const Icon(Icons.photo_library_outlined, color: Colors.white70),
                label: Text(trSi(isFr, 'Choisir dans la galerie', 'Choose from gallery'), style: const TextStyle(color: Colors.white70)),
              ),
              TextButton.icon(
                onPressed: _manualEntry,
                icon: const Icon(Icons.edit, color: Colors.white70),
                label: Text(trSi(isFr, 'Passer à la saisie manuelle', 'Switch to manual entry'), style: const TextStyle(color: Colors.white70)),
              ),
            ],
          ),
        ),
      );
    }

    final isFrontCamera = _controller!.description.lensDirection == CameraLensDirection.front;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Live Camera Preview with Pinch-to-Zoom
          Positioned.fill(
            child: GestureDetector(
              onScaleStart: (_) => _baseZoom = _currentZoom,
              onScaleUpdate: (details) => _setZoom(_baseZoom * details.scale),
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: _controller!.value.previewSize?.height ?? 1080,
                  height: _controller!.value.previewSize?.width ?? 1920,
                  child: CameraPreview(_controller!),
                ),
              ),
            ),
          ),
          
          // Target focus reticle with clear aspect guidance
          // Quatre coins dorés et un discret faisceau (03/12), plutôt qu'un cadre blanc fermé.
          // Le viseur se regarde, il ne se touche pas (03/12) : les gestes passent à la caméra dessous.
          Center(
            child: IgnorePointer(
            child: ViseurDore(
              largeur: 290,
              hauteur: 420,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black.withAlpha(160),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        trSi(isFr, '🍾 Rapprochez la bouteille', '🍾 Move closer to bottle'),
                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const Icon(Icons.crop_free, size: 64, color: Colors.white38),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: isFrontCamera
                        ? Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade900.withAlpha(200),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              trSi(isFr, '⚠️ Caméra avant active', '⚠️ Front camera active'),
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                          )
                        : Text(
                            _mode.consigne ?? trSi(isFr, 'Cadrez l\'étiquette dans le rectangle', 'Frame label inside rectangle'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _mode == ModeDeScan.ajouter ? Colors.white70 : Colors.white,
                              fontSize: 12,
                              fontWeight: _mode == ModeDeScan.ajouter ? FontWeight.normal : FontWeight.w600,
                            ),
                          ),
                  ),
                ],
              ),
            )),
          ),

          // Top action bar
          Positioned(
            top: 48,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                CircleAvatar(
                  backgroundColor: Colors.black54,
                  child: IconButton(tooltip: tr('Fermer', 'Close'), 
                    icon: const Icon(Icons.close, color: Colors.white, size: 24),
                    onPressed: () => context.pop(),
                  ),
                ),
                Row(
                  children: [
                    if (_cameras.length > 1) ...[
                      CircleAvatar(
                        backgroundColor: Colors.black54,
                        child: IconButton(
                          icon: const Icon(Icons.flip_camera_ios, color: Colors.white, size: 22),
                          tooltip: trSi(isFr, 'Changer d\'objectif (Dorsale / Frontale)', 'Switch camera (Rear / Front)'),
                          onPressed: _switchCamera,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    CircleAvatar(
                      backgroundColor: Colors.black54,
                      child: IconButton(
                        icon: Icon(
                          _isFlashOn ? Icons.flash_on : Icons.flash_off,
                          color: _isFlashOn ? Colors.amber : Colors.white,
                          size: 22,
                        ),
                        tooltip: trSi(isFr, 'Torche / Éclairage cave', 'Flashlight / Cellar light'),
                        onPressed: _toggleFlash,
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () => context.push('/scan/menu'),
                      icon: const Icon(Icons.restaurant_menu, color: Colors.white, size: 16),
                      label: Text(trSi(isFr, 'Carte Menu', 'Wine List'), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                      style: TextButton.styleFrom(
                        backgroundColor: const Color(0xFFC2185B).withAlpha(200),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      ),
                    ),
                    if (ref.watch(accesScanRayonProvider).value ?? false) ...[
                      const SizedBox(width: 6),
                      TextButton.icon(
                        onPressed: () => context.push('/scan/rayon'),
                        icon: const Icon(Icons.storefront_outlined, color: Colors.white, size: 16),
                        label: Text(trSi(isFr, 'Rayon', 'Aisle'), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                        style: TextButton.styleFrom(
                          backgroundColor: const Color(0xFF8B1E3F).withAlpha(220),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        ),
                      ),
                    ],
                    if (_mode == ModeDeScan.ajouter) ...[
                      const SizedBox(width: 6),
                      TextButton.icon(
                        key: const Key('scan_ouvrir_rafale'),
                        onPressed: () => context.push('/scan/rafale'),
                        icon: const Icon(Icons.burst_mode_outlined, color: Colors.white, size: 16),
                        label: Text(tr('Rafale', 'Batch'), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                        style: TextButton.styleFrom(
                          backgroundColor: const Color(0xFFC9A84C).withAlpha(200),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        ),
                      ),
                    ],
                    if (_mode != ModeDeScan.consulter) ...[
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: _manualEntry,
                      icon: const Icon(Icons.edit, color: Colors.white, size: 16),
                      label: Text(trSi(isFr, 'Manuel', 'Manual'), style: const TextStyle(color: Colors.white, fontSize: 13)),
                      style: TextButton.styleFrom(
                        backgroundColor: Colors.black54,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      ),
                    ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (!ref.watch(isOnlineProvider))
            Positioned(
              top: MediaQuery.of(context).padding.top + 60,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.amber.shade900.withAlpha(225),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
                ),
                child: Row(
                  children: [
                    const Icon(Icons.wifi_off, color: Colors.white, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        trSi(isFr, 'Hors-ligne : l\'analyse photo IA nécessite du réseau. La saisie manuelle reste disponible.', 'Offline: AI photo analysis requires an internet connection. Manual entry remains available.'),
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Zoom preset chips (1x, 2x)
          // Le zoom, le mode et le déclencheur s'empilent depuis le bas (05/12) : rien ne se chevauche en grande
          // police ni sur un petit écran.
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_maxZoom > 1.2) ...[
                      Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(160),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildZoomButton(1.0, '1x'),
                      const SizedBox(width: 6),
                      _buildZoomButton(2.0, trSi(isFr, '2x (Recommandé)', '2x (Recommended)')),
                      if (_maxZoom >= 3.0) ...[
                        const SizedBox(width: 6),
                        _buildZoomButton(3.0, '3x'),
                      ],
                    ],
                  ),
                ),
              ),
                      const SizedBox(height: 10),
                    ],
                    Center(child: _selecteurDeMode()),
                    const SizedBox(height: 14),
                    Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Gallery Picker
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: Colors.black54,
                      child: IconButton(
                        icon: const Icon(Icons.photo_library_outlined, color: Colors.white, size: 26),
                        tooltip: trSi(isFr, 'Galerie photos', 'Photo gallery'),
                        onPressed: _pickGallery,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(trSi(isFr, 'Galerie', 'Gallery'), style: const TextStyle(color: Colors.white70, fontSize: 11)),
                  ],
                ),

                // Shutter Button
                // Au déclenchement : le bouton reste, un anneau doré fin tourne autour (03/12).
                _isCapturing
                    ? SizedBox(
                        width: 78,
                        height: 78,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: 66,
                              height: 66,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.85)),
                              child: Icon(Icons.camera_alt, color: _mode.accent, size: 30),
                            ),
                            const SizedBox(
                              width: 78,
                              height: 78,
                              child: CircularProgressIndicator(color: Color(0xFFD4AF37), strokeWidth: 2),
                            ),
                          ],
                        ),
                      )
                    : GestureDetector(
                        onTap: _takePhoto,
                        child: Container(
                          width: 78,
                          height: 78,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                            border: Border.all(color: _mode.accent, width: 4.5),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black45,
                                blurRadius: 16,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Center(
                            child: Icon(Icons.camera_alt, color: _mode.accent, size: 38),
                          ),
                        ),
                      ),

                // Native Camera Trigger
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: Colors.black54,
                      child: IconButton(
                        icon: const Icon(Icons.camera, color: Colors.white, size: 26),
                        tooltip: trSi(isFr, 'Appareil photo haute résolution', 'High resolution camera'),
                        onPressed: _pickNativeCamera,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(trSi(isFr, 'Natif', 'Native'), style: const TextStyle(color: Colors.white70, fontSize: 11)),
                  ],
                ),
              ],
            ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + (ref.watch(isOnlineProvider) ? 60 : 112),
            left: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PastilleEtiquettesEnAttente(),
                if (_mode == ModeDeScan.consulter &&
                    (ref.watch(historiqueConsultationsProvider).valueOrNull ?? const []).isNotEmpty)
                  TextButton.icon(
                    key: const ValueKey('consultes-recemment'),
                    onPressed: () => _consultesRecemment(ref.read(historiqueConsultationsProvider).valueOrNull ?? const []),
                    icon: const Icon(Icons.history, color: Colors.white, size: 18),
                    label: Text(tr('Consultés récemment', 'Recently looked up'),
                        style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.black54,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                  ),
              ],
            ),
          ),
          // L'éclair du diaphragme, 120 ms, au déclenchement (03/12).
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: _flash ? 0.8 : 0,
              duration: const Duration(milliseconds: 60),
              child: Container(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildZoomButton(double zoom, String label) {
    final isSelected = (_currentZoom - zoom).abs() < 0.3;
    return GestureDetector(
      onTap: () => _setZoom(zoom),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF8B1E3F) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.white70,
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
