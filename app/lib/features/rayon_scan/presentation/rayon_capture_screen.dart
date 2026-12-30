import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/services/fonctions_ia.dart' show LimiteIaAtteinte;
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/currency_helper.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/widgets/chatmelier_loader.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/taste_profile.dart';
import '../../envies/data/envies_repository.dart';
import '../../envies/domain/envie_vin.dart';
import '../../friends/data/friends_repository.dart' show palaisDesAmisProvider;
import '../../friends/data/groupes_convives_store.dart';
import '../../friends/presentation/dialog_nom_groupe_convives.dart';
import '../../menu_scan/data/cellar_context_provider.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../offline/data/coupure_reseau.dart';
import '../../scan/presentation/viseur_dore.dart';
import '../data/cache_collectif_rayon.dart';
import '../data/detecteur_bouteilles_ar_service.dart';
import '../data/file_attente_photos_rayon.dart';
import '../data/ocr_ar_service.dart';
import '../data/panier_rayon_provider.dart';
import '../data/rayon_scan_service.dart';
import '../data/rayons_recents_store.dart';
import '../domain/boite_noire_ar.dart';
import '../domain/detecteur_balayage_rayon.dart';
import '../domain/detecteur_contours_bouteilles.dart';
import '../domain/empreinte_etiquette.dart';
import '../domain/encodeur_trame_camera.dart';
import '../domain/enrichisseur_rayon.dart';
import '../domain/moteur_accords_plats.dart';
import '../domain/moteur_reconnaissance_locale_ar.dart';
import '../domain/rayon_scanne.dart';
import '../domain/tracker_ar_rayon.dart';
import 'duel_rayon_sheet.dart';
import 'feuille_choix_plat_rayon.dart';
import 'fiche_bouteille_rayon_sheet.dart';
import 'loupe_ar_rayon_overlay.dart';
import 'meuble_virtuel_rayon_sheet.dart';
import 'panier_rayon_sheet.dart';
import 'scanner_ean_rayon_sheet.dart';

/// Mode de capture devant le rayon :
/// - V1 **Photo (1–3)** ;
/// - V2 **Balayage** (capture continue d'allée 5–10 s → Top 5) ;
/// - V3 **Loupe AR** (bulles ancrées en direct 60 fps sur pause `0,4 s`).
enum ModeCaptureRayon {
  photo,
  balayage,
  loupeAr,
}

