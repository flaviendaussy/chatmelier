import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

/// Service d'analyse d'un rayon de supermarché / caviste :
/// 1. Découpe chaque photo haute-res en 2–3 bandes chevauchantes (dans un isolat) ;
/// 2. Envoie les bandes en UNE requête `scan-menu` (`mode: 'rayon'`) — 1 seul quota IA ;
/// 3. Reconstruit les bouteilles avec `box_2d`, prix/promo, facings, MDD et déduplique.
class RayonScanService {
  final FonctionsIa _ia;

  /// Enregistre les octets d'aperçu en mémoire pour le web ou un essai sans disque.
  static final Map<String, Uint8List> _apercusMemoire = {};

  static Uint8List? apercuEnMemoire(String cle) => _apercusMemoire[cle];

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

    final photosMeta = <PhotoDuRayon>[];
    final toutesBandes = <BandePhotoRayon>[];

    for (var i = 0; i < limiteSources.length; i++) {
      final rawBytes = await _lireOctets(limiteSources[i]);
      final resultat = await TuileurPhotoRayon.tuilerEnArrierePlan(
        rawBytes,
        photoIndex: i,
        maxBandes: maxBandesParPhoto,
      );
      final cleMemoire = 'mem://$rayonId/$i';
      _enregistrerMemoire(cleMemoire, resultat.apercuJpeg);
      final cheminDisque = await RayonsRecentsStore.enregistrerApercuPhoto(rayonId, i, resultat.apercuJpeg);
      photosMeta.add(PhotoDuRayon(
        index: i,
        cheminLocal: cheminDisque.isNotEmpty ? cheminDisque : cleMemoire,
        largeur: resultat.largeurApercu > 0 ? resultat.largeurApercu : resultat.largeurOriginale,
        hauteur: resultat.hauteurApercu > 0 ? resultat.hauteurApercu : resultat.hauteurOriginale,
      ));
      toutesBandes.addAll(resultat.bandes);
    }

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
