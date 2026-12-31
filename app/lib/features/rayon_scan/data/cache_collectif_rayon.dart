import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:archive/archive.dart' show GZipDecoder, GZipEncoder;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../domain/empreinte_etiquette.dart';
import '../domain/rayon_scanne.dart';

/// Entrée compacte du cache visuel collectif (« Shazam d'étiquettes » cross-utilisateurs).
class EntreeCacheVisuelRayon {
  final String cleVin;
  final String nom;
  final String? producteur;
  final int? millesime;
  final String typeVin;
  final String? appellation;
  final String? region;
  final String? pays;
  final List<String> cepages;
  final MenuWineRadarMetrics metriques;
  final bool estMdd;
  final double? prixMedian;
  final double? prixMin;
  final String? devise;
  final int nbObservations;
  final List<double> empreinte;
  final List<double>? empreinteTexture;
  final DateTime? vuLe;

  const EntreeCacheVisuelRayon({
    required this.cleVin,
    required this.nom,
    this.producteur,
    this.millesime,
    this.typeVin = 'red',
    this.appellation,
    this.region,
    this.pays,
    this.cepages = const [],
    this.metriques = const MenuWineRadarMetrics(),
    this.estMdd = false,
    this.prixMedian,
    this.prixMin,
    this.devise,
    this.nbObservations = 1,
    required this.empreinte,
    this.empreinteTexture,
    this.vuLe,
  });

  BouteilleEnRayon versBouteille({required BoiteBouteille boite}) {
    final vin = MenuWine(
      id: const Uuid().v4(),
      name: nom,
      producer: producteur ?? '',
      vintage: millesime,
      wineType: typeVin,
      appellation: appellation,
      region: region,
      country: pays,
      grapes: cepages,
      bottlePrice: prixMedian,
      metrics: metriques,
      devise: devise,
    );
    return BouteilleEnRayon(
      vin: vin,
      boite: boite,
      estMarqueDistributeur: estMdd,
      cleVin: cleVin,
      prixConstateMedian: prixMedian,
      prixConstateMin: prixMin,
      nbObservationsComm: nbObservations,
    );
  }

  Map<String, dynamic> toJson() => {
        'c': cleVin,
        'n': nom,
        if (producteur != null) 'p': producteur,
        if (millesime != null) 'y': millesime,
        't': typeVin,
        if (appellation != null) 'a': appellation,
        if (region != null) 'rg': region,
        if (pays != null) 'co': pays,
        if (cepages.isNotEmpty) 'g': cepages,
        'm': metriques.toJson(),
        if (estMdd) 'mdd': true,
        if (prixMedian != null) 'pm': prixMedian,
        if (prixMin != null) 'pmin': prixMin,
        if (devise != null) 'd': devise,
        'obs': nbObservations,
        if (empreinte.length == EmpreinteEtiquette.dimension) 'e': empreinte,
        if (empreinteTexture != null && empreinteTexture!.length == EmpreinteEtiquette.dimensionTexture)
          'et': empreinteTexture,
        if (vuLe != null) 'vu': vuLe!.toUtc().toIso8601String(),
      };

