import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/detecteur_contours_bouteilles.dart';
import 'ocr_ar_service.dart';

/// Service natif Web-safe de détection neuronale de bouteilles / étiquettes :
/// - **Android** : Google LiteRT `EfficientDet-Lite0` (COCO `bottle`) en mémoire embarquée (`0 €`, hors-ligne) ;
/// - **iOS** : Apple `Vision` (`VNDetectRectanglesRequest`, zéro CocoaPods) ;
/// - **Web / tests** : retourne silencieusement `actif: false, contours: []` (ou `null` pour `analyserTrameAr`).
class DetecteurBouteillesArService {
  static const MethodChannel _channel = MethodChannel('com.chatmelier/detecteur_ar');

  bool _indisponible = false;
  bool _fusionIndisponible = false;

  bool get estDisponible => !kIsWeb && !_indisponible;

  static List<ContourBouteilleDetecte> _parserBoites(List<dynamic>? raw) {
    if (raw == null || raw.isEmpty) return const [];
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
    return out;
  }

  static List<LigneOcrAr> _parserLignes(List<dynamic>? raw) {
    if (raw == null || raw.isEmpty) return const [];
    final out = <LigneOcrAr>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final texte = (item['t'] ?? '').toString().trim();
      if (texte.isEmpty) continue;
      final y0 = (item['y0'] as num?)?.toDouble();
      final x0 = (item['x0'] as num?)?.toDouble();
      final y1 = (item['y1'] as num?)?.toDouble();
      final x1 = (item['x1'] as num?)?.toDouble();
      if (y0 == null || x0 == null || y1 == null || x1 == null) continue;
      out.add(LigneOcrAr(
        texte: texte,
        ymin: y0.clamp(0.0, 1.0),
        xmin: x0.clamp(0.0, 1.0),
        ymax: y1.clamp(0.0, 1.0),
        xmax: x1.clamp(0.0, 1.0),
      ));
    }
    return out;
  }

  /// AR V17 : Appel natif fusionné (`1 seul` passage `MethodChannel`, `1 seul` décodage `Bitmap`/`CGImage`)
  /// exécutant détecteur de bouteilles ET OCR en parallèle. Retourne `null` sur Web / indisponible pour
  /// repli transparent vers les 2 appels séparés.
  Future<({bool detecteurActif, List<ContourBouteilleDetecte> boites, List<LigneOcrAr> lignes})?>
      analyserTrameAr(Uint8List jpegBytes) async {
    if (kIsWeb || _fusionIndisponible || _indisponible || jpegBytes.isEmpty) return null;
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'analyserTrameAr',
        {'bytes': jpegBytes},
      );
      if (raw == null) return null;
      return (
        detecteurActif: true,
        boites: _parserBoites(raw['boites'] as List<dynamic>?),
        lignes: _parserLignes(raw['lignes'] as List<dynamic>?),
      );
    } on MissingPluginException {
      _fusionIndisponible = true;
      return null;
    } on PlatformException {
      _fusionIndisponible = true;
      return null;
    } catch (_) {
      return null;
    }
  }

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
      return (actif: true, contours: _parserBoites(raw));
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
