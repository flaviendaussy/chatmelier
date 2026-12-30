import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../config/constants.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/services/accord_ia.dart';
import '../../../shared/services/envoi_par_lots.dart';
import '../../../shared/services/fonctions_ia.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../auth/data/ai_cost_tracker_service.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../menu_scan/domain/menu_flagging_engine.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../domain/analyseur_photo_rayon_local.dart';
import '../domain/empreinte_etiquette.dart';
import '../domain/moteur_reconnaissance_locale_ar.dart';
import '../domain/rayon_scanne.dart';
import '../domain/tuileur_photo_rayon.dart';
import 'cache_collectif_rayon.dart';
import 'detecteur_bouteilles_ar_service.dart';
import 'rayons_recents_store.dart';

final rayonScanServiceProvider = Provider<RayonScanService>((ref) {
  final client = ref.read(supabaseProvider);
  final cache = ref.read(cacheCollectifRayonProvider);
  return RayonScanService(FonctionsIa(client), client: client, cacheCollectif: cache);
});

/// Événement progressif émis pendant la lecture SSE bande par bande (Rayon WOW V4) :
/// les premières bulles apparaissent dès ~3,5–4 s pendant que les autres zones arrivent.
class EvenementFluxRayon {
  final RayonScanne rayonPartiel;
  final int bandesLues;
  final int bandesTotales;
  final bool termine;
  final String? etape;
  final bool horsLigne;
  final int nbReconnuesLocalement;

  const EvenementFluxRayon({
    required this.rayonPartiel,
    required this.bandesLues,
    required this.bandesTotales,
    required this.termine,
    this.etape,
    this.horsLigne = false,
    this.nbReconnuesLocalement = 0,
  });
}

/// Photo brute prête à être tuilée et analysée (V1 : 1 à 3 clichés ; V2 : keyframes vidéo).
class SourcePhotoRayon {
  final String? chemin;
  final Uint8List? octets;

  const SourcePhotoRayon({this.chemin, this.octets});
}

/// Résultat léger d'une tranche unique en mode Loupe AR Live (`mode: 'rayon_ar'`).
class ResultatZoneAr {
  final List<BouteilleEnRayon> bouteilles;
  final List<BoiteBouteille> masques;
  final String? devise;
  final int dureeMs;
  final Uint8List photoJpeg;

  const ResultatZoneAr({
    required this.bouteilles,
    this.masques = const [],
    this.devise,
    required this.dureeMs,
    required this.photoJpeg,
  });

  bool get reseauLent => dureeMs >= 9500;
}

/// Événement temps réel bouteille par bouteille du streaming SSE AR (`mode: 'rayon_ar'`, `stream: true`).
class EvenementZoneAr {
  final BouteilleEnRayon? bouteille;
  final List<BoiteBouteille> masques;
  final String? devise;
  final int dureeMs;
  final bool termine;
  final Map<String, ({double? prixMedian, double? prixMin, int? nbObs})>? enrichissementCollectif;

  const EvenementZoneAr({
    this.bouteille,
    this.masques = const [],
    this.devise,
    required this.dureeMs,
    this.termine = false,
    this.enrichissementCollectif,
  });
}

/// Service d'analyse d'un rayon de supermarché / caviste :
/// 1. Découpe chaque photo haute-res en 2–3 bandes chevauchantes (dans un isolat) ;
/// 2. Envoie les bandes en UNE requête `scan-menu` (`mode: 'rayon'`) — 1 seul quota IA ;
/// 3. Reconstruit les bouteilles avec `box_2d`, prix/promo, facings, MDD et déduplique.
class RayonScanService {
  final FonctionsIa _ia;
  final SupabaseClient? _client;
  final CacheCollectifRayon? _cacheCollectif;
  http.Client? _httpPersistant;

  http.Client _obtenirHttpPersistant() => _httpPersistant ??= http.Client();

  void _reinitialiserHttpPersistant() {
    try {
      _httpPersistant?.close();
    } catch (_) {}
    _httpPersistant = null;
  }

  /// AR V17 : Ouvre et réchauffe la connexion DNS/TCP/TLS `keep-alive` vers `scan-menu`
  /// dès l'ouverture de la Loupe AR (économise ~600–1 500 ms sur la toute 1re étagère en 4G).
  Future<void> prechaufferReseauAr() async {
    if (_client == null) return;
    try {
      final uri = Uri.parse('${AppConstants.supabaseUrl}/functions/v1/scan-menu');
      final req = http.Request('OPTIONS', uri);
      final rep = await _obtenirHttpPersistant().send(req).timeout(const Duration(seconds: 4));
      await rep.stream.drain<void>();
    } catch (_) {
      // Pré-chauffage purement opportuniste : ne doit jamais gêner ou afficher d'erreur.
    }
  }

  /// Enregistre les octets d'aperçu en mémoire pour le web ou un essai sans disque.
  static final Map<String, Uint8List> _apercusMemoire = {};

  static Uint8List? apercuEnMemoire(String cle) => _apercusMemoire[cle];

  /// Met en cache un aperçu photo en mémoire (ex. « Figer l'écran » en mode Loupe AR).
  static void enregistrerApercuMemoire(String cle, Uint8List bytes) => _enregistrerMemoire(cle, bytes);

  @visibleForTesting
  static void enregistrerApercuPourTest(String cle, Uint8List bytes) => _enregistrerMemoire(cle, bytes);

  RayonScanService(this._ia, {SupabaseClient? client, CacheCollectifRayon? cacheCollectif})
      : _client = client,
        _cacheCollectif = cacheCollectif;

  /// Ouvre la connexion TLS/HTTP2 vers `scan-menu` dès l'entrée dans l'écran Scan Rayon
  /// pour économiser ~200–400 ms sur la toute 1re bulle AR ou Photo (zéro coût IA).
  Future<void> prechaufferConnexion() async {
    if (_client == null || AppConstants.supabaseUrl.isEmpty) return;
    final transport = http.Client();
    try {
      final req = http.Request('OPTIONS', Uri.parse('${AppConstants.supabaseUrl}/functions/v1/scan-menu'));
      final rep = await transport.send(req).timeout(const Duration(seconds: 3));
      await rep.stream.drain<void>();
    } catch (_) {
    } finally {
      transport.close();
    }
  }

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
    final dedupliquees = [
      for (final b in TuileurPhotoRayon.dedupliquer(extraites))
        _cacheCollectif?.enrichirLocalementParCle(b) ?? b,
    ];

    // Applique les badges éditoriaux (Pépite / Bonne affaire) avec plafonds sains.
    final vinsFlagges = MenuFlaggingEngine.applyFlags([for (final b in dedupliquees) b.vin], null);
    final finales = [
      for (var i = 0; i < dedupliquees.length; i++) dedupliquees[i].copyWith(vin: vinsFlagges[i]),
    ];

    AppLogger.info('RAYON_SCAN',
        'Rayon analysé : ${photosMeta.length} photo(s), ${bandesEnvoyees.length} bande(s) -> ${finales.length} bouteille(s) uniques');

    final resultatFinal = RayonScanne(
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
    unawaited(uploaderEmpreintesEnArrierePlan(photosMeta, finales));
    return resultatFinal;
  }

