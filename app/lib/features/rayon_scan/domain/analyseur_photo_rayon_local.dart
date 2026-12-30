import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../menu_scan/domain/cellar_bridge.dart';
import '../data/cache_collectif_rayon.dart';
import '../data/ocr_ar_service.dart';
import 'detecteur_contours_bouteilles.dart';
import 'empreinte_etiquette.dart';
import 'moteur_reconnaissance_locale_ar.dart';
import 'rayon_scanne.dart';
import 'tuileur_photo_rayon.dart';

/// Signature testable d'analyse native fusionnée d'une bande photo (détection bouteilles + OCR).
typedef AnalyseurTramePhotoFn = Future<({
  List<ContourBouteilleDetecte> boites,
  List<LigneOcrAr> lignes,
})?> Function(Uint8List jpeg);

/// Colonne OCR détectée dans une bande photo mais non reconnue localement (candidate Étage 2 serveur `0 €`).
class ColonnePhotoInconnue {
  final int photoIndex;
  final int bandeIndex;
  final ColonneOcrBouteille colonne; // boîte déjà projetée en coordonnées [0..1] de la photo complète
  final List<double>? empreinteVisuelle;

  const ColonnePhotoInconnue({
    required this.photoIndex,
    required this.bandeIndex,
    required this.colonne,
    this.empreinteVisuelle,
  });
}

/// Bilan de couverture locale d'une bande photo.
class BilanBandePhotoLocal {
  final int bandeIndex;
  final int nbDetectees;
  final int nbReconnuesLocal;
  final int nbInconnues;
  final bool completementCouverte;

  const BilanBandePhotoLocal({
    required this.bandeIndex,
    required this.nbDetectees,
    required this.nbReconnuesLocal,
    required this.nbInconnues,
    required this.completementCouverte,
  });
}

/// Résultat global de l'Étage 1 (100 % local / offline) sur les bandes d'une photo de rayon.
class ResultatAnalysePhotoLocale {
  final List<BouteilleEnRayon> bouteilles;
  final List<ColonnePhotoInconnue> colonnesInconnues;
  final List<BilanBandePhotoLocal> bilansBandes;
  final int dureeMs;

  const ResultatAnalysePhotoLocale({
    required this.bouteilles,
    required this.colonnesInconnues,
    required this.bilansBandes,
    required this.dureeMs,
  });
}

/// Moteur Dart pur / Web-safe d'analyse locale multi-bandes pour le mode Photo complet.
///
/// Étage 1 : exécute le détecteur natif (EfficientDet-Lite0 / Apple Vision) + OCR sur chaque bande
/// nette de 1536 px, reconnaît instantanément les bouteilles présentes dans la Cave/Journal,
/// le cache local (2 500 vins) et l'encyclopédie embarquée (1 060 domaines), extrait leurs
/// empreintes 48 floats pour la passe serveur `pg_trgm`/`pgvector` (Étage 2), et détermine
/// prudemment quelles bandes doivent encore passer par Gemini (Étage 3).
class AnalyseurPhotoRayonLocal {
  AnalyseurPhotoRayonLocal._();

  /// Projette une boîte normalisée `[0..1]` d'une bande découpée vers `[0..1]` de la photo complète.
  static BoiteBouteille projeterBoite(BoiteBouteille locale, BandePhotoRayon bande) {
    final dy = (bande.y1 - bande.y0).clamp(0.01, 1.0).toDouble();
    final dx = (bande.x1 - bande.x0).clamp(0.01, 1.0).toDouble();
    return BoiteBouteille(
      ymin: (bande.y0 + locale.ymin * dy).clamp(0.0, 1.0).toDouble(),
      ymax: (bande.y0 + locale.ymax * dy).clamp(0.0, 1.0).toDouble(),
      xmin: (bande.x0 + locale.xmin * dx).clamp(0.0, 1.0).toDouble(),
      xmax: (bande.x0 + locale.xmax * dx).clamp(0.0, 1.0).toDouble(),
    );
  }

