import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../data/rayon_scan_service.dart';
import '../domain/rayon_scanne.dart';

/// La photo d'un rayon, à la finesse qu'un écran sait montrer.
///
/// Une vraie photo a douze millions de points : ouverte telle quelle, elle prend cinquante mégaoctets de mémoire.
ImageProvider? imageDuRayon(PhotoDuRayon? photo) {
  if (photo == null || photo.cheminLocal.isEmpty) return null;
  final ImageProvider image;
  if (photo.cheminLocal.startsWith('mem://')) {
    final octets = RayonScanService.apercuEnMemoire(photo.cheminLocal);
    if (octets == null) return null;
    image = MemoryImage(octets);
  } else {
    if (kIsWeb) return null;
    final f = File(photo.cheminLocal);
    if (!f.existsSync()) return null;
    image = FileImage(f);
  }
  return ResizeImage(image, width: 2048, height: 2048, policy: ResizeImagePolicy.fit);
}