  /// Analyse hybride 3 étages pour le mode Photo complet :
  /// 1. **Étage 1 (Offline instantané, `< 0,6 s`, `0 €`)** : détecteur natif + OCR + cache local 2 500 vins ;
  /// 2. **Étage 2 (Serveur `pg_trgm` + `pgvector`, `~0,3 s`, `0 €`)** : résout les inconnues sur 11 466 vins ;
  /// 3. **Étage 3 (Gemini SSE ciblé)** : envoyé uniquement sur les bandes non couvertes à 100 %,
  ///    avec repli hors-ligne gracieux si le réseau coupe.
  Stream<EvenementFluxRayon> analyserPhotosEnFlux({
    required List<SourcePhotoRayon> sources,
    String languageCode = 'fr',
    String? nomMagasinHint,
    String? platInitial,
    double? budgetMaxInitial,
    bool estBalayage = false,
    ContexteDeCave contexteCave = const ContexteDeCave(),
    AnalyseurTramePhotoFn? analyseurTrameLocal,
  }) async* {
    if (sources.isEmpty) {
      throw ErreurDite(tr('Prenez au moins une photo du rayon.', 'Take at least one photo of the shelf.'));
    }

    final rayonId = const Uuid().v4();
    final limiteSources = sources.take(5).toList();
    final maxBandesParPhoto = limiteSources.length >= 4
        ? 1
        : (limiteSources.length == 3 ? 2 : 3);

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
    final bandesEnvoyees = [for (final t in tuiles) ...t.bandes].take(6).toList();
    final scanneLe = DateTime.now();

    final accumulees = <BouteilleEnRayon>[];
    String? devise;
    String? nomMagasin = _nonVide(nomMagasinHint);
    var bandesLues = 0;
    var aRecuFlux = false;
    var nbLocales = 0;
    var nbDbHits = 0;

    RayonScanne construireRayon() {
      final dedupliquees = [
        for (final b in TuileurPhotoRayon.dedupliquer(accumulees))
          _cacheCollectif?.enrichirLocalementParCle(b) ?? b,
      ];
      final vinsFlagges = MenuFlaggingEngine.applyFlags([for (final b in dedupliquees) b.vin], null);
      final finales = [
        for (var i = 0; i < dedupliquees.length; i++) dedupliquees[i].copyWith(vin: vinsFlagges[i]),
      ];
      return RayonScanne(
        id: rayonId,
        nomMagasin: nomMagasin,
        scanneLe: scanneLe,
        devise: devise,
        photos: photosMeta,
        bouteilles: finales,
        platInitial: _nonVide(platInitial),
        budgetMaxInitial: budgetMaxInitial,
        estBalayage: estBalayage || photosMeta.length >= 2,
      );
    }

    // ─── Étage 1 : passe 100 % offline sur les bandes de 1536 px ──────────────
    if (_cacheCollectif != null) {
      try {
        await _cacheCollectif.chargerDisqueSiBesoin();
      } catch (_) {}
    }
    final detecteurDefaut = analyseurTrameLocal == null ? DetecteurBouteillesArService() : null;
    final resLocal = await AnalyseurPhotoRayonLocal.analyserBandes(
      bandes: bandesEnvoyees,
      contexteCave: contexteCave,
      entreesCache: _cacheCollectif?.entreesFiables ?? const [],
      analyseurNatif: analyseurTrameLocal ??
          (jpeg) async {
            final r = await detecteurDefaut!.analyserTrameAr(jpeg);
            if (r == null) return null;
            return (boites: r.boites, lignes: r.lignes);
          },
    );

    final bandesCompleteesParOcr = <int>{};
    var bandesPourGemini = AnalyseurPhotoRayonLocal.filtrerBandesPourGemini(
      bandesEnvoyees: bandesEnvoyees,
      bilansBandes: resLocal.bilansBandes,
    );

    if (resLocal.bouteilles.isNotEmpty) {
      accumulees.addAll(resLocal.bouteilles);
      nbLocales = resLocal.bouteilles.length;
      if (bandesPourGemini.isEmpty) {
        AppLogger.info(
          'RAYON_PHOTO_HYBRIDE',
          '100 % local en ${resLocal.dureeMs}ms : $nbLocales bouteille(s), 0/${bandesEnvoyees.length} bande(s) Gemini',
        );
        yield EvenementFluxRayon(
          rayonPartiel: construireRayon(),
          bandesLues: bandesEnvoyees.length,
          bandesTotales: bandesEnvoyees.length,
          termine: true,
          nbReconnuesLocalement: nbLocales,
        );
        return;
      }
      yield EvenementFluxRayon(
        rayonPartiel: construireRayon(),
        bandesLues: 0,
        bandesTotales: bandesEnvoyees.length,
        termine: false,
        nbReconnuesLocalement: nbLocales,
        etape: tr('Lecture locale prête · complétion IA…', 'Local scan ready · AI completing…'),
      );
    }

    if (!await AccordIa.obtenir()) {
      if (accumulees.isNotEmpty) {
        yield EvenementFluxRayon(
          rayonPartiel: construireRayon(),
          bandesLues: bandesEnvoyees.length,
          bandesTotales: bandesEnvoyees.length,
          termine: true,
          horsLigne: true,
          nbReconnuesLocalement: nbLocales,
        );
        return;
      }
      throw ErreurDite(AccordIa.refus);
    }

    final client = _client;
    if (client == null || AppConstants.supabaseUrl.isEmpty) {
      if (accumulees.isNotEmpty) {
        yield EvenementFluxRayon(
          rayonPartiel: construireRayon(),
          bandesLues: bandesEnvoyees.length,
          bandesTotales: bandesEnvoyees.length,
          termine: true,
          horsLigne: true,
          nbReconnuesLocalement: nbLocales,
        );
        return;
      }
      final rayon = await analyserPhotos(
        sources: sources,
        languageCode: languageCode,
        nomMagasinHint: nomMagasinHint,
        platInitial: platInitial,
        budgetMaxInitial: budgetMaxInitial,
        estBalayage: estBalayage,
      );
      yield EvenementFluxRayon(
        rayonPartiel: rayon,
        bandesLues: 1,
        bandesTotales: 1,
        termine: true,
      );
      return;
    }

    // ─── Étage 2 : passe serveur `pg_trgm` + `pgvector` sur 11 466 vins (0 €) ──
    if (resLocal.colonnesInconnues.isNotEmpty) {
      final lotOcr = resLocal.colonnesInconnues.take(18).toList();
      final payloadCols = [
        for (var k = 0; k < lotOcr.length; k++) (index: k, colonne: lotOcr[k].colonne),
      ];
      final empreintesMap = <int, List<double>>{
        for (var k = 0; k < lotOcr.length; k++)
          if (lotOcr[k].empreinteVisuelle case final vec?) k: vec,
      };
      try {
        final resOcr = await analyserZoneArParOcr(
          colonnes: payloadCols,
          languageCode: languageCode,
          empreintesVisuelles: empreintesMap,
        );
        devise ??= resOcr.devise;
        nbDbHits = resOcr.nbDbHits;
        if (resOcr.bouteilles.isNotEmpty) {
          for (final b in resOcr.bouteilles) {
            var photoIdx = b.photoIndex;
            if (b.boite != null) {
              final bcx = b.boite!.xmin + b.boite!.largeur * 0.5;
              final bcy = b.boite!.ymin + b.boite!.hauteur * 0.45;
              var bestDist = double.infinity;
              for (final c in lotOcr) {
                final ccx = c.colonne.boite.xmin + c.colonne.boite.largeur * 0.5;
                final ccy = c.colonne.boite.ymin + c.colonne.boite.hauteur * 0.45;
                final d = (bcx - ccx).abs() + (bcy - ccy).abs();
                if (d < bestDist) {
                  bestDist = d;
                  photoIdx = c.photoIndex;
                }
              }
            }
            accumulees.add(b.copyWith(photoIndex: photoIdx));
          }
          // Vérifie si une bande (>= 4 détections) vient d'être résolue à 100 % par Étage 2.
          final nonResolusSet = resOcr.indicesNonResolus.toSet();
          final toutesDansLot = lotOcr.length == resLocal.colonnesInconnues.length;
          if (toutesDansLot) {
            final inconnuesRestantesParBande = <int>{
              for (final idx in nonResolusSet)
                if (idx >= 0 && idx < lotOcr.length) lotOcr[idx].bandeIndex,
            };
            for (final bilan in resLocal.bilansBandes) {
              if (bilan.nbDetectees >= 4 && !inconnuesRestantesParBande.contains(bilan.bandeIndex)) {
                bandesCompleteesParOcr.add(bilan.bandeIndex);
              }
            }
            bandesPourGemini = AnalyseurPhotoRayonLocal.filtrerBandesPourGemini(
              bandesEnvoyees: bandesEnvoyees,
              bilansBandes: resLocal.bilansBandes,
              bandesCompleteesParServeurOcr: bandesCompleteesParOcr,
            );
          }
          if (bandesPourGemini.isEmpty) {
            AppLogger.info(
              'RAYON_PHOTO_HYBRIDE',
              'Local + DB complets : local=$nbLocales, db_hits=$nbDbHits, 0/${bandesEnvoyees.length} bande(s) Gemini (${resLocal.dureeMs}ms local)',
            );
            yield EvenementFluxRayon(
              rayonPartiel: construireRayon(),
              bandesLues: bandesEnvoyees.length,
              bandesTotales: bandesEnvoyees.length,
              termine: true,
              nbReconnuesLocalement: nbLocales,
            );
            return;
          }
          yield EvenementFluxRayon(
            rayonPartiel: construireRayon(),
            bandesLues: bandesCompleteesParOcr.length,
            bandesTotales: bandesEnvoyees.length,
            termine: false,
            nbReconnuesLocalement: nbLocales,
            etape: tr('Lecture locale prête · complétion IA…', 'Local scan ready · AI completing…'),
          );
        }
      } on LimiteIaAtteinte {
        if (accumulees.isNotEmpty) {
          yield EvenementFluxRayon(
            rayonPartiel: construireRayon(),
            bandesLues: bandesEnvoyees.length,
            bandesTotales: bandesEnvoyees.length,
            termine: true,
            horsLigne: true,
            nbReconnuesLocalement: nbLocales,
          );
          return;
        }
        rethrow;
      } catch (e) {
        AppLogger.info('RAYON_PHOTO_OCR', 'Étage 2 ignoré (repli Gemini) : $e');
      }
    }

    AppLogger.info(
      'RAYON_PHOTO_HYBRIDE',
      'Étage 1=${resLocal.dureeMs}ms ($nbLocales locales), Étage 2 db_hits=$nbDbHits -> Étage 3 Gemini : ${bandesPourGemini.length}/${bandesEnvoyees.length} bande(s)',
    );

    // ─── Étage 3 : flux SSE Gemini uniquement sur les bandes restantes ────────
    var jeton = client.auth.currentSession?.accessToken;
    if (jeton == null) {
      try {
        jeton = (await client.auth.signInAnonymously()).session?.accessToken;
      } catch (_) {}
    }

    final corps = <String, dynamic>{
      'mode': 'rayon',
      'stream': true,
      'languageCode': languageCode,
      'imagesBase64': [for (final b in bandesPourGemini) base64Encode(b.jpegBytes)],
      'bandes': [for (final b in bandesPourGemini) b.metadonneesServeur()],
    };

    final transport = http.Client();

    try {
      final req = http.Request('POST', Uri.parse('${AppConstants.supabaseUrl}/functions/v1/scan-menu'));
      req.headers.addAll({
        'apikey': AppConstants.supabaseAnonKey,
        'Authorization': 'Bearer ${jeton ?? AppConstants.supabaseAnonKey}',
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        ...EnvoiParLots.enteteDuClient,
      });
      req.body = jsonEncode(corps);

      final rep = await transport.send(req).timeout(const Duration(seconds: 120));
      if (rep.statusCode == 429) {
        final bodyText = await rep.stream.bytesToString();
        try {
          final err = jsonDecode(bodyText);
          if (err is Map && err['error'] == 'limite_du_jour') {
            throw LimiteIaAtteinte(
              limite: (err['limite'] as num?)?.toInt(),
              anonyme: err['anonyme'] == true,
            );
          }
        } catch (e) {
          if (e is LimiteIaAtteinte) rethrow;
        }
      }
      if (rep.statusCode != 200) {
        throw http.ClientException('SSE HTTP ${rep.statusCode}');
      }

      final ct = (rep.headers['content-type'] ?? '').toLowerCase();
      if (!ct.contains('text/event-stream')) {
        // Ancienne version du serveur (JSON direct) : décode sans perdre l'appel !
        final bodyText = await rep.stream.bytesToString();
        final donnees = Map<String, dynamic>.from(jsonDecode(bodyText) as Map);
        devise = ScannedMenu.normaliserDevise(donnees['currency']);
        nomMagasin ??= _nonVide(donnees['restaurant_name']?.toString());
        accumulees.addAll(parserBouteillesServeur((donnees['wines'] as List?) ?? const [], devise: devise));
        final rayon = construireRayon();
        unawaited(uploaderEmpreintesEnArrierePlan(photosMeta, rayon.bouteilles));
        yield EvenementFluxRayon(
          rayonPartiel: rayon,
          bandesLues: bandesEnvoyees.length,
          bandesTotales: bandesEnvoyees.length,
          termine: true,
        );
        return;
      }

      final lignes = rep.stream.transform(utf8.decoder).transform(const LineSplitter());
      await for (final ligne in lignes) {
        if (!ligne.startsWith('data:')) continue;
        final payload = ligne.substring(5).trim();
        if (payload.isEmpty) continue;
        Map<String, dynamic> evt;
        try {
          evt = Map<String, dynamic>.from(jsonDecode(payload) as Map);
        } catch (_) {
          continue;
        }
        final type = evt['type']?.toString();
        if (type == 'bande') {
          aRecuFlux = true;
          devise ??= ScannedMenu.normaliserDevise(evt['currency']);
          nomMagasin ??= _nonVide(evt['restaurant_name']?.toString());
          final bruts = (evt['wines'] as List?) ?? const [];
          accumulees.addAll(parserBouteillesServeur(bruts, devise: devise));
          bandesLues = (evt['bandes_lues'] as num?)?.toInt() ?? (bandesLues + 1);
          final rayonPartiel = construireRayon();
          yield EvenementFluxRayon(
            rayonPartiel: rayonPartiel,
            bandesLues: bandesLues,
            bandesTotales: bandesEnvoyees.length,
            termine: false,
            etape: tr(
              'Zone {k}/{n} lue…',
              'Zone {k}/{n} read…',
              {'k': bandesLues, 'n': bandesEnvoyees.length},
            ),
          );
        } else if (type == 'fin') {
          aRecuFlux = true;
          unawaited(Future.wait(
            AiCostTrackerService().enregistrerCoutsServeur(evt, client.auth.currentUser?.id),
          ));
          final rayonFinal = construireRayon();
          unawaited(uploaderEmpreintesEnArrierePlan(photosMeta, rayonFinal.bouteilles));
          yield EvenementFluxRayon(
            rayonPartiel: rayonFinal,
            bandesLues: bandesEnvoyees.length,
            bandesTotales: bandesEnvoyees.length,
            termine: true,
          );
          return;
        } else if (type == 'erreur') {
          throw ErreurDite(tr(
            'Impossible de lire ce rayon pour le moment. Rapprochez-vous ou vérifiez l\'éclairage.',
            'Couldn\'t read this shelf right now. Move closer or check the lighting.',
          ));
        }
      }

      if (aRecuFlux) {
        final rayonFinal = construireRayon();
        unawaited(uploaderEmpreintesEnArrierePlan(photosMeta, rayonFinal.bouteilles));
        yield EvenementFluxRayon(
          rayonPartiel: rayonFinal,
          bandesLues: bandesLues,
          bandesTotales: bandesEnvoyees.length,
          termine: true,
        );
        return;
      }
      throw http.ClientException('SSE vide');
    } catch (e) {
      if (e is LimiteIaAtteinte || e is ErreurDite) rethrow;
      if (aRecuFlux && accumulees.isNotEmpty) {
        yield EvenementFluxRayon(
          rayonPartiel: construireRayon(),
          bandesLues: bandesLues,
          bandesTotales: bandesEnvoyees.length,
          termine: true,
        );
        return;
      }
      // Repli automatique sans coupure vers l'appel classique si le flux SSE échoue avant la 1re zone.
      AppLogger.info('RAYON_SSE', 'Repli vers appel classique : $e');
      final rep = await _ia.appeler(
        'scan-menu',
        {...corps, 'stream': false},
        delai: const Duration(seconds: 120),
      );
      if (!rep.ok) {
        if (rep.limiteAtteinte) throw LimiteIaAtteinte(limite: rep.limite, anonyme: rep.anonyme);
        if (rep.sansAccord) throw ErreurDite(AccordIa.refus);
        if (accumulees.isNotEmpty) {
          yield EvenementFluxRayon(
            rayonPartiel: construireRayon(),
            bandesLues: bandesEnvoyees.length,
            bandesTotales: bandesEnvoyees.length,
            termine: true,
            horsLigne: true,
            nbReconnuesLocalement: nbLocales,
          );
          return;
        }
        throw ErreurDite(rep.erreur == 'reseau'
            ? tr('Connexion interrompue devant le rayon. Réessayez dans un instant.',
                'Connection dropped in the aisle. Try again in a moment.')
            : tr('Impossible de lire ce rayon pour le moment. Rapprochez-vous ou vérifiez l\'éclairage.',
                'Couldn\'t read this shelf right now. Move closer or check the lighting.'));
      }
      final donnees = rep.donnees!;
      devise = ScannedMenu.normaliserDevise(donnees['currency']);
      nomMagasin ??= _nonVide(donnees['restaurant_name']?.toString());
      accumulees.addAll(parserBouteillesServeur((donnees['wines'] as List?) ?? const [], devise: devise));
      final rayonFinal = construireRayon();
      unawaited(uploaderEmpreintesEnArrierePlan(photosMeta, rayonFinal.bouteilles));
      yield EvenementFluxRayon(
        rayonPartiel: rayonFinal,
        bandesLues: bandesEnvoyees.length,
        bandesTotales: bandesEnvoyees.length,
        termine: true,
      );
    } finally {
      transport.close();
    }
  }

