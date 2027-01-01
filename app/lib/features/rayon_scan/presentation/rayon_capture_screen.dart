import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
import '../data/appareil_photo_rayon.dart';
import '../data/cache_collectif_rayon.dart';
import '../data/envoi_seances_ar.dart';
import '../data/file_attente_photos_rayon.dart';
import '../data/pose_rayon.dart';
import '../data/reprise_rayon.dart';
import '../data/ocr_ar_service.dart';
import '../data/panier_rayon_provider.dart';
import '../data/rayon_scan_service.dart';
import '../data/rayons_recents_store.dart';
import '../domain/horloge_capteur.dart';
import '../domain/boite_noire_ar.dart';
import '../domain/detecteur_balayage_rayon.dart';
import '../domain/encodeur_trame_camera.dart';
import '../domain/enrichisseur_rayon.dart';
import '../domain/lecteur_rayon_ar.dart';
import '../domain/moteur_accords_plats.dart';
import '../domain/moteur_reconnaissance_locale_ar.dart';
import '../domain/rayon_scanne.dart';
import '../domain/tracker_ar_rayon.dart';
import 'duel_rayon_sheet.dart';
import 'feuille_choix_plat_rayon.dart';
import 'fiche_bouteille_rayon_sheet.dart';
import 'image_du_rayon.dart';
import 'loupe_ar_rayon_overlay.dart';
import 'meuble_virtuel_rayon_sheet.dart';
import 'panier_rayon_sheet.dart';
import 'scanner_ean_rayon_sheet.dart';

