import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/detecteur_contours_bouteilles.dart';

/// Service natif Web-safe de détection neuronale de bouteilles / étiquettes :
/// - **Android** : Google LiteRT `EfficientDet-Lite0` (COCO `bottle`) en mémoire embarquée (`0 €`, hors-ligne) ;
/// - **iOS** : Apple `Vision` (`VNDetectRectanglesRequest`, zéro CocoaPods) ;
/// - **Web / tests** : retourne silencieusement `actif: false, contours: []`.
class DetecteurBouteillesArService {
  static const MethodChannel _channel = MethodChannel('com.chatmelier/detecteur_ar');

  bool _indisponible = false;

  bool get estDisponible => !kIsWeb && !_indisponible;

  /// Appelle le détecteur natif et distingue explicitement :
  /// - `actif: true` avec `contours: []` (le réseau neuronal tourne et ne voit AUCUNE bouteille : chips/sol/mur !) ;
  /// - `actif: false` (Web, canal indisponible ou erreur plateforme → repli heuristique autorisé).
  Future<({bool actif, List<ContourBouteilleDetecte> contours})> detecterBouteillesAvecStatut(
    Uint8List jpegBytes,
  ) async {
    if (kIsWeb || _indisponible || jpegBytes.isEmpty) {
      return (actif: false, contours: const <ContourBouteilleDetecte>[]);
    }
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'detecterBouteilles',
        {'bytes': jpegBytes},
      );
      if (raw == null) {
        return (actif: false, contours: const <ContourBouteilleDetecte>[]);
      }
      final out = <ContourBouteilleDetecte>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final x0 = (item['x0'] as num?)?.toDouble();
        final y0 = (item['y0'] as num?)?.toDouble();
        final x1 = (item['x1'] as num?)?.toDouble();
        final y1 = (item['y1'] as num?)?.toDouble();
        final s = (item['s'] as num?)?.toDouble() ?? 0.0;
        if (x0 == null || y0 == null || x1 == null || y1 == null) continue;
        if (!x0.isFinite || !y0.isFinite || !x1.isFinite || !y1.isFinite || !s.isFinite) continue;
        final cx0 = x0.clamp(0.0, 1.0);
        final cy0 = y0.clamp(0.0, 1.0);
        final cx1 = x1.clamp(0.0, 1.0);
        final cy1 = y1.clamp(0.0, 1.0);
        if (cx1 - cx0 < 0.02 || cy1 - cy0 < 0.06) continue;
        final h = cy1 - cy0;
        final ly0 = ((item['ly0'] as num?)?.toDouble() ?? (cy0 + 0.28 * h)).clamp(cy0, cy1);
        final ly1 = ((item['ly1'] as num?)?.toDouble() ?? (cy0 + 0.80 * h)).clamp(ly0, cy1);
        out.add(ContourBouteilleDetecte(
          xmin: cx0,
          ymin: cy0,
          xmax: cx1,
          ymax: cy1,
          labelYmin: ly0,
          labelYmax: ly1,
          confiance: s.clamp(0.0, 1.0),
          estNeural: true,
        ));
      }
      return (actif: true, contours: out);
    } on MissingPluginException {
      _indisponible = true;
      return (actif: false, contours: const <ContourBouteilleDetecte>[]);
    } on PlatformException {
      _indisponible = true;
      return (actif: false, contours: const <ContourBouteilleDetecte>[]);
    } catch (_) {
      return (actif: false, contours: const <ContourBouteilleDetecte>[]);
    }
  }

  Future<List<ContourBouteilleDetecte>> detecterBouteilles(Uint8List jpegBytes) async {
    final res = await detecterBouteillesAvecStatut(jpegBytes);
    return res.contours;
  }
}

final detecteurBouteillesArServiceProvider = Provider<DetecteurBouteillesArService>((ref) {
  return DetecteurBouteillesArService();
});