  /// Recherche instantanée par code-barres EAN-13 :
  /// 1. D'abord dans la mémoire collective Supabase (~20 ms, 0 € IA) ;
  /// 2. Repli gratuit sur OpenFoodFacts si inconnu, puis mise en cache collective en arrière-plan.
  Future<BouteilleEnRayon?> rechercherParEan(String ean, {http.Client? clientHttp}) async {
    final client = _client;
    final propre = ean.replaceAll(RegExp(r'[^0-9]'), '');
    if (propre.length < 8 || propre.length > 14) return null;
    if (client != null) {
      try {
        final data = await client.rpc('rechercher_vin_rayon_par_ean', params: {'p_ean': propre});
        if (data is List && data.isNotEmpty) {
          final row = Map<String, dynamic>.from(data.first as Map);
          return bouteilleDepuisCatalogue(row);
        }
      } catch (e) {
        AppLogger.info('RAYON_EAN', 'Recherche EAN ignorée : $e');
      }
    }

    // Repli gratuit OpenFoodFacts (timeout 4 s, 0 crédit IA).
    final transport = clientHttp ?? http.Client();
    final fermerClient = clientHttp == null;
    try {
      final uri = Uri.parse(
        'https://world.openfoodfacts.org/api/v2/product/$propre.json'
        '?fields=product_name,brands,categories,categories_tags,origins,countries,quantity,labels_tags',
      );
      final rep = await transport
          .get(uri, headers: const {'User-Agent': 'Chatmelier/1.36 (mobile wine cellar app)'})
          .timeout(const Duration(seconds: 4));
      if (rep.statusCode != 200) return null;
      final json = _jsonOuNull(rep.body);
      if (json == null) return null;
      final bouteille = parserOpenFoodFacts(json, ean: propre);
      if (bouteille != null && client != null) {
        unawaited(enregistrerEnCatalogueCollectif(bouteille, ean13: propre));
      }
      return bouteille;
    } catch (e) {
      AppLogger.info('RAYON_EAN_OFF', 'Repli OpenFoodFacts ignoré : $e');
      return null;
    } finally {
      if (fermerClient) transport.close();
    }
  }

