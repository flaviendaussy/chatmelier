import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/services/accord_ia.dart';
import '../../../shared/services/fonctions_ia.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../menu_scan/domain/menu_flagging_engine.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../domain/rayon_scanne.dart';
import '../domain/tuileur_photo_rayon.dart';
import 'rayons_recents_store.dart';

final rayonScanServiceProvider = Provider<RayonScanService>((ref) {
  final client = ref.read(supabaseProvider);
  return RayonScanService(FonctionsIa(client));
});

/// Photo brute prête à être tuilée et analysée (V1 : 1 à 3 clichés ; V2 : keyframes vidéo).
class SourcePhotoRayon {
  final String? chemin;
  final Uint8List? octets;

  const SourcePhotoRayon({this.chemin, this.octets});
}

/// Résultat léger d'une tranche unique en mode Loupe AR Live (`mode: 'rayon_ar'`).
class ResultatZoneAr {
  final List<BouteilleEnRayon> bouteilles;
  final String? devise;
  final int dureeMs;
  final Uint8List photoJpeg;

  const ResultatZoneAr({
    required this.bouteilles,
    this.devise,
    required this.dureeMs,
    required this.photoJpeg,
  });

  bool get reseauLent => dureeMs >= 9500;
}

/// Service d'analyse d'un rayon de supermarché / caviste :
/// 1. Découpe chaque photo haute-res en 2–3 bandes chevauchantes (dans un isolat) ;
/// 2. Envoie les bandes en UNE requête `scan-menu` (`mode: 'rayon'`) — 1 seul quota IA ;
/// 3. Reconstruit les bouteilles avec `box_2d`, prix/promo, facings, MDD et déduplique.
class RayonScanService {
  final FonctionsIa _ia;

  /// Enregistre les octets d'aperçu en mémoire pour le web ou un essai sans disque.
  static final Map<String, Uint8List> _apercusMemoire = {};

  static Uint8List? apercuEnMemoire(String cle) => _apercusMemoire[cle];

  /// Met en cache un aperçu photo en mémoire (ex. « Figer l'écran » en mode Loupe AR).
  static void enregistrerApercuMemoire(String cle, Uint8List bytes) => _enregistrerMemoire(cle, bytes);

  @visibleForTesting
  static void enregistrerApercuPourTest(String cle, Uint8List bytes) => _enregistrerMemoire(cle, bytes);

  RayonScanService(this._ia);