/// Mode de capture devant le rayon :
/// - V1 **Photo (1–3)** ;
/// - V2 **Balayage** (capture continue d'allée 5–10 s → Top 5) ;
/// - V3 **Loupe AR** : le viseur reste ouvert, de vraies photos lisent le rayon, les bulles tiennent en place.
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
  // Retards mesurés sur de vrais téléphones, avant que la carte n'apprenne celui-ci : l'image arrive 45 ms après
  // la réalité sur iPhone, 145 ms sur Android ; l'aperçu à l'écran, lui, en a moins.
  final TrackerArRayon _trackerAr = defaultTargetPlatform == TargetPlatform.iOS
      ? TrackerArRayon(retardImageMs: 45, retardApercuMs: 45)
      : TrackerArRayon(retardImageMs: 145, retardApercuMs: 70);
  final HorlogeCapteur _horlogeGyro = HorlogeCapteur();
  late final Ticker _affichageAr = Ticker((_) => _suivreLApercu());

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

  // Loupe AR : la photo lit, la carte tient, le direct montre.
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  StreamSubscription<AccelerometerEvent>? _accelSub;
  late final LecteurRayonAr _lecteurAr = _creerLecteurAr();
  AppareilPhotoRayon? _appareilAr;
  late final PoseCourte _poseAr = PoseCourte(
    surPose: (p) => _lecteurAr.annoncerPose(p),
    oterLaLimite: defaultTargetPlatform == TargetPlatform.iOS ? () async => _appareilAr?.poserLibrement() : null,
    surAbandon: (raison) => _boiteNoire.noterLecture('pose', {'abandon': raison}),
  );
  Completer<({String chemin, DateTime vueLe})?>? _imageDemandeeAr;
  bool _photoEnCoursAr = false;
  bool _figeAr = false;
  ImageProvider? _photoFigeeAr;
  int _dernierNbRelocSlamLog = 0;
  bool _modeHaloAr = false;
  FiltreLoupeAr _filtreAr = FiltreLoupeAr.tout;
  AncreBouteilleAr? _selectionAr;
  AncreBouteilleAr? _duelGaucheAr;
  bool _domainesIndependantsAr = false;
  final Set<String> _idsConvivesAr = {};
  double _evCourantAr = -0.7;
  int _tramesSombresAr = 0;
  int _tramesSurexAr = 0;
  DateTime _derniereMajEvAr = DateTime.fromMillisecondsSinceEpoch(0);
  int _tramesBasseLumiereAr = 0;
  bool _conseillerTorcheAr = false;
  Pose? _poseDeLaPhotoAr;
  String? _deviseAr;
  final BoiteNoireAr _boiteNoire = BoiteNoireAr();
  bool _snapshotRecEnCours = false;
  Timer? _chronoRec;
  int _secondesRec = 0;

  Future<void> _ecritureRec = Future.value();

  /// De quoi envoyer les enregistrements quand l'écran n'est plus là.
  ({ProviderContainer fournisseurs, ScaffoldMessengerState messages})? _horsEcranRec;
  final ValueNotifier<EtatSuiviAr> _etatArNotifier = ValueNotifier<EtatSuiviAr>(EtatSuiviAr.depart);
  EtatSuiviAr get _etatAr => _etatArNotifier.value;
  set _etatAr(EtatSuiviAr v) => _etatArNotifier.value = v;

  /// Les bulles et les marques ont changé, sans nouvelle image de la caméra.
  void _rafraichirAr() => _etatAr = _etatAr.copierAvecAncres(_trackerAr.ancres, aLire: _trackerAr.masques);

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
    unawaited(_envoyerRecsAr());
    _chronoBalayage?.cancel();
    _secoursCapture?.cancel();
    _timerFocus?.cancel();
    _timerFlash?.cancel();
    _gyroSub?.cancel();
    _affichageAr.dispose();
    _accelSub?.cancel();
    _lecteurAr.dispose();
    unawaited(_poseAr.relacher());
    unawaited(_appareilAr?.relacher());
    _etatArNotifier.dispose();
    _retenirLeRetard();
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
      // En photo, la torche allumée par la Loupe reste allumée : la lire ne change pas la lumière.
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
          _rafraichirAr();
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
        _rafraichirAr();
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

  // ─── La Loupe ────────────────────────────────────────────────────────────────

  LecteurRayonAr _creerLecteurAr() {
    ContexteDeCave cave() => ref.read(cellarContextProvider).valueOrNull ?? const ContexteDeCave();
    CacheCollectifRayon memoire() => ref.read(cacheCollectifRayonProvider);
    String langue() => mounted ? Localizations.localeOf(context).languageCode : 'fr';
    return LecteurRayonAr(
      tracker: _trackerAr,
      unMorceauALaFois: defaultTargetPlatform == TargetPlatform.android,
      moyens: MoyensDeLecture(
        photographier: () async => await _appareilAr?.photographier(),
        imageDuViseur: _imageDuViseurAr,
        lireTuile: (chemin, tuile) => ref.read(ocrArServiceProvider).lireTuile(chemin, tuile),
        survoler: (chemin, tuile) => ref.read(ocrArServiceProvider).lireTuile(chemin, tuile, echelle: 0.5),
        reconnaitre: (c) => MoteurReconnaissanceLocaleAr.reconnaitreColonne(
          c,
          contexteCave: cave(),
          entreesCache: memoire().entreesFiables,
        ),
        reconnaitreSansReseau: MoteurReconnaissanceLocaleAr.reconnaitreSansReseau,
        corriger: (b, lignes) => MoteurReconnaissanceLocaleAr.corrigerHallucinationIa(
          // Toutes ces lignes sont celles de son étiquette.
          b.copyWith(boite: const BoiteBouteille(ymin: 0, xmin: 0, ymax: 1, xmax: 1)),
          lignes,
          contexteCave: cave(),
          entreesCache: memoire().entreesFiables,
        ),
        enrichir: (b) => _enrichirLocalement([memoire().enrichirLocalementParCle(b)], devise: _deviseAr).first,
        lireTextes: (colonnes) =>
            ref.read(rayonScanServiceProvider).analyserZoneArParOcr(colonnes: colonnes, languageCode: langue()),
        lireImage: (jpeg) => ref
            .read(rayonScanServiceProvider)
            .analyserZoneArEnFlux(rawBytes: jpeg, languageCode: langue(), dejaRedimensionne: true),
      ),
      surVin: (b, {required premier}) {
        // Un vin de sa liste d'envies se sent dans la main avant de se voir.
        if (b.envie != null) {
          HapticFeedback.heavyImpact();
        } else if (premier) {
          HapticFeedback.lightImpact();
        }
      },
      surDevise: (d) {
        _deviseAr ??= d;
        _trackerAr.appliquerDeviseManquante(_deviseAr!);
      },
      surArret: _direArretAr,
      surPose: (p) {
        _poseDeLaPhotoAr = p;
        unawaited(_poseAr.apresPhoto(p, DateTime.now()));
      },
      surPhotoLue: (vins) {
        memoire().memoriserLecture(vins);
        final service = ref.read(rayonScanServiceProvider);
        unawaited(() async {
          for (final b in vins) {
            await service.enregistrerEnCatalogueCollectif(b);
          }
        }());
      },
    )..addListener(_surLecteurAr);
  }

  void _surLecteurAr() {
    if (!mounted) return;
    // La photo est faite : on peut déjà bouger, la lecture continue toute seule. En marchant, rien à signaler.
    if (_photoEnCoursAr && !_lecteurAr.photoEnCours && _etatAr.vitesse < 0.1) HapticFeedback.selectionClick();
    _photoEnCoursAr = _lecteurAr.photoEnCours;
    _rafraichirAr();
  }

  /// La limite du jour, ou l'accord refusé : on le dit une fois, et la Loupe continue avec ce que le téléphone sait.
  void _direArretAr(Object raison) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        persist: false,
        content: Text(raison is LimiteIaAtteinte ? raison.message() : messageDErreur(raison)),
      ),
    );
  }

  /// La prochaine image du viseur, quand l'appareil photo ne répond pas.
  Future<({String chemin, DateTime vueLe})?> _imageDuViseurAr() {
    if (!_fluxActif) return Future.value();
    final c = _imageDemandeeAr = Completer();
    // L'image suivante arrive en un dixième de seconde ; l'écrire peut en prendre dix fois plus sur un vieux téléphone.
    return c.future.timeout(const Duration(seconds: 5), onTimeout: () {
      AppLogger.info('RAYON_AR', 'Le viseur ne donne pas d’image');
      return null;
    });
  }

  Future<({String chemin, DateTime vueLe})?> _ecrireImageDuViseur(CameraImage image, DateTime vueLe) async {
    final trame = _copierTrameCamera(image, dimensionMax: 1920, qualiteJpeg: 90);
    final jpeg = trame == null ? null : await EncodeurTrameCamera.encoderJpegEnArrierePlan(trame);
    if (jpeg == null || jpeg.isEmpty) return null;
    final f = File('${Directory.systemTemp.path}/chatmelier_viseur_${vueLe.millisecondsSinceEpoch}.jpg');
    await f.writeAsBytes(jpeg);
    return (chemin: f.path, vueLe: vueLe);
  }

  Future<void> _demarrerLoupeAr() async {
    if (!mounted) return;
    Usage.trace('scan_rayon_loupe_ar');
    _horsEcranRec = (
      fournisseurs: ProviderScope.containerOf(context, listen: false),
      messages: ScaffoldMessenger.of(context),
    );
    try {
      unawaited(ref.read(rayonScanServiceProvider).prechaufferReseauAr());
      unawaited(ref.read(ocrArServiceProvider).prechauffer());
      unawaited(ref.read(cacheCollectifRayonProvider).precharger());
    } catch (_) {
      // Pré-chauffe strictement opportuniste (ne bloque jamais l'ouverture de la Loupe AR).
    }
    _trackerAr.onEvictionAncre = (nom, raison, echecs) {
      _boiteNoire.noterEvictionAncre(nom: nom, raison: raison, echecs: echecs);
    };
    _evCourantAr = -0.7;
    _tramesSombresAr = 0;
    _tramesSurexAr = 0;
    _tramesBasseLumiereAr = 0;
    _conseillerTorcheAr = false;
    _poseDeLaPhotoAr = null;
    _nouveauRayonAr(raison: 'demarrer_loupe');
    unawaited(SharedPreferences.getInstance().then((p) {
      if (p.getInt(_cleRetard) case final ms?) _trackerAr.partirDuRetard(ms);
    }, onError: (_) {}));
    final ctrl = _controller;
    if (!_cameraPrete || ctrl == null) return;
    final appareil = _appareilAr = AppareilPhotoRayon(ctrl);
    await appareil.preparer(torche: _torcheActive);
    if (!mounted || _mode != ModeCaptureRayon.loupeAr) return;

    // 1. Le gyroscope dit comment la main tourne, entre deux images de la caméra.
    _gyroSub?.cancel();
    try {
      _gyroSub = gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
        (event) {
          if (!mounted || _mode != ModeCaptureRayon.loupeAr) return;
          final heure = _horlogeGyro.heure(event.timestamp, DateTime.now());
          _boiteNoire.noterGyroscope(omegaX: event.x, omegaY: event.y, omegaZ: event.z, heure: heure);
          _trackerAr.integrerGyroscope(omegaX: event.x, omegaY: event.y, omegaZ: event.z, maintenant: heure);
        },
        onError: (_) {},
      );
    } catch (_) {}

    // 1b. L'accéléromètre ne sert qu'à la boîte noire : la carte voit déjà le roulis dans l'image.
    _accelSub?.cancel();
    try {
      _accelSub = accelerometerEventStream(samplingPeriod: SensorInterval.normalInterval).listen(
        (event) {
          if (_boiteNoire.estActive) _boiteNoire.noterAccelerometre(ax: event.x, ay: event.y, az: event.z);
        },
        onError: (_) {},
      );
    } catch (_) {}

    // 2. Les images de la caméra retrouvent le téléphone sur la carte du rayon.
    await _lancerFluxOptiqueAr();
    if (mounted && _fluxActif && !_affichageAr.isActive) unawaited(_affichageAr.start());
  }

  /// Une autre allée : ni bulles, ni photos de la précédente.
  void _nouveauRayonAr({required String raison}) {
    _trackerAr.reinitialiser();
    _lecteurAr.reinitialiser();
    _dernierNbRelocSlamLog = 0;
    _boiteNoire.noterReset(raison: raison);
    _etatAr = EtatSuiviAr.depart;
    setState(() {
      _selectionAr = null;
      _duelGaucheAr = null;
    });
  }

  /// À chaque image de l'écran, les bulles prennent la place que le gyroscope et l'élan leur donnent : elles
  /// n'attendent pas l'image suivante de la caméra pour bouger avec elle.
  void _suivreLApercu() {
    if (!mounted || _mode != ModeCaptureRayon.loupeAr || !_etatAr.suiviValide) return;
    if (_trackerAr.ancres.isEmpty && _trackerAr.masques.isEmpty) return;
    _trackerAr.afficherA(DateTime.now());
    _rafraichirAr();
  }

  static const String _cleRetard = 'ar_retard_image_ms';

  /// Le retard de l'image, appris en bougeant : la prochaine visite n'aura pas à le rapprendre.
  void _retenirLeRetard() {
    if (!_trackerAr.retardAppris) return;
    final ms = _trackerAr.retardImageMs;
    unawaited(SharedPreferences.getInstance().then((p) => p.setInt(_cleRetard, ms), onError: (_) => false));
  }

  Future<void> _arreterLoupeAr() async {
    _retenirLeRetard();
    if (_affichageAr.isActive) _affichageAr.stop();
    _gyroSub?.cancel();
    _gyroSub = null;
    _accelSub?.cancel();
    _accelSub = null;
    unawaited(_envoyerRecsAr());
    await _arreterFluxAnalyse();
    await _poseAr.relacher();
    await _appareilAr?.relacher();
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

    final chrono = Stopwatch()..start();
    final etatActuel = _trackerAr.traiterTrameOptique(grille, maintenant);
    chrono.stop();
    if (_trackerAr.nbRelocSlam > _dernierNbRelocSlamLog) {
      _dernierNbRelocSlamLog = _trackerAr.nbRelocSlam;
      _boiteNoire.noterRelocSlam(nbAncres: _trackerAr.ancres.length);
    }
    if (_imageDemandeeAr case final demande? when !demande.isCompleted) {
      _imageDemandeeAr = null;
      demande.complete(_ecrireImageDuViseur(image, maintenant));
    }

    // Auto-exposition adaptative anti-néon / basse lumière (~0,04 ms)
    final ctrlAr = _controller;
    final lum = TrackerArRayon.calculerLuminanceMoyenne(grille);
    if (ctrlAr != null && ctrlAr.value.isInitialized) {
      unawaited(_poseAr.surImage(
        lum,
        maintenant,
        grille: etatActuel.suiviValide ? grille : null,
        dx: _trackerAr.dernierDxOptique,
        dy: _trackerAr.dernierDyOptique,
      ));
      if (_poseAr.imposee) {
        _tramesSombresAr = _tramesSurexAr = 0;
      } else if (lum < 55) {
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

    // Trop sombre pour lire, et depuis un moment : la torche se propose en un geste.
    final sombre = manqueDeLumiere(
      clarte: lum,
      plate: etatActuel.nettete < TrackerArRayon.seuilNetteteAr,
      photo: _poseDeLaPhotoAr,
    );
    if (sombre && etatActuel.ancres.isEmpty && !_torcheActive) {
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

    // La main se pose devant des bouteilles pas encore lues : une photo part, et le viseur continue.
    final peutLire = _lecteurAr.pret && !_figeAr && !_trackerAr.plafondAtteint;
    final vaLire = peutLire &&
        (etatActuel.estStable || etatActuel.enPassant) &&
        etatActuel.sceneContientBouteilles &&
        !etatActuel.zoneCouranteCouverte;

    if (_boiteNoire.estActive) {
      _boiteNoire.noterTrame(
        grille,
        heure: maintenant,
        etat: etatActuel,
        dx: _trackerAr.dernierDxOptique,
        dy: _trackerAr.dernierDyOptique,
        fovH: _trackerAr.fovHorizontalEstime,
        retardImageMs: _trackerAr.retardImageMs,
        zoom: _zoomCourant,
        ev: _evCourantAr,
        nbSlamCles: _trackerAr.nbImagesClesSlam,
        calculUs: chrono.elapsedMicroseconds,
        bloqueur: switch (null) {
          _ when _trackerAr.plafondAtteint => 'plafond',
          _ when _lecteurAr.photoEnCours => 'photo',
          _ when !_lecteurAr.pret => 'lecture',
          _ when etatActuel.nettete < TrackerArRayon.seuilNetteteAr => 'flou',
          _ when !etatActuel.sceneContientBouteilles => 'sans_bouteille',
          _ when etatActuel.zoneCouranteCouverte => 'couverte',
          _ when !etatActuel.estStable && !etatActuel.enPassant => etatActuel.tropVite ? 'trop_vite' : 'instable',
          _ => 'pret',
        },
      );
      if (!_snapshotRecEnCours && _boiteNoire.doitPrendreSnapshot(maintenant)) {
        _snapshotRecEnCours = true;
        final ancres = _trackerAr.ancres;
        final trameRec = _copierTrameCamera(image, dimensionMax: 480, qualiteJpeg: 60);
        if (trameRec != null) {
          unawaited(EncodeurTrameCamera.encoderJpegEnArrierePlan(trameRec).then((jpg) {
            if (jpg != null && jpg.isNotEmpty) _boiteNoire.ajouterImage(jpg, heure: maintenant, ancres: ancres);
          }).whenComplete(() => _snapshotRecEnCours = false));
        } else {
          _snapshotRecEnCours = false;
        }
      }
    }

    if (vaLire) unawaited(_lecteurAr.photographier());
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
    final sensorRot = _controller?.description.sensorOrientation ?? 0;
    final rot = (!estBgra && image.width > image.height) ? sensorRot : 0;
    return TrameCameraBrute.depuisPlans(
      largeur: image.width,
      hauteur: image.height,
      estBgra: estBgra,
      rotationDegres: rot,
      plans: [
        for (final p in image.planes)
          (octets: p.bytes, octetsParLigne: p.bytesPerRow, octetsParPixel: p.bytesPerPixel),
      ],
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

  /// Arrête l'enregistrement et le garde : il partira quand on quittera la Loupe.
  void _finirRecAr() {
    if (!_boiteNoire.estActive) return;
    _chronoRec?.cancel();
    _chronoRec = null;
    _lecteurAr.surEvenement = null;
    final messages = _horsEcranRec?.messages;
    _ecritureRec = _boiteNoire.arreterEtExporterZip().then((_) {}, onError: (Object e) {
      AppLogger.warning('AR_DEBUG', 'Séance perdue : $e');
      if (messages?.mounted ?? false) messages!.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    });
  }

  /// La Loupe se ferme, pour figer, changer de mode ou s'en aller : les enregistrements partent, même si l'écran n'est
  /// déjà plus là.
  Future<void> _envoyerRecsAr() async {
    _finirRecAr();
    final hors = _horsEcranRec;
    _horsEcranRec = null;
    if (hors == null) return;
    await _ecritureRec;
    final bilan = await EnvoiSeancesAr.envoyer((seance) async {
      final client = hors.fournisseurs.read(supabaseProvider);
      await client.storage
          .from('ar-debug-sessions')
          .uploadBinary(
            '${client.auth.currentUser!.id}/${seance.uri.pathSegments.last}',
            await seance.readAsBytes(),
            fileOptions: const FileOptions(contentType: 'application/zip', upsert: true),
          )
          .timeout(const Duration(minutes: 10));
    });
    if (bilan == null || !hors.messages.mounted) return;
    hors.messages.showSnackBar(
      bilan.restent.isEmpty
          ? SnackBar(
              duration: const Duration(seconds: 5),
              content: Text(tr('Session AR envoyée ({taille} Mo)', 'AR session uploaded ({taille} MB)',
                  {'taille': (bilan.partis / (1024 * 1024)).toStringAsFixed(1)})),
            )
          : SnackBar(
              duration: const Duration(seconds: 12),
              persist: false,
              content:
                  Text(tr('Session AR non envoyée, gardée sur le téléphone.', 'AR session not sent, kept on the phone.')),
              action: SnackBarAction(
                label: tr('Partager', 'Share'),
                onPressed: () => Share.shareXFiles(
                  [for (final f in bilan.restent) XFile(f.path)],
                  subject: 'Chatmelier AR debug',
                ),
              ),
            ),
    );
  }

  void _basculerBoiteNoireAr() {
    if (_boiteNoire.estActive) {
      _finirRecAr();
      setState(() => _secondesRec = 0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          content: Text(tr('Enregistrement gardé. Il partira quand vous quitterez la Loupe.',
              'Recording saved. It will be sent when you leave the Loupe.')),
        ),
      );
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
      ancresInitiales: _trackerAr.ancres,
      zoomInitial: _zoomCourant,
      fovHInitial: _trackerAr.fovHorizontalEstime,
      fovVInitial: _trackerAr.fovVerticalEstime,
      retardImageMs: _trackerAr.retardImageMs,
      retardApercuMs: _trackerAr.retardApercuMs,
    );
    _lecteurAr.surEvenement = _boiteNoire.noterLecture;
    setState(() => _secondesRec = 0);
    _chronoRec?.cancel();
    _chronoRec = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_boiteNoire.estActive) return;
      setState(() => _secondesRec = _boiteNoire.dureeSecondes);
      if (_secondesRec >= 45) _basculerBoiteNoireAr();
    });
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
      // Les vins déjà lus prennent leur accord avec ce plat, sans rien redemander à l'IA.
      final reEnrichies = _enrichirLocalement([for (final a in _trackerAr.ancres) a.bouteille], devise: _deviseAr);
      final parId = {for (final b in reEnrichies) b.vin.id: b};
      _trackerAr.remplacerBouteilles(parId);
      _rafraichirAr();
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
      onOuvrirFiche: _ouvrirFicheAr,
      onCompleterManquantes: _demanderScanManuelAr,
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
      _rafraichirAr();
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

  /// « Figer » : la vraie photo, avec tout ce que la Loupe a lu, pour baisser le bras et choisir tranquillement.
  Future<void> _figerEcranAr() async {
    if (_figeAr) return;
    HapticFeedback.mediumImpact();
    setState(() => _figeAr = true);
    var figee = false;
    try {
      final photo = await _lecteurAr.photoAFiger();
      if (!mounted) return;
      if (photo?.chemin case final chemin?) {
        // Montrée tout de suite : on peut baisser le bras pendant qu'elle finit d'être lue.
        setState(() => _photoFigeeAr = imageDuRayon(
              PhotoDuRayon(index: 0, cheminLocal: chemin, largeur: photo!.largeur, hauteur: photo.hauteur),
            ));
      }
      await _lecteurAr.attendre(photo);
      if (!mounted) return;
      if (_trackerAr.ancres.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Visez le rayon un instant avant de figer.', 'Aim at the shelf for a moment before freezing.'))),
        );
        return;
      }
      final rayonId = const Uuid().v4();
      final chemin = photo == null
          ? ''
          : await RayonsRecentsStore.enregistrerApercuPhoto(rayonId, 0, await File(photo.chemin!).readAsBytes());
      final rayon = RayonScanne(
        id: rayonId,
        scanneLe: DateTime.now(),
        devise: _deviseAr,
        photos: [
          if (chemin.isNotEmpty)
            PhotoDuRayon(index: 0, cheminLocal: chemin, largeur: photo!.largeur, hauteur: photo.hauteur),
        ],
        bouteilles: _lecteurAr.vinsFiges(chemin.isEmpty ? null : photo),
        platInitial: _plat,
        budgetMaxInitial: _budgetMax,
      );
      _boiteNoire.noterLecture('figer', {
        'id': photo?.id,
        'vins': rayon.bouteilles.length,
        'places': rayon.bouteilles.where((b) => b.boite != null).length,
      });
      await _arreterLoupeAr();
      if (!mounted) return;
      figee = true;
      context.pushReplacement('/scan/rayon/result', extra: rayon);
    } catch (e) {
      AppLogger.warning('RAYON_AR', 'Rayon impossible à figer : $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageDErreur(e))));
      }
    } finally {
      if (mounted) {
        setState(() {
          _figeAr = false;
          if (!figee) _photoFigeeAr = null;
        });
      }
    }
  }

  /// Le vin et la photo sur laquelle il a été lu, à sa place dessus.
  ({BouteilleEnRayon bouteille, PhotoDuRayon? photo}) _surSaPhotoAr(BouteilleEnRayon b) {
    final a = _trackerAr.ancres.where((a) => a.bouteille.vin.id == b.vin.id).firstOrNull;
    final photo = a == null ? null : _lecteurAr.photoDe(a.zoneId);
    final boite = b.boite;
    if (photo?.chemin == null || boite == null) return (bouteille: b, photo: null);
    return (
      bouteille: b.copyWith(boite: photo!.boiteVersPhoto(boite)),
      photo: PhotoDuRayon(index: 0, cheminLocal: photo.chemin!, largeur: photo.largeur, hauteur: photo.hauteur),
    );
  }

  Future<void> _ouvrirFicheAr(BouteilleEnRayon b) async {
    final vu = _surSaPhotoAr(b);
    await FicheBouteilleRayonSheet.montrer(
      context,
      bouteille: vu.bouteille,
      photo: vu.photo,
      platActif: _plat,
      onCorriger: (corrigee) {
        // La fiche parle de la photo ; la carte garde la place qu'elle connaît.
        final aSaPlace = corrigee.copyWith(boite: b.boite);
        _trackerAr.remplacerBouteilleAncre(b.vin.id, aSaPlace);
        _rafraichirAr();
        if (!mounted) return;
        setState(() {
          if (_selectionAr?.bouteille.vin.id == b.vin.id) _selectionAr = _selectionAr!.avec(bouteille: aSaPlace);
        });
      },
    );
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
    final g = _surSaPhotoAr(gauche.bouteille), d = _surSaPhotoAr(droite.bouteille);
    final choisie = await DuelRayonSheet.montrer(
      context,
      gauche: g.bouteille,
      droite: d.bouteille,
      photoGauche: g.photo,
      photoDroite: d.photo,
      platActif: _plat,
    );
    if (!mounted) return;
    setState(() => _duelGaucheAr = null);
    if (choisie == null) return;
    await _ouvrirFicheAr(choisie.vin.id == gauche.bouteille.vin.id ? gauche.bouteille : droite.bouteille);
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
                    'Réseau indisponible : vos photos sont gardées. Le rayon sera lu dès que le réseau revient.',
                    'No connection: your photos are saved. The shelf will be read as soon as you are back online.',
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

          // La couche des bulles se redessine seule, à chaque image de l'écran.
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
                    ratioPreview: _ratioPreviewAr(),
                    photoEnCours: _lecteurAr.photoEnCours,
                    lit: _lecteurAr.lit,
                    enRetard: !_lecteurAr.pret && !_lecteurAr.photoEnCours,
                    plafondAtteint: _trackerAr.plafondAtteint,
                    sansReseau: _lecteurAr.sansReseau,
                    nbEnAttente: _lecteurAr.nbEnAttente,
                    telephoneSeul: _lecteurAr.arret != null,
                    modeHalo: _modeHaloAr,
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
                    onOuvrirFiche: (a) => _ouvrirFicheAr(a.bouteille),
                    onFermerSelection: () => setState(() => _selectionAr = null),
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
                    onReinitialiserRayon: () => _nouveauRayonAr(raison: 'manuel'),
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
                                        // Une seule lecture pour ces photos : celle-ci, ou celle du retour du réseau.
                                        final reprise = qRef.read(repriseRayonProvider.notifier);
                                        if (reprise.lit(lot.id)) {
                                          ScaffoldMessenger.maybeOf(this.context)?.showSnackBar(SnackBar(
                                              content: Text(tr('Ce rayon est déjà en cours de lecture.',
                                                  'This shelf is already being read.'))));
                                          return;
                                        }
                                        reprise.reserver(lot.id);
                                        setState(() {
                                          _photos
                                            ..clear()
                                            ..addAll(chargees);
                                          _plat = lot.platInitial ?? _plat;
                                          _budgetMax = lot.budgetMaxInitial ?? _budgetMax;
                                          _lotFileAttenteEnCoursId = lot.id;
                                        });
                                        unawaited(_analyser(estBalayage: lot.estBalayage)
                                            .whenComplete(() => reprise.reserver(null)));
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

          if (_photoFigeeAr case final image?) Positioned.fill(child: PhotoFigeeAr(image: image)),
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

  /// « Lire ici » : une photo tout de suite, même de ce qui est resté illisible.
  void _demanderScanManuelAr() {
    if (!_lecteurAr.pret || _trackerAr.plafondAtteint || !_cameraPrete) return;
    HapticFeedback.mediumImpact();
    unawaited(_lecteurAr.photographier(manuelle: true));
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
          onPressed: _lecteurAr.pret && !_trackerAr.plafondAtteint && _cameraPrete ? _demanderScanManuelAr : null,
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
          onPressed: _figeAr ? null : _figerEcranAr,
          icon: _figeAr
              ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.pause_circle_outline, size: 17),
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