  /// Parse une réponse OpenFoodFacts v2 en [BouteilleEnRayon] si elle décrit un vin crédible.
  @visibleForTesting
  static BouteilleEnRayon? parserOpenFoodFacts(Map<String, dynamic> json, {required String ean}) {
    if ((json['status'] as num?)?.toInt() == 0) return null;
    final pRaw = json['product'];
    if (pRaw is! Map) return null;
    final p = Map<String, dynamic>.from(pRaw);
    final nom = (p['product_name'] ?? '').toString().trim();
    if (nom.length < 2) return null;

    final brands = (p['brands'] ?? '').toString().trim();
    final cats = (p['categories'] ?? '').toString().toLowerCase();
    final catTags = [for (final t in (p['categories_tags'] as List? ?? const [])) '$t'.toLowerCase()];
    final labelsTags = [for (final t in (p['labels_tags'] as List? ?? const [])) '$t'.toLowerCase()];
    final texte = '$nom $cats ${catTags.join(' ')}'.toLowerCase();

    final estVin = texte.contains('vin') ||
        texte.contains('wine') ||
        texte.contains('vino') ||
        texte.contains('champagne') ||
        texte.contains('cremant') ||
        texte.contains('crémant') ||
        texte.contains('prosecco') ||
        texte.contains('cava') ||
        texte.contains('bordeaux') ||
        texte.contains('bourgogne') ||
        texte.contains('burgundy') ||
        texte.contains('beaujolais') ||
        texte.contains('rhone') ||
        texte.contains('rhône') ||
        texte.contains('rioja') ||
        texte.contains('chianti') ||
        texte.contains('porto') ||
        texte.contains('sauternes');
    if (!estVin) return null;

    String typeVin = 'red';
    if (texte.contains('champagne') ||
        texte.contains('cremant') ||
        texte.contains('crémant') ||
        texte.contains('prosecco') ||
        texte.contains('cava') ||
        texte.contains('effervescent') ||
        texte.contains('sparkling') ||
        texte.contains('spumante') ||
        texte.contains('brut')) {
      typeVin = 'sparkling';
    } else if (texte.contains('rosé') || texte.contains('rose') || texte.contains('rosato') || texte.contains('rosado')) {
      typeVin = 'rose';
    } else if (texte.contains('blanc') ||
        texte.contains('white') ||
        texte.contains('bianco') ||
        texte.contains('blanco') ||
        texte.contains('chardonnay') ||
        texte.contains('sauvignon') ||
        texte.contains('riesling')) {
      typeVin = 'white';
    } else if (texte.contains('porto') || texte.contains('port') || texte.contains('sherry') || texte.contains('xeres')) {
      typeVin = 'fortified';
    } else if (texte.contains('moelleux') || texte.contains('liquoreux') || texte.contains('sauternes') || texte.contains('sweet')) {
      typeVin = 'dessert';
    }

    String? certBio;
    final labelsStr = labelsTags.join(' ');
    if (labelsStr.contains('demeter') || labelsStr.contains('biodyn')) {
      certBio = 'biodynamie';
    } else if (labelsStr.contains('hve') || labelsStr.contains('haute-valeur-environnementale')) {
      certBio = 'hve';
    } else if (labelsStr.contains('organic') ||
        labelsStr.contains('bio') ||
        labelsStr.contains('ab-agriculture-biologique')) {
      certBio = 'bio';
    }

    final producer = brands.split(',').first.trim();
    final country = (p['countries'] ?? '').toString().split(',').first.trim();
    final cle = EmpreinteEtiquette.cleVin(
      nom: nom,
      producteur: producer,
      typeVin: typeVin,
    );
    final vin = MenuWine(
      id: const Uuid().v4(),
      name: nom,
      producer: producer,
      wineType: typeVin,
      country: country.isEmpty ? null : country,
      metrics: const MenuWineRadarMetrics(),
    );
    return BouteilleEnRayon(
      vin: vin,
      cleVin: cle.length >= 3 ? cle : 'ean:$ean',
      certificationBio: certBio,
    );
  }

