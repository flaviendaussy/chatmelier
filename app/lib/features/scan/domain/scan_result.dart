import '../../cellar/domain/apogee.dart';
import '../../cellar/domain/type_de_vin.dart';
import '../../cellar/domain/wine.dart';

class ScanResult {
  final String name;
  final String? producer;
  final String? cuveeParcel;
  final int? vintage;
  final String wineType;
  final String country;
  final String region;
  final String? subRegion;
  final String? appellation;
  final String? classification;
  final double? alcoholPct;
  final List<Grape> grapes;
  final String? tastingNotes;
  final int? idealDrinkingStart;
  final int? idealDrinkingEnd;
  final int? peakDrinkingStart;
  final int? peakDrinkingEnd;
  final List<String> foodPairings;
  final String? summary;
  final List<CriticScore> criticScores;
  final double? estimatedMarketValue;
  final String estimatedValueCurrency;
  final List<String> sourcesVerified;
  final bool fromCache;
  final int detectedQuantity;
  final String? packagingType;

  /// La description vient d'une vraie recherche en ligne (04/12) : la fenêtre est alors « vérifiée en ligne ».
  final bool isVerifiedOnline;

  /// D'où vient la fenêtre, telle que le serveur ou le catalogue la dit (05/12) : 'sources_web',
  /// 'ia_sommelier', 'estimation_style' ; et les sources œnologiques citées.
  final String? apogeeSource;
  final List<String> apogeeSources;

  /// Ce que le sommelier dit de la fenêtre : une phrase, et sa confiance ('haute', 'moyenne', 'faible').
  final String? apogeeNote;
  final String? apogeeConfidence;

  /// La garde d'un vin sans millésime, en années après l'achat.
  final int? gardeNmAns;

  /// L'élevage, demandé dans la même réponse (04/12).
  final String? elevageType;
  final int? elevageMonths;

  const ScanResult({
    required this.name,
    this.producer,
    this.cuveeParcel,
    this.vintage,
    required this.wineType,
    required this.country,
    required this.region,
    this.subRegion,
    this.appellation,
    this.classification,
    this.alcoholPct,
    this.grapes = const [],
    this.tastingNotes,
    this.idealDrinkingStart,
    this.idealDrinkingEnd,
    this.peakDrinkingStart,
    this.peakDrinkingEnd,
    this.foodPairings = const [],
    this.summary,
    this.criticScores = const [],
    this.estimatedMarketValue,
    this.estimatedValueCurrency = 'EUR',
    this.sourcesVerified = const [],
    this.fromCache = false,
    this.detectedQuantity = 1,
    this.packagingType,
    this.isVerifiedOnline = false,
    this.apogeeSource,
    this.apogeeSources = const [],
    this.apogeeNote,
    this.apogeeConfidence,
    this.gardeNmAns,
    this.elevageType,
    this.elevageMonths,
  });