  /// Analyse 1 à 5 photos/sections d'un rayon (V1 photo ou V2 balayage continu)
  /// et retourne le [RayonScanne] prêt à être enrichi localement.
  Future<RayonScanne> analyserPhotos({
    required List<SourcePhotoRayon> sources,
    String languageCode = 'fr',
    String? nomMagasinHint,
    String? platInitial,
    double? budgetMaxInitial,
    bool estBalayage = false,
    void Function(String etape)? onEtape,
  }) async {
    if (sources.isEmpty) {
      throw ErreurDite(tr('Prenez au moins une photo du rayon.', 'Take at least one photo of the shelf.'));
    }
    if (!await AccordIa.obtenir()) throw ErreurDite(AccordIa.refus);

    final rayonId = const Uuid().v4();
    final limiteSources = sources.take(5).toList();
    // Budget serveur de 6 bandes en parallèle sur 1 seul quota IA :
    // 1–2 photos → 3 bandes/photo ; 3 photos → 2 bandes/photo ; 4–5 sections (V2 balayage) → 1 vue nette/section.
    final maxBandesParPhoto = limiteSources.length >= 4
        ? 1
        : (limiteSources.length == 3 ? 2 : 3);

    onEtape?.call(tr('Découpage haute précision des étagères…', 'Preparing high-clarity shelf strips…'));

    // Tuilage et compression de toutes les photos en parallèle sur les cœurs CPU disponibles
    // (3–4× plus rapide en mode multi-photos et Balayage 5 sections).
    final tuiles = await Future.wait([
      for (var i = 0; i < limiteSources.length; i++)
        () async {
          final rawBytes = await _lireOctets(limiteSources[i]);
          final resultat = await TuileurPhotoRayon.tuilerEnArrierePlan(
            rawBytes,
            photoIndex: i,
            maxBandes: maxBandesParPhoto,
          );
          final cleMemoire = 'mem://$rayonId/$i';
          _enregistrerMemoire(cleMemoire, resultat.apercuJpeg);
          final cheminDisque = await RayonsRecentsStore.enregistrerApercuPhoto(rayonId, i, resultat.apercuJpeg);
          final meta = PhotoDuRayon(
            index: i,
            cheminLocal: cheminDisque.isNotEmpty ? cheminDisque : cleMemoire,
            largeur: resultat.largeurApercu > 0 ? resultat.largeurApercu : resultat.largeurOriginale,
            hauteur: resultat.hauteurApercu > 0 ? resultat.hauteurApercu : resultat.hauteurOriginale,
          );
          return (meta: meta, bandes: resultat.bandes);
        }(),
    ]);

    final photosMeta = [for (final t in tuiles) t.meta];
    final toutesBandes = [for (final t in tuiles) ...t.bandes];

    final bandesEnvoyees = toutesBandes.take(6).toList();
    onEtape?.call(tr(
      'Lecture des étiquettes, prix et promotions ({n} zones)…',
      'Reading labels, prices and promos ({n} zones)…',
      {'n': bandesEnvoyees.length},
    ));

    final corps = <String, dynamic>{
      'mode': 'rayon',
      'languageCode': languageCode,
      'imagesBase64': [for (final b in bandesEnvoyees) base64Encode(b.jpegBytes)],
      'bandes': [for (final b in bandesEnvoyees) b.metadonneesServeur()],
    };

    final rep = await _ia.appeler('scan-menu', corps, delai: const Duration(seconds: 120));
    if (!rep.ok) {
      if (rep.limiteAtteinte) {
        throw LimiteIaAtteinte(limite: rep.limite, anonyme: rep.anonyme);
      }
      if (rep.sansAccord) {
        throw ErreurDite(AccordIa.refus);
      }
      throw ErreurDite(rep.erreur == 'reseau'
          ? tr('Connexion interrompue devant le rayon. Réessayez dans un instant.',
              'Connection dropped in the aisle. Try again in a moment.')
          : tr('Impossible de lire ce rayon pour le moment. Rapprochez-vous ou vérifiez l\'éclairage.',
              'Couldn\'t read this shelf right now. Move closer or check the lighting.'));
    }

    final donnees = rep.donnees!;
    final devise = ScannedMenu.normaliserDevise(donnees['currency']);
    final nomMagasin = _nonVide(nomMagasinHint) ?? _nonVide(donnees['restaurant_name']?.toString());
    final bruts = (donnees['wines'] as List?) ?? const [];

    onEtape?.call(tr('Croisement avec votre palais, votre cave et vos envies…',
        'Matching with your palate, cellar and wishlist…'));

    final extraites = parserBouteillesServeur(bruts, devise: devise);
    final dedupliquees = TuileurPhotoRayon.dedupliquer(extraites);

    // Applique les badges éditoriaux (Pépite / Bonne affaire) avec plafonds sains.
    final vinsFlagges = MenuFlaggingEngine.applyFlags([for (final b in dedupliquees) b.vin], null);
    final finales = [
      for (var i = 0; i < dedupliquees.length; i++) dedupliquees[i].copyWith(vin: vinsFlagges[i]),
    ];

    AppLogger.info('RAYON_SCAN',
        'Rayon analysé : ${photosMeta.length} photo(s), ${bandesEnvoyees.length} bande(s) -> ${finales.length} bouteille(s) uniques');

    return RayonScanne(
      id: rayonId,
      nomMagasin: nomMagasin,
      scanneLe: DateTime.now(),
      devise: devise,
      photos: photosMeta,
      bouteilles: finales,
      platInitial: _nonVide(platInitial),
      budgetMaxInitial: budgetMaxInitial,
      estBalayage: estBalayage || photosMeta.length >= 2,
    );
  }

  /// Analyse rapide d'une zone unique de viseur pour la V3 « Loupe AR Live » (`mode: 'rayon_ar'`).
  ///
  /// Compresse la capture à `1280 px` (~150–200 Ko) hors du fil principal, envoie sans prose
  /// longue pour viser 2,5–4,5 s, et remonte la latence mesurée pour détecter un réseau lent.
  Future<ResultatZoneAr> analyserZoneAr({
    required Uint8List rawBytes,
    String languageCode = 'fr',
  }) async {
    if (!await AccordIa.obtenir()) throw ErreurDite(AccordIa.refus);
    final jpeg = await compute(_redimensionnerPourAr, rawBytes);
    final debut = DateTime.now();
    final rep = await _ia.appeler(
      'scan-menu',
      {
        'mode': 'rayon_ar',
        'languageCode': languageCode,
        'imagesBase64': [base64Encode(jpeg)],
        'bandes': [const {'photoIndex': 0, 'y0': 0.0, 'y1': 1.0, 'x0': 0.0, 'x1': 1.0}],
      },
      delai: const Duration(seconds: 35),
    );
    final dureeMs = DateTime.now().difference(debut).inMilliseconds;
    if (!rep.ok) {
      if (rep.limiteAtteinte) {
        throw LimiteIaAtteinte(limite: rep.limite, anonyme: rep.anonyme);
      }
      if (rep.sansAccord) {
        throw ErreurDite(AccordIa.refus);
      }
      throw ErreurDite(tr('Réseau trop lent ou instable pour la Loupe AR.',
          'Network too slow or unstable for Live AR Loupe.'));
    }
    final donnees = rep.donnees!;
    final devise = ScannedMenu.normaliserDevise(donnees['currency']);
    final bruts = (donnees['wines'] as List?) ?? const [];
    final extraites = parserBouteillesServeur(bruts, devise: devise);
    final dedupliquees = TuileurPhotoRayon.dedupliquer(extraites);
    AppLogger.info('RAYON_AR', 'Zone AR lue en ${dureeMs}ms -> ${dedupliquees.length} bouteille(s)');
    return ResultatZoneAr(
      bouteilles: dedupliquees,
      devise: devise,
      dureeMs: dureeMs,
      photoJpeg: jpeg,
    );
  }