  /// Corrige un vin ou un prix dans le cache local (en conservant son empreinte 48 floats)
  /// puis dans la mémoire collective serveur (`corriger_vin_rayon_client`).
  Future<bool> corrigerEnCatalogueCollectif({
    required String? ancienneCle,
    required BouteilleEnRayon corrigee,
  }) async {
    _cacheCollectif?.remplacerLocalement(ancienneCle: ancienneCle, corrigee: corrigee);
    final client = _client;
    if (client == null) return false;
    final v = corrigee.vin;
    final nouvCle = EmpreinteEtiquette.cleVin(
      nom: v.name,
      producteur: v.producer,
      millesime: v.vintage,
      typeVin: v.wineType,
    );
    if (nouvCle.length < 3 || v.name.trim().length < 3) return false;
    try {
      final res = await client.rpc('corriger_vin_rayon_client', params: {
        'p_ancienne_cle': ancienneCle ?? '',
        'p_nouvelle_cle': nouvCle,
        'p_nom': v.name.trim(),
        'p_producteur': v.producer.trim().isEmpty ? null : v.producer.trim(),
        'p_millesime': v.vintage,
        'p_type_vin': v.wineType,
        'p_prix': v.bottlePrice,
        'p_devise': v.devise,
      });
      return res == true;
    } catch (e) {
      AppLogger.info('RAYON_CORR', 'Correction collective ignorée : $e');
      return false;
    }
  }

  /// Associe un EAN-13 et/ou une empreinte visuelle 48 floats à un vin dans la mémoire collective
  /// (zéro donnée personnelle, zéro photo brute).
  Future<bool> enregistrerEnCatalogueCollectif(
    BouteilleEnRayon b, {
    String? ean13,
    List<double>? empreinte,
  }) async {
    final client = _client;
    if (client == null) return false;
    final v = b.vin;
    if (!EmpreinteEtiquette.estIdentiteFiable(nom: v.name, producteur: v.producer)) {
      return false;
    }
    final cle = b.cleVin ??
        EmpreinteEtiquette.cleVin(
          nom: v.name,
          producteur: v.producer,
          millesime: v.vintage,
          typeVin: v.wineType,
        );
    try {
      final res = await client.rpc('enrichir_catalogue_rayon_client', params: {
        'p_cle_vin': cle,
        'p_nom': v.name,
        'p_producteur': v.producer.trim().isEmpty ? null : v.producer.trim(),
        'p_millesime': v.vintage,
        'p_type_vin': v.wineType,
        'p_appellation': v.appellation,
        'p_region': v.region,
        'p_pays': v.country,
        'p_cepages': v.grapes,
        'p_metriques': v.metrics.toJson(),
        'p_est_mdd': b.estMarqueDistributeur,
        'p_prix': v.bottlePrice,
        'p_devise': v.devise,
        'p_ean13': ean13,
        'p_empreinte': empreinte,
      });
      return res == true;
    } catch (e) {
      AppLogger.info('RAYON_COMM', 'Enrichissement collectif ignoré : $e');
      return false;
    }
  }

  /// Extrait en arrière-plan (isolat) les empreintes visuelles 48 floats des bouteilles détectées
  /// et les verse dans la mémoire collective (sans jamais envoyer de photo brute).
  Future<void> uploaderEmpreintesEnArrierePlan(
    List<PhotoDuRayon> photos,
    List<BouteilleEnRayon> bouteilles,
  ) async {
    if (_client == null || photos.isEmpty || bouteilles.isEmpty) return;
    try {
      final parPhoto = <int, List<BouteilleEnRayon>>{};
      for (final b in bouteilles.take(12)) {
        if (b.boite == null) continue;
        parPhoto.putIfAbsent(b.photoIndex, () => []).add(b);
      }
      for (final entry in parPhoto.entries) {
        final photo = photos.where((p) => p.index == entry.key).firstOrNull;
        if (photo == null) continue;
        Uint8List? bytes = _apercusMemoire[photo.cheminLocal];
        if (bytes == null && !kIsWeb && !photo.cheminLocal.startsWith('mem://')) {
          final f = File(photo.cheminLocal);
          if (await f.exists()) bytes = await f.readAsBytes();
        }
        if (bytes == null || bytes.isEmpty) continue;
        final empreintes = await compute(_extraireEmpreintesCompletesIsole, (bytes, entry.value));
        for (final b in entry.value) {
          if (!EmpreinteEtiquette.estIdentiteFiable(nom: b.vin.name, producteur: b.vin.producer)) continue;
          final emp = empreintes[b.vin.id];
          if (emp != null) {
            _cacheCollectif?.memoriserLocalement(b, emp.couleur, empreinteTexture: emp.texture);
            await enregistrerEnCatalogueCollectif(b, empreinte: emp.couleur);
          }
        }
      }
    } catch (_) {}
  }