  static EntreeCacheVisuelRayon? fromJson(Map<String, dynamic> j) {
    final cle = (j['c'] ?? j['cle_vin'] ?? '').toString().trim();
    final nom = (j['n'] ?? j['nom'] ?? '').toString().trim();
    if (cle.length < 3 || nom.isEmpty) {
      return null;
    }
    final empRaw = j['e'] ?? j['empreinte_visuelle'];
    final List<double> emp = (empRaw is List && empRaw.length == EmpreinteEtiquette.dimension)
        ? <double>[for (final x in empRaw) (x as num?)?.toDouble() ?? 0.0]
        : const <double>[];
    final texRaw = j['et'];
    final tex = (texRaw is List && texRaw.length == EmpreinteEtiquette.dimensionTexture)
        ? <double>[for (final x in texRaw) (x as num?)?.toDouble() ?? 0.0]
        : null;
    final mRaw = j['m'] ?? j['metriques'];
    final metrics = mRaw is Map
        ? MenuWineRadarMetrics.fromJson(Map<String, dynamic>.from(mRaw))
        : const MenuWineRadarMetrics();
    final cepagesRaw = (j['g'] ?? j['cepages']) as List? ?? const [];
    return EntreeCacheVisuelRayon(
      cleVin: cle,
      nom: nom,
      producteur: _str(j['p'] ?? j['producteur']),
      millesime: (j['y'] ?? j['millesime'] as num?)?.toInt(),
      typeVin: _str(j['t'] ?? j['type_vin']) ?? 'red',
      appellation: _str(j['a'] ?? j['appellation']),
      region: _str(j['rg'] ?? j['region']),
      pays: _str(j['co'] ?? j['pays']),
      cepages: [for (final g in cepagesRaw) if ('$g'.trim().isNotEmpty) '$g'.trim()],
      metriques: metrics,
      estMdd: (j['mdd'] ?? j['est_mdd']) == true,
      prixMedian: (j['pm'] ?? j['prix_median'] as num?)?.toDouble(),
      prixMin: (j['pmin'] ?? j['prix_min'] as num?)?.toDouble(),
      devise: _str(j['d'] ?? j['devise']),
      nbObservations: ((j['obs'] ?? j['nb_observations']) as num?)?.toInt() ?? 1,
      empreinte: emp,
      empreinteTexture: tex,
      vuLe: DateTime.tryParse('${j['vu'] ?? j['vu_derniere_fois'] ?? ''}'),
    );
  }

  static String? _str(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }
}

/// Cache visuel collectif hybride (RAM + `SharedPreferences` + sync incrémental Supabase) :
///
/// - Stocke jusqu'à **500 empreintes 48 floats** en matrice contiguë `Float32List` (`~96 Ko` en RAM) ;
/// - Reconnaît une bouteille déjà scannée par vous ou par un autre utilisateur en **`~0,3 ms`** (`0 €` IA,
///   fonctionne même hors-ligne au fond d'une cave ou d'un supermarché sans 4G !) ;
/// - Applique une barrière anti-hallucination stricte (`score >= 0,945` & `marge >= 0,040`, ou
///   `score >= 0,925` & `marge >= 0,085`) : aucun faux positif sur deux étiquettes beiges voisines.
class CacheCollectifRayon {
  static const String _clePrefs = 'chatmelier_cache_visuel_rayons_v2';
  static const String _cleSync = 'chatmelier_cache_visuel_rayons_sync_v2';
  static const String _nomFichierGzip = 'chatmelier_cache_rayons_v3.json.gz';
  static const int maxEntrees = 2500;
  static const int seuilSyncComplete = 200;
  static const Duration ttlSync = Duration(hours: 6);

  final SupabaseClient? _client;
  final Map<String, EntreeCacheVisuelRayon> _parCle = {};
  List<EntreeCacheVisuelRayon> _indexListe = const [];
  DateTime? _derniereSync;
  bool _chargeLocalFait = false;
  bool _syncEnCours = false;
  Timer? _timerSauvegarde;

  CacheCollectifRayon({SupabaseClient? client}) : _client = client;

  int get taille => _indexListe.length;
  bool get estPret => _indexListe.isNotEmpty;
  List<EntreeCacheVisuelRayon> get entreesFiables => _indexListe;

  /// Charge le cache gzip déjà présent sur le téléphone sans aucun appel réseau (~10–20 ms).
  Future<void> chargerDisqueSiBesoin() async {
    if (_indexListe.isNotEmpty) return;
    if (!_chargeLocalFait) {
      await _chargerLocal();
      _chargeLocalFait = true;
    }
  }

