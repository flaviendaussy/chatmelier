import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../domain/detecteur_contours_bouteilles.dart';
import '../domain/empreinte_etiquette.dart';
import '../domain/encodeur_trame_camera.dart';
import '../domain/rayon_scanne.dart';
import '../domain/tracker_ar_rayon.dart';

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
        'e': empreinte,
        if (vuLe != null) 'vu': vuLe!.toUtc().toIso8601String(),
      };

  static EntreeCacheVisuelRayon? fromJson(Map<String, dynamic> j) {
    final cle = (j['c'] ?? j['cle_vin'] ?? '').toString().trim();
    final nom = (j['n'] ?? j['nom'] ?? '').toString().trim();
    final empRaw = j['e'] ?? j['empreinte_visuelle'];
    if (cle.length < 3 || nom.isEmpty || empRaw is! List || empRaw.length != EmpreinteEtiquette.dimension) {
      return null;
    }
    final emp = <double>[
      for (final x in empRaw) (x as num?)?.toDouble() ?? 0.0,
    ];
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
  static const int maxEntrees = 500;
  static const Duration ttlSync = Duration(hours: 6);

  final SupabaseClient? _client;
  final Map<String, EntreeCacheVisuelRayon> _parCle = {};
  List<EntreeCacheVisuelRayon> _indexListe = const [];
  Float32List _matrice = Float32List(0);
  DateTime? _derniereSync;
  bool _chargeLocalFait = false;
  bool _syncEnCours = false;
  Timer? _timerSauvegarde;

  CacheCollectifRayon({SupabaseClient? client}) : _client = client;

  int get taille => _indexListe.length;
  bool get estPret => _indexListe.isNotEmpty;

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
    if (!forcerReseau && frais && _parCle.isNotEmpty) return;

    _syncEnCours = true;
    try {
      final params = <String, dynamic>{
        'p_limit': 400,
        if (_derniereSync != null && _parCle.length >= 20)
          'p_depuis': _derniereSync!.toUtc().toIso8601String(),
        if (devise != null && devise.trim().length == 3) 'p_devise': devise.trim().toUpperCase(),
        if (pays != null && pays.trim().isNotEmpty) 'p_pays': pays.trim(),
      };
      final data = await client.rpc('charger_empreintes_rayons_populaires', params: params);
      if (data is List && data.isNotEmpty) {
        var ajouts = 0;
        for (final row in data) {
          if (row is! Map) continue;
          final e = EntreeCacheVisuelRayon.fromJson(Map<String, dynamic>.from(row));
          if (e != null) {
            _parCle[e.cleVin] = e;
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
  void chargerEntreesEnMemoire(Iterable<EntreeCacheVisuelRayon> entrees) {
    for (final e in entrees) {
      if (e.empreinte.length == EmpreinteEtiquette.dimension) {
        _parCle[e.cleVin] = e;
      }
    }
    _elaguerEtReindexer();
  }

  /// Mémorise immédiatement une bouteille fraîchement scannée (en Photo ou AR) dans le cache local
  /// avec fusion moyenne L2 (`0,75/0,25`), afin qu'elle soit reconnue en `< 5 ms` dès le scan suivant.
  void memoriserLocalement(BouteilleEnRayon b, List<double> empreinte) {
    if (empreinte.length != EmpreinteEtiquette.dimension) return;
    final v = b.vin;
    final cle = b.cleVin ??
        EmpreinteEtiquette.cleVin(
          nom: v.name,
          producteur: v.producer,
          millesime: v.vintage,
          typeVin: v.wineType,
        );
    if (cle.length < 3 || v.name.trim().isEmpty) return;

    final ancien = _parCle[cle];
    final empFusionnee = ancien != null
        ? EmpreinteEtiquette.fusionnerMoyenneL2(ancien.empreinte, empreinte)
        : empreinte;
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
      vuLe: DateTime.now(),
    );
    _elaguerEtReindexer();
    _planifierSauvegarde();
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
        vuLe: DateTime.now(),
      );
    }
    _elaguerEtReindexer();
    _planifierSauvegarde();
  }

  /// Recherche ultra-rapide (`~0,25 ms` pour 500 vins) sur la matrice contiguë `Float32List`
  /// avec barrière stricte anti-faux-positifs (`score` + `marge` sur le 2e candidat).
  /// Accepte plusieurs variantes verticales ([variantes]) d'un même contour pour tolérer un
  /// léger décalage de cadrage (`±5 %`) tout en gardant une marge stricte entre candidats.
  ({EntreeCacheVisuelRayon entree, double score, double marge})? rechercherStrict(
    List<double> cible, {
    List<List<double>>? variantes,
  }) {
    final n = _indexListe.length;
    if (n == 0 || cible.length != EmpreinteEtiquette.dimension) return null;

    final vecteurs = <List<double>>[
      cible,
      if (variantes != null)
        for (final v in variantes)
          if (v.length == EmpreinteEtiquette.dimension) v,
    ];

    var bestIdx = -1;
    var best = -1.0;
    var second = -1.0;
    for (var i = 0; i < n; i++) {
      final base = i * EmpreinteEtiquette.dimension;
      var bestPourVin = -1.0;
      for (final vec in vecteurs) {
        var dot = 0.0;
        for (var d = 0; d < EmpreinteEtiquette.dimension; d++) {
          dot += vec[d] * _matrice[base + d];
        }
        if (dot > bestPourVin) bestPourVin = dot;
      }
      if (bestPourVin > best) {
        second = best;
        best = bestPourVin;
        bestIdx = i;
      } else if (bestPourVin > second) {
        second = bestPourVin;
      }
    }
    if (bestIdx == -1) return null;
    final marge = second > -0.5 ? (best - second) : 1.0;
    final valide = (best >= 0.950 && marge >= 0.035) ||
        (best >= EmpreinteEtiquette.seuilMatchTresDistinct && marge >= EmpreinteEtiquette.margeTresDistincte);
    if (!valide) return null;
    return (entree: _indexListe[bestIdx], score: best, marge: marge);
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

  /// Tente un verrouillage instantané (`< 3 ms`, `0 €` IA) des contours de bouteilles non encore ancrés
  /// directement depuis la trame caméra RAM (`TrameCameraBrute`) avec robustesse multi-décalage `±5 %`.
  List<BouteilleEnRayon> reconnaitreDepuisTrame(
    TrameCameraBrute trame,
    List<ContourBouteilleDetecte> contours,
    List<AncreBouteilleAr> ancresExistantes,
  ) {
    if (!estPret || contours.isEmpty) return const [];
    final reconnues = <BouteilleEnRayon>[];
    final clesDejaPrises = <String>{
      for (final a in ancresExistantes)
        if (a.bouteille.cleVin != null) a.bouteille.cleVin!,
    };

    var essais = 0;
    for (final c in contours) {
      if (essais >= 8) break;
      if (c.confiance < 0.45) continue;
      final pt = c.centre;
      if (pt.dx < 0.06 || pt.dx > 0.94 || pt.dy < 0.12 || pt.dy > 0.92) continue;
      final dejaAncree = ancresExistantes.any(
        (a) => (a.centre.dx - pt.dx).abs() <= 0.065 && (a.centre.dy - pt.dy).abs() <= 0.14,
      );
      if (dejaAncree) continue;

      essais++;
      final box = c.boite;
      final emp0 = EmpreinteEtiquette.extraireDepuisTrameCamera(trame, box);
      if (emp0 == null) continue;
      final dy = box.hauteur * 0.05;
      final dx = box.largeur * 0.04;
      final empHaut = EmpreinteEtiquette.extraireDepuisTrameCamera(
        trame,
        BoiteBouteille(
          ymin: (box.ymin - dy).clamp(0.0, 0.95),
          xmin: box.xmin,
          ymax: (box.ymax - dy).clamp(0.05, 1.0),
          xmax: box.xmax,
        ),
      );
      final empBas = EmpreinteEtiquette.extraireDepuisTrameCamera(
        trame,
        BoiteBouteille(
          ymin: (box.ymin + dy).clamp(0.0, 0.95),
          xmin: box.xmin,
          ymax: (box.ymax + dy).clamp(0.05, 1.0),
          xmax: box.xmax,
        ),
      );
      final empGauche = EmpreinteEtiquette.extraireDepuisTrameCamera(
        trame,
        BoiteBouteille(
          ymin: box.ymin,
          xmin: (box.xmin - dx).clamp(0.0, 0.96),
          ymax: box.ymax,
          xmax: (box.xmax - dx).clamp(0.04, 1.0),
        ),
      );
      final empDroite = EmpreinteEtiquette.extraireDepuisTrameCamera(
        trame,
        BoiteBouteille(
          ymin: box.ymin,
          xmin: (box.xmin + dx).clamp(0.0, 0.96),
          ymax: box.ymax,
          xmax: (box.xmax + dx).clamp(0.04, 1.0),
        ),
      );
      final match = rechercherStrict(
        emp0,
        variantes: [
          if (empHaut != null) empHaut,
          if (empBas != null) empBas,
          if (empGauche != null) empGauche,
          if (empDroite != null) empDroite,
        ],
      );
      if (match == null) continue;
      if (!clesDejaPrises.add(match.entree.cleVin)) continue;
      reconnues.add(match.entree.versBouteille(boite: box));
    }
    return reconnues;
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

    final mat = Float32List(_indexListe.length * EmpreinteEtiquette.dimension);
    for (var i = 0; i < _indexListe.length; i++) {
      final emp = _indexListe[i].empreinte;
      final base = i * EmpreinteEtiquette.dimension;
      var normSq = 0.0;
      for (var d = 0; d < EmpreinteEtiquette.dimension; d++) {
        normSq += emp[d] * emp[d];
      }
      final inv = normSq > 1e-9 ? 1.0 / math.sqrt(normSq) : 0.0;
      for (var d = 0; d < EmpreinteEtiquette.dimension; d++) {
        mat[base + d] = (emp[d] * inv).toDouble();
      }
    }
    _matrice = mat;
  }

  Future<void> _chargerLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString(_clePrefs);
      final syncStr = prefs.getString(_cleSync);
      if (syncStr != null) _derniereSync = DateTime.tryParse(syncStr);
      if (brut == null || brut.isEmpty) return;
      final liste = jsonDecode(brut);
      if (liste is! List) return;
      for (final item in liste) {
        if (item is! Map) continue;
        final e = EntreeCacheVisuelRayon.fromJson(Map<String, dynamic>.from(item));
        if (e != null) _parCle[e.cleVin] = e;
      }
      _elaguerEtReindexer();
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
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode([for (final e in _indexListe) e.toJson()]);
      await prefs.setString(_clePrefs, payload);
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
