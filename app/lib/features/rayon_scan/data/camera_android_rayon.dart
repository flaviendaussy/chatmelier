// CameraX prend chaque usage (viseur, photo, flux) à sa propre définition ; l'extension `camera` leur impose la même.
// Ses classes internes sont le seul chemin pour les séparer : d'où la version exacte dans pubspec.yaml.
// ignore_for_file: implementation_imports, invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:io' show Platform;

import 'package:camera_android_camerax/camera_android_camerax.dart';
import 'package:camera_android_camerax/src/camerax_library.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';

/// À appeler une fois au lancement, avant toute caméra.
void installerCameraAndroidRayon() {
  if (Platform.isAndroid) CameraPlatform.instance = CameraAndroidRayon();
}

/// La caméra d'Android, avec pour le rayon ([ResolutionPreset.veryHigh], que lui seul demande) : un viseur en 1080p,
/// un flux léger pour le suivi, et de vraies photos de douze millions de points. Ailleurs, l'extension d'origine.
class CameraAndroidRayon extends AndroidCameraCameraX {
  static const int largeurPhoto = 4096, hauteurPhoto = 3072;
  static const int _largeurFlux = 1280, _hauteurFlux = 720;

  /// Une image sur deux : la carte du rayon n'en demande pas plus, et chacune est copiée en entier.
  static const int _ecartMinMs = 50;

  bool _rayon = false;
  final Stopwatch _horloge = Stopwatch()..start();
  int _derniereMs = -1000;

  static ResolutionSelector _selecteur(int largeur, int hauteur, AspectRatio proportions) => ResolutionSelector(
        resolutionStrategy: ResolutionStrategy(
          boundSize: CameraSize(width: largeur, height: hauteur),
          fallbackRule: ResolutionStrategyFallbackRule.closestLowerThenHigher,
        ),
        aspectRatioStrategy: AspectRatioStrategy(
          preferredAspectRatio: proportions,
          fallbackRule: AspectRatioStrategyFallbackRule.auto,
        ),
      );

  @override
  Future<int> createCameraWithSettings(CameraDescription cameraDescription, MediaSettings? mediaSettings) async {
    _rayon = mediaSettings?.resolutionPreset == ResolutionPreset.veryHigh;
    final id = await super.createCameraWithSettings(cameraDescription, mediaSettings);
    if (_rayon) {
      // Pas encore liée à la caméra : la remplacer ici ne coûte rien.
      imageCapture = ImageCapture(
        resolutionSelector: _selecteur(largeurPhoto, hauteurPhoto, AspectRatio.ratio4To3),
        targetRotation: await deviceOrientationManager.getDefaultDisplayRotation(),
        jpegQuality: 90,
      );
    }
    return id;
  }

  @override
  Future<void> initializeCamera(int cameraId, {ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown}) {
    if (!_rayon) return super.initializeCamera(cameraId, imageFormatGroup: imageFormatGroup);
    PigeonOverrides.imageAnalysis_new = ({resolutionSelector, targetRotation, targetFpsRange, outputImageFormat}) =>
        ImageAnalysis.pigeon_new(
          resolutionSelector: _selecteur(_largeurFlux, _hauteurFlux, AspectRatio.ratio16To9),
          targetRotation: targetRotation,
          targetFpsRange: targetFpsRange,
          outputImageFormat: outputImageFormat,
        );
    try {
      // Le flux est créé avant la première attente : l'appel revient ici avec lui.
      return super.initializeCamera(cameraId, imageFormatGroup: imageFormatGroup);
    } finally {
      PigeonOverrides.imageAnalysis_new = null;
    }
  }

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(int cameraId, {CameraImageStreamOptions? options}) {
    if (!_rayon) return super.onStreamedFrameAvailable(cameraId, options: options);
    final vers = StreamController<CameraImageData>(
      onListen: () async {
        await imageAnalysis!.setTargetRotation(await deviceOrientationManager.getDefaultDisplayRotation());
        await imageAnalysis!.setAnalyzer(Analyzer(analyze: (_, image) => _transmettre(image)));
      },
      onCancel: () => imageAnalysis!.clearAnalyzer(),
    );
    cameraImageDataStreamController = vers;
    return vers.stream;
  }

  Future<void> _transmettre(ImageProxy image) async {
    final t = _horloge.elapsedMilliseconds;
    try {
      if (t - _derniereMs < _ecartMinMs) return;
      _derniereMs = t;
      final plans = await image.getPlanes();
      final vers = cameraImageDataStreamController;
      if (vers == null || vers.isClosed) return;
      vers.add(CameraImageData(
        format: CameraImageFormat(ImageFormatGroup.yuv420, raw: image.format),
        width: image.width,
        height: image.height,
        planes: [
          for (final p in plans)
            CameraImagePlane(bytes: p.buffer, bytesPerRow: p.rowStride, bytesPerPixel: p.pixelStride),
        ],
      ));
    } finally {
      await image.close();
    }
  }
}
