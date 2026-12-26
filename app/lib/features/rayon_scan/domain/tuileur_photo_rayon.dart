import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

import '../../../shared/utils/sans_accents.dart';
import 'rayon_scanne.dart';

/// Une bande découpée d'une photo de rayon, prête à être envoyée en parallèle à Gemini.
class BandePhotoRayon {
  final int photoIndex;
  final int bandeIndex;
  final double y0;
  final double y1;
  final double x0;
  final double x1;
  final Uint8List jpegBytes;
  final int largeur;
  final int hauteur;

  const BandePhotoRayon({
    required this.photoIndex,
    required this.bandeIndex,
    required this.y0,
    required this.y1,
    this.x0 = 0.0,
    this.x1 = 1.0,
    required this.jpegBytes,
    required this.largeur,
    required this.hauteur,
  });

  Map<String, dynamic> metadonneesServeur() => {
        'photoIndex': photoIndex,
        'y0': y0,
        'y1': y1,
        'x0': x0,
        'x1': x1,
      };
}

class ResultatTuilagePhoto {
  final int largeurOriginale;
  final int hauteurOriginale;
  final Uint8List apercuJpeg;
  final int largeurApercu;
  final int hauteurApercu;
  final List<BandePhotoRayon> bandes;

  const ResultatTuilagePhoto({
    required this.largeurOriginale,
    required this.hauteurOriginale,
    required this.apercuJpeg,
    required this.largeurApercu,
    required this.hauteurApercu,
    required this.bandes,
  });
}

/// Découpe automatiquement une photo haute résolution de rayon en bandes horizontales
/// légèrement chevauchantes (10 %) pour préserver 100 % de lisibilité sur les étiquettes,
/// millésimes et petits prix e-ink sans figer l'interface (calcul dans un isolat).
class TuileurPhotoRayon {
  TuileurPhotoRayon._();

  static const int largeurMaxBande = 1800;
  static const int dimensionMaxApercu = 1800;
  static const int qualiteJpegBande = 82;
  static const int qualiteJpegApercu = 84;

  /// Version asynchrone hors du fil principal (`compute`).
  static Future<ResultatTuilagePhoto> tuilerEnArrierePlan(
    Uint8List rawBytes, {
    required int photoIndex,
    int maxBandes = 3,
  }) =>
      compute(_tuilerIsole, (rawBytes, photoIndex, maxBandes));

  static ResultatTuilagePhoto _tuilerIsole((Uint8List, int, int) req) =>
      tuiler(req.$1, photoIndex: req.$2, maxBandes: req.$3);

  /// Plan de découpe pur (testable sans image lourde) : retourne des couples `(y0, y1)`.
  static List<(double, double)> planDeBandes({
    required int largeur,
    required int hauteur,
    int maxBandes = 3,
  }) {
    if (maxBandes <= 1 || hauteur < 1100) return const [(0.0, 1.0)];
    final ratioH = largeur > 0 ? hauteur / largeur : 1.0;
    // Photo portrait haute (rayon 4-5 étagères) : 3 bandes avec ~11 % de recouvrement pour garder
    // les étiquettes de prix situées sous chaque étagère dans la même bande que leurs bouteilles.
    if (maxBandes >= 3 && ratioH >= 1.1 && hauteur >= 1800) {
      return const [(0.0, 0.45), (0.34, 0.76), (0.65, 1.0)];
    }
    // Photo paysage (casiers bois / Fine Wine) ou moyenne : 2 bandes avec 12 % de recouvrement.
    if (maxBandes >= 2 && (hauteur >= 1200 || largeur >= 1800)) {
      return const [(0.0, 0.56), (0.44, 1.0)];
    }
    return const [(0.0, 1.0)];
  }