/// Écran de capture unifié du laboratoire Supermarché (V1/V2/V3 — réservé aux essais internes admin).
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
  final TrackerArRayon _trackerAr = TrackerArRayon();

  late ModeCaptureRayon _mode = widget.modeInitial;

  CameraController? _controller;
  bool _cameraPrete = false;
  bool _cameraIndisponible = false;
  bool _captureEnCours = false;
  bool _analyseEnCours = false;
  String _etapeAnalyse = '';

  // Contrôles pro caméra (torche, zoom optique 1×/1.5×/2×, tap-to-focus, flash visuel)
  bool _torcheActive = false;
  double _zoomCourant = 1.0;
  double _zoomDebutPinch = 1.0;
  DateTime _dernierZoomPinch = DateTime.fromMillisecondsSinceEpoch(0);
  double _minZoom = 1.0;
  double _maxZoom = 3.0;
  Offset? _pointFocus;
  Timer? _timerFocus;
  bool _flashCapture = false;
  Timer? _timerFlash;

  // État V2 Balayage continu
  bool _balayageActif = false;
  bool _fluxActif = false;
  int _secondesBalayage = 0;
  double _progressionSectionBalayage = 0.0;
  VitesseBalayage _vitesse = VitesseBalayage.immobile;
  DateTime _derniereTrameAnalysee = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _chronoBalayage;
  Timer? _secoursCapture;

  // État V3/V5 Loupe AR Live
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<EvenementZoneAr>? _fluxZoneArSub;
  int _dernierNbRelocSlamLog = 0;
  bool _analyseZoneArEnCours = false;
  bool _quotaArAtteint = false;
  bool _reseauLentAr = false;
  bool _modeHaloAr = false;
  FiltreLoupeAr _filtreAr = FiltreLoupeAr.tout;
  AncreBouteilleAr? _selectionAr;
  AncreBouteilleAr? _duelGaucheAr;
  bool _domainesIndependantsAr = false;
  final Set<String> _idsConvivesAr = {};
  Uint8List? _dernierClicheAr;
  ({double y0, double y1})? _bandeDernierClicheAr;
  TrameCameraBrute? _derniereTrameAr;
  DateTime _derniereMajTrameAr = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _dernierEssaiOcrAr = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _dernieresLignesOcrArLe = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _dernierHitLocalArLe = DateTime.fromMillisecondsSinceEpoch(0);
  bool _ocrEnCours = false;
  bool _detecteurEnCours = false;
  List<LigneOcrAr> _dernieresLignesOcrAr = const <LigneOcrAr>[];
  DateTime _prochainEssaiReseauAr = DateTime.fromMillisecondsSinceEpoch(0);
  double _evCourantAr = -0.7;
  int _tramesSombresAr = 0;
  int _tramesSurexAr = 0;
  DateTime _derniereMajEvAr = DateTime.fromMillisecondsSinceEpoch(0);
  int _tramesBasseLumiereAr = 0;
  bool _conseillerTorcheAr = false;
  bool _captureManuelleArDemandee = false;
  String? _deviseAr;
  final BoiteNoireAr _boiteNoire = BoiteNoireAr();
  bool _snapshotRecEnCours = false;
  Timer? _chronoRec;
  int _secondesRec = 0;
  final ValueNotifier<EtatSuiviAr> _etatArNotifier = ValueNotifier<EtatSuiviAr>(
    const EtatSuiviAr(
      suiviValide: true,
      inliers: 9,
      zoneCouranteCouverte: false,
      estStable: false,
      progressionStabilite: 0,
      nettete: 0,
      ancres: [],
    ),
  );
  EtatSuiviAr get _etatAr => _etatArNotifier.value;
  set _etatAr(EtatSuiviAr v) => _etatArNotifier.value = v;

  String? _plat;
  double? _budgetMax;

  int get _limitePhotos => _mode == ModeCaptureRayon.balayage ? _maxSectionsBalayage : _maxPhotosModePhoto;

  bool _cachePrecharge = false;
  String? _lotFileAttenteEnCoursId;

  @override
  void initState() {
    super.initState();
    Usage.trace('scan_rayon');
    unawaited(MoteurAccordsPlats.charger());
    try {
      unawaited(ref.read(rayonScanServiceProvider).prechaufferConnexion());
    } catch (_) {
      // Tests widgets sans Supabase initialisé : pas de pré-chauffage réseau.
    }
    _demarrerCamera();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_cachePrecharge) {
      _cachePrecharge = true;
      final deviseLocale = CurrencyHelper.getCurrencyForLocale(Localizations.maybeLocaleOf(context));
      unawaited(ref.read(cacheCollectifRayonProvider).precharger(devise: deviseLocale));
    }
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
      await _appliquerExposition(ctrl, _mode == ModeCaptureRayon.photo ? -0.5 : -0.7);
      try {
        _minZoom = await ctrl.getMinZoomLevel();
        _maxZoom = await ctrl.getMaxZoomLevel();
      } catch (_) {}
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _controller = ctrl;
        _cameraPrete = true;
      });
      if (_mode == ModeCaptureRayon.loupeAr) {
        await _demarrerLoupeAr();
      }
    } catch (e) {
      AppLogger.info('RAYON_SCAN', 'Caméra directe indisponible : $e');
      if (mounted) setState(() => _cameraIndisponible = true);
    }
  }

  Future<void> _appliquerExposition(CameraController ctrl, double ev) async {
    try {
      final minEv = await ctrl.getMinExposureOffset();
      final maxEv = await ctrl.getMaxExposureOffset();
      await ctrl.setExposureOffset(ev.clamp(minEv, maxEv).toDouble());
    } catch (_) {}
  }

  @override
  void dispose() {
    _chronoBalayage?.cancel();
    _secoursCapture?.cancel();
    _timerFocus?.cancel();
    _timerFlash?.cancel();
    _gyroSub?.cancel();
    _accelSub?.cancel();
    _fluxZoneArSub?.cancel();
    _chronoRec?.cancel();
    _etatArNotifier.dispose();
    if (_fluxActif) {
      _controller?.stopImageStream().catchError((_) {});
    }
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _basculerTorche() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    HapticFeedback.selectionClick();
    final prochain = !_torcheActive;
    try {
      await ctrl.setFlashMode(prochain ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torcheActive = prochain);
    } catch (_) {}
  }

  Future<void> _cyclerZoom() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    HapticFeedback.selectionClick();
    final paliers = [1.0, 1.5, 2.0].where((z) => z >= _minZoom && z <= _maxZoom).toList();
    if (paliers.isEmpty) return;
    final idx = paliers.indexWhere((z) => (z - _zoomCourant).abs() < 0.15);
    final suivant = paliers[(idx + 1) % paliers.length];
    final ancien = _zoomCourant;
    try {
      await ctrl.setZoomLevel(suivant);
      if (mounted) {
        if (_mode == ModeCaptureRayon.loupeAr && ancien > 0) {
          final ratio = suivant / ancien;
          _trackerAr.appliquerChangementZoom(ratio);
          _boiteNoire.noterZoom(ratio: ratio, zoomCourant: suivant);
          _etatAr = EtatSuiviAr(
            suiviValide: _etatAr.suiviValide,
            inliers: _etatAr.inliers,
            zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
            estStable: false,
            progressionStabilite: 0,
            nettete: _etatAr.nettete,
            ancres: _trackerAr.ancres,
            contoursDetectes: _trackerAr.derniersContours,
            nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
          );
        }
        setState(() => _zoomCourant = suivant);
      }
    } catch (_) {}
  }

  void _debutPinchZoom(ScaleStartDetails _) {
    _zoomDebutPinch = _zoomCourant;
  }

  Future<void> _majPinchZoom(ScaleUpdateDetails details) async {
    if (details.pointerCount < 2) return;
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final maintenant = DateTime.now();
    if (maintenant.difference(_dernierZoomPinch).inMilliseconds < 50) return;
    _dernierZoomPinch = maintenant;
    final maxZ = math.min(_maxZoom, 4.0);
    final cible = (_zoomDebutPinch * details.scale).clamp(_minZoom, math.max(_minZoom, maxZ)).toDouble();
    final ancien = _zoomCourant;
    if ((cible - ancien).abs() < 0.03) return;
    try {
      await ctrl.setZoomLevel(cible);
      if (!mounted) return;
      _zoomCourant = cible;
      if (_mode == ModeCaptureRayon.loupeAr && ancien > 0) {
        final ratio = cible / ancien;
        _trackerAr.appliquerChangementZoom(ratio);
        _boiteNoire.noterZoom(ratio: ratio, zoomCourant: cible);
        _etatAr = EtatSuiviAr(
          suiviValide: _etatAr.suiviValide,
          inliers: _etatAr.inliers,
          zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
          estStable: false,
          progressionStabilite: 0,
          nettete: _etatAr.nettete,
          ancres: _trackerAr.ancres,
          contoursDetectes: _trackerAr.derniersContours,
          nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
        );
      }
      if ((cible - ancien).abs() >= 0.08) {
        setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _faireMiseAuPoint(TapUpDetails details, Size taille) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || taille.width <= 0 || taille.height <= 0) return;
    HapticFeedback.selectionClick();
    final nx = (details.localPosition.dx / taille.width).clamp(0.05, 0.95);
    final ny = (details.localPosition.dy / taille.height).clamp(0.05, 0.95);
    setState(() => _pointFocus = details.localPosition);
    _timerFocus?.cancel();
    _timerFocus = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _pointFocus = null);
    });
    try {
      await ctrl.setFocusPoint(Offset(nx, ny));
      await ctrl.setExposurePoint(Offset(nx, ny));
    } catch (_) {}
  }

  void _declencherFlashVisuel() {
    if (!mounted) return;
    setState(() => _flashCapture = true);
    _timerFlash?.cancel();
    _timerFlash = Timer(const Duration(milliseconds: 160), () {
      if (mounted) setState(() => _flashCapture = false);
    });
  }

  Future<void> _changerMode(ModeCaptureRayon nouveau) async {
    if (_mode == nouveau) return;
    if (_balayageActif) await _arreterBalayage(lancerAnalyse: false);
    if (_mode == ModeCaptureRayon.loupeAr) await _arreterLoupeAr();
    setState(() {
      _mode = nouveau;
      _selectionAr = null;
      _duelGaucheAr = null;
    });
    if (_controller != null && _controller!.value.isInitialized) {
      await _appliquerExposition(_controller!, nouveau == ModeCaptureRayon.photo ? -0.5 : -0.7);
    }
    if (nouveau == ModeCaptureRayon.loupeAr) {
      await _demarrerLoupeAr();
    }
  }

  // ─── Mode V3 : Loupe AR Live (Gyro 50 Hz + NCC 15 Hz + pause 0,4 s) ──────────

  Future<void> _demarrerLoupeAr() async {
    Usage.trace('scan_rayon_loupe_ar');
    try {
      unawaited(ref.read(rayonScanServiceProvider).prechaufferReseauAr());
      unawaited(ref.read(cacheCollectifRayonProvider).precharger());
    } catch (_) {
      // Pré-chauffe strictement opportuniste (ne bloque jamais l'ouverture de la Loupe AR).
    }
    _trackerAr.reinitialiser();
    _trackerAr.onEvictionAncre = (nom, raison, echecs) {
      _boiteNoire.noterEvictionAncre(nom: nom, raison: raison, echecs: echecs);
    };
    _dernierNbRelocSlamLog = 0;
    _boiteNoire.noterReset(raison: 'demarrer_loupe');
    _evCourantAr = -0.7;
    _quotaArAtteint = false;
    _tramesSombresAr = 0;
    _tramesSurexAr = 0;
    _tramesBasseLumiereAr = 0;
    _conseillerTorcheAr = false;
    _prochainEssaiReseauAr = DateTime.fromMillisecondsSinceEpoch(0);
    _etatAr = const EtatSuiviAr(
      suiviValide: true,
      inliers: 9,
      zoneCouranteCouverte: false,
      estStable: false,
      progressionStabilite: 0,
      nettete: 0,
      ancres: [],
    );
    setState(() {
      _reseauLentAr = false;
      _selectionAr = null;
      _duelGaucheAr = null;
    });
    if (!_cameraPrete || _controller == null) return;

    // 1. Gyroscope 50 Hz isolé via ValueNotifier : glissement 0 ms sans rebuild de CameraPreview !
    _gyroSub?.cancel();
    try {
      _gyroSub = gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
        (event) {
          if (!mounted || _mode != ModeCaptureRayon.loupeAr) return;
          final maintenantGyro = DateTime.now();
          if (_boiteNoire.estActive) {
            _boiteNoire.noterGyroscope(
              omegaX: event.x,
              omegaY: event.y,
              omegaZ: event.z,
            );
          }
          final aBouge = _trackerAr.integrerGyroscope(
            omegaX: event.x,
            omegaY: event.y,
            omegaZ: event.z,
            maintenant: maintenantGyro,
          );
          if (aBouge && _trackerAr.ancres.isNotEmpty) {
            _etatAr = EtatSuiviAr(
              suiviValide: _etatAr.suiviValide,
              inliers: _etatAr.inliers,
              zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
              estStable: _etatAr.estStable,
              progressionStabilite: _etatAr.progressionStabilite,
              nettete: _etatAr.nettete,
              ancres: _trackerAr.ancres,
              contoursDetectes: _etatAr.contoursDetectes,
              nbBouteillesNonAncrees: _etatAr.nbBouteillesNonAncrees,
            );
          }
        },
        onError: (_) {},
      );
    } catch (_) {}

    // 1b. Horizon gravitaire doux (accéléromètre) pour garder les étiquettes alignées sur la vraie horizontale.
    _accelSub?.cancel();
    try {
      _accelSub = accelerometerEventStream(samplingPeriod: SensorInterval.normalInterval).listen(
        (event) {
          if (!mounted || _mode != ModeCaptureRayon.loupeAr) return;
          if (_boiteNoire.estActive) {
            _boiteNoire.noterAccelerometre(
              ax: event.x,
              ay: event.y,
              az: event.z,
            );
          }
          final aCorrige = _trackerAr.integrerAccelerometre(
            ax: event.x,
            ay: event.y,
            az: event.z,
          );
          if (aCorrige && _trackerAr.ancres.isNotEmpty) {
            _etatAr = _etatAr.copierAvecAncres(List.unmodifiable(_trackerAr.ancres));
          }
        },
        onError: (_) {},
      );
    } catch (_) {}

    // 2. Flux optique 15 Hz pour recalage NCC + détection micro-pause 0,4 s
    await _lancerFluxOptiqueAr();
  }

  Future<void> _arreterLoupeAr() async {
    _gyroSub?.cancel();
    _gyroSub = null;
    _accelSub?.cancel();
    _accelSub = null;
    _fluxZoneArSub?.cancel();
    _fluxZoneArSub = null;
    _captureManuelleArDemandee = false;
    _chronoRec?.cancel();
    _chronoRec = null;
    _boiteNoire.annuler();
    await _arreterFluxAnalyse();
  }

  Future<void> _lancerFluxOptiqueAr() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _mode != ModeCaptureRayon.loupeAr || _fluxActif) return;
    try {
      _fluxActif = true;
      await ctrl.startImageStream(_surTrameAr);
    } catch (e) {
      _fluxActif = false;
      AppLogger.info('RAYON_AR', 'Flux optique indisponible : $e');
    }
  }

  void _surTrameAr(CameraImage image) {
    if (_mode != ModeCaptureRayon.loupeAr || _captureEnCours || image.planes.isEmpty) return;
    final maintenant = DateTime.now();
    // Cadence ~15 Hz (~66 ms) pour garder ~1–2 ms CPU par trame.
    if (maintenant.difference(_derniereTrameAnalysee).inMilliseconds < 65) return;
    _derniereTrameAnalysee = maintenant;

    final plan0 = image.planes.first;
    final estBgra = image.format.group == ImageFormatGroup.bgra8888;
    final sensorRot = _controller?.description.sensorOrientation ?? 0;
    final rot = (!estBgra && image.width > image.height) ? sensorRot : 0;

    final grille = TrackerArRayon.echantillonnerGrille(
      plan0.bytes,
      largeur: image.width,
      hauteur: image.height,
      bytesPerRow: plan0.bytesPerRow,
      pixelStride: estBgra ? 4 : (plan0.bytesPerPixel ?? 1),
      offsetCanal: estBgra ? 1 : 0,
      rotationDegres: rot,
    );

    if (_boiteNoire.estActive) {
      _boiteNoire.noterGrilleOptique(grille);
    }
    final etat = _trackerAr.traiterTrameOptique(grille, maintenant);
    final etatActuel = etat;
    if (_trackerAr.nbRelocSlam > _dernierNbRelocSlamLog) {
      _dernierNbRelocSlamLog = _trackerAr.nbRelocSlam;
      _boiteNoire.noterRelocSlam(nbAncres: _trackerAr.ancres.length);
    }

    // V14 (« Œil bionique ») : Encode 1 seul JPEG 640 px puis lance EN PARALLÈLE :
    // 1) le détecteur neuronal natif de bouteilles (Android LiteRT EfficientDet-Lite0 / iOS Vision) ;
    // 2) l'OCR natif (ML Kit / Apple Vision) → Cave/Journal → Cache offline 2 500 vins → Base embarquée.
    if (!kIsWeb &&
        etatActuel.suiviValide &&
        etatActuel.nettete >= TrackerArRayon.seuilNetteteAr &&
        !_ocrEnCours &&
        !_detecteurEnCours &&
        maintenant.difference(_dernierEssaiOcrAr).inMilliseconds >= 450) {
      final trameOcr = _copierTrameCamera(image, dimensionMax: 640, qualiteJpeg: 70);
      if (trameOcr != null) {
        _ocrEnCours = true;
        _detecteurEnCours = true;
        _dernierEssaiOcrAr = maintenant;
        final contoursSnap = etatActuel.contoursDetectes;
        unawaited(() async {
          try {
            final swOcr = Stopwatch()..start();
            final jpg = await EncodeurTrameCamera.encoderJpegEnArrierePlan(trameOcr);
            if (jpg == null || jpg.isEmpty || !mounted || _mode != ModeCaptureRayon.loupeAr) return;
            final fusionRes =
                await ref.read(detecteurBouteillesArServiceProvider).analyserTrameAr(jpg);
            late final ({bool actif, List<ContourBouteilleDetecte> contours}) detRes;
            late final List<LigneOcrAr> lignes;
            if (fusionRes != null) {
              detRes = (actif: fusionRes.detecteurActif, contours: fusionRes.boites);
              lignes = fusionRes.lignes;
            } else {
              final resultats = await Future.wait<dynamic>([
                ref.read(detecteurBouteillesArServiceProvider).detecterBouteillesAvecStatut(jpg),
                ref.read(ocrArServiceProvider).reconnaitreTexte(jpg),
              ]);
              detRes = resultats[0] as ({bool actif, List<ContourBouteilleDetecte> contours});
              lignes = resultats[1] as List<LigneOcrAr>;
            }
            swOcr.stop();
            if (!mounted || _mode != ModeCaptureRayon.loupeAr) return;
            final boitesNeurales = detRes.contours;
            if (detRes.actif) {
              // Appelle toujours injecterContoursNeuraux même si vide (chips/sol) pour bloquer l'heuristique.
              _trackerAr.injecterContoursNeuraux(boitesNeurales, DateTime.now());
              _etatAr = EtatSuiviAr(
                suiviValide: _etatAr.suiviValide,
                inliers: _etatAr.inliers,
                zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
                estStable: _etatAr.estStable,
                progressionStabilite: _etatAr.progressionStabilite,
                nettete: _etatAr.nettete,
                ancres: _trackerAr.ancres,
                contoursDetectes: _trackerAr.derniersContours,
                nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
              );
            }
            _dernieresLignesOcrAr = lignes;
            _dernieresLignesOcrArLe = DateTime.now();
            if (lignes.isEmpty) {
              _boiteNoire.noterOcrLocal(
                nbLignes: 0,
                dureeMs: swOcr.elapsedMilliseconds,
                nbMatchs: 0,
                nbNeuraux: detRes.actif ? boitesNeurales.length : null,
                boitesNeurales: boitesNeurales,
              );
              return;
            }
            final contoursPourOcr =
                detRes.actif ? _trackerAr.derniersContours : contoursSnap;
            final contexteCave = ref.read(cellarContextProvider).valueOrNull ?? const ContexteDeCave();
            final entreesCache = ref.read(cacheCollectifRayonProvider).entreesFiables;
            final reconnues = MoteurReconnaissanceLocaleAr.reconnaitreBouteilles(
              lignes: lignes,
              contours: contoursPourOcr,
              ancresExistantes: _trackerAr.ancres,
              contexteCave: contexteCave,
              entreesCache: entreesCache,
              extracteurEmpreinteColonne: (boite) =>
                  EmpreinteEtiquette.extraireDepuisTrameCamera(trameOcr, boite),
            );
            var nbAjoutees = 0;
            if (reconnues.isNotEmpty) {
              final enrichies = _enrichirLocalement(reconnues, devise: _deviseAr);
              for (final b in enrichies) {
                if (_trackerAr.integrerAncreCacheLocal(b)) nbAjoutees++;
              }
              if (nbAjoutees > 0 && mounted) {
                _dernierHitLocalArLe = DateTime.now();
                HapticFeedback.selectionClick();
                _boiteNoire.noterCacheHit(
                  nbHits: nbAjoutees,
                  noms: [for (final b in enrichies) b.vin.name],
                  bouteilles: enrichies,
                );
                _etatAr = EtatSuiviAr(
                  suiviValide: _etatAr.suiviValide,
                  inliers: _etatAr.inliers,
                  zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
                  estStable: _etatAr.estStable,
                  progressionStabilite: _etatAr.progressionStabilite,
                  nettete: _etatAr.nettete,
                  ancres: _trackerAr.ancres,
                  contoursDetectes: _trackerAr.derniersContours,
                  nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
                );
              }
            }
            _boiteNoire.noterOcrLocal(
              nbLignes: lignes.length,
              dureeMs: swOcr.elapsedMilliseconds,
              nbMatchs: nbAjoutees,
              nbNeuraux: detRes.actif ? boitesNeurales.length : null,
              extraits: [for (final l in lignes) l.texte],
              lignes: lignes,
              boitesNeurales: boitesNeurales,
            );
          } catch (_) {
            // Détecteur / OCR locaux optionnels : ne doivent jamais perturber le flux caméra AR.
          } finally {
            _ocrEnCours = false;
            _detecteurEnCours = false;
          }
        }());
      }
    }

    // Auto-exposition adaptative anti-néon / basse lumière (~0,04 ms)
    final ctrlAr = _controller;
    if (ctrlAr != null && ctrlAr.value.isInitialized) {
      final lum = TrackerArRayon.calculerLuminanceMoyenne(grille);
      if (lum < 55) {
        _tramesSombresAr = (_tramesSombresAr + 1).clamp(0, 60);
        _tramesSurexAr = 0;
        if (_tramesSombresAr >= 10 &&
            _evCourantAr < -0.1 &&
            maintenant.difference(_derniereMajEvAr).inMilliseconds >= 2500) {
          _evCourantAr = 0.0;
          _derniereMajEvAr = maintenant;
          unawaited(_appliquerExposition(ctrlAr, 0.0));
        }
      } else if (lum > 195) {
        _tramesSurexAr = (_tramesSurexAr + 1).clamp(0, 60);
        _tramesSombresAr = 0;
        if (_tramesSurexAr >= 10 &&
            _evCourantAr > -0.75 &&
            maintenant.difference(_derniereMajEvAr).inMilliseconds >= 2500) {
          _evCourantAr = -0.8;
          _derniereMajEvAr = maintenant;
          unawaited(_appliquerExposition(ctrlAr, -0.8));
        }
      } else {
        _tramesSombresAr = 0;
        _tramesSurexAr = 0;
      }
    }

    // Suivi basse lumière / flou prolongé pour proposer la torche en 1 tap
    if (etatActuel.nettete < TrackerArRayon.seuilNetteteAr && etatActuel.ancres.isEmpty && !_torcheActive) {
      _tramesBasseLumiereAr = (_tramesBasseLumiereAr + 1).clamp(0, 100);
    } else {
      _tramesBasseLumiereAr = 0;
    }
    final doitConseillerTorche = _tramesBasseLumiereAr >= 24 && !_torcheActive;

    // Isolation 15 Hz via ValueNotifier : ne déclenche setState que si un flag d'état HUD change.
    _etatAr = etatActuel;
    if (mounted && doitConseillerTorche != _conseillerTorcheAr) {
      setState(() => _conseillerTorcheAr = doitConseillerTorche);
    }

    if (_boiteNoire.estActive) {
      final lum = TrackerArRayon.calculerLuminanceMoyenne(grille);
      final String bloqueur = _trackerAr.plafondAtteint
          ? 'plafond'
          : _quotaArAtteint
              ? 'quota'
              : _analyseZoneArEnCours
              ? 'analyse'
              : maintenant.isBefore(_prochainEssaiReseauAr)
                  ? 'backoff'
                  : etatActuel.nettete < TrackerArRayon.seuilNetteteAr
                      ? 'flou'
                      : !etatActuel.sceneContientBouteilles
                          ? 'sans_bouteille'
                          : etatActuel.zoneCouranteCouverte
                              ? 'couverte'
                              : !etatActuel.estStable
                                  ? 'instable'
                                  : 'pret';
      _boiteNoire.noterOptique(
        dx: _trackerAr.dernierDxOptique,
        dy: _trackerAr.dernierDyOptique,
        inliers: etatActuel.inliers,
        nettete: etatActuel.nettete,
        stable: etatActuel.estStable,
        couverte: etatActuel.zoneCouranteCouverte,
        nbAncres: etatActuel.ancres.length,
        fovH: _trackerAr.fovHorizontalEstime,
        nbContours: etatActuel.contoursDetectes.length,
        zoom: _zoomCourant,
        bloqueurScan: bloqueur,
        luminance: lum,
        ev: _evCourantAr,
        nbSlamCles: _trackerAr.nbImagesClesSlam,
      );
      if (!_snapshotRecEnCours && _boiteNoire.doitPrendreSnapshot(maintenant)) {
        _snapshotRecEnCours = true;
        final trameRec = _copierTrameCamera(image, dimensionMax: 360, qualiteJpeg: 60);
        if (trameRec != null) {
          unawaited(EncodeurTrameCamera.encoderJpegEnArrierePlan(trameRec).then((jpg) {
            if (jpg != null && jpg.isNotEmpty) {
              _boiteNoire.ajouterImage(jpg, ancres: _trackerAr.ancres);
            }
          }).whenComplete(() => _snapshotRecEnCours = false));
        } else {
          _snapshotRecEnCours = false;
        }
      }
    }

    final declenchementAuto = etatActuel.estStable &&
        etatActuel.sceneContientBouteilles &&
        !etatActuel.zoneCouranteCouverte &&
        !_analyseZoneArEnCours &&
        !_quotaArAtteint &&
        !_trackerAr.plafondAtteint &&
        !maintenant.isBefore(_prochainEssaiReseauAr);
    final declenchementManuel = _captureManuelleArDemandee &&
        !_analyseZoneArEnCours &&
        !_quotaArAtteint &&
        !_trackerAr.plafondAtteint;

    if (declenchementAuto || declenchementManuel) {
      _captureManuelleArDemandee = false;
      // Snapshot immédiat des plans RAM de la trame live → encodage JPEG 800 px en isolat
      // SANS jamais couper le flux caméra ni appeler takePicture() (zéro coupure vidéo !).
      final dimCap = _reseauLentAr
          ? EncodeurTrameCamera.dimensionMaxArReseauLent
          : EncodeurTrameCamera.dimensionMaxAr;
      final qualCap = _reseauLentAr
          ? EncodeurTrameCamera.qualiteJpegArReseauLent
          : EncodeurTrameCamera.qualiteJpegAr;
      final trame = _copierTrameCamera(image, dimensionMax: dimCap, qualiteJpeg: qualCap);
      _derniereTrameAr = trame;
      _derniereMajTrameAr = maintenant;
      unawaited(_capturerEtAnalyserZoneAr(trameInstant: trame));
    } else if (_derniereTrameAr == null ||
        (etatActuel.nettete >= TrackerArRayon.seuilNetteteAr &&
            maintenant.difference(_derniereMajTrameAr).inMilliseconds >= 450)) {
      _derniereTrameAr = _copierTrameCamera(image);
      _derniereMajTrameAr = maintenant;
    }
  }

  TrameCameraBrute? _copierTrameCamera(
    CameraImage image, {
    int dimensionMax = EncodeurTrameCamera.dimensionMaxAr,
    int qualiteJpeg = EncodeurTrameCamera.qualiteJpegAr,
    double cropY0 = 0.0,
    double cropY1 = 1.0,
  }) {
    if (image.planes.isEmpty) return null;
    final estBgra = image.format.group == ImageFormatGroup.bgra8888;
    final p0 = image.planes[0];
    final p1 = image.planes.length > 1 ? image.planes[1] : null;
    final p2 = image.planes.length > 2 ? image.planes[2] : null;
    final sensorRot = _controller?.description.sensorOrientation ?? 0;
    final rot = (!estBgra && image.width > image.height) ? sensorRot : 0;
    return TrameCameraBrute(
      largeur: image.width,
      hauteur: image.height,
      estBgra: estBgra,
      rotationDegres: rot,
      plan0: Uint8List.fromList(p0.bytes),
      bytesPerRow0: p0.bytesPerRow,
      plan1: p1 != null ? Uint8List.fromList(p1.bytes) : null,
      bytesPerRow1: p1?.bytesPerRow ?? 0,
      pixelStride1: p1?.bytesPerPixel ?? 1,
      plan2: p2 != null ? Uint8List.fromList(p2.bytes) : null,
      bytesPerRow2: p2?.bytesPerRow ?? 0,
      pixelStride2: p2?.bytesPerPixel ?? 1,
      dimensionMax: dimensionMax,
      qualiteJpeg: qualiteJpeg,
      cropY0: cropY0,
      cropY1: cropY1,
    );
  }

  double? _ratioPreviewAr() {
    final ps = _controller?.value.previewSize;
    if (ps == null || ps.width <= 0 || ps.height <= 0) return null;
    return ps.height / ps.width;
  }

  Future<void> _basculerBoiteNoireAr() async {
    if (_boiteNoire.estActive) {
      _chronoRec?.cancel();
      _chronoRec = null;
      final zip = await _boiteNoire.arreterEtExporterZip();
      if (mounted) setState(() => _secondesRec = 0);
      if (zip != null && mounted) {
        var envoye = false;
        var tailleMo = '0.0';
        try {
          final octets = await zip.readAsBytes();
          tailleMo = (octets.length / (1024 * 1024)).toStringAsFixed(1);
          final client = ref.read(supabaseProvider);
          final user = client.auth.currentUser;
          if (user != null && octets.isNotEmpty && octets.length <= 50 * 1024 * 1024) {
            final nomFichier = zip.uri.pathSegments.isNotEmpty
                ? zip.uri.pathSegments.last
                : 'ar_debug_${DateTime.now().millisecondsSinceEpoch}.zip';
            final cheminDistant = '${user.id}/$nomFichier';
            await client.storage
                .from('ar-debug-sessions')
                .uploadBinary(
                  cheminDistant,
                  octets,
                  fileOptions: const FileOptions(contentType: 'application/zip', upsert: true),
                )
                .timeout(const Duration(seconds: 90));
            envoye = true;
          }
        } catch (e) {
          AppLogger.info('AR_DEBUG_UPLOAD', 'Envoi Supabase différé, repli partage : $e');
        }
        if (!mounted) return;
        if (envoye) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 5),
              persist: false,
              content: Text(tr(
                'Session AR envoyée ({taille} Mo)',
                'AR session uploaded ({taille} MB)',
                {'taille': tailleMo},
              )),
              action: SnackBarAction(
                label: tr('Partager', 'Share'),
                onPressed: () {
                  Share.shareXFiles([XFile(zip.path)], subject: 'Chatmelier AR debug');
                },
              ),
            ),
          );
        } else {
          try {
            await Share.shareXFiles(
              [XFile(zip.path)],
              subject: 'Chatmelier AR debug',
            );
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Export boîte noire : ${zip.path} ($e)')),
              );
            }
          }
        }
      }
      return;
    }

    final sz = MediaQuery.sizeOf(context);
    final ps = _controller?.value.previewSize;
    _boiteNoire.demarrer(
      screenW: sz.width,
      screenH: sz.height,
      previewW: ps?.width,
      previewH: ps?.height,
      sensorOrientation: _controller?.description.sensorOrientation ?? 0,
      ratioPreview: _ratioPreviewAr(),
      appVersion: const String.fromEnvironment('CHATMELIER_VERSION', defaultValue: ''),
      tailleCacheLocal: ref.read(cacheCollectifRayonProvider).taille,
      detecteurNeuralDispo: ref.read(detecteurBouteillesArServiceProvider).estDisponible,
      ancresInitiales: _trackerAr.ancres,
      zoomInitial: _zoomCourant,
      fovHInitial: _trackerAr.fovHorizontalEstime,
      fovVInitial: _trackerAr.fovVerticalEstime,
    );
    setState(() => _secondesRec = 0);
    _chronoRec?.cancel();
    _chronoRec = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_boiteNoire.estActive) return;
      setState(() => _secondesRec = _boiteNoire.dureeSecondes);
      if (_secondesRec >= 45) unawaited(_basculerBoiteNoireAr());
    });
  }

  void _signalerQuotaArAtteint(LimiteIaAtteinte e) {
    final dejaSignale = _quotaArAtteint;
    _quotaArAtteint = true;
    if (!mounted) return;
    setState(() => _analyseZoneArEnCours = false);
    if (!dejaSignale) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          persist: false,
          content: Text(e.message()),
        ),
      );
    }
  }

  Future<void> _capturerEtAnalyserZoneAr({TrameCameraBrute? trameInstant}) async {
    final ctrl = _controller;
    if (ctrl == null ||
        !ctrl.value.isInitialized ||
        _analyseZoneArEnCours ||
        _quotaArAtteint ||
        _trackerAr.plafondAtteint) {
      return;
    }

    final captureId = _trackerAr.demarrerCaptureZone();
    setState(() => _analyseZoneArEnCours = true);

    final trameBase = trameInstant ?? _derniereTrameAr;
    final lang = mounted ? Localizations.localeOf(context).languageCode : 'fr';
    final vinsRecus = <Map<String, dynamic>>[];
    final bouteillesRecues = <BouteilleEnRayon>[];
    var dernierMs = 0;

    void integrerVinRecu(BouteilleEnRayon brut, int ms, {bool appliquerGardeOcr = false, List<LigneOcrAr> lignesOcr = const []}) {
      final contexteCave = ref.read(cellarContextProvider).valueOrNull ?? const ContexteDeCave();
      final cacheLocal = ref.read(cacheCollectifRayonProvider);
      final verifiee = (appliquerGardeOcr && lignesOcr.isNotEmpty)
          ? MoteurReconnaissanceLocaleAr.corrigerHallucinationIa(
              brut,
              lignesOcr,
              contexteCave: contexteCave,
              entreesCache: cacheLocal.entreesFiables,
            )
          : brut;
      final enrichieCache = cacheLocal.enrichirLocalementParCle(verifiee);
      final enrichies = _enrichirLocalement([enrichieCache], devise: _deviseAr);
      if (enrichies.isEmpty) return;
      final b = enrichies.first;
      if (b.envie != null) {
        HapticFeedback.heavyImpact();
      } else if (vinsRecus.isEmpty) {
        HapticFeedback.lightImpact();
      }
      bouteillesRecues.add(b);
      vinsRecus.add({
        'n': b.vin.name,
        if (b.vin.producer.isNotEmpty) 'p': b.vin.producer,
        if (b.vin.wineType.isNotEmpty) 'ty': b.vin.wineType,
        if (b.vin.vintage != null) 'm': b.vin.vintage,
        if (b.vin.bottlePrice != null) 'pr': b.vin.bottlePrice,
        if ((b.vin.devise ?? '').isNotEmpty) 'cu': b.vin.devise,
        'ms': ms,
        if (b.boite != null) 'bb': [b.boite!.ymin, b.boite!.xmin, b.boite!.ymax, b.boite!.xmax],
      });
      _boiteNoire.noterVinFlux(captureId: captureId, bouteille: b, dureeMs: ms);
      _trackerAr.integrerVinEnFlux(captureId, b);
      _etatAr = EtatSuiviAr(
        suiviValide: _etatAr.suiviValide,
        inliers: _etatAr.inliers,
        zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
        estStable: false,
        progressionStabilite: 0,
        nettete: _etatAr.nettete,
        ancres: _trackerAr.ancres,
        contoursDetectes: _trackerAr.derniersContours,
        nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
      );
    }

    // ── V13 Passe A : OCR local rapide (~25 ms) pour la voie OCR-First (~600 octets texte-only) ──
    var lignesOcrA = _dernieresLignesOcrAr;
    if (!kIsWeb &&
        (lignesOcrA.isEmpty ||
            DateTime.now().difference(_dernieresLignesOcrArLe).inMilliseconds >= 450) &&
        trameBase != null) {
      try {
        final trameOcrA = TrameCameraBrute(
          largeur: trameBase.largeur,
          hauteur: trameBase.hauteur,
          estBgra: trameBase.estBgra,
          rotationDegres: trameBase.rotationDegres,
          plan0: trameBase.plan0,
          bytesPerRow0: trameBase.bytesPerRow0,
          plan1: trameBase.plan1,
          bytesPerRow1: trameBase.bytesPerRow1,
          pixelStride1: trameBase.pixelStride1,
          plan2: trameBase.plan2,
          bytesPerRow2: trameBase.bytesPerRow2,
          pixelStride2: trameBase.pixelStride2,
          dimensionMax: 640,
          qualiteJpeg: 70,
        );
        final jpgA = await EncodeurTrameCamera.encoderJpegEnArrierePlan(trameOcrA);
        if (jpgA != null && jpgA.isNotEmpty) {
          final fusionA =
              await ref.read(detecteurBouteillesArServiceProvider).analyserTrameAr(jpgA);
          late final ({bool actif, List<ContourBouteilleDetecte> contours}) detA;
          late final List<LigneOcrAr> lues;
          if (fusionA != null) {
            detA = (actif: fusionA.detecteurActif, contours: fusionA.boites);
            lues = fusionA.lignes;
          } else {
            final resA = await Future.wait<dynamic>([
              ref.read(detecteurBouteillesArServiceProvider).detecterBouteillesAvecStatut(jpgA),
              ref.read(ocrArServiceProvider).reconnaitreTexte(jpgA),
            ]);
            detA = resA[0] as ({bool actif, List<ContourBouteilleDetecte> contours});
            lues = resA[1] as List<LigneOcrAr>;
          }
          if (detA.actif && mounted) {
            _trackerAr.injecterContoursNeuraux(detA.contours, DateTime.now());
          }
          if (lues.isNotEmpty) {
            lignesOcrA = lues;
            if (mounted) {
              _dernieresLignesOcrAr = lues;
              _dernieresLignesOcrArLe = DateTime.now();
            }
          }
        }
      } catch (_) {}
    }

    // ── V13 Passe B : Envoi OCR-First texte-only (~600 octets, ~0,5 s, zéro JPEG sur 4G faible) ──
    final colonnesBrutes = lignesOcrA.isEmpty
        ? const <ColonneOcrBouteille>[]
        : MoteurReconnaissanceLocaleAr.regrouperLignesParBouteille(lignesOcrA, _trackerAr.derniersContours);
    final colonnesCloud = MoteurReconnaissanceLocaleAr.preparerColonnesPourOcrCloud(
      colonnes: colonnesBrutes,
      ancresExistantes: _trackerAr.ancres,
    );
    var ocrTimeoutReseau = false;
    List<int> indicesNonResolus = const [];

    if (!kIsWeb && colonnesCloud.isNotEmpty) {
      final tailleApprox = colonnesCloud.fold<int>(64, (s, c) => s + c.colonne.texte.length + 52);
      _boiteNoire.noterScanIa(
        captureId: captureId,
        phase: 'envoi',
        voie: 'ocr_texte',
        bytesEnvoyes: tailleApprox,
        zoom: _zoomCourant,
      );
      try {
        final empreintesCols = <int, List<double>>{};
        if (trameBase != null) {
          for (final c in colonnesCloud) {
            final emp = EmpreinteEtiquette.extraireDepuisTrameCamera(trameBase, c.colonne.boite);
            if (emp != null && emp.length == EmpreinteEtiquette.dimension) {
              empreintesCols[c.index] = emp;
            }
          }
        }
        final repOcr = await ref.read(rayonScanServiceProvider).analyserZoneArParOcr(
              colonnes: colonnesCloud,
              languageCode: lang,
              empreintesVisuelles: empreintesCols,
            );
        if (!mounted) return;
        dernierMs = repOcr.dureeMs;
        if (repOcr.devise != null) {
          _deviseAr ??= repOcr.devise;
          _trackerAr.appliquerDeviseManquante(_deviseAr!);
        }
        for (final b in repOcr.bouteilles) {
          integrerVinRecu(b, repOcr.dureeMs);
        }
        indicesNonResolus = repOcr.indicesNonResolus;

        // Succès complet OCR-First : finalisation instantanée sans jamais uploader de photo !
        if (repOcr.bouteilles.isNotEmpty && indicesNonResolus.isEmpty) {
          _trackerAr.finaliserCaptureFlux(captureId, nbVinsRecus: vinsRecus.length);
          _prochainEssaiReseauAr = DateTime.fromMillisecondsSinceEpoch(0);
          if (trameBase != null) {
            unawaited(EncodeurTrameCamera.encoderJpegEnArrierePlan(trameBase).then((jpg) {
              if (jpg != null && jpg.isNotEmpty && mounted) {
                _dernierClicheAr = jpg;
                _bandeDernierClicheAr = null;
                unawaited(ref.read(rayonScanServiceProvider).uploaderEmpreintesArEnArrierePlan(
                      jpg,
                      bouteillesRecues,
                    ));
              }
            }).catchError((_) {}));
          }
          _boiteNoire.noterScanIa(
            captureId: captureId,
            phase: 'fin',
            voie: 'ocr_texte',
            dureeMs: repOcr.dureeMs,
            nbVins: vinsRecus.length,
            modele: repOcr.modele,
            nbDbHits: repOcr.nbDbHits,
            nbNonResolus: indicesNonResolus.length,
            vinsBruts: vinsRecus,
          );
          _etatAr = EtatSuiviAr(
            suiviValide: _etatAr.suiviValide,
            inliers: _etatAr.inliers,
            zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
            estStable: false,
            progressionStabilite: 0,
            nettete: _etatAr.nettete,
            ancres: _trackerAr.ancres,
            contoursDetectes: _trackerAr.derniersContours,
            nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
          );
          setState(() {
            _analyseZoneArEnCours = false;
            _reseauLentAr = repOcr.dureeMs >= 5500;
          });
          return;
        }
      } on LimiteIaAtteinte catch (e) {
        _trackerAr.annulerCaptureZone(captureId);
        _signalerQuotaArAtteint(e);
        AppLogger.warning('RAYON_AR', 'Quota IA atteint (OCR-First) : $e');
        return;
      } on TimeoutException {
        ocrTimeoutReseau = true;
      } catch (e) {
        AppLogger.info('RAYON_AR', 'Repli depuis OCR-First : $e');
      }
    }

    // ── V13 Passe C1 : Mini-Crop Collage chirurgical (~14–22 Ko) sur 1..3 bouteilles ambiguës ──
    if (indicesNonResolus.isNotEmpty && trameBase != null && !ocrTimeoutReseau) {
      final boitesAmbigues = <BoiteBouteille>[
        for (final idx in indicesNonResolus.take(3))
          if (colonnesCloud.any((c) => c.index == idx))
            colonnesCloud.firstWhere((c) => c.index == idx).colonne.boite,
      ];
      if (boitesAmbigues.isNotEmpty) {
        final collage = await EncodeurTrameCamera.encoderVignettesCollageEnArrierePlan(
          trameBase,
          boitesAmbigues,
        );
        if (collage != null && collage.jpeg.isNotEmpty && mounted) {
          _boiteNoire.noterScanIa(
            captureId: captureId,
            phase: 'envoi',
            voie: 'vision_collage',
            bytesEnvoyes: collage.jpeg.length,
            jpegEnvoye: collage.jpeg,
            zoom: _zoomCourant,
          );
          try {
            final completerC = Completer<void>();
            _fluxZoneArSub?.cancel();
            _fluxZoneArSub = ref
                .read(rayonScanServiceProvider)
                .analyserZoneArEnFlux(
                  rawBytes: collage.jpeg,
                  languageCode: lang,
                  dejaRedimensionne: true,
                )
                .listen(
              (evt) {
                if (!mounted) return;
                dernierMs = evt.dureeMs;
                if (evt.devise != null) {
                  _deviseAr ??= evt.devise;
                  _trackerAr.appliquerDeviseManquante(_deviseAr!);
                }
                if (evt.bouteille?.boite != null) {
                  final bx = evt.bouteille!.boite!;
                  final cx = (bx.xmin + bx.xmax) * 0.5;
                  final tranche = collage.tranches.firstWhere(
                    (tr) => cx >= tr.sx0 && cx <= tr.sx1,
                    orElse: () => collage.tranches.first,
                  );
                  final spanX = (tranche.sx1 - tranche.sx0).clamp(0.05, 1.0);
                  final ox = tranche.origine;
                  final reprojected = BoiteBouteille(
                    ymin: (ox.ymin + bx.ymin.clamp(0.0, 1.0) * (ox.ymax - ox.ymin)).clamp(0.0, 1.0),
                    xmin: (ox.xmin + ((bx.xmin - tranche.sx0) / spanX).clamp(0.0, 1.0) * (ox.xmax - ox.xmin)).clamp(0.0, 1.0),
                    ymax: (ox.ymin + bx.ymax.clamp(0.0, 1.0) * (ox.ymax - ox.ymin)).clamp(0.0, 1.0),
                    xmax: (ox.xmin + ((bx.xmax - tranche.sx0) / spanX).clamp(0.0, 1.0) * (ox.xmax - ox.xmin)).clamp(0.0, 1.0),
                  );
                  integrerVinRecu(evt.bouteille!.copyWith(boite: reprojected), evt.dureeMs);
                }
                if (evt.termine) {
                  _trackerAr.finaliserCaptureFlux(
                    captureId,
                    masques: evt.masques,
                    nbVinsRecus: vinsRecus.length,
                  );
                  _prochainEssaiReseauAr = DateTime.fromMillisecondsSinceEpoch(0);
                  _boiteNoire.noterScanIa(
                    captureId: captureId,
                    phase: 'fin',
                    voie: 'vision_collage',
                    dureeMs: evt.dureeMs,
                    nbVins: vinsRecus.length,
                    vinsBruts: vinsRecus,
                    masques: evt.masques,
                  );
                  _etatAr = EtatSuiviAr(
                    suiviValide: _etatAr.suiviValide,
                    inliers: _etatAr.inliers,
                    zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
                    estStable: false,
                    progressionStabilite: 0,
                    nettete: _etatAr.nettete,
                    ancres: _trackerAr.ancres,
                    contoursDetectes: _trackerAr.derniersContours,
                    nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
                  );
                  setState(() {
                    _analyseZoneArEnCours = false;
                    if (evt.dureeMs >= 5500) {
                      _reseauLentAr = true;
                    } else if (evt.dureeMs < 4500) {
                      _reseauLentAr = false;
                    }
                  });
                  if (!completerC.isCompleted) completerC.complete();
                }
              },
              onError: (Object err) {
                if (err is LimiteIaAtteinte) {
                  _trackerAr.annulerCaptureZone(captureId);
                  _signalerQuotaArAtteint(err);
                  AppLogger.warning('RAYON_AR', 'Quota IA atteint (collage) : $err');
                  if (!completerC.isCompleted) completerC.complete();
                  return;
                }
                _boiteNoire.noterScanIa(
                  captureId: captureId,
                  phase: 'erreur',
                  voie: 'vision_collage',
                  erreur: '$err',
                );
                if (!completerC.isCompleted) completerC.complete();
              },
              onDone: () {
                if (!completerC.isCompleted) completerC.complete();
              },
            );
            await completerC.future;
            if (_quotaArAtteint || (mounted && !_analyseZoneArEnCours)) return;
          } catch (_) {}
        }
      }
    }

    // Si OCR-First a déjà résolu au moins 1 vin (et le collage a échoué ou timeout), on termine proprement.
    if (bouteillesRecues.isNotEmpty) {
      _trackerAr.finaliserCaptureFlux(captureId, nbVinsRecus: vinsRecus.length);
      _prochainEssaiReseauAr = DateTime.fromMillisecondsSinceEpoch(0);
      if (trameBase != null) {
        unawaited(EncodeurTrameCamera.encoderJpegEnArrierePlan(trameBase).then((jpg) {
          if (jpg != null && jpg.isNotEmpty && mounted) {
            _dernierClicheAr = jpg;
            _bandeDernierClicheAr = null;
            unawaited(ref.read(rayonScanServiceProvider).uploaderEmpreintesArEnArrierePlan(
                  jpg,
                  bouteillesRecues,
                ));
          }
        }).catchError((_) {}));
      }
      _boiteNoire.noterScanIa(
        captureId: captureId,
        phase: 'fin',
        voie: 'ocr_texte',
        dureeMs: dernierMs,
        nbVins: vinsRecus.length,
        vinsBruts: vinsRecus,
      );
      _etatAr = EtatSuiviAr(
        suiviValide: _etatAr.suiviValide,
        inliers: _etatAr.inliers,
        zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
        estStable: false,
        progressionStabilite: 0,
        nettete: _etatAr.nettete,
        ancres: _trackerAr.ancres,
        contoursDetectes: _trackerAr.derniersContours,
        nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
      );
      if (mounted) {
        setState(() {
          _analyseZoneArEnCours = false;
          _reseauLentAr = ocrTimeoutReseau || dernierMs >= 5500;
        });
      }
      return;
    }

    if (ocrTimeoutReseau) {
      _trackerAr.annulerCaptureZone(captureId);
      _prochainEssaiReseauAr = DateTime.now().add(const Duration(seconds: 2));
      _boiteNoire.noterScanIa(captureId: captureId, phase: 'erreur', voie: 'ocr_texte', erreur: 'timeout');
      if (mounted) {
        setState(() {
          _analyseZoneArEnCours = false;
          _reseauLentAr = true;
        });
      }
      return;
    }

    // ── V13 Passe C2 : Repli complet Vision SSE (800/640 px, timeouts 9 s / 7 s / 16 s) ──
    Uint8List? bytes;
    var dejaRedimensionne = false;
    // Recadrage vertical intelligent autour des rangées détectées (+50 % netteté utile !)
    final bandeActive = DetecteurContoursBouteilles.calculerRecadrageVerticalActif(_trackerAr.derniersContours);
    final dimCible = _reseauLentAr
        ? EncodeurTrameCamera.dimensionMaxArReseauLent
        : EncodeurTrameCamera.dimensionMaxAr;
    final qualCible = _reseauLentAr
        ? EncodeurTrameCamera.qualiteJpegArReseauLent
        : EncodeurTrameCamera.qualiteJpegAr;
    final trame = (trameBase != null && bandeActive != null)
        ? TrameCameraBrute(
            largeur: trameBase.largeur,
            hauteur: trameBase.hauteur,
            estBgra: trameBase.estBgra,
            rotationDegres: trameBase.rotationDegres,
            plan0: trameBase.plan0,
            bytesPerRow0: trameBase.bytesPerRow0,
            plan1: trameBase.plan1,
            bytesPerRow1: trameBase.bytesPerRow1,
            pixelStride1: trameBase.pixelStride1,
            plan2: trameBase.plan2,
            bytesPerRow2: trameBase.bytesPerRow2,
            pixelStride2: trameBase.pixelStride2,
            dimensionMax: dimCible,
            qualiteJpeg: qualCible,
            cropY0: bandeActive.y0,
            cropY1: bandeActive.y1,
          )
        : (trameBase != null && _reseauLentAr
            ? TrameCameraBrute(
                largeur: trameBase.largeur,
                hauteur: trameBase.hauteur,
                estBgra: trameBase.estBgra,
                rotationDegres: trameBase.rotationDegres,
                plan0: trameBase.plan0,
                bytesPerRow0: trameBase.bytesPerRow0,
                plan1: trameBase.plan1,
                bytesPerRow1: trameBase.bytesPerRow1,
                pixelStride1: trameBase.pixelStride1,
                plan2: trameBase.plan2,
                bytesPerRow2: trameBase.bytesPerRow2,
                pixelStride2: trameBase.pixelStride2,
                dimensionMax: dimCible,
                qualiteJpeg: qualCible,
              )
            : trameBase);
    final bandeEnvoyee = (trameBase != null && bandeActive != null) ? bandeActive : null;

    // 1. Chemin ultra-fluide : encodage direct de la trame RAM dans un isolat (0 coupure flux vidéo).
    if (trame != null) {
      try {
        bytes = await EncodeurTrameCamera.encoderJpegEnArrierePlan(trame);
        if (bytes != null && bytes.isNotEmpty) {
          dejaRedimensionne = true;
          _dernierClicheAr = bytes;
          _bandeDernierClicheAr = bandeEnvoyee;
        }
      } catch (e) {
        AppLogger.info('RAYON_AR', 'Encodage direct trame ignoré, repli takePicture : $e');
      }
    }

    // 2. Repli propre vers takePicture() uniquement si aucune trame RAM n'est disponible.
    if (bytes == null || bytes.isEmpty) {
      if (mounted) setState(() => _captureEnCours = true);
      try {
        await _arreterFluxAnalyse();
        final file = await ctrl.takePicture();
        bytes = await file.readAsBytes();
        _dernierClicheAr = bytes;
        _bandeDernierClicheAr = null;
      } catch (e) {
        _trackerAr.annulerCaptureZone(captureId);
        if (mounted) {
          setState(() {
            _captureEnCours = false;
            _analyseZoneArEnCours = false;
          });
        }
        if (_mode == ModeCaptureRayon.loupeAr) await _lancerFluxOptiqueAr();
        return;
      }
      if (mounted) setState(() => _captureEnCours = false);
      if (_mode == ModeCaptureRayon.loupeAr) await _lancerFluxOptiqueAr();
    }

    _boiteNoire.noterScanIa(
      captureId: captureId,
      phase: 'envoi',
      voie: 'vision_sse',
      bytesEnvoyes: bytes.length,
      jpegEnvoye: bytes,
      bande: bandeEnvoyee,
      zoom: _zoomCourant,
    );

    // V11 : OCR natif lancé en parallèle de Gemini (~25 ms vs ~1 500 ms) comme garde-fou anti-hallucination.
    var lignesOcrCapture = _dernieresLignesOcrAr;
    final ocrCaptureFuture = ref.read(ocrArServiceProvider).reconnaitreTexte(bytes).then((ls) {
      final mappees = bandeEnvoyee == null
          ? ls
          : [for (final l in ls) l.remapperDepuisBande(bandeEnvoyee)];
      if (mappees.isNotEmpty) {
        lignesOcrCapture = mappees;
        if (mounted) _dernieresLignesOcrAr = mappees;
      }
      return mappees;
    }).catchError((_) => _dernieresLignesOcrAr);

    try {
      final stream = ref.read(rayonScanServiceProvider).analyserZoneArEnFlux(
            rawBytes: bytes,
            languageCode: lang,
            dejaRedimensionne: dejaRedimensionne,
            bandeVerticale: bandeEnvoyee,
          );
      final completer = Completer<void>();
      var chaineEvt = Future<void>.value();
      _fluxZoneArSub?.cancel();
      _fluxZoneArSub = stream.listen(
        (evt) {
          chaineEvt = chaineEvt.then((_) async {
            if (!mounted) return;
            dernierMs = evt.dureeMs;
            if (evt.devise != null) {
              _deviseAr ??= evt.devise;
              _trackerAr.appliquerDeviseManquante(_deviseAr!);
            }
            if (evt.bouteille != null) {
              // Attend la fin de l'OCR local (déjà terminé en ~25 ms en conditions réelles) sans bloquer.
              try {
                await ocrCaptureFuture.timeout(const Duration(milliseconds: 200));
              } catch (_) {}
              if (!mounted) return;
              final contexteCave = ref.read(cellarContextProvider).valueOrNull ?? const ContexteDeCave();
              final cacheLocal = ref.read(cacheCollectifRayonProvider);
              final verifiee = MoteurReconnaissanceLocaleAr.corrigerHallucinationIa(
                evt.bouteille!,
                lignesOcrCapture,
                contexteCave: contexteCave,
                entreesCache: cacheLocal.entreesFiables,
              );
              final enrichieCache = cacheLocal.enrichirLocalementParCle(verifiee);
              final enrichies = _enrichirLocalement([enrichieCache], devise: _deviseAr);
              if (enrichies.isNotEmpty) {
                final b = enrichies.first;
                if (b.envie != null) {
                  // Vibration marquée dès qu'on croise un vin de sa Liste d'envies en magasin !
                  HapticFeedback.heavyImpact();
                } else if (vinsRecus.isEmpty) {
                  HapticFeedback.lightImpact();
                }
                bouteillesRecues.add(b);
                vinsRecus.add({
                  'n': b.vin.name,
                  if (b.vin.producer.isNotEmpty) 'p': b.vin.producer,
                  if (b.vin.wineType.isNotEmpty) 'ty': b.vin.wineType,
                  if (b.vin.vintage != null) 'm': b.vin.vintage,
                  if (b.vin.bottlePrice != null) 'pr': b.vin.bottlePrice,
                  if ((b.vin.devise ?? '').isNotEmpty) 'cu': b.vin.devise,
                  'ms': evt.dureeMs,
                  if (b.boite != null) 'bb': [b.boite!.ymin, b.boite!.xmin, b.boite!.ymax, b.boite!.xmax],
                });
                _boiteNoire.noterVinFlux(captureId: captureId, bouteille: b, dureeMs: evt.dureeMs);
                _trackerAr.integrerVinEnFlux(captureId, b);
                _etatAr = EtatSuiviAr(
                  suiviValide: _etatAr.suiviValide,
                  inliers: _etatAr.inliers,
                  zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
                  estStable: false,
                  progressionStabilite: 0,
                  nettete: _etatAr.nettete,
                  ancres: _trackerAr.ancres,
                  contoursDetectes: _trackerAr.derniersContours,
                  nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
                );
              }
            }
            if (evt.enrichissementCollectif != null && evt.enrichissementCollectif!.isNotEmpty) {
              _trackerAr.appliquerEnrichissementCollectif(evt.enrichissementCollectif!);
              _etatAr = EtatSuiviAr(
                suiviValide: _etatAr.suiviValide,
                inliers: _etatAr.inliers,
                zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
                estStable: _etatAr.estStable,
                progressionStabilite: _etatAr.progressionStabilite,
                nettete: _etatAr.nettete,
                ancres: _trackerAr.ancres,
                contoursDetectes: _trackerAr.derniersContours,
                nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
              );
            }
            if (evt.termine) {
              _trackerAr.finaliserCaptureFlux(
                captureId,
                masques: evt.masques,
                nbVinsRecus: vinsRecus.length,
              );
              _prochainEssaiReseauAr = DateTime.fromMillisecondsSinceEpoch(0);
              if (bouteillesRecues.isNotEmpty && bytes != null && bytes.isNotEmpty) {
                unawaited(ref.read(rayonScanServiceProvider).uploaderEmpreintesArEnArrierePlan(
                      bytes,
                      bouteillesRecues,
                      bandeVerticale: bandeEnvoyee,
                    ));
              }
              _boiteNoire.noterScanIa(
                captureId: captureId,
                phase: 'fin',
                voie: 'vision_sse',
                dureeMs: evt.dureeMs,
                nbVins: vinsRecus.length,
                vinsBruts: vinsRecus,
                masques: evt.masques,
              );
              _etatAr = EtatSuiviAr(
                suiviValide: _etatAr.suiviValide,
                inliers: _etatAr.inliers,
                zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
                estStable: false,
                progressionStabilite: 0,
                nettete: _etatAr.nettete,
                ancres: _trackerAr.ancres,
                contoursDetectes: _trackerAr.derniersContours,
                nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
              );
              setState(() {
                _analyseZoneArEnCours = false;
                if (evt.dureeMs >= 5500) {
                  _reseauLentAr = true;
                } else if (evt.dureeMs < 4500) {
                  _reseauLentAr = false;
                }
              });
              if (!completer.isCompleted) completer.complete();
            }
          });
        },
        onError: (Object err) {
          _trackerAr.annulerCaptureZone(captureId);
          _boiteNoire.noterScanIa(captureId: captureId, phase: 'erreur', dureeMs: dernierMs, erreur: '$err');
          if (err is LimiteIaAtteinte) {
            _signalerQuotaArAtteint(err);
            AppLogger.warning('RAYON_AR', 'Quota IA atteint (vision SSE) : $err');
            if (!completer.isCompleted) completer.complete();
            return;
          }
          _prochainEssaiReseauAr = DateTime.now().add(const Duration(seconds: 2));
          if (mounted) {
            setState(() {
              _analyseZoneArEnCours = false;
              _reseauLentAr = true;
            });
          }
          AppLogger.warning('RAYON_AR', 'Lecture zone AR échouée : $err');
          if (!completer.isCompleted) completer.complete();
        },
        onDone: () {
          if (_analyseZoneArEnCours && mounted) {
            _trackerAr.finaliserCaptureFlux(captureId, nbVinsRecus: vinsRecus.length);
            _etatAr = EtatSuiviAr(
              suiviValide: _etatAr.suiviValide,
              inliers: _etatAr.inliers,
              zoneCouranteCouverte: _trackerAr.zoneCentraleDejaCouverte(),
              estStable: false,
              progressionStabilite: 0,
              nettete: _etatAr.nettete,
              ancres: _trackerAr.ancres,
            );
            setState(() => _analyseZoneArEnCours = false);
          }
          if (!completer.isCompleted) completer.complete();
        },
      );
      await completer.future;
    } catch (e) {
      _trackerAr.annulerCaptureZone(captureId);
      if (e is LimiteIaAtteinte) {
        _signalerQuotaArAtteint(e);
        AppLogger.warning('RAYON_AR', 'Quota IA atteint (vision SSE) : $e');
        return;
      }
      _prochainEssaiReseauAr = DateTime.now().add(const Duration(seconds: 2));
      if (mounted) {
        setState(() {
          _analyseZoneArEnCours = false;
          _reseauLentAr = true;
        });
      }
      AppLogger.warning('RAYON_AR', 'Lecture zone AR échouée : $e');
    }
  }

  TasteProfile? _palaisCourant() {
    final profils = ref.read(tasteProfilesListProvider).valueOrNull;
    if (profils == null || profils.isEmpty) return null;
    return profils.firstWhere((p) => p.isPrimary, orElse: () => profils.first);
  }

  Future<void> _choisirPlatAr() async {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final res = await FeuilleChoixPlatRayon.ouvrir(context, platInitial: _plat, isFr: isFr);
    if (!mounted || res == null) return;
    setState(() {
      _plat = res.isEmpty ? null : res;
      // Ré-enrichit instantanément toutes les ancres déjà détectées avec le nouveau plat (0 ms, 0 €)
      // tout en préservant leurs templates 15×19 et leur statut cache !
      final reEnrichies = _enrichirLocalement([for (final a in _trackerAr.ancres) a.bouteille], devise: _deviseAr);
      final parId = {for (final b in reEnrichies) b.vin.id: b};
      _trackerAr.remplacerBouteilles(parId);
      _etatAr = EtatSuiviAr(
        suiviValide: _etatAr.suiviValide,
        inliers: _etatAr.inliers,
        zoneCouranteCouverte: _etatAr.zoneCouranteCouverte,
        estStable: _etatAr.estStable,
        progressionStabilite: _etatAr.progressionStabilite,
        nettete: _etatAr.nettete,
        ancres: _trackerAr.ancres,
        contoursDetectes: _trackerAr.derniersContours,
        nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
      );
    });
  }

  Future<void> _ouvrirMeubleVirtuelAr() async {
    if (_etatAr.ancres.isEmpty && _trackerAr.masques.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Visez le rayon quelques instants pour construire le meuble virtuel.',
            'Aim at the shelf briefly to build your virtual shelf.'))),
      );
      return;
    }
    await MeubleVirtuelRayonSheet.ouvrir(
      context,
      ancres: _etatAr.ancres,
      masques: _trackerAr.masques,
      platActif: _plat,
      budgetMax: _budgetMax,
      devise: _deviseAr,
      onChangerBudget: (b) => setState(() => _budgetMax = b),
      domainesIndependantsSeulement: _domainesIndependantsAr,
      onChangerDomainesIndependants: (v) => setState(() => _domainesIndependantsAr = v),
      panierCount: ref.read(panierRayonProvider.notifier).totalBouteilles,
      onOuvrirPanier: () => PanierRayonSheet.montrer(context),
      onOuvrirFiche: (b) => FicheBouteilleRayonSheet.montrer(
        context,
        bouteille: _bouteillePourApercuAr(b),
        photo: _photoArCourante(),
        platActif: _plat,
        onCorriger: (corrigee) {
          _trackerAr.remplacerBouteilleAncre(b.vin.id, corrigee);
          _etatAr = _etatAr.copierAvecAncres(List.unmodifiable(_trackerAr.ancres));
          _etatArNotifier.value = _etatAr;
          if (mounted) setState(() {});
        },
      ),
      onCompleterManquantes: () {
        if (!_analyseZoneArEnCours && !_trackerAr.plafondAtteint) {
          unawaited(_capturerEtAnalyserZoneAr());
        }
      },
      onChoisirPlat: () => unawaited(_choisirPlatAr()),
    );
  }

  List<TasteProfile> _candidatsConvivesAr() {
    final profils = ref.read(tasteProfilesListProvider).valueOrNull;
    final palais = (profils != null && profils.isNotEmpty)
        ? profils.firstWhere((p) => p.isPrimary, orElse: () => profils.first)
        : null;
    List<TasteProfile> amisPalais = const [];
    try {
      amisPalais = ref.read(palaisDesAmisProvider).valueOrNull ?? const <TasteProfile>[];
    } catch (_) {}
    return [
      for (final p in (profils ?? const <TasteProfile>[]))
        if (palais == null || p.id != palais.id) p,
      for (final a in amisPalais)
        if ((palais == null || a.id != palais.id) &&
            !(profils ?? const <TasteProfile>[]).any((p) => p.id == a.id))
          a,
    ];
  }

  List<TasteProfile> _convivesActifsAr() {
    if (_idsConvivesAr.isEmpty) return const [];
    return [
      for (final c in _candidatsConvivesAr())
        if (_idsConvivesAr.contains(c.id)) c,
    ];
  }

  Future<void> _choisirConvivesAr() async {
    final candidats = _candidatsConvivesAr();
    final selection = Set<String>.from(_idsConvivesAr);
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
                          key: Key('ar_convive_chip_${p.id}'),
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
                      key: const Key('ar_convives_appliquer'),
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
      _idsConvivesAr
        ..clear()
        ..addAll(res);
    });
    if (_trackerAr.ancres.isNotEmpty) {
      final reEnrichies = _enrichirLocalement([for (final a in _trackerAr.ancres) a.bouteille], devise: _deviseAr);
      final parId = {for (final b in reEnrichies) b.vin.id: b};
      _trackerAr.remplacerBouteilles(parId);
      _etatAr = EtatSuiviAr(
        suiviValide: _etatAr.suiviValide,
        inliers: _etatAr.inliers,
        zoneCouranteCouverte: _etatAr.zoneCouranteCouverte,
        estStable: _etatAr.estStable,
        progressionStabilite: _etatAr.progressionStabilite,
        nettete: _etatAr.nettete,
        ancres: _trackerAr.ancres,
        contoursDetectes: _trackerAr.derniersContours,
        nbBouteillesNonAncrees: _trackerAr.nbBouteillesNonAncrees,
      );
    }
  }

  List<BouteilleEnRayon> _enrichirLocalement(List<BouteilleEnRayon> brutes, {String? devise}) {
    final profils = ref.read(tasteProfilesListProvider).valueOrNull;
    final palais = (profils != null && profils.isNotEmpty)
        ? profils.firstWhere((p) => p.isPrimary, orElse: () => profils.first)
        : null;
    final modeleV3 = ref.read(modelePalaisV3Provider);
    final contexteCave = ref.read(cellarContextProvider).valueOrNull ?? const ContexteDeCave();
    final envies = ref.read(enviesProvider).valueOrNull ?? const <EnvieVin>[];
    final isFr = mounted ? Localizations.localeOf(context).languageCode == 'fr' : true;

    final fauxRayon = RayonScanne(
      id: 'ar_live',
      scanneLe: DateTime.now(),
      devise: devise,
      photos: const [],
      bouteilles: brutes,
    );
    return EnrichisseurRayon.enrichir(
      fauxRayon,
      palais: palais,
      modeleV3: modeleV3,
      convives: _convivesActifsAr(),
      contexteCave: contexteCave,
      envies: envies,
      plat: _plat,
      isFr: isFr,
    ).bouteilles;
  }

  /// « Figer l'écran » : bascule vers `RayonAugmenteScreen` avec l'image figée plein cadre
  /// synchronisée à l'instant T et toutes les ancres visibles pour baisser le bras et lire tranquillement.
  Future<void> _figerEcranAr() async {
    final ancresVisibles = _trackerAr.ancres.where((a) => a.estVisible).toList();
    if (ancresVisibles.isEmpty && _dernierClicheAr == null && _derniereTrameAr == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Stabilisez 0,4 s sur le rayon avant de figer.', 'Hold steady 0.4s before freezing.'))),
      );
      return;
    }
    final trameCourante = _derniereTrameAr;
    await _arreterLoupeAr();

    Uint8List? photoFigee;
    ({double y0, double y1})? bandeFigee;
    if (trameCourante != null) {
      try {
        photoFigee = await EncodeurTrameCamera.encoderJpegEnArrierePlan(
          TrameCameraBrute(
            largeur: trameCourante.largeur,
            hauteur: trameCourante.hauteur,
            estBgra: trameCourante.estBgra,
            rotationDegres: trameCourante.rotationDegres,
            plan0: trameCourante.plan0,
            bytesPerRow0: trameCourante.bytesPerRow0,
            plan1: trameCourante.plan1,
            bytesPerRow1: trameCourante.bytesPerRow1,
            pixelStride1: trameCourante.pixelStride1,
            plan2: trameCourante.plan2,
            bytesPerRow2: trameCourante.bytesPerRow2,
            pixelStride2: trameCourante.pixelStride2,
            dimensionMax: 1080,
            qualiteJpeg: 82,
          ),
        );
      } catch (_) {}
    }
    if (photoFigee == null || photoFigee.isEmpty) {
      photoFigee = _dernierClicheAr;
      bandeFigee = _bandeDernierClicheAr;
    }

    final rayonId = const Uuid().v4();
    final photos = <PhotoDuRayon>[];
    if (photoFigee != null && photoFigee.isNotEmpty) {
      final cle = 'mem://$rayonId/0';
      RayonScanService.enregistrerApercuMemoire(cle, photoFigee);
      final chemin = await RayonsRecentsStore.enregistrerApercuPhoto(rayonId, 0, photoFigee);
      photos.add(PhotoDuRayon(index: 0, cheminLocal: chemin.isNotEmpty ? chemin : cle, largeur: 1080, hauteur: 1440));
    }
    final bouteilles = [
      for (final a in (ancresVisibles.isNotEmpty ? ancresVisibles : _trackerAr.ancres))
        _remapperBoitePourBande(
          a.bouteille.copyWith(photoIndex: 0, boite: a.boiteBornee),
          bandeFigee,
        ),
    ];
    final rayon = RayonScanne(
      id: rayonId,
      scanneLe: DateTime.now(),
      devise: _deviseAr,
      photos: photos,
      bouteilles: bouteilles,
      platInitial: _plat,
      budgetMaxInitial: _budgetMax,
    );
    if (!mounted) return;
    context.pushReplacement('/scan/rayon/result', extra: rayon);
  }

  BouteilleEnRayon _bouteillePourApercuAr(BouteilleEnRayon b) =>
      _remapperBoitePourBande(b, _bandeDernierClicheAr);

  static BouteilleEnRayon _remapperBoitePourBande(
    BouteilleEnRayon b,
    ({double y0, double y1})? bande,
  ) {
    final bx = b.boite;
    if (bande == null || bx == null) return b;
    final span = bande.y1 - bande.y0;
    if (span <= 0.1) return b;
    final ly0 = ((bx.ymin - bande.y0) / span).clamp(0.0, 0.96).toDouble();
    final ly1 = ((bx.ymax - bande.y0) / span).clamp(ly0 + 0.04, 1.0).toDouble();
    return b.copyWith(boite: BoiteBouteille(ymin: ly0, xmin: bx.xmin, ymax: ly1, xmax: bx.xmax));
  }

  List<AncreBouteilleAr> _ancresFiltreesAr(List<AncreBouteilleAr> toutes) {
    final selId = _selectionAr?.bouteille.vin.id;
    final budgetFiltre = [
      for (final a in toutes)
        if (a.bouteille.vin.id == selId ||
            ((!_domainesIndependantsAr || !a.bouteille.estMarqueDistributeur) &&
                (_budgetMax == null ||
                    a.bouteille.vin.bottlePrice == null ||
                    a.bouteille.vin.bottlePrice! <= _budgetMax!)))
          a,
    ];
    return switch (_filtreAr) {
      FiltreLoupeAr.tout => budgetFiltre,
      FiltreLoupeAr.promos => [for (final a in budgetFiltre) if (a.bouteille.aUnePromo || a.bouteille.vin.isDeal) a],
      FiltreLoupeAr.envies => [for (final a in budgetFiltre) if (a.bouteille.envie != null) a],
      FiltreLoupeAr.top => ([...budgetFiltre]
            ..sort((a, b) => EnrichisseurRayon.scoreComposite(b.bouteille, platActif: (_plat ?? '').isNotEmpty)
                .compareTo(EnrichisseurRayon.scoreComposite(a.bouteille, platActif: (_plat ?? '').isNotEmpty))))
          .take(5)
          .toList(),
    };
  }

  void _cyclerBudgetAr() {
    HapticFeedback.selectionClick();
    const paliers = <double?>[null, 10.0, 15.0, 20.0, 30.0, 50.0];
    final idx = paliers.indexWhere((p) => p == _budgetMax);
    setState(() => _budgetMax = paliers[(idx + 1) % paliers.length]);
  }

  Future<void> _ouvrirDuelAr(AncreBouteilleAr gauche, AncreBouteilleAr droite) async {
    final photo = _photoArCourante();
    final choisie = await DuelRayonSheet.montrer(
      context,
      gauche: _bouteillePourApercuAr(gauche.bouteille),
      droite: _bouteillePourApercuAr(droite.bouteille),
      photoGauche: photo,
      photoDroite: photo,
      platActif: _plat,
    );
    if (!mounted) return;
    setState(() => _duelGaucheAr = null);
    if (choisie != null) {
      await FicheBouteilleRayonSheet.montrer(
        context,
        bouteille: choisie,
        photo: photo,
        platActif: _plat,
      );
    }
  }

  void _gererSelectionAr(AncreBouteilleAr ancre) {
    final g = _duelGaucheAr;
    if (g != null && ancre.bouteille.vin.id != g.bouteille.vin.id) {
      unawaited(_ouvrirDuelAr(g, ancre));
      return;
    }
    setState(() => _selectionAr = ancre);
  }

  void _lancerDuelDepuisSelectionAr() {
    final sel = _selectionAr;
    if (sel == null) return;
    final autres = [for (final a in _trackerAr.ancres) if (a.bouteille.vin.id != sel.bouteille.vin.id) a];
    if (autres.isEmpty) return;
    if (autres.length == 1) {
      setState(() => _selectionAr = null);
      unawaited(_ouvrirDuelAr(sel, autres.first));
      return;
    }
    setState(() {
      _duelGaucheAr = sel;
      _selectionAr = null;
    });
  }

  void _duelContreTopAr() {
    final g = _duelGaucheAr;
    if (g == null) return;
    final aUnPlat = (_plat ?? '').isNotEmpty;
    final autres = [for (final a in _trackerAr.ancres) if (a.bouteille.vin.id != g.bouteille.vin.id) a]
      ..sort((a, b) => EnrichisseurRayon.scoreComposite(b.bouteille, platActif: aUnPlat)
          .compareTo(EnrichisseurRayon.scoreComposite(a.bouteille, platActif: aUnPlat)));
    if (autres.isEmpty) return;
    unawaited(_ouvrirDuelAr(g, autres.first));
  }

  PhotoDuRayon? _photoArCourante() {
    final bytes = _dernierClicheAr;
    if (bytes == null) return null;
    const cle = 'mem://ar_live/latest';
    RayonScanService.enregistrerApercuMemoire(cle, bytes);
    return const PhotoDuRayon(index: 0, cheminLocal: cle, largeur: 1080, hauteur: 1440);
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
    if (maintenant.difference(_derniereTrameAnalysee).inMilliseconds < 190) return;
    _derniereTrameAnalysee = maintenant;

    final plan0 = image.planes.first;
    final estBgra = image.format.group == ImageFormatGroup.bgra8888;
    final sensorRot = _controller?.description.sensorOrientation ?? 0;
    final rot = (!estBgra && image.width > image.height) ? sensorRot : 0;
    final grille = DetecteurBalayageRayon.echantillonnerPlanY(
      plan0.bytes,
      largeur: image.width,
      hauteur: image.height,
      bytesPerRow: plan0.bytesPerRow,
      pixelStride: estBgra ? 4 : (plan0.bytesPerPixel ?? 1),
      offsetCanal: estBgra ? 1 : 0,
      rotationDegres: rot,
    );

    final decision = _detecteur.analyserTrame(grille, maintenant);
    final prog = (decision.deplacementCumule / DetecteurBalayageRayon.seuilDeplacementMin).clamp(0.0, 1.0);
    if (mounted && (decision.vitesse != _vitesse || (prog - _progressionSectionBalayage).abs() >= 0.05)) {
      setState(() {
        _vitesse = decision.vitesse;
        _progressionSectionBalayage = prog;
      });
    }
    if (decision.declencherCapture) {
      final trame = _copierTrameCamera(image, dimensionMax: 1440, qualiteJpeg: 82);
      unawaited(_capturerSectionBalayage(trameInstant: trame));
    }
  }

  Future<void> _capturerSectionBalayage({TrameCameraBrute? trameInstant}) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _captureEnCours || !_balayageActif) return;
    if (_photos.length >= _maxSectionsBalayage) {
      await _arreterBalayage(lancerAnalyse: true);
      return;
    }
    setState(() => _captureEnCours = true);
    try {
      Uint8List? bytes;
      String? chemin;
      if (trameInstant != null) {
        // Chemin rapide sans coupure vidéo : encode directement la trame RAM en isolat.
        try {
          bytes = await EncodeurTrameCamera.encoderJpegEnArrierePlan(trameInstant);
        } catch (e) {
          AppLogger.info('RAYON_SCAN', 'Encodage direct balayage ignoré, repli takePicture : $e');
        }
      }
      var fluxArrete = false;
      if (bytes == null || bytes.isEmpty) {
        await _arreterFluxAnalyse();
        fluxArrete = true;
        final file = await ctrl.takePicture();
        bytes = await file.readAsBytes();
        chemin = file.path;
      }
      _detecteur.marquerCaptureEffectuee(DateTime.now());
      HapticFeedback.mediumImpact();
      _declencherFlashVisuel();
      if (!mounted) return;
      setState(() {
        _photos.add((chemin: chemin, octets: bytes!));
        _progressionSectionBalayage = 0.0;
      });
      if (_photos.length >= _maxSectionsBalayage) {
        HapticFeedback.heavyImpact();
        await _arreterBalayage(lancerAnalyse: true);
      } else if (_balayageActif && fluxArrete) {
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
        HapticFeedback.lightImpact();
        _declencherFlashVisuel();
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

    final service = ref.read(rayonScanServiceProvider);
    final contexteCave = ref.read(cellarContextProvider).valueOrNull ?? const ContexteDeCave();
    final fluxSource = service.analyserPhotosEnFlux(
      sources: [for (final p in _photos) SourcePhotoRayon(chemin: p.chemin, octets: p.octets)],
      languageCode: lang,
      platInitial: _plat,
      budgetMaxInitial: _budgetMax,
      estBalayage: enBalayage,
      contexteCave: contexteCave,
    );

    // Contrôleur mono-abonné : met en tampon tout événement SSE (y compris `fin`) qui arriverait
    // pendant les quelques millisecondes de transition vers `RayonAugmenteScreen` -> zéro perte.
    final relai = StreamController<EvenementFluxRayon>();
    final premierPret = Completer<EvenementFluxRayon?>();
    var dejaNavigue = false;
    EvenementFluxRayon? dernier;

    late final StreamSubscription<EvenementFluxRayon> sub;
    relai.onCancel = () => sub.cancel();
    sub = fluxSource.listen(
      (evt) {
        dernier = evt;
        if (!dejaNavigue) {
          if (evt.rayonPartiel.bouteilles.isNotEmpty || evt.termine) {
            dejaNavigue = true;
            if (!premierPret.isCompleted) premierPret.complete(evt);
          } else if (mounted && evt.etape != null) {
            setState(() => _etapeAnalyse = evt.etape!);
          }
        } else if (!relai.isClosed) {
          relai.add(evt);
        }
      },
      onError: (Object err, StackTrace st) {
        if (!premierPret.isCompleted) {
          premierPret.completeError(err, st);
        } else if (!relai.isClosed) {
          relai.addError(err, st);
        }
        if (!relai.isClosed) unawaited(relai.close());
      },
      onDone: () {
        if (!premierPret.isCompleted) premierPret.complete(dernier);
        if (!relai.isClosed) unawaited(relai.close());
      },
    );

    try {
      final premier = await premierPret.future;
      if (!mounted) {
        await sub.cancel();
        if (!relai.isClosed) await relai.close();
        return;
      }
      if (premier == null || (premier.termine && premier.rayonPartiel.bouteilles.isEmpty)) {
        await sub.cancel();
        if (!relai.isClosed) await relai.close();
        if (!mounted) return;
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
      if (premier.termine) {
        await sub.cancel();
        if (!relai.isClosed) await relai.close();
        if (_lotFileAttenteEnCoursId != null) {
          unawaited(ref.read(fileAttentePhotosRayonProvider.notifier).retirer(_lotFileAttenteEnCoursId!));
          _lotFileAttenteEnCoursId = null;
        }
        if (!mounted) return;
        context.pushReplacement(
          '/scan/rayon/result',
          extra: premier.horsLigne
              ? (rayon: premier.rayonPartiel, flux: null, horsLigne: true)
              : premier.rayonPartiel,
        );
      } else {
        if (_lotFileAttenteEnCoursId != null) {
          unawaited(ref.read(fileAttentePhotosRayonProvider.notifier).retirer(_lotFileAttenteEnCoursId!));
          _lotFileAttenteEnCoursId = null;
        }
        context.pushReplacement(
          '/scan/rayon/result',
          extra: (rayon: premier.rayonPartiel, flux: relai.stream),
        );
      }
    } catch (e) {
      await sub.cancel();
      if (!relai.isClosed) await relai.close();
      final msg = messageDErreur(e);
      final estReseau = estUneCoupureReseau(e) ||
          (e is ErreurDite &&
              (msg.toLowerCase().contains('connexion') || msg.toLowerCase().contains('connection')));
      if (estReseau && !kIsWeb && _lotFileAttenteEnCoursId == null) {
        await ref.read(fileAttentePhotosRayonProvider.notifier).ajouter(
              photos: _photos,
              platInitial: _plat,
              budgetMaxInitial: _budgetMax,
              estBalayage: enBalayage,
            );
      }
      _lotFileAttenteEnCoursId = null;
      if (!mounted) return;
      setState(() => _analyseEnCours = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            estReseau && !kIsWeb
                ? tr(
                    'Réseau indisponible : photo(s) sauvegardée(s) localement. Analysez dès que le réseau revient.',
                    'Offline: photo(s) saved locally. Analyze when connection returns.',
                  )
                : msg,
          ),
        ),
      );
    }
  }

  Future<void> _scannerCodeBarresEan() async {
    final res = await ScannerEanRayonSheet.ouvrir(context);
    if (!mounted || res?.bouteille == null) return;
    final enrichies = _enrichirLocalement([res!.bouteille!], devise: res.bouteille!.vin.devise);
    if (!mounted || enrichies.isEmpty) return;
    await FicheBouteilleRayonSheet.montrer(
      context,
      bouteille: enrichies.first,
      platActif: _plat,
    );
  }

  Future<void> _editerRepasEtBudget() async {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final res = await showModalBottomSheet<({String? plat, double? budget})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FeuilleRepasBudgetRayon(
        platInitial: _plat,
        budgetInitial: _budgetMax,
        isFr: isFr,
      ),
    );
    if (!mounted || res == null) return;
    setState(() {
      _plat = res.plat;
      _budgetMax = res.budget;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_analyseEnCours) {
      return _EcranAnalyseLaser(
        photoApercu: _photos.isNotEmpty ? _photos.first.octets : null,
        etape: _etapeAnalyse,
        nbPhotos: _photos.length,
      );
    }

    final recents = ref.watch(rayonsRecentsProvider).valueOrNull ?? const <RayonScanne>[];
    final enBalayage = _mode == ModeCaptureRayon.balayage;
    final enLoupeAr = _mode == ModeCaptureRayon.loupeAr;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (_cameraPrete && _controller != null)
            Positioned.fill(
              child: LayoutBuilder(
                builder: (_, c) => GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapUp: (d) => _faireMiseAuPoint(d, Size(c.maxWidth, c.maxHeight)),
                  onScaleStart: _debutPinchZoom,
                  onScaleUpdate: _majPinchZoom,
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
            )
          else
            Positioned.fill(
              child: _fondSansCamera(recents),
            ),

          // Réticule doré furtif lors d'un tap-to-focus
          if (_pointFocus case final pt?)
            Positioned(
              left: pt.dx - 28,
              top: pt.dy - 28,
              child: IgnorePointer(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: _or, width: 2.0),
                  ),
                ),
              ),
            ),

          // Flash doré très bref au déclenchement (Photo & Balayage)
          if (_flashCapture)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(color: _or.withValues(alpha: 0.22)),
              ),
            ),

          // Contrôles pro discrets sur le bord droit (Zoom optique 1×/1.5×/2× + Torche)
          if (_cameraPrete && _controller != null)
            Positioned(
              right: 12,
              top: MediaQuery.paddingOf(context).top + (enLoupeAr ? 132 : 118),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _boutonCameraPro(
                    cle: const Key('rayon_zoom'),
                    onTap: _cyclerZoom,
                    child: Text(
                      '${_zoomCourant == _zoomCourant.roundToDouble() ? _zoomCourant.round() : _zoomCourant.toStringAsFixed(1)}×',
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _boutonCameraPro(
                    cle: const Key('rayon_torche'),
                    actif: _torcheActive,
                    onTap: _basculerTorche,
                    child: Icon(
                      _torcheActive ? Icons.flashlight_on_rounded : Icons.flashlight_off_outlined,
                      size: 18,
                      color: _torcheActive ? Colors.black : Colors.white,
                    ),
                  ),
                ],
              ),
            ),

          if (_cameraPrete && !enLoupeAr)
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

          // Couche AR complète isolée via ValueNotifier (50 Hz gyro / 15 Hz optique sans rebuild global !)
          if (enLoupeAr)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onScaleStart: _debutPinchZoom,
                onScaleUpdate: _majPinchZoom,
                child: ValueListenableBuilder<EtatSuiviAr>(
                  valueListenable: _etatArNotifier,
                  builder: (context, etatAr, _) => LoupeArRayonOverlay(
                    etat: etatAr,
                    ancresFiltrees: _ancresFiltreesAr(etatAr.ancres),
                    nbMasques: _trackerAr.masques.length,
                    ratioPreview: _ratioPreviewAr(),
                    analyseEnCours: _analyseZoneArEnCours,
                    plafondAtteint: _trackerAr.plafondAtteint,
                    reseauLent: _reseauLentAr,
                    memoireLocaleActive:
                        DateTime.now().difference(_dernierHitLocalArLe).inSeconds < 15,
                    modeHalo: _modeHaloAr,
                    zonesAnalysees: _trackerAr.zonesAnalysees,
                    filtre: _filtreAr,
                    selection: _selectionAr,
                    palais: _palaisCourant(),
                    platActif: _plat,
                    budgetMax: _budgetMax,
                    devise: _deviseAr,
                    duelGauche: _duelGaucheAr,
                    domainesIndependantsSeulement: _domainesIndependantsAr,
                    nbConvives: _idsConvivesAr.length,
                    afficherBoutonRec: ref.watch(accesBoiteNoireArProvider).value ?? false,
                    enregistrementActif: _boiteNoire.estActive,
                    dureeRecSecondes: _secondesRec,
                    panierCount: ref.watch(panierRayonProvider).fold<int>(0, (s, a) => s + a.quantite),
                    onOuvrirPanier: () => PanierRayonSheet.montrer(context),
                    estAncreAuPanier: (a) => ref.read(panierRayonProvider).any(
                          (x) => x.id == PanierRayonNotifier.cleArticle(a.bouteille),
                        ),
                    onAjouterPanier: (a) {
                      ref.read(panierRayonProvider.notifier).ajouter(a.bouteille);
                      HapticFeedback.selectionClick();
                    },
                    ancreHorsChamp: _trackerAr.meilleureAncreHorsChamp(platActif: (_plat ?? '').isNotEmpty),
                    conseillerTorche: _conseillerTorcheAr && !_torcheActive,
                    onFermer: () async {
                      await _arreterLoupeAr();
                      if (!context.mounted) return;
                      context.canPop() ? context.pop() : context.go('/ce-soir');
                    },
                    onChangerFiltre: (f) => setState(() => _filtreAr = f),
                    onSelectionner: _gererSelectionAr,
                    onOuvrirFiche: (a) => FicheBouteilleRayonSheet.montrer(
                      context,
                      bouteille: _bouteillePourApercuAr(a.bouteille),
                      photo: _photoArCourante(),
                      platActif: _plat,
                      onCorriger: (corrigee) {
                        _trackerAr.remplacerBouteilleAncre(a.bouteille.vin.id, corrigee);
                        _etatAr = _etatAr.copierAvecAncres(List.unmodifiable(_trackerAr.ancres));
                        _etatArNotifier.value = _etatAr;
                        if (mounted) {
                          setState(() {
                            if (_selectionAr?.bouteille.vin.id == a.bouteille.vin.id) {
                              _selectionAr = _selectionAr!.avec(bouteille: corrigee);
                            }
                          });
                        }
                      },
                    ),
                    onFermerSelection: () => setState(() => _selectionAr = null),
                    onBasculerPhoto: () => _changerMode(ModeCaptureRayon.photo),
                    onBasculerHalo: () => setState(() => _modeHaloAr = !_modeHaloAr),
                    onChoisirPlat: _choisirPlatAr,
                    onChangerBudget: _cyclerBudgetAr,
                    onBasculerDomainesIndependants: () =>
                        setState(() => _domainesIndependantsAr = !_domainesIndependantsAr),
                    onChoisirConvives: _choisirConvivesAr,
                    onLancerDuel: _lancerDuelDepuisSelectionAr,
                    onAnnulerDuel: () => setState(() => _duelGaucheAr = null),
                    onDuelContreTop: _duelContreTopAr,
                    onBasculerRec: _basculerBoiteNoireAr,
                    onReinitialiserRayon: () {
                      _trackerAr.reinitialiser();
                      _boiteNoire.noterReset(raison: 'manuel');
                      _etatAr = const EtatSuiviAr(
                        suiviValide: true,
                        inliers: 9,
                        zoneCouranteCouverte: false,
                        estStable: false,
                        progressionStabilite: 0,
                        nettete: 0,
                        ancres: [],
                      );
                      setState(() {
                        _selectionAr = null;
                        _duelGaucheAr = null;
                        _reseauLentAr = false;
                      });
                    },
                    onActiverTorche: _basculerTorche,
                  ),
                ),
              ),
            )
          else
            Positioned(
              top: MediaQuery.paddingOf(context).top + 10,
              left: 12,
              right: 12,
              child: enBalayage ? _hudBalayage() : _hudPhoto(),
            ),

          // Zone inférieure : Repas & Budget + switch 3 modes + actions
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
                  if (!_balayageActif && !enLoupeAr) ...[
                    Consumer(
                      builder: (_, qRef, __) {
                        final lots = qRef.watch(fileAttentePhotosRayonProvider);
                        if (lots.isEmpty) return const SizedBox.shrink();
                        final lot = lots.first;
                        return Container(
                          key: const Key('rayon_bandeau_file_attente'),
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2B2014).withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: _or.withValues(alpha: 0.65)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.wifi_off_rounded, size: 16, color: _or),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  tr(
                                    '{n} photo(s) en attente hors-ligne',
                                    '{n} photo(s) queued offline',
                                    {'n': lot.nombrePhotos},
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: _or,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: _analyseEnCours
                                    ? null
                                    : () async {
                                        final chargees = <({String? chemin, Uint8List octets})>[];
                                        if (!kIsWeb) {
                                          for (final c in lot.chemins) {
                                            final f = File(c);
                                            if (await f.exists()) {
                                              chargees.add((chemin: c, octets: await f.readAsBytes()));
                                            }
                                          }
                                        }
                                        if (!mounted || chargees.isEmpty) {
                                          unawaited(qRef.read(fileAttentePhotosRayonProvider.notifier).retirer(lot.id));
                                          return;
                                        }
                                        setState(() {
                                          _photos
                                            ..clear()
                                            ..addAll(chargees);
                                          _plat = lot.platInitial ?? _plat;
                                          _budgetMax = lot.budgetMaxInitial ?? _budgetMax;
                                          _lotFileAttenteEnCoursId = lot.id;
                                        });
                                        unawaited(_analyser(estBalayage: lot.estBalayage));
                                      },
                                child: Text(tr('Analyser', 'Analyze'), style: const TextStyle(fontWeight: FontWeight.w800)),
                              ),
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                icon: const Icon(Icons.close, size: 16, color: Colors.white70),
                                onPressed: () =>
                                    unawaited(qRef.read(fileAttentePhotosRayonProvider.notifier).retirer(lot.id)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: GestureDetector(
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
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          key: const Key('rayon_scanner_ean'),
                          onTap: _scannerCodeBarresEan,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: _or.withValues(alpha: 0.55)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.qr_code_scanner_rounded, size: 15, color: _or),
                                const SizedBox(width: 4),
                                Text(
                                  tr('EAN', 'EAN'),
                                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  // Sélecteur 3 modes : Photo | Balayage | Loupe AR
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _piluleMode(
                          cle: const Key('rayon_toggle_photo'),
                          label: tr('Photo', 'Photo'),
                          actif: _mode == ModeCaptureRayon.photo,
                          onTap: () => _changerMode(ModeCaptureRayon.photo),
                        ),
                        _piluleMode(
                          cle: const Key('rayon_toggle_balayage'),
                          label: tr('Balayage', 'Sweep'),
                          actif: enBalayage,
                          onTap: () => _changerMode(ModeCaptureRayon.balayage),
                        ),
                        _piluleMode(
                          cle: const Key('rayon_toggle_ar'),
                          label: tr('Loupe AR', 'AR Loupe'),
                          actif: enLoupeAr,
                          onTap: () => _changerMode(ModeCaptureRayon.loupeAr),
                        ),
                      ],
                    ),
                  ),
                  if (!enLoupeAr && _photos.isNotEmpty) ...[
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
                  if (enLoupeAr)
                    ValueListenableBuilder<EtatSuiviAr>(
                      valueListenable: _etatArNotifier,
                      builder: (_, etatAr, __) => _barreActionsAr(etatAr.ancres.length),
                    )
                  else if (enBalayage)
                    _barreActionsBalayage()
                  else
                    _barreActionsPhoto(),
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                  decoration: BoxDecoration(color: _or, borderRadius: BorderRadius.circular(6)),
                  child: Text(
                    tr('INTERNE', 'INTERNAL'),
                    style: const TextStyle(color: Colors.black, fontSize: 9.5, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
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
              ],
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
                              color: i < _photos.length ? _or : Colors.white.withValues(alpha: 0.28),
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                texteVitesse,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
              ),
              if (_balayageActif) ...[
                const SizedBox(height: 4),
                SizedBox(
                  width: 148,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: _progressionSectionBalayage,
                      minHeight: 3,
                      backgroundColor: Colors.white24,
                      valueColor: const AlwaysStoppedAnimation<Color>(_or),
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: actif ? _bordeaux : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: actif ? Colors.white : Colors.white70,
            fontSize: 12,
            fontWeight: actif ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  void _demanderScanManuelAr() {
    if (_analyseZoneArEnCours || _trackerAr.plafondAtteint || !_cameraPrete) return;
    HapticFeedback.mediumImpact();
    if (_fluxActif) {
      // Capture garantie sur la toute prochaine trame caméra live (< 66 ms), jamais une vieille image !
      _captureManuelleArDemandee = true;
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        if (!mounted || !_captureManuelleArDemandee || _analyseZoneArEnCours) return;
        _captureManuelleArDemandee = false;
        unawaited(_capturerEtAnalyserZoneAr());
      });
    } else {
      unawaited(_capturerEtAnalyserZoneAr());
    }
  }

  Widget _barreActionsAr(int nbMap) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        OutlinedButton.icon(
          key: const Key('ar_forcer_scan'),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Colors.white38),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
          onPressed: (_analyseZoneArEnCours || _trackerAr.plafondAtteint || !_cameraPrete)
              ? null
              : _demanderScanManuelAr,
          icon: const Icon(Icons.center_focus_strong_outlined, size: 17),
          label: Text(tr('Lire ici', 'Read here'), style: const TextStyle(fontSize: 12)),
        ),
        OutlinedButton.icon(
          key: const Key('ar_meuble_virtuel'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFFF7DC8B),
            side: BorderSide(color: _or.withValues(alpha: 0.65)),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
          onPressed: _ouvrirMeubleVirtuelAr,
          icon: const Icon(Icons.view_module_outlined, size: 17),
          label: Text(
            nbMap > 0 ? '${tr('Meuble', 'Shelf')} ($nbMap)' : tr('Meuble', 'Shelf'),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        FilledButton.icon(
          key: const Key('ar_figer_ecran'),
          style: FilledButton.styleFrom(
            backgroundColor: _bordeaux,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
          onPressed: _figerEcranAr,
          icon: const Icon(Icons.pause_circle_outline, size: 17),
          label: Text(tr('Figer', 'Freeze'), style: const TextStyle(fontSize: 12)),
        ),
      ],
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
    final enLoupeAr = _mode == ModeCaptureRayon.loupeAr;
    return Container(
      color: const Color(0xFF171216),
      padding: const EdgeInsets.fromLTRB(24, 130, 24, 210),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                enLoupeAr
                    ? Icons.view_in_ar_outlined
                    : (enBalayage ? Icons.panorama_horizontal_outlined : Icons.storefront_outlined),
                size: 54,
                color: _or,
              ),
              const SizedBox(height: 14),
              Text(
                enLoupeAr
                    ? tr('Loupe AR en direct', 'Live AR Loupe')
                    : (enBalayage
                        ? tr('Balayez l\'allée en continu', 'Sweep along the wine aisle')
                        : tr('Photographiez le rayon de vin', 'Photograph the wine aisle')),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                _cameraIndisponible
                    ? (enLoupeAr
                        ? tr('La Loupe AR nécessite la caméra en direct sur téléphone. Utilisez le mode Photo pour analyser une image de votre galerie.',
                            'AR Loupe requires a live phone camera. Switch to Photo mode to analyze a gallery image.')
                        : enBalayage
                            ? tr('Sélectionnez jusqu\'à 5 photos d\'une même allée dans votre galerie pour obtenir le Top 5 global.',
                                'Pick up to 5 photos of the same aisle from your gallery to get your unified Top 5.')
                            : tr('Prenez 1 à 3 photos nettes (ou choisissez-les dans votre galerie) : Chatmelier repère les meilleures bouteilles, les promos et vos envies.',
                                'Take 1 to 3 crisp photos (or pick from your gallery): Chatmelier spots your best matches, deals and wishlist wines.'))
                    : tr('Préparation de la caméra…', 'Preparing camera…'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 13.5, height: 1.4),
              ),
              if (recents.isNotEmpty && !enLoupeAr) ...[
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

  Widget _boutonCameraPro({
    required Key cle,
    required VoidCallback onTap,
    required Widget child,
    bool actif = false,
  }) {
    return GestureDetector(
      key: cle,
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: actif ? _or : Colors.black.withValues(alpha: 0.65),
          border: Border.all(color: actif ? _or : Colors.white24),
        ),
        alignment: Alignment.center,
        child: child,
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

/// Écran de chargement immersif : affiche la photo du rayon capturée avec un faisceau laser doré
/// qui balaye les étagères pendant l'analyse IA parallèle.
class _EcranAnalyseLaser extends StatefulWidget {
  final Uint8List? photoApercu;
  final String etape;
  final int nbPhotos;

  const _EcranAnalyseLaser({
    required this.photoApercu,
    required this.etape,
    required this.nbPhotos,
  });

  @override
  State<_EcranAnalyseLaser> createState() => _EcranAnalyseLaserState();
}

class _EcranAnalyseLaserState extends State<_EcranAnalyseLaser> with SingleTickerProviderStateMixin {
  static const _or = Color(0xFFC9A84C);
  late final AnimationController _laser = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  )..repeat(reverse: true);
  Timer? _chrono;
  int _secondes = 0;

  @override
  void initState() {
    super.initState();
    _chrono = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _secondes++);
    });
  }

  @override
  void dispose() {
    _chrono?.cancel();
    _laser.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF141013),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.photoApercu case final octets?) ...[
            Image.memory(octets, fit: BoxFit.cover),
            Container(color: const Color(0xFF141013).withValues(alpha: 0.72)),
          ],
          AnimatedBuilder(
            animation: _laser,
            builder: (context, _) {
              final h = MediaQuery.sizeOf(context).height;
              final y = h * (0.14 + _laser.value * 0.72);
              return Positioned(
                top: y,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Container(
                    height: 3.5,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          _or.withValues(alpha: 0.0),
                          _or,
                          const Color(0xFFFFECAD),
                          _or,
                          _or.withValues(alpha: 0.0),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(color: _or.withValues(alpha: 0.8), blurRadius: 18, spreadRadius: 4),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
              decoration: BoxDecoration(
                color: const Color(0xFF181217).withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: _or.withValues(alpha: 0.45)),
                boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24)],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ChatmelierLoader.detective(size: 96),
                  const SizedBox(height: 16),
                  Text(
                    widget.etape,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.nbPhotos >= 2
                        ? tr('{n} sections d\'allée analysées en parallèle pour votre Top 5 global',
                            '{n} aisle sections analyzed in parallel for your unified Top 5',
                            {'n': widget.nbPhotos})
                        : tr('Lecture simultanée des étiquettes, millésimes, prix et promotions',
                            'Reading labels, vintages, prices and promotions in parallel'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12.5),
                  ),
                  if (_secondes > 0) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: _or.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '$_secondes s',
                        style: const TextStyle(
                          color: Color(0xFFF7DC8B),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeuilleRepasBudgetRayon extends StatefulWidget {
  final String? platInitial;
  final double? budgetInitial;
  final bool isFr;

  const _FeuilleRepasBudgetRayon({
    required this.platInitial,
    required this.budgetInitial,
    required this.isFr,
  });

  @override
  State<_FeuilleRepasBudgetRayon> createState() => _FeuilleRepasBudgetRayonState();
}

class _FeuilleRepasBudgetRayonState extends State<_FeuilleRepasBudgetRayon> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.platInitial ?? '');
  late double? _budgetLocal = widget.budgetInitial;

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
            tr('Repas & budget (optionnel)', 'Meal & budget (optional)'),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl,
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
              for (final s in MoteurAccordsPlats.rechercherSuggestions(_ctrl.text, isFr: widget.isFr, limite: 8))
                ActionChip(
                  label: Text(s, style: const TextStyle(fontSize: 12)),
                  onPressed: () => setState(() => _ctrl.text = s),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(tr('Budget max par bouteille', 'Max budget per bottle'), style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              ChoiceChip(
                label: Text(tr('Tous', 'Any')),
                selected: _budgetLocal == null,
                onSelected: (_) => setState(() => _budgetLocal = null),
              ),
              for (final b in [10.0, 15.0, 20.0, 30.0])
                ChoiceChip(
                  label: Text('< ${b.round()} €'),
                  selected: _budgetLocal == b,
                  onSelected: (_) => setState(() => _budgetLocal = b),
                ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () => Navigator.pop(context, (
              plat: _ctrl.text.trim().isEmpty ? null : _ctrl.text.trim(),
              budget: _budgetLocal,
            )),
            child: Text(tr('Valider', 'Apply')),
          ),
        ],
      ),
    );
  }
}
