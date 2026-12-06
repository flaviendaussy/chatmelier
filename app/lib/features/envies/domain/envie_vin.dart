import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/wine.dart';
import '../../menu_scan/domain/menu_wine.dart';

/// Un vin repéré à acheter plus tard (`public.envies_vins` · Cycle 3).
class EnvieVin {
  final String id;
  final String? wineId;
  final String nomLibre;
  final String? producteur;
  final int? millesime;
  final String? couleur;
  final String? region;

  /// `'resto'`, `'consulter'`, `'angle_mort'`, `'chat'`, `'manuel'`.
  final String source;
  final String? note;
  final double? prixCible;
  final String devise;
  final DateTime? acheteLe;
  final DateTime createdAt;

  const EnvieVin({
    required this.id,
    this.wineId,
    required this.nomLibre,
    this.producteur,
    this.millesime,
    this.couleur,
    this.region,
    this.source = 'manuel',
    this.note,
    this.prixCible,
    this.devise = 'EUR',
    this.acheteLe,
    required this.createdAt,
  });

  bool get estAchete => acheteLe != null;

  String get titreAffiche {
    final base = nomLibre.trim().isNotEmpty ? nomLibre.trim() : (producteur ?? '');
    return millesime != null ? '$base $millesime' : base;
  }

  String get libelleSource => switch (source) {
        'resto' => tr('Repéré au restaurant', 'Spotted at a restaurant'),
        'consulter' => tr('Scanné en magasin', 'Scanned in store'),
        'angle_mort' => tr('Suggestion de découverte', 'Discovery pick'),
        'chat' => tr('Proposé par le sommelier', 'Suggested by sommelier'),
        _ => tr('Ajouté manuellement', 'Added manually'),
      };

  Map<String, dynamic> toJson({String? userId}) => {
        'id': id,
        if (userId != null) 'user_id': userId,
        if (wineId != null) 'wine_id': wineId,
        'nom_libre': nomLibre,
        if (producteur != null && producteur!.isNotEmpty) 'producteur': producteur,
        if (millesime != null) 'millesime': millesime,
        if (couleur != null && couleur!.isNotEmpty) 'couleur': couleur,
        if (region != null && region!.isNotEmpty) 'region': region,
        'source': source,
        if (note != null && note!.isNotEmpty) 'note': note,
        if (prixCible != null) 'prix_cible': prixCible,
        'devise': devise,
        if (acheteLe != null) 'achete_le': acheteLe!.toUtc().toIso8601String(),
        'created_at': createdAt.toUtc().toIso8601String(),
      };

  factory EnvieVin.fromJson(Map<String, dynamic> json) {
    return EnvieVin(
      id: (json['id'] ?? '').toString(),
      wineId: json['wine_id']?.toString(),
      nomLibre: (json['nom_libre'] ?? '').toString(),
      producteur: json['producteur']?.toString(),
      millesime: (json['millesime'] as num?)?.toInt(),
      couleur: json['couleur']?.toString(),
      region: json['region']?.toString(),
      source: (json['source'] ?? 'manuel').toString(),
      note: json['note']?.toString(),
      prixCible: (json['prix_cible'] as num?)?.toDouble(),
      devise: (json['devise'] ?? 'EUR').toString(),
      acheteLe: json['achete_le'] != null ? DateTime.tryParse(json['achete_le'].toString()) : null,
      createdAt: DateTime.tryParse('${json['created_at'] ?? ''}') ?? DateTime.now(),
    );
  }

  EnvieVin copyWith({
    String? id,
    String? wineId,
    String? nomLibre,
    String? producteur,
    int? millesime,
    String? couleur,
    String? region,
    String? source,
    String? note,
    double? prixCible,
    String? devise,
    DateTime? acheteLe,
    bool effacerAchat = false,
    DateTime? createdAt,
  }) {
    return EnvieVin(
      id: id ?? this.id,
      wineId: wineId ?? this.wineId,
      nomLibre: nomLibre ?? this.nomLibre,
      producteur: producteur ?? this.producteur,
      millesime: millesime ?? this.millesime,
      couleur: couleur ?? this.couleur,
      region: region ?? this.region,
      source: source ?? this.source,
      note: note ?? this.note,
      prixCible: prixCible ?? this.prixCible,
      devise: devise ?? this.devise,
      acheteLe: effacerAchat ? null : (acheteLe ?? this.acheteLe),
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// Rapprochement prudent (zéro faux positif) entre un vin scanné / de carte et `envies_vins`.
class CorrespondanceEnvie {
  CorrespondanceEnvie._();

  static const _motsVides = {
    'chateau', 'domaine', 'maison', 'clos', 'cuvée', 'cuvee', 'vin', 'de', 'du', 'des', 'la', 'le', 'les', 'd', 'l',
    'et', 'a', 'au', 'aux', 'en', 'sur', 'sous', 'grand', 'cru', 'premier', '1er', 'reserve', 'rouge', 'blanc', 'rose',
  };

  static Set<String> _motsSignificatifs(String? texte) {
    if (texte == null || texte.trim().isEmpty) return const {};
    final propre = sansAccents(texte).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    return {
      for (final m in propre.split(' '))
        if (m.length >= 3 && !_motsVides.contains(m)) m,
    };
  }

  static bool _correspond({
    required EnvieVin envie,
    String? wineId,
    required String nom,
    String? producteur,
    int? millesime,
  }) {
    if (envie.estAchete) return false;
    if (wineId != null && wineId.isNotEmpty && envie.wineId != null && envie.wineId == wineId) {
      return true;
    }
    // Si les deux portent un millésime différent, on ne confond pas deux millésimes distincts.
    if (envie.millesime != null && millesime != null && envie.millesime != millesime) {
      return false;
    }

    final motsEnvie = _motsSignificatifs('${envie.nomLibre} ${envie.producteur ?? ''}');
    final motsVin = _motsSignificatifs('$nom ${producteur ?? ''}');
    if (motsEnvie.isEmpty || motsVin.isEmpty) return false;

    final communs = motsEnvie.intersection(motsVin);
    if (communs.isEmpty) return false;

    // Correspondance exacte sur un nom distinctif >= 5 caractères ou recouvrement >= 70 %.
    final ratioEnvie = communs.length / motsEnvie.length;
    final ratioVin = communs.length / motsVin.length;
    if (ratioEnvie >= 0.7 && ratioVin >= 0.5) return true;
    if (communs.length >= 2 && ratioEnvie >= 0.65) return true;
    return false;
  }

  /// Cherche une envie non achetée correspondant à un [Wine] (mode Consulter / Scan).
  static EnvieVin? pourVin(Wine vin, List<EnvieVin> envies) {
    for (final e in envies) {
      if (_correspond(
        envie: e,
        wineId: vin.id,
        nom: vin.name,
        producteur: vin.producer,
        millesime: vin.vintage,
      )) {
        return e;
      }
    }
    return null;
  }

  /// Cherche une envie non achetée correspondant à un [MenuWine] (carte de restaurant / rayon).
  static EnvieVin? pourVinDeCarte(MenuWine vin, List<EnvieVin> envies) {
    for (final e in envies) {
      if (_correspond(
        envie: e,
        nom: vin.name,
        producteur: vin.producer,
        millesime: vin.vintage,
      )) {
        return e;
      }
    }
    return null;
  }
}
