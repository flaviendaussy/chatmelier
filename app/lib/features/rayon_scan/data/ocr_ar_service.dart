import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Un mot d'une ligne, et sa place en largeur : deux mots éloignés sont sur deux bouteilles.
typedef MotOcrAr = ({String texte, double xmin, double xmax});

/// Une ligne de texte lue sur l'appareil par OCR natif (ML Kit Android / Vision iOS),
/// avec coordonnées normalisées `[0..1]` dans le repère haut-gauche.
class LigneOcrAr {
  final String texte;
  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;
  final List<MotOcrAr> mots;

  const LigneOcrAr({
    required this.texte,
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
    this.mots = const [],
  });

  double get centreX => (xmin + xmax) * 0.5;
  double get centreY => (ymin + ymax) * 0.5;
  double get largeur => (xmax - xmin).clamp(0.0, 1.0);
  double get hauteur => (ymax - ymin).clamp(0.0, 1.0);
}

/// La lecture du texte par le téléphone lui-même (`com.chatmelier/ocr_ar`), sans réseau et sans IA :
/// ML Kit sur Android, Vision sur iPhone ; rien sur le web.
class OcrArService {
  static const MethodChannel _channel = MethodChannel('com.chatmelier/ocr_ar');

  const OcrArService();

  /// Ce qu'ont pris les derniers morceaux, en millisecondes : ouvrir la photo, puis la lire. Pour les journaux.
  static final List<({int ouvrir, int lire})> mesures = [];

  /// La première lecture charge le modèle, parfois plusieurs secondes : autant le faire avant la première photo.
  Future<void> prechauffer() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('prechauffer');
    } catch (_) {
      // Pas de lecteur de texte sur cet appareil.
    }
  }

  /// Lit le texte d'une tuile de la photo [chemin]. [tuile] et les lignes rendues sont dans le repère de la photo
  /// entière, dans le bon sens, de `0` à `1`. [echelle] : `0.5` lit quatre fois moins de points, donc bien plus vite.
  Future<List<LigneOcrAr>> lireTuile(String chemin, Rect tuile, {double echelle = 1}) async {
    if (kIsWeb) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>('lireTuile', {
        'chemin': chemin,
        'x0': tuile.left,
        'y0': tuile.top,
        'x1': tuile.right,
        'y1': tuile.bottom,
        'echelle': echelle,
      });
      final out = <LigneOcrAr>[];
      for (final item in raw ?? const []) {
        if (item is! Map) continue;
        if (item['mesure'] case [final num ouvrir, final num lire]) mesures.add((ouvrir: ouvrir.round(), lire: lire.round()));
        if (depuisNatif(item) case final l?) out.add(l);
      }
      if (mesures.length > 60) mesures.removeRange(0, mesures.length - 60);
      return out;
    } catch (_) {
      // Pas de lecteur de texte sur cet appareil : l'IA lira la photo.
      return const [];
    }
  }

  @visibleForTesting
  static LigneOcrAr? depuisNatif(Map<dynamic, dynamic> item) {
    final texte = (item['t'] ?? '').toString().trim();
    double? n(String k) => (item[k] as num?)?.toDouble().clamp(0.0, 1.0);
    final y0 = n('y0'), x0 = n('x0'), y1 = n('y1'), x1 = n('x1');
    if (texte.isEmpty || y0 == null || x0 == null || y1 == null || x1 == null) return null;
    return LigneOcrAr(
      texte: texte,
      ymin: y0,
      xmin: x0,
      ymax: y1,
      xmax: x1,
      mots: [
        for (final m in (item['m'] as List?) ?? const [])
          if (m is List && m.length == 3)
            (texte: '${m[0]}', xmin: (m[1] as num).toDouble(), xmax: (m[2] as num).toDouble()),
      ],
    );
  }
}

final ocrArServiceProvider = Provider<OcrArService>((ref) => const OcrArService());