  static Uint8List _redimensionnerPourAr(Uint8List raw) {
    final decoded = img.decodeImage(raw);
    if (decoded == null) return raw;
    var im = img.bakeOrientation(decoded);
    // 1120 px q76 (~110 Ko) : assez net pour les prix e-ink et 2× plus rapide à envoyer sur 4G magasin.
    const maxDim = 1120;
    if (im.width > maxDim || im.height > maxDim) {
      im = im.width >= im.height
          ? img.copyResize(im, width: maxDim)
          : img.copyResize(im, height: maxDim);
    }
    return Uint8List.fromList(img.encodeJpg(im, quality: 76));
  }

  /// Transforme la liste JSON renvoyée par `scan-menu` (`mode: 'rayon'`) en [BouteilleEnRayon].
  @visibleForTesting
  static List<BouteilleEnRayon> parserBouteillesServeur(List<dynamic> rawWines, {String? devise}) {
    const uuid = Uuid();
    final resultat = <BouteilleEnRayon>[];
    for (final item in rawWines) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final nom = (map['name'] ?? '').toString().trim();
      if (nom.isEmpty) continue;
      final metrics = map['metrics'] is Map
          ? MenuWineRadarMetrics.fromJson(Map<String, dynamic>.from(map['metrics'] as Map))
          : const MenuWineRadarMetrics();
      final vin = MenuWine(
        id: uuid.v4(),
        name: nom,
        producer: (map['producer'] ?? '').toString().trim(),
        vintage: (map['vintage'] as num?)?.toInt(),
        wineType: (map['wine_type'] ?? 'red').toString(),
        appellation: _nonVide(map['appellation']?.toString()),
        region: _nonVide(map['region']?.toString()),
        country: _nonVide(map['country']?.toString()),
        grapes: [for (final g in (map['grapes'] as List? ?? const [])) if ('$g'.trim().isNotEmpty) '$g'.trim()],
        bottlePrice: (map['bottle_price'] as num?)?.toDouble(),
        metrics: metrics,
        tags: [for (final t in (map['tags'] as List? ?? const [])) if ('$t'.trim().isNotEmpty) '$t'.trim().toLowerCase()],
        sommelierComment: _nonVide(map['sommelier_comment']?.toString()),
        foodPairings: [for (final fp in (map['food_pairings'] as List? ?? const [])) if ('$fp'.trim().isNotEmpty) '$fp'.trim()],
        isGem: map['is_gem'] == true,
        gemReason: _nonVide(map['gem_reason']?.toString()),
        isDeal: map['is_deal'] == true,
        dealReason: _nonVide(map['deal_reason']?.toString()),
        devise: devise,
        contenanceMl: MenuWine.contenanceDepuis(map['bottle_ml']),
      );
      resultat.add(BouteilleEnRayon(
        vin: vin,
        photoIndex: (map['photo_index'] as num?)?.toInt() ?? 0,
        boite: BoiteBouteille.fromJson(map['box_2d']),
        prixBarre: (map['original_price'] as num?)?.toDouble(),
        mentionPromo: _nonVide(map['promo_label']?.toString()),
        nbFacings: ((map['facings'] as num?)?.toInt() ?? 1).clamp(1, 20),
        estMarqueDistributeur: map['is_private_label'] == true,
      ));
    }
    return resultat;
  }

  static Future<Uint8List> _lireOctets(SourcePhotoRayon s) async {
    if (s.octets != null && s.octets!.isNotEmpty) return s.octets!;
    final p = s.chemin ?? '';
    if (p.isEmpty) throw ErreurDite(tr('Photo introuvable.', 'Photo not found.'));
    try {
      return await XFile(p).readAsBytes();
    } catch (_) {
      return await File(p).readAsBytes();
    }
  }

  static void _enregistrerMemoire(String cle, Uint8List bytes) {
    if (_apercusMemoire.length >= 9) {
      _apercusMemoire.remove(_apercusMemoire.keys.first);
    }
    _apercusMemoire[cle] = bytes;
  }

  static String? _nonVide(String? s) {
    if (s == null) return null;
    final t = s.trim();
    return t.isEmpty ? null : t;
  }
}
