import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Une ligne de texte lue sur l'appareil par OCR natif (ML Kit Android / Vision iOS),
/// avec coordonnées normalisées `[0..1]` dans le repère haut-gauche.
class LigneOcrAr {
  final String texte;
  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;

  const LigneOcrAr({
    required this.texte,
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
  });

  double get centreX => (xmin + xmax) * 0.5;
  double get centreY => (ymin + ymax) * 0.5;
  double get largeur => (xmax - xmin).clamp(0.0, 1.0);
  double get hauteur => (ymax - ymin).clamp(0.0, 1.0);

  /// Remappe une ligne lue sur une bande verticale recadrée `[bande.y0..bande.y1]`
  /// vers le repère plein-cadre `[0..1]`.
  LigneOcrAr remapperDepuisBande(({double y0, double y1}) bande) {
    final span = (bande.y1 - bande.y0).clamp(0.05, 1.0);
    return LigneOcrAr(
      texte: texte,
      ymin: (bande.y0 + ymin * span).clamp(0.0, 1.0),
      xmin: xmin,
      ymax: (bande.y0 + ymax * span).clamp(0.0, 1.0),
      xmax: xmax,
    );
  }
}

/// Service léger appelant le pont OCR natif (`com.chatmelier/ocr_ar`) :
/// - Android : Google ML Kit Text Recognition (`20–40 ms` hors-ligne, `0 €`) ;
/// - iOS : Apple Vision `VNRecognizeTextRequest` (`20–40 ms` hors-ligne, `0 €`) ;
/// - Web / tests sans plugin : retourne proprement `[]`.
class OcrArService {
  static const MethodChannel _channel = MethodChannel('com.chatmelier/ocr_ar');

  final Future<List<LigneOcrAr>> Function(Uint8List jpegBytes)? _lecteurTest;

  const OcrArService({Future<List<LigneOcrAr>> Function(Uint8List jpegBytes)? lecteurTest})
      : _lecteurTest = lecteurTest;

  Future<List<LigneOcrAr>> reconnaitreTexte(Uint8List jpegBytes) async {
    if (jpegBytes.isEmpty) return const [];
    final override = _lecteurTest;
    if (override != null) {
      return override(jpegBytes);
    }
    if (kIsWeb) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'reconnaitreTexte',
        {'bytes': jpegBytes},
      );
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
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    } catch (_) {
      return const [];
    }
  }
}

final ocrArServiceProvider = Provider<OcrArService>((ref) => const OcrArService());