  factory ScanResult.fromJson(Map<String, dynamic> json) {
    final rawName = json['name'] as String? ?? 'Vin sans nom';
    final rawProducer = json['producer'] as String?;
    final rawAppellation = json['appellation'] as String?;

    // Le type lu par le scan prime sur le nom (V2.5 · Q4) : « Grumello » n'est plus du
    // rhum, l'AOC Corse Porto-Vecchio n'est plus un porto. Voir TypeDeVin.
    final resolvedType = TypeDeVin.resoudre(
      stocke: json['wine_type'] as String?,
      nom: rawName,
      producteur: rawProducer,
      appellation: rawAppellation,
      alcool: (json['alcohol_pct'] as num?)?.toDouble(),
    );

    return ScanResult(
      name: rawName,
      producer: rawProducer,
      cuveeParcel: json['cuvee_parcel'] as String?,
      vintage: (json['vintage'] as num?)?.toInt() ?? int.tryParse(json['vintage']?.toString() ?? ''),
      wineType: resolvedType,
      country: json['country'] as String? ?? '',
      region: json['region'] as String? ?? '',
      subRegion: json['sub_region'] as String?,
      appellation: json['appellation'] as String?,
      classification: json['classification'] as String?,
      alcoholPct: (json['alcohol_pct'] as num?)?.toDouble(),
      grapes: (json['grapes'] as List<dynamic>?)
          ?.map((g) => Grape.fromJson(g))
          .toList() ?? const [],
      tastingNotes: json['tasting_notes'] as String?,
      idealDrinkingStart: (json['ideal_drinking_start'] as num?)?.toInt(),
      idealDrinkingEnd: (json['ideal_drinking_end'] as num?)?.toInt(),
      peakDrinkingStart: (json['peak_drinking_start'] as num?)?.toInt(),
      peakDrinkingEnd: (json['peak_drinking_end'] as num?)?.toInt(),
      foodPairings: (json['food_pairings'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      summary: json['ai_summary'] as String? ?? json['summary'] as String?,
      criticScores: (json['critic_scores'] as List<dynamic>?)
          ?.map((s) => CriticScore.fromJson(s as Map<String, dynamic>))
          .toList() ?? const [],
      estimatedMarketValue: (json['estimated_market_value'] as num?)?.toDouble(),
      estimatedValueCurrency: json['estimated_value_currency'] as String? ?? 'EUR',
      sourcesVerified: (json['sources_verified'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      fromCache: json['from_cache'] as bool? ?? false,
      detectedQuantity: (json['detected_quantity'] as num?)?.toInt() ?? 1,
      packagingType: json['packaging_type'] as String?,
      // Une fiche vérifiée par « Vérifier l'apogée en ligne » l'est aussi (05/12).
      isVerifiedOnline: json['is_verified_online'] == true || json['apogee_source'] == 'sources_web',
      apogeeSource: json['apogee_source'] is String ? json['apogee_source'] as String : null,
      apogeeSources: [for (final x in (json['apogee_sources'] as List?) ?? const []) if (x is String && x.trim().isNotEmpty) x.trim()],
      apogeeNote: json['apogee_note'] is String ? json['apogee_note'] as String : null,
      apogeeConfidence: json['apogee_confidence'] is String ? json['apogee_confidence'] as String : null,
      gardeNmAns: (json['garde_nm_ans'] as num?)?.toInt(),
      elevageType: Apogee.elevageLu(json['elevage_type']),
      elevageMonths: (json['elevage_months'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'producer': producer,
        'cuvee_parcel': cuveeParcel,
        'vintage': vintage,
        'wine_type': wineType,
        'country': country,
        'region': region,
        'sub_region': subRegion,
        'appellation': appellation,
        'classification': classification,
        'alcohol_pct': alcoholPct,
        'grapes': grapes.map((g) => g.toJson()).toList(),
        'tasting_notes': tastingNotes,
        'ideal_drinking_start': idealDrinkingStart,
        'ideal_drinking_end': idealDrinkingEnd,
        'peak_drinking_start': peakDrinkingStart,
        'peak_drinking_end': peakDrinkingEnd,
        'food_pairings': foodPairings,
        'ai_summary': summary,
        'critic_scores': criticScores.map((s) => s.toJson()).toList(),
        'estimated_market_value': estimatedMarketValue,
        'estimated_value_currency': estimatedValueCurrency,
        'sources_verified': sourcesVerified,
        'from_cache': fromCache,
        'detected_quantity': detectedQuantity,
        'packaging_type': packagingType,
        'is_verified_online': isVerifiedOnline,
        'apogee_source': apogeeSource,
        'apogee_sources': apogeeSources,
        'apogee_note': apogeeNote,
        'apogee_confidence': apogeeConfidence,
        'garde_nm_ans': gardeNmAns,
        'elevage_type': elevageType,
        'elevage_months': elevageMonths,
      };

  ScanResult copyWith({
    String? name,
    String? producer,
    String? cuveeParcel,
    int? vintage,
    String? wineType,
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    double? alcoholPct,
    List<Grape>? grapes,
    String? tastingNotes,
    int? idealDrinkingStart,
    int? idealDrinkingEnd,
    int? peakDrinkingStart,
    int? peakDrinkingEnd,
    List<String>? foodPairings,
    String? summary,
    List<CriticScore>? criticScores,
    double? estimatedMarketValue,
    String? estimatedValueCurrency,
    List<String>? sourcesVerified,
    bool? fromCache,
    int? detectedQuantity,
    String? packagingType,
    bool? isVerifiedOnline,
    String? apogeeSource,
    List<String>? apogeeSources,
    String? apogeeNote,
    String? apogeeConfidence,
    int? gardeNmAns,
    String? elevageType,
    int? elevageMonths,
  }) {
    return ScanResult(
      name: name ?? this.name,
      producer: producer ?? this.producer,
      cuveeParcel: cuveeParcel ?? this.cuveeParcel,
      vintage: vintage ?? this.vintage,
      wineType: wineType ?? this.wineType,
      country: country ?? this.country,
      region: region ?? this.region,
      subRegion: subRegion ?? this.subRegion,
      appellation: appellation ?? this.appellation,
      classification: classification ?? this.classification,
      alcoholPct: alcoholPct ?? this.alcoholPct,
      grapes: grapes ?? this.grapes,
      tastingNotes: tastingNotes ?? this.tastingNotes,
      idealDrinkingStart: idealDrinkingStart ?? this.idealDrinkingStart,
      idealDrinkingEnd: idealDrinkingEnd ?? this.idealDrinkingEnd,
      peakDrinkingStart: peakDrinkingStart ?? this.peakDrinkingStart,
      peakDrinkingEnd: peakDrinkingEnd ?? this.peakDrinkingEnd,
      foodPairings: foodPairings ?? this.foodPairings,
      summary: summary ?? this.summary,
      criticScores: criticScores ?? this.criticScores,
      estimatedMarketValue: estimatedMarketValue ?? this.estimatedMarketValue,
      estimatedValueCurrency: estimatedValueCurrency ?? this.estimatedValueCurrency,
      sourcesVerified: sourcesVerified ?? this.sourcesVerified,
      fromCache: fromCache ?? this.fromCache,
      detectedQuantity: detectedQuantity ?? this.detectedQuantity,
      packagingType: packagingType ?? this.packagingType,
      isVerifiedOnline: isVerifiedOnline ?? this.isVerifiedOnline,
      apogeeSource: apogeeSource ?? this.apogeeSource,
      apogeeSources: apogeeSources ?? this.apogeeSources,
      apogeeNote: apogeeNote ?? this.apogeeNote,
      apogeeConfidence: apogeeConfidence ?? this.apogeeConfidence,
      gardeNmAns: gardeNmAns ?? this.gardeNmAns,
      elevageType: elevageType ?? this.elevageType,
      elevageMonths: elevageMonths ?? this.elevageMonths,
    );
  }
}