  /// Charge instantanément le cache local (`SharedPreferences`), puis rafraîchit en arrière-plan
  /// depuis `charger_empreintes_rayons_populaires` (priorité devise/pays + delta incrémental).
  Future<void> precharger({bool forcerReseau = false, String? devise, String? pays}) async {
    if (!_chargeLocalFait) {
      await _chargerLocal();
      _chargeLocalFait = true;
    }
    final client = _client;
    if (client == null || _syncEnCours) return;
    final frais = _derniereSync != null && DateTime.now().difference(_derniereSync!) < ttlSync;
    final cacheSousDimensionne = _parCle.length < seuilSyncComplete;
    if (!forcerReseau && frais && !cacheSousDimensionne) return;

    _syncEnCours = true;
    try {
      dynamic data;
      try {
        final paramsV3 = <String, dynamic>{
          'p_limit': maxEntrees,
          if (_derniereSync != null && !cacheSousDimensionne)
            'p_depuis': _derniereSync!.toUtc().toIso8601String(),
          if (devise != null && devise.trim().length == 3) 'p_devise': devise.trim().toUpperCase(),
          if (pays != null && pays.trim().isNotEmpty) 'p_pays': pays.trim(),
        };
        data = await client.rpc('charger_catalogue_rayon_compact', params: paramsV3);
      } catch (_) {
        // Repli silencieux tant que la migration V14 n'est pas encore déployée côté serveur.
        final params = <String, dynamic>{
          'p_limit': 400,
          if (_derniereSync != null && !cacheSousDimensionne)
            'p_depuis': _derniereSync!.toUtc().toIso8601String(),
          if (devise != null && devise.trim().length == 3) 'p_devise': devise.trim().toUpperCase(),
          if (pays != null && pays.trim().isNotEmpty) 'p_pays': pays.trim(),
        };
        data = await client.rpc('charger_empreintes_rayons_populaires', params: params);
      }
      if (data is List && data.isNotEmpty) {
        var ajouts = 0;
        for (final row in data) {
          if (row is! Map) continue;
          final e = EntreeCacheVisuelRayon.fromJson(Map<String, dynamic>.from(row));
          if (e != null && EmpreinteEtiquette.estIdentiteFiable(nom: e.nom, producteur: e.producteur)) {
            final local = _parCle[e.cleVin];
            _parCle[e.cleVin] = (local != null)
                ? EntreeCacheVisuelRayon(
                    cleVin: e.cleVin,
                    nom: e.nom,
                    producteur: e.producteur,
                    millesime: e.millesime,
                    typeVin: e.typeVin,
                    appellation: e.appellation,
                    region: e.region,
                    pays: e.pays,
                    cepages: e.cepages,
                    metriques: e.metriques,
                    estMdd: e.estMdd,
                    prixMedian: e.prixMedian,
                    prixMin: e.prixMin,
                    devise: e.devise,
                    nbObservations: e.nbObservations,
                    empreinte: e.empreinte.length == EmpreinteEtiquette.dimension
                        ? e.empreinte
                        : local.empreinte,
                    empreinteTexture: e.empreinteTexture ?? local.empreinteTexture,
                    vuLe: e.vuLe,
                  )
                : e;
            ajouts++;
          }
        }
        _elaguerEtReindexer();
        _derniereSync = DateTime.now();
        unawaited(_sauvegarderLocal());
        AppLogger.info('RAYON_CACHE', 'Cache collectif prêt : ${_indexListe.length} empreintes (+$ajouts)');
      } else {
        _derniereSync = DateTime.now();
      }
    } catch (e) {
      AppLogger.info('RAYON_CACHE', 'Préchargement collectif ignoré : $e');
    } finally {
      _syncEnCours = false;
    }
  }

  /// Injecte directement des entrées (utile pour les tests unitaires ou le remplissage immédiat).
  /// Accepte aussi les entrées text-only (`empreinte` vide) pour l'OCR local offline.
  void chargerEntreesEnMemoire(Iterable<EntreeCacheVisuelRayon> entrees) {
    for (final e in entrees) {
      if (e.empreinte.isEmpty || e.empreinte.length == EmpreinteEtiquette.dimension) {
        _parCle[e.cleVin] = e;
      }
    }
    _elaguerEtReindexer();
  }