  /// Extrait en arrière-plan (isolat) les empreintes visuelles 48 floats des bouteilles lues
  /// en mode Loupe AR Live, met à jour le cache collectif local immédiatement ET contribue au
  /// catalogue collectif serveur pour accélérer les prochains utilisateurs (zéro photo envoyée).
  Future<void> uploaderEmpreintesArEnArrierePlan(
    Uint8List jpegBytes,
    List<BouteilleEnRayon> bouteilles, {
    ({double y0, double y1})? bandeVerticale,
  }) async {
    if (jpegBytes.isEmpty || bouteilles.isEmpty) return;
    try {
      final spanY = bandeVerticale != null ? (bandeVerticale.y1 - bandeVerticale.y0) : 1.0;
      final eligibles = <BouteilleEnRayon>[];
      for (final b in bouteilles.take(10)) {
        if (b.boite == null || !EmpreinteEtiquette.estIdentiteFiable(nom: b.vin.name, producteur: b.vin.producer)) {
          continue;
        }
        if (bandeVerticale != null && spanY > 0.1) {
          // Convertit la boîte plein-cadre vers les coordonnées locales du JPEG recadré verticalement.
          final bx = b.boite!;
          final ly0 = ((bx.ymin - bandeVerticale.y0) / spanY).clamp(0.0, 0.96);
          final ly1 = ((bx.ymax - bandeVerticale.y0) / spanY).clamp(ly0 + 0.04, 1.0);
          eligibles.add(b.copyWith(boite: BoiteBouteille(ymin: ly0, xmin: bx.xmin, ymax: ly1, xmax: bx.xmax)));
        } else {
          eligibles.add(b);
        }
      }
      if (eligibles.isEmpty) return;
      final empreintes = await compute(_extraireEmpreintesCompletesIsole, (jpegBytes, eligibles));
      for (var i = 0; i < eligibles.length; i++) {
        final b = bouteilles.where((x) => x.vin.id == eligibles[i].vin.id).firstOrNull ?? eligibles[i];
        final emp = empreintes[eligibles[i].vin.id];
        if (emp == null) continue;
        _cacheCollectif?.memoriserLocalement(b, emp.couleur, empreinteTexture: emp.texture);
        if (_client != null) {
          await enregistrerEnCatalogueCollectif(b, empreinte: emp.couleur);
        }
      }
    } catch (_) {}
  }

  static Map<String, ({List<double> couleur, List<double>? texture})> _extraireEmpreintesCompletesIsole(
    (Uint8List, List<BouteilleEnRayon>) req,
  ) =>
      EmpreinteEtiquette.extraireLotComplet(req.$1, req.$2);

  @visibleForTesting
  static BouteilleEnRayon bouteilleDepuisCatalogue(Map<String, dynamic> row) {
    final metricsRaw = row['metriques'];
    final metrics = metricsRaw is Map
        ? MenuWineRadarMetrics.fromJson(Map<String, dynamic>.from(metricsRaw))
        : const MenuWineRadarMetrics();
    final prixMed = (row['prix_median'] as num?)?.toDouble();
    final prixMin = (row['prix_min'] as num?)?.toDouble();
    final devise = ScannedMenu.normaliserDevise(row['devise']);
    final vin = MenuWine(
      id: const Uuid().v4(),
      name: (row['nom'] ?? '').toString().trim(),
      producer: (row['producteur'] ?? '').toString().trim(),
      vintage: (row['millesime'] as num?)?.toInt(),
      wineType: (row['type_vin'] ?? 'red').toString(),
      appellation: _nonVide(row['appellation']?.toString()),
      region: _nonVide(row['region']?.toString()),
      country: _nonVide(row['pays']?.toString()),
      grapes: [for (final g in (row['cepages'] as List? ?? const [])) if ('$g'.trim().isNotEmpty) '$g'.trim()],
      bottlePrice: prixMed,
      metrics: metrics,
      devise: devise,
    );
    return BouteilleEnRayon(
      vin: vin,
      estMarqueDistributeur: row['est_mdd'] == true,
      cleVin: _nonVide(row['cle_vin']?.toString()),
      prixConstateMedian: prixMed,
      prixConstateMin: prixMin,
      nbObservationsComm: (row['nb_observations'] as num?)?.toInt(),
    );
  }

