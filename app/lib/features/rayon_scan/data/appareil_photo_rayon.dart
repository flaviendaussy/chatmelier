import 'dart:async';
import 'dart:io' show File, Platform;

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart' show CameraPlatform;
import 'package:flutter/foundation.dart' show kIsWeb;

import '../../../shared/utils/app_logger.dart';

/// L'appareil photo de la Loupe : de vraies photos du rayon, sans arrêter le viseur, sans flash et sans bruit.
class AppareilPhotoRayon {
  final CameraController _camera;
  AppareilPhotoRayon(this._camera);

  bool _indisponible = false;
  int _echecs = 0;

  /// `false` : cet appareil ne sait pas, ou plus. La Loupe lit alors une image du viseur.
  bool get disponible => !_indisponible && _camera.value.isInitialized;
  bool get occupe => _camera.value.isTakingPicture;

  /// Sur iPhone, demander une qualité est le signal de la photo entière et silencieuse
  /// (packages/camera_avfoundation).
  Future<void> preparer({required bool torche}) async {
    try {
      if (_surIphone) await CameraPlatform.instance.setJpegImageQuality(_camera.cameraId, 90);
      if (!torche) await _camera.setFlashMode(FlashMode.off);
    } catch (e) {
      AppLogger.info('RAYON_AR', 'Réglage de la photo ignoré : $e');
    }
  }

  /// Rend l'appareil au mode photo ordinaire.
  Future<void> relacher() => _qualite(100);

  /// Toujours la photo entière et silencieuse, mais l'iPhone la pose aussi longtemps qu'il veut.
  Future<void> poserLibrement() => _qualite(95);

  Future<void> _qualite(int q) async {
    if (!_surIphone || !_camera.value.isInitialized) return;
    try {
      await CameraPlatform.instance.setJpegImageQuality(_camera.cameraId, q);
    } catch (_) {
      // La caméra se ferme : rien à rendre.
    }
  }

  static bool get _surIphone => !kIsWeb && Platform.isIOS;

  /// Le fichier JPEG de la photo, ou `null`. À supprimer une fois lu.
  Future<String?> photographier() async {
    if (!disponible || occupe) return null;
    final prise = _camera.takePicture();
    try {
      final f = await prise.timeout(const Duration(seconds: 5));
      _echecs = 0;
      return f.path;
    } catch (e) {
      // Elle arrivera peut-être encore, pour personne.
      if (e is TimeoutException) unawaited(prise.then((f) => File(f.path).delete().then((_) {}), onError: (_) {}));
      _echecs++;
      _indisponible = _echecs >= 2 || (e is CameraException && e.code == 'ShutterSoundRequired');
      AppLogger.info('RAYON_AR', 'Photo du rayon impossible${_indisponible ? ', le viseur prend le relais' : ''} : $e');
      return null;
    }
  }
}