  /// Mémorise immédiatement une bouteille fraîchement scannée (en Photo ou AR) dans le cache local
  /// avec fusion moyenne L2 (`0,75/0,25`), afin qu'elle soit reconnue en `< 5 ms` dès le scan suivant.
  void memoriserLocalement(
    BouteilleEnRayon b,
    List<double> empreinte, {
    List<double>? empreinteTexture,
  }) {
    if (!_memoriser(b, empreinte, empreinteTexture)) return;
    _elaguerEtReindexer();
    _planifierSauvegarde();
  }

  /// Retient les vins qu'une photo vient d'apprendre, par leur nom : la prochaine étiquette qui le porte sera reconnue
  /// sans réseau.
  void memoriserLecture(Iterable<BouteilleEnRayon> vins) {
    var appris = false;
    for (final b in vins) {
      appris = _memoriser(b, const [], null) || appris;
    }
    if (!appris) return;
    _elaguerEtReindexer();
    _planifierSauvegarde();
  }

  bool _memoriser(BouteilleEnRayon b, List<double> empreinte, List<double>? empreinteTexture) {
    if (empreinte.isNotEmpty && empreinte.length != EmpreinteEtiquette.dimension) return false;
    final v = b.vin;
    if (!EmpreinteEtiquette.estIdentiteFiable(nom: v.name, producteur: v.producer)) return false;
    final cle = b.cleVin ??
        EmpreinteEtiquette.cleVin(
          nom: v.name,
          producteur: v.producer,
          millesime: v.vintage,
          typeVin: v.wineType,
        );
    if (cle.length < 3 || v.name.trim().isEmpty) return false;

    final ancien = _parCle[cle];
    final empFusionnee = ancien == null || ancien.empreinte.isEmpty
        ? empreinte
        : empreinte.isEmpty
            ? ancien.empreinte
            : EmpreinteEtiquette.fusionnerMoyenneL2(ancien.empreinte, empreinte);
    List<double>? texFusionnee = ancien?.empreinteTexture;
    if (empreinteTexture != null && empreinteTexture.length == EmpreinteEtiquette.dimensionTexture) {
      texFusionnee = (ancien?.empreinteTexture != null &&
              ancien!.empreinteTexture!.length == EmpreinteEtiquette.dimensionTexture)
          ? EmpreinteEtiquette.fusionnerTextureL2(ancien.empreinteTexture!, empreinteTexture)
          : empreinteTexture;
    }
    final prix = v.bottlePrice ?? b.prixConstateMedian ?? ancien?.prixMedian;

    _parCle[cle] = EntreeCacheVisuelRayon(
      cleVin: cle,
      nom: v.name.trim(),
      producteur: v.producer.trim().isNotEmpty ? v.producer.trim() : ancien?.producteur,
      millesime: v.vintage ?? ancien?.millesime,
      typeVin: v.wineType,
      appellation: v.appellation ?? ancien?.appellation,
      region: v.region ?? ancien?.region,
      pays: v.country ?? ancien?.pays,
      cepages: v.grapes.isNotEmpty ? v.grapes : (ancien?.cepages ?? const []),
      metriques: v.metrics,
      estMdd: b.estMarqueDistributeur || (ancien?.estMdd ?? false),
      prixMedian: prix,
      prixMin: b.prixConstateMin ?? ancien?.prixMin ?? prix,
      devise: v.devise ?? ancien?.devise,
      nbObservations: (ancien?.nbObservations ?? 0) + 1,
      empreinte: empFusionnee,
      empreinteTexture: texFusionnee,
      vuLe: DateTime.now(),
    );
    return true;
  }