  /// Analyse rapide d'une zone unique de viseur pour la V3 « Loupe AR Live » (`mode: 'rayon_ar'`).
  ///
  /// Compresse la capture à `1280 px` (~150–200 Ko) hors du fil principal, envoie sans prose
  /// longue pour viser 2,5–4,5 s, et remonte la latence mesurée pour détecter un réseau lent.
  Future<ResultatZoneAr> analyserZoneAr({
    required Uint8List rawBytes,
    String languageCode = 'fr',
    bool dejaRedimensionne = false,
    ({double y0, double y1})? bandeVerticale,
  }) async {
    if (!await AccordIa.obtenir()) throw ErreurDite(AccordIa.refus);
    final jpeg = dejaRedimensionne ? rawBytes : await compute(_redimensionnerPourAr, rawBytes);
    final debut = DateTime.now();
    final rep = await _ia.appeler(
      'scan-menu',
      {
        'mode': 'rayon_ar',
        'languageCode': languageCode,
        'imagesBase64': [base64Encode(jpeg)],
        'bandes': [
          {
            'photoIndex': 0,
            'y0': bandeVerticale?.y0 ?? 0.0,
            'y1': bandeVerticale?.y1 ?? 1.0,
            'x0': 0.0,
            'x1': 1.0,
          }
        ],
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
    final dedupliquees = [
      for (final b in TuileurPhotoRayon.dedupliquer(extraites))
        _cacheCollectif?.enrichirLocalementParCle(b) ?? b,
    ];
    final masques = parserBoitesMasquees((donnees['unreadable_boxes'] as List?) ?? const []);
    AppLogger.info('RAYON_AR', 'Zone AR lue en ${dureeMs}ms -> ${dedupliquees.length} bouteille(s), ${masques.length} masquée(s)');
    return ResultatZoneAr(
      bouteilles: dedupliquees,
      masques: masques,
      devise: devise,
      dureeMs: dureeMs,
      photoJpeg: jpeg,
    );
  }

  /// Construit le payload JSON compact pour `scan-menu` (`mode: 'rayon_ar_ocr'`),
  /// en joignant optionnellement les 48 floats visuels (`v`) pour la fusion hybride `pg_trgm` + `pgvector`.
  @visibleForTesting
  static Map<String, dynamic> construirePayloadOcrAr({
    required List<({int index, ColonneOcrBouteille colonne})> colonnes,
    String languageCode = 'fr',
    Map<int, List<double>> empreintesVisuelles = const {},
  }) {
    final payloadCols = [
      for (final c in colonnes)
        {
          'i': c.index,
          't': c.colonne.texte.length > 260 ? c.colonne.texte.substring(0, 260) : c.colonne.texte,
          if (c.colonne.millesime != null) 'y': c.colonne.millesime,
          if (c.colonne.prixLu != null) 'p': c.colonne.prixLu,
          if (c.colonne.couleurIndice != null) 'col': c.colonne.couleurIndice,
          if (empreintesVisuelles[c.index] case final vec?
              when vec.length == EmpreinteEtiquette.dimension && vec.every((x) => x.isFinite))
            'v': [for (final x in vec) double.parse(x.toStringAsFixed(3))],
          'bb': [
            c.colonne.boite.ymin,
            c.colonne.boite.xmin,
            c.colonne.boite.ymax,
            c.colonne.boite.xmax,
          ],
        },
    ];
    return {
      'mode': 'rayon_ar_ocr',
      'languageCode': languageCode,
      'colonnes': payloadCols,
    };
  }

  /// Voie OCR-First ultra-légère (`mode: 'rayon_ar_ocr'`, ~600 octets texte-only, zéro JPEG) :
  /// identifie les bouteilles à partir du texte déjà extrait sur l'appareil par ML Kit / Apple Vision,
  /// avec fusion hybride optionnelle `pg_trgm` + `pgvector` HNSW via [empreintesVisuelles].
  /// Réutilise le client HTTP persistant (`keep-alive`) et échoue vite (`7 s`).
  Future<({
    List<BouteilleEnRayon> bouteilles,
    List<int> indicesNonResolus,
    String? devise,
    int dureeMs,
    String? modele,
    int nbDbHits,
  })>
      analyserZoneArParOcr({
    required List<({int index, ColonneOcrBouteille colonne})> colonnes,
    String languageCode = 'fr',
    Map<int, List<double>> empreintesVisuelles = const {},
  }) async {
    if (colonnes.isEmpty) {
      return (
        bouteilles: const <BouteilleEnRayon>[],
        indicesNonResolus: const <int>[],
        devise: null,
        dureeMs: 0,
        modele: null,
        nbDbHits: 0,
      );
    }
    if (!await AccordIa.obtenir()) throw ErreurDite(AccordIa.refus);
    final client = _client;
    if (client == null) {
      return (
        bouteilles: const <BouteilleEnRayon>[],
        indicesNonResolus: const <int>[],
        devise: null,
        dureeMs: 0,
        modele: null,
        nbDbHits: 0,
      );
    }

    final corps = jsonEncode(construirePayloadOcrAr(
      colonnes: colonnes,
      languageCode: languageCode,
      empreintesVisuelles: empreintesVisuelles,
    ));

    final uri = Uri.parse('${AppConstants.supabaseUrl}/functions/v1/scan-menu');
    final token = client.auth.currentSession?.accessToken;
    final debut = DateTime.now();
    try {
      final transport = _obtenirHttpPersistant();
      final rep = await transport
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'apikey': AppConstants.supabaseAnonKey,
              if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
            body: corps,
          )
          .timeout(const Duration(seconds: 7));
      final dureeMs = DateTime.now().difference(debut).inMilliseconds;
      if (rep.statusCode == 429) {
        final j = _jsonOuNull(rep.body);
        throw LimiteIaAtteinte(
          limite: (j?['limite'] as num?)?.toInt() ?? 0,
          anonyme: j?['anonyme'] == true,
        );
      }
      if (rep.statusCode != 200) {
        throw http.ClientException('OCR cloud HTTP ${rep.statusCode}');
      }
      final donnees = _jsonOuNull(rep.body);
      if (donnees == null) {
        throw http.ClientException('OCR cloud JSON invalide');
      }
      unawaited(Future.wait(
        AiCostTrackerService().enregistrerCoutsServeur(donnees, client.auth.currentUser?.id),
      ));
      final devise = ScannedMenu.normaliserDevise(donnees['currency']);
      final bruts = (donnees['wines'] as List?) ?? const [];
      var nbDbHits = 0;
      for (final raw in bruts) {
        if (raw is Map && (raw['source'] == 'db_trgm' || raw['source'] == 'db_hybrid')) {
          nbDbHits++;
        }
      }
      final modeleOcr = donnees['modele']?.toString();
      final parsees = [
        for (final b in parserBouteillesServeur(bruts, devise: devise))
          _cacheCollectif?.enrichirLocalementParCle(b) ?? b,
      ];
      final unRaw = (donnees['unresolved_indices'] as List?) ?? const [];
      final nonResolus = [
        for (final u in unRaw)
          if (u is num) u.toInt(),
      ];
      AppLogger.info(
        'RAYON_OCR',
        'OCR-First (${modeleOcr ?? '?'}) : ${parsees.length} vin(s) ($nbDbHits DB), ${nonResolus.length} ambigu(s) • ${corps.length} o • ${dureeMs}ms',
      );
      return (
        bouteilles: parsees,
        indicesNonResolus: nonResolus,
        devise: devise,
        dureeMs: dureeMs,
        modele: modeleOcr,
        nbDbHits: nbDbHits,
      );
    } catch (e) {
      if (e is LimiteIaAtteinte || e is ErreurDite) rethrow;
      _reinitialiserHttpPersistant();
      rethrow;
    }
  }

  /// Streaming SSE bouteille par bouteille en mode Loupe AR (`mode: 'rayon_ar'`, `stream: true`) :
  /// chaque bouteille est émise dès que Gemini finit son objet JSON (~1,0–1,6 s pour la 1re bulle !),
  /// avec repli automatique transparent sur [analyserZoneAr] si le SSE n'est pas disponible.
  Stream<EvenementZoneAr> analyserZoneArEnFlux({
    required Uint8List rawBytes,
    String languageCode = 'fr',
    bool dejaRedimensionne = false,
    ({double y0, double y1})? bandeVerticale,
  }) async* {
    if (!await AccordIa.obtenir()) throw ErreurDite(AccordIa.refus);
    final jpeg = dejaRedimensionne ? rawBytes : await compute(_redimensionnerPourAr, rawBytes);
    final debut = DateTime.now();

    final client = _client;
    if (client == null) {
      final res = await analyserZoneAr(
        rawBytes: jpeg,
        languageCode: languageCode,
        dejaRedimensionne: true,
        bandeVerticale: bandeVerticale,
      );
      for (final b in res.bouteilles) {
        yield EvenementZoneAr(bouteille: b, devise: res.devise, dureeMs: res.dureeMs);
      }
      yield EvenementZoneAr(masques: res.masques, devise: res.devise, dureeMs: res.dureeMs, termine: true);
      return;
    }

    final uri = Uri.parse('${AppConstants.supabaseUrl}/functions/v1/scan-menu');
    final token = client.auth.currentSession?.accessToken;
    final transport = _obtenirHttpPersistant();
    var aEmis = false;
    var reponseNonSse = false;
    var nbVinsEmis = 0;
    int? premierVinClientMs;
    String? devise;

    try {
      final req = http.Request('POST', uri);
      req.headers.addAll({
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        'apikey': AppConstants.supabaseAnonKey,
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      });
      req.body = jsonEncode({
        'mode': 'rayon_ar',
        'stream': true,
        'languageCode': languageCode,
        'imagesBase64': [base64Encode(jpeg)],
        'bandes': [
          {
            'photoIndex': 0,
            'y0': bandeVerticale?.y0 ?? 0.0,
            'y1': bandeVerticale?.y1 ?? 1.0,
            'x0': 0.0,
            'x1': 1.0,
          }
        ],
      });

      final rep = await transport.send(req).timeout(const Duration(seconds: 9));
      if (rep.statusCode == 429) {
        final corpsErr = await rep.stream.bytesToString();
        final j = _jsonOuNull(corpsErr);
        throw LimiteIaAtteinte(
          limite: (j?['limite'] as num?)?.toInt() ?? 0,
          anonyme: j?['anonyme'] == true,
        );
      }
      final ct = rep.headers['content-type'] ?? '';
      if (rep.statusCode != 200 || !ct.contains('text/event-stream')) {
        reponseNonSse = true;
        throw http.ClientException('SSE AR indisponible (${rep.statusCode})');
      }

      var tampon = '';
      final flux = rep.stream.transform(utf8.decoder).timeout(const Duration(seconds: 7));
      await for (final morceau in flux) {
        if (DateTime.now().difference(debut).inSeconds >= 16) {
          if (aEmis) break;
          throw TimeoutException('Flux SSE AR trop lent');
        }
        tampon += morceau;
        final lignes = tampon.split('\n');
        tampon = lignes.removeLast();
        for (final ligne in lignes) {
          final t = ligne.trim();
          if (!t.startsWith('data:')) continue;
          final charge = t.substring(5).trim();
          if (charge.isEmpty) continue;
          final evt = _jsonOuNull(charge);
          if (evt == null) continue;
          final type = evt['type']?.toString();
          final ms = DateTime.now().difference(debut).inMilliseconds;
          if (type == 'vin' && evt['wine'] is Map) {
            aEmis = true;
            premierVinClientMs ??= ms;
            devise ??= ScannedMenu.normaliserDevise(evt['currency']);
            final parsed = parserBouteillesServeur([evt['wine']], devise: devise);
            if (parsed.isNotEmpty) {
              nbVinsEmis++;
              yield EvenementZoneAr(bouteille: parsed.first, devise: devise, dureeMs: ms);
            }
          } else if (type == 'enrichissement' && evt['items'] is List) {
            final parCle = <String, ({double? prixMedian, double? prixMin, int? nbObs})>{};
            for (final it in (evt['items'] as List)) {
              if (it is! Map) continue;
              final cle = it['cle_vin']?.toString().trim();
              if (cle == null || cle.isEmpty) continue;
              parCle[cle] = (
                prixMedian: (it['prix_constate_median'] as num?)?.toDouble(),
                prixMin: (it['prix_constate_min'] as num?)?.toDouble(),
                nbObs: (it['nb_observations_comm'] as num?)?.toInt(),
              );
            }
            if (parCle.isNotEmpty) {
              yield EvenementZoneAr(
                devise: devise,
                dureeMs: ms,
                enrichissementCollectif: parCle,
              );
            }
          } else if (type == 'fin') {
            aEmis = true;
            devise ??= ScannedMenu.normaliserDevise(evt['currency']);
            unawaited(Future.wait(
              AiCostTrackerService().enregistrerCoutsServeur(evt, client.auth.currentUser?.id),
            ));
            final masques = parserBoitesMasquees((evt['unreadable_boxes'] as List?) ?? const []);
            final modele = evt['modele']?.toString() ?? '?';
            final ttfbSrv = evt['ttfb_ms'];
            AppLogger.info(
              'RAYON_AR',
              'Flux AR ($modele) : $nbVinsEmis vin(s), ${masques.length} masquée(s) • 1re bulle ${premierVinClientMs ?? ms}ms (srv ${ttfbSrv ?? '-'}ms) • total ${ms}ms',
            );
            yield EvenementZoneAr(masques: masques, devise: devise, dureeMs: ms, termine: true);
            return;
          } else if (type == 'erreur') {
            throw ErreurDite(tr('Réseau trop lent ou instable pour la Loupe AR.',
                'Network too slow or unstable for Live AR Loupe.'));
          }
        }
      }
      if (aEmis) {
        yield EvenementZoneAr(
          devise: devise,
          dureeMs: DateTime.now().difference(debut).inMilliseconds,
          termine: true,
        );
        return;
      }
      throw http.ClientException('Flux SSE AR vide');
    } catch (e) {
      if (e is LimiteIaAtteinte || e is ErreurDite) rethrow;
      if (aEmis) {
        yield EvenementZoneAr(
          devise: devise,
          dureeMs: DateTime.now().difference(debut).inMilliseconds,
          termine: true,
        );
        return;
      }
      if (!reponseNonSse) {
        _reinitialiserHttpPersistant();
        // Ne jamais relancer un second appel de 35 s sur timeout / coupure 4G (gel de 65 s en magasin).
        AppLogger.info('RAYON_AR_SSE', 'Arrêt rapide flux AR : $e');
        throw ErreurDite(tr('Réseau trop lent ou instable pour la Loupe AR.',
            'Network too slow or unstable for Live AR Loupe.'));
      }
      AppLogger.info('RAYON_AR_SSE', 'Repli AR classique (non-SSE) : $e');
      final res = await analyserZoneAr(
        rawBytes: jpeg,
        languageCode: languageCode,
        dejaRedimensionne: true,
        bandeVerticale: bandeVerticale,
      );
      for (final b in res.bouteilles) {
        yield EvenementZoneAr(bouteille: b, devise: res.devise, dureeMs: res.dureeMs);
      }
      yield EvenementZoneAr(masques: res.masques, devise: res.devise, dureeMs: res.dureeMs, termine: true);
    }
  }

  static List<BoiteBouteille> parserBoitesMasquees(List<dynamic> rawBoxes) => [
        for (final item in rawBoxes)
          if (BoiteBouteille.fromJson(item) case final b?) b,
      ];

  static Map<String, dynamic>? _jsonOuNull(String s) {
    try {
      final d = jsonDecode(s);
      return d is Map ? Map<String, dynamic>.from(d) : null;
    } catch (_) {
      return null;
    }
  }

  static Uint8List _redimensionnerPourAr(Uint8List raw) {
    final decoded = img.decodeImage(raw);
    if (decoded == null) return raw;
    var im = img.bakeOrientation(decoded);
    // 760 px q74 (~50 Ko) : reste dans 1 seule tuile Vision Gemini (≤ 768 px) et ultra-rapide sur 4G.
    const maxDim = 760;
    if (im.width > maxDim || im.height > maxDim) {
      im = im.width >= im.height
          ? img.copyResize(im, width: maxDim)
          : img.copyResize(im, height: maxDim);
    }
    return Uint8List.fromList(img.encodeJpg(im, quality: 74));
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
        promoLot: _nonVide(map['promo_lot']?.toString()),
        certificationBio: _nonVide(map['certification_bio']?.toString()),
        nbFacings: ((map['facings'] as num?)?.toInt() ?? 1).clamp(1, 20),
        estMarqueDistributeur: map['is_private_label'] == true,
        cleVin: _nonVide(map['cle_vin']?.toString()),
        prixConstateMedian: (map['prix_constate_median'] as num?)?.toDouble(),
        prixConstateMin: (map['prix_constate_min'] as num?)?.toDouble(),
        nbObservationsComm: (map['nb_observations_comm'] as num?)?.toInt(),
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