  /// Lance la passe locale Étage 1 sur toutes les [bandes] (tolère tout échec plateforme/Web).
  static Future<ResultatAnalysePhotoLocale> analyserBandes({
    required List<BandePhotoRayon> bandes,
    required ContexteDeCave contexteCave,
    required List<EntreeCacheVisuelRayon> entreesCache,
    AnalyseurTramePhotoFn? analyseurNatif,
    bool extraireEmpreintes = true,
  }) async {
    final debut = DateTime.now();
    if (bandes.isEmpty || analyseurNatif == null) {
      return ResultatAnalysePhotoLocale(
        bouteilles: const [],
        colonnesInconnues: const [],
        bilansBandes: [
          for (var i = 0; i < bandes.length; i++)
            BilanBandePhotoLocal(
              bandeIndex: i,
              nbDetectees: 0,
              nbReconnuesLocal: 0,
              nbInconnues: 0,
              completementCouverte: false,
            ),
        ],
        dureeMs: DateTime.now().difference(debut).inMilliseconds,
      );
    }

    final toutesReconnues = <BouteilleEnRayon>[];
    final toutesInconnues = <ColonnePhotoInconnue>[];
    final bilans = <BilanBandePhotoLocal>[];

    for (var i = 0; i < bandes.length; i++) {
      final bande = bandes[i];
      ({List<ContourBouteilleDetecte> boites, List<LigneOcrAr> lignes})? trame;
      try {
        trame = await analyseurNatif(bande.jpegBytes);
      } catch (_) {
        trame = null;
      }
      if (trame == null || (trame.lignes.isEmpty && trame.boites.isEmpty)) {
        bilans.add(BilanBandePhotoLocal(
          bandeIndex: i,
          nbDetectees: 0,
          nbReconnuesLocal: 0,
          nbInconnues: 0,
          completementCouverte: false,
        ));
        continue;
      }

      img.Image? imageDecodee;
      if (extraireEmpreintes && bande.jpegBytes.isNotEmpty) {
        try {
          imageDecodee = img.decodeJpg(bande.jpegBytes);
        } catch (_) {
          imageDecodee = null;
        }
      }
      final cacheEmpreintes = <String, List<double>?>{};
      List<double>? empreintePour(BoiteBouteille b) {
        if (imageDecodee == null) return null;
        final cle = '${b.xmin.toStringAsFixed(2)}_${b.ymin.toStringAsFixed(2)}_${b.xmax.toStringAsFixed(2)}_${b.ymax.toStringAsFixed(2)}';
        return cacheEmpreintes.putIfAbsent(
          cle,
          () => EmpreinteEtiquette.extraireDepuisImage(imageDecodee!, b),
        );
      }

      final reconnuesBande = MoteurReconnaissanceLocaleAr.reconnaitreBouteilles(
        lignes: trame.lignes,
        contours: trame.boites,
        ancresExistantes: const [],
        contexteCave: contexteCave,
        entreesCache: entreesCache,
        extracteurEmpreinteColonne: imageDecodee != null ? empreintePour : null,
      );

      for (final b in reconnuesBande) {
        toutesReconnues.add(b.copyWith(
          photoIndex: bande.photoIndex,
          boite: b.boite != null ? projeterBoite(b.boite!, bande) : null,
        ));
      }

      final colonnes = MoteurReconnaissanceLocaleAr.regrouperLignesParBouteille(
        trame.lignes,
        trame.boites,
      );
      var nbInconnuesBande = 0;
      for (final col in colonnes) {
        final textePropre = col.texte.trim();
        if (textePropre.length < 4) continue;
        final cx = col.boite.xmin + col.boite.largeur * 0.5;
        final cy = col.boite.ymin + col.boite.hauteur * 0.45;
        final dejaReconnue = reconnuesBande.any((b) {
          final bb = b.boite;
          if (bb == null) return false;
          final bcx = bb.xmin + bb.largeur * 0.5;
          final bcy = bb.ymin + bb.hauteur * 0.45;
          return (bcx - cx).abs() <= 0.065 && (bcy - cy).abs() <= 0.14;
        });
        if (dejaReconnue) continue;

        nbInconnuesBande++;
        final emp = empreintePour(col.boite);
        final boiteProjetee = projeterBoite(col.boite, bande);
        toutesInconnues.add(ColonnePhotoInconnue(
          photoIndex: bande.photoIndex,
          bandeIndex: i,
          colonne: ColonneOcrBouteille(
            boite: boiteProjetee,
            lignes: col.lignes,
            texte: col.texte,
            millesime: col.millesime,
            couleurIndice: col.couleurIndice,
            prixLu: col.prixLu,
            prixBarreLu: col.prixBarreLu,
            mentionPromoLue: col.mentionPromoLue,
            promoLotLu: col.promoLotLu,
          ),
          empreinteVisuelle: emp,
        ));
      }

      final nbDetectees = math.max(trame.boites.length, colonnes.length);
      final couverte = nbDetectees >= 4 && reconnuesBande.length >= nbDetectees && nbInconnuesBande == 0;
      bilans.add(BilanBandePhotoLocal(
        bandeIndex: i,
        nbDetectees: nbDetectees,
        nbReconnuesLocal: reconnuesBande.length,
        nbInconnues: nbInconnuesBande,
        completementCouverte: couverte,
      ));
    }

    final dedupliquees = TuileurPhotoRayon.dedupliquer(toutesReconnues);
    return ResultatAnalysePhotoLocale(
      bouteilles: dedupliquees,
      colonnesInconnues: toutesInconnues,
      bilansBandes: bilans,
      dureeMs: DateTime.now().difference(debut).inMilliseconds,
    );
  }

  /// Retourne uniquement les bandes qui doivent encore être envoyées à Gemini (Étage 3).
  static List<BandePhotoRayon> filtrerBandesPourGemini({
    required List<BandePhotoRayon> bandesEnvoyees,
    required List<BilanBandePhotoLocal> bilansBandes,
    Set<int> bandesCompleteesParServeurOcr = const {},
  }) {
    final parIdx = {for (final b in bilansBandes) b.bandeIndex: b};
    final out = <BandePhotoRayon>[];
    for (var i = 0; i < bandesEnvoyees.length; i++) {
      final bilan = parIdx[i];
      if (bilan == null) {
        out.add(bandesEnvoyees[i]);
        continue;
      }
      if (bilan.completementCouverte || bandesCompleteesParServeurOcr.contains(i)) {
        continue;
      }
      out.add(bandesEnvoyees[i]);
    }
    return out;
  }
}