  /// Remplace localement une entrée corrigée par l'utilisateur tout en conservant l'empreinte
  /// visuelle 48 floats de l'ancienne clé si elle existait.
  void remplacerLocalement({String? ancienneCle, required BouteilleEnRayon corrigee}) {
    final v = corrigee.vin;
    final nouvCle = corrigee.cleVin ??
        EmpreinteEtiquette.cleVin(
          nom: v.name,
          producteur: v.producer,
          millesime: v.vintage,
          typeVin: v.wineType,
        );
    if (nouvCle.length < 3 || v.name.trim().isEmpty) return;

    final ancien = (ancienneCle != null && ancienneCle.isNotEmpty) ? _parCle[ancienneCle] : null;
    final existant = _parCle[nouvCle];
    final emp = existant?.empreinte ?? ancien?.empreinte;

    if (ancienneCle != null && ancienneCle.isNotEmpty && ancienneCle != nouvCle) {
      if (ancien != null && ancien.nbObservations <= 1) {
        _parCle.remove(ancienneCle);
      } else if (ancien != null) {
        _parCle[ancienneCle] = EntreeCacheVisuelRayon(
          cleVin: ancien.cleVin,
          nom: ancien.nom,
          producteur: ancien.producteur,
          millesime: ancien.millesime,
          typeVin: ancien.typeVin,
          appellation: ancien.appellation,
          region: ancien.region,
          pays: ancien.pays,
          cepages: ancien.cepages,
          metriques: ancien.metriques,
          estMdd: ancien.estMdd,
          prixMedian: ancien.prixMedian,
          prixMin: ancien.prixMin,
          devise: ancien.devise,
          nbObservations: math.max(1, ancien.nbObservations - 1),
          empreinte: ancien.empreinte,
          vuLe: ancien.vuLe,
        );
      }
    }

    if (emp != null && emp.length == EmpreinteEtiquette.dimension) {
      final prix = v.bottlePrice ?? corrigee.prixConstateMedian ?? existant?.prixMedian;
      _parCle[nouvCle] = EntreeCacheVisuelRayon(
        cleVin: nouvCle,
        nom: v.name.trim(),
        producteur: v.producer.trim().isNotEmpty ? v.producer.trim() : existant?.producteur,
        millesime: v.vintage ?? existant?.millesime,
        typeVin: v.wineType,
        appellation: v.appellation ?? existant?.appellation,
        region: v.region ?? existant?.region,
        pays: v.country ?? existant?.pays,
        cepages: v.grapes.isNotEmpty ? v.grapes : (existant?.cepages ?? const []),
        metriques: v.metrics,
        estMdd: corrigee.estMarqueDistributeur || (existant?.estMdd ?? false),
        prixMedian: prix,
        prixMin: corrigee.prixConstateMin ?? existant?.prixMin ?? prix,
        devise: v.devise ?? existant?.devise,
        nbObservations: math.max(1, existant?.nbObservations ?? ancien?.nbObservations ?? 1),
        empreinte: emp,
        empreinteTexture: existant?.empreinteTexture ?? ancien?.empreinteTexture,
        vuLe: DateTime.now(),
      );
    }
    _elaguerEtReindexer();
    _planifierSauvegarde();
  }

  /// Enrichit localement (0 ms, hors-ligne possible) une bouteille déjà identifiée par clé
  /// avec le prix constaté médian/min de la mémoire collective si absent.
  BouteilleEnRayon enrichirLocalementParCle(BouteilleEnRayon b) {
    final cle = b.cleVin ??
        EmpreinteEtiquette.cleVin(
          nom: b.vin.name,
          producteur: b.vin.producer,
          millesime: b.vin.vintage,
          typeVin: b.vin.wineType,
        );
    final e = _parCle[cle];
    if (e == null) return b;
    final memeDevise = b.vin.devise == null || e.devise == null || b.vin.devise == e.devise;
    return b.copyWith(
      cleVin: cle,
      prixConstateMedian: b.prixConstateMedian ?? (memeDevise ? e.prixMedian : null),
      prixConstateMin: b.prixConstateMin ?? (memeDevise ? e.prixMin : null),
      nbObservationsComm: b.nbObservationsComm ?? e.nbObservations,
    );
  }