  /// Découpe synchrone (appelée depuis l'isolat ou les tests unitaires).
  static ResultatTuilagePhoto tuiler(
    Uint8List rawBytes, {
    required int photoIndex,
    int maxBandes = 3,
  }) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      return ResultatTuilagePhoto(
        largeurOriginale: 0,
        hauteurOriginale: 0,
        apercuJpeg: rawBytes,
        largeurApercu: 0,
        hauteurApercu: 0,
        bandes: [
          BandePhotoRayon(
            photoIndex: photoIndex,
            bandeIndex: 0,
            y0: 0,
            y1: 1,
            jpegBytes: rawBytes,
            largeur: 0,
            hauteur: 0,
          ),
        ],
      );
    }

    // Corrige l'orientation EXIF si la photo vient de l'appareil photo Android/iOS.
    final source = img.bakeOrientation(decoded);
    final w = source.width;
    final h = source.height;

    // Aperçu net pour l'affichage interactif (pinch-to-zoom) + sauvegarde cache léger.
    img.Image apercu = source;
    if (w > dimensionMaxApercu || h > dimensionMaxApercu) {
      apercu = w >= h
          ? img.copyResize(source, width: dimensionMaxApercu)
          : img.copyResize(source, height: dimensionMaxApercu);
    }
    final apercuJpeg = Uint8List.fromList(img.encodeJpg(apercu, quality: qualiteJpegApercu));

    final plan = planDeBandes(largeur: w, hauteur: h, maxBandes: maxBandes);
    final bandes = <BandePhotoRayon>[];
    for (var i = 0; i < plan.length; i++) {
      final (y0, y1) = plan[i];
      final topPx = (y0 * h).round().clamp(0, math.max(0, h - 1)).toInt();
      final botPx = (y1 * h).round().clamp(topPx + 1, h).toInt();
      final cropH = botPx - topPx;

      img.Image strip = plan.length == 1
          ? source
          : img.copyCrop(source, x: 0, y: topPx, width: w, height: cropH);
      if (strip.width > largeurMaxBande) {
        strip = img.copyResize(strip, width: largeurMaxBande);
      }
      final bytes = Uint8List.fromList(img.encodeJpg(strip, quality: qualiteJpegBande));
      bandes.add(BandePhotoRayon(
        photoIndex: photoIndex,
        bandeIndex: i,
        y0: topPx / h,
        y1: botPx / h,
        jpegBytes: bytes,
        largeur: strip.width,
        hauteur: strip.height,
      ));
    }

    return ResultatTuilagePhoto(
      largeurOriginale: w,
      hauteurOriginale: h,
      apercuJpeg: apercuJpeg,
      largeurApercu: apercu.width,
      hauteurApercu: apercu.height,
      bandes: bandes,
    );
  }

  /// Fusionne les doublons causés par le recouvrement de 10 % entre bandes et par les
  /// facings identiques côte à côte sur la même photo.
  static List<BouteilleEnRayon> dedupliquer(List<BouteilleEnRayon> brutes) {
    final retenues = <BouteilleEnRayon>[];
    for (final candidate in brutes) {
      final candidateSerree = candidate.boite != null
          ? candidate.copyWith(boite: serrerBoiteUneBouteille(candidate.boite!))
          : candidate;
      final indexExistant = retenues.indexWhere((e) => _estDoublon(e, candidateSerree));
      if (indexExistant == -1) {
        retenues.add(candidateSerree);
      } else {
        retenues[indexExistant] = _fusionner(retenues[indexExistant], candidateSerree);
      }
    }
    return retenues;
  }

  /// Empêche une boîte trop large (ex. 3–4 facings fusionnés par l'IA) d'englober des vins voisins :
  /// recentre la largeur autour d'une seule bouteille réaliste tout en gardant la hauteur exacte.
  static BoiteBouteille serrerBoiteUneBouteille(BoiteBouteille b) {
    final w = b.largeur;
    final h = b.hauteur;
    final maxW = math.min(0.18, math.max(0.085, h * 0.52));
    if (w <= maxW) return b;
    final cx = (b.xmin + b.xmax) / 2;
    final demi = maxW / 2;
    return BoiteBouteille(
      ymin: b.ymin,
      xmin: (cx - demi).clamp(0.0, 1.0 - maxW).toDouble(),
      ymax: b.ymax,
      xmax: (cx + demi).clamp(maxW, 1.0).toDouble(),
    );
  }

  static bool _estDoublon(BouteilleEnRayon a, BouteilleEnRayon b) {
    if (!_memeIdentite(a, b)) return false;
    // Sur deux photos différentes d'un même rayon : on déduplique aussi si même nom+producteur+millésime.
    if (a.photoIndex != b.photoIndex) {
      return a.vin.vintage == b.vin.vintage;
    }
    final ba = a.boite;
    final bb = b.boite;
    if (ba == null || bb == null) return true;
    // Recouvrement de bande (IoU > 0.22) ou facings voisins sur la même étagère (écart Y < 14 %, X < 26 %).
    if (ba.iou(bb) >= 0.22) return true;
    final dx = (ba.centre.dx - bb.centre.dx).abs();
    final dy = (ba.centre.dy - bb.centre.dy).abs();
    return dy <= 0.14 && dx <= 0.26;
  }

  static bool _memeIdentite(BouteilleEnRayon a, BouteilleEnRayon b) {
    if (a.vin.vintage != null && b.vin.vintage != null && a.vin.vintage != b.vin.vintage) {
      return false;
    }
    if (a.vin.wineType != b.vin.wineType) return false;
    final na = _cleTexte('${a.vin.producer} ${a.vin.name}');
    final nb = _cleTexte('${b.vin.producer} ${b.vin.name}');
    if (na.isEmpty || nb.isEmpty) return false;
    if (na == nb) return true;
    final motsA = _motsSignificatifs(na);
    final motsB = _motsSignificatifs(nb);
    if (motsA.isEmpty || motsB.isEmpty) return false;
    final communs = motsA.intersection(motsB).length;
    final minLen = math.min(motsA.length, motsB.length);
    return communs >= 2 && communs / minLen >= 0.75;
  }

  static BouteilleEnRayon _fusionner(BouteilleEnRayon a, BouteilleEnRayon b) {
    // Garde l'entrée la plus complète (prix + promo + commentaire + boîte).
    final scoreA = _completude(a);
    final scoreB = _completude(b);
    final base = scoreA >= scoreB ? a : b;
    final autre = identical(base, a) ? b : a;
    final memePhoto = a.photoIndex == b.photoIndex;
    final chevauchementBande = memePhoto && a.boite != null && b.boite != null && a.boite!.iou(b.boite!) >= 0.22;

    final boiteFusionnee = memePhoto && a.boite != null && b.boite != null
        ? serrerBoiteUneBouteille(base.boite!)
        : (base.boite != null ? serrerBoiteUneBouteille(base.boite!) : autre.boite);

    final facings = chevauchementBande
        ? math.max(a.nbFacings, b.nbFacings)
        : (memePhoto ? (a.nbFacings + b.nbFacings).clamp(1, 12).toInt() : math.max(a.nbFacings, b.nbFacings));

    return base.copyWith(
      vin: base.vin.bottlePrice != null ? base.vin : base.vin.copyWith(bottlePrice: autre.vin.bottlePrice),
      boite: boiteFusionnee,
      prixBarre: base.prixBarre ?? autre.prixBarre,
      mentionPromo: base.mentionPromo ?? autre.mentionPromo,
      nbFacings: facings,
      estMarqueDistributeur: base.estMarqueDistributeur || autre.estMarqueDistributeur,
      cleVin: base.cleVin ?? autre.cleVin,
      prixConstateMedian: base.prixConstateMedian ?? autre.prixConstateMedian,
      prixConstateMin: base.prixConstateMin ?? autre.prixConstateMin,
      nbObservationsComm: base.nbObservationsComm ?? autre.nbObservationsComm,
    );
  }

  static int _completude(BouteilleEnRayon x) {
    var s = 0;
    if (x.vin.bottlePrice != null) s += 3;
    if (x.aUnePromo) s += 2;
    if (x.boite != null) s += 2;
    if (x.vin.producer.trim().isNotEmpty) s += 2;
    if (x.vin.vintage != null) s += 1;
    if ((x.vin.appellation ?? '').trim().isNotEmpty) s += 1;
    return s;
  }

  static String _cleTexte(String s) =>
      sansAccents(s).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static Set<String> _motsSignificatifs(String nettoye) {
    const vides = {
      'le', 'la', 'les', 'de', 'du', 'des', 'd', 'et', 'en', 'au', 'aux',
      'domaine', 'chateau', 'clos', 'maison', 'cuvee', 'vin', 'wine',
      'rouge', 'blanc', 'rose', 'red', 'white',
    };
    return {
      for (final m in nettoye.split(' '))
        if (m.length >= 3 && !vides.contains(m)) m,
    };
  }
}