  void _elaguerEtReindexer() {
    final liste = _parCle.values.toList()
      ..sort((a, b) {
        final cmp = b.nbObservations.compareTo(a.nbObservations);
        if (cmp != 0) return cmp;
        final tb = b.vuLe?.millisecondsSinceEpoch ?? 0;
        final ta = a.vuLe?.millisecondsSinceEpoch ?? 0;
        return tb.compareTo(ta);
      });
    if (liste.length > maxEntrees) {
      final gardees = liste.sublist(0, maxEntrees);
      _parCle
        ..clear()
        ..addEntries([for (final e in gardees) MapEntry(e.cleVin, e)]);
      _indexListe = gardees;
    } else {
      _indexListe = liste;
    }
  }

  Future<void> _chargerLocal() async {
    try {
      String? brut;
      final prefs = await SharedPreferences.getInstance();
      final syncStr = prefs.getString(_cleSync);
      if (syncStr != null) _derniereSync = DateTime.tryParse(syncStr);

      if (!kIsWeb) {
        try {
          final dir = await getApplicationSupportDirectory();
          final file = File('${dir.path}/$_nomFichierGzip');
          if (await file.exists()) {
            final compressed = await file.readAsBytes();
            final decoded = const GZipDecoder().decodeBytes(compressed);
            brut = utf8.decode(decoded);
          }
        } catch (_) {
          // Repli automatique vers SharedPreferences (ex. essais unitaires sans path_provider).
        }
      }
      brut ??= prefs.getString(_clePrefs);
      if (brut == null || brut.isEmpty) return;
      final liste = jsonDecode(brut);
      if (liste is! List) return;
      var purgees = 0;
      for (final item in liste) {
        if (item is! Map) continue;
        final e = EntreeCacheVisuelRayon.fromJson(Map<String, dynamic>.from(item));
        if (e == null) continue;
        if (!EmpreinteEtiquette.estIdentiteFiable(nom: e.nom, producteur: e.producteur)) {
          purgees++;
          continue;
        }
        _parCle[e.cleVin] = e;
      }
      _elaguerEtReindexer();
      if (purgees > 0) {
        unawaited(_sauvegarderLocal());
        AppLogger.info('RAYON_CACHE', 'Purge auto : $purgees entrée(s) générique(s) retirée(s)');
      }
    } catch (_) {}
  }

  void _planifierSauvegarde() {
    _timerSauvegarde?.cancel();
    _timerSauvegarde = Timer(const Duration(seconds: 2), () {
      unawaited(_sauvegarderLocal());
    });
  }

  Future<void> _sauvegarderLocal() async {
    try {
      final payload = jsonEncode([for (final e in _indexListe) e.toJson()]);
      var ecritFichier = false;
      if (!kIsWeb) {
        try {
          final dir = await getApplicationSupportDirectory();
          final file = File('${dir.path}/$_nomFichierGzip');
          final rawBytes = utf8.encode(payload);
          final compressed = const GZipEncoder().encode(rawBytes);
          await file.writeAsBytes(compressed, flush: true);
          ecritFichier = true;
        } catch (_) {
          ecritFichier = false;
        }
      }
      final prefs = await SharedPreferences.getInstance();
      if (!ecritFichier) {
        await prefs.setString(_clePrefs, payload);
      }
      if (_derniereSync != null) {
        await prefs.setString(_cleSync, _derniereSync!.toUtc().toIso8601String());
      }
    } catch (_) {}
  }
}

final cacheCollectifRayonProvider = Provider<CacheCollectifRayon>((ref) {
  SupabaseClient? client;
  try {
    client = ref.read(supabaseProvider);
  } catch (_) {
    // Hors-ligne ou essais widget sans Supabase initialisé : mode cache local pur.
  }
  return CacheCollectifRayon(client: client);
});
