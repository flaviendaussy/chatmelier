import 'package:flutter/material.dart';
import 'type_de_vin.dart';
import 'wine_service_advisor.dart';
import '../../../shared/utils/langue.dart';

/// Où en est un vin dans sa garde. [notApplicable] (04/12) : un spiritueux, une liqueur, un muté oxydatif
/// (tawny, madère, xérès) n'a pas d'apogée à attendre — il n'entre ni dans les compteurs de maturité, ni
/// dans les tris, ni dans le rendez-vous d'apogée. Ils étaient tous « à l'apogée ».
enum DrinkWindowStatus { tooYoung, aging, inPeak, drinkSoon, pastPeak, notApplicable }

extension DrinkWindowStatusX on DrinkWindowStatus {
  /// Le nom du statut, en deux langues côte à côte (les autres dans les catalogues).
  Phrase get phrase => switch (this) {
        DrinkWindowStatus.tooYoung => const Phrase('Trop jeune', 'Too Young'),
        DrinkWindowStatus.aging => const Phrase('En garde', 'Aging'),
        DrinkWindowStatus.inPeak => const Phrase('À l\'apogée', 'At Peak'),
        DrinkWindowStatus.drinkSoon => const Phrase('À boire vite', 'Drink Soon'),
        DrinkWindowStatus.pastPeak => const Phrase('Passé', 'Past Peak'),
        DrinkWindowStatus.notApplicable => const Phrase('Sans apogée', 'No peak'),
      };

  /// Un statut de garde, qui compte dans la maturité de la cave (tout sauf [DrinkWindowStatus.notApplicable]).
  bool get aUneGarde => this != DrinkWindowStatus.notApplicable;

  String get labelFr => phrase.fr;

  String get labelEn => phrase.en;

  Color get color {
    switch (this) {
      case DrinkWindowStatus.tooYoung:
        return const Color(0xFF64B5F6); // Soft blue
      case DrinkWindowStatus.aging:
        return const Color(0xFF4FC3F7); // Cyan/sky blue
      case DrinkWindowStatus.inPeak:
        return const Color(0xFF81C784); // Vibrant sommelier green
      case DrinkWindowStatus.drinkSoon:
        return const Color(0xFFFFB74D); // Warm orange
      case DrinkWindowStatus.pastPeak:
        return const Color(0xFFE53935); // Crimson red
      case DrinkWindowStatus.notApplicable:
        return const Color(0xFF9E9E9E); // Neutral grey
    }
  }
}

class Grape {
  final String name;
  final double? pct;

  const Grape({required this.name, this.pct});

  /// Les noms des cépages d'une colonne `wines.grapes`, qu'elle tienne des chaînes (« Merlot ») ou
  /// des objets (`{"name": "Merlot", "pct": 80}`). `List<String>.from` plantait sur les objets, en
  /// silence, et bloquait le débouchage (dégustation express, sommelier, histoire du vin : 01/12).
  static List<String>? nomsDepuisJson(dynamic brut) {
    if (brut is! List) return null;
    return [
      for (final g in brut)
        if (g != null && Grape.fromJson(g).name.trim().isNotEmpty) Grape.fromJson(g).name.trim(),
    ];
  }

  factory Grape.fromJson(dynamic json) {
    if (json is String) return Grape(name: json);
    if (json is Map) {
      final name = (json['name'] ?? json['grape'] ?? json['variety'] ?? 'Cépage').toString();
      double? pct;
      final rawPct = json['pct'] ?? json['percentage'] ?? json['percent'];
      if (rawPct is num) {
        pct = rawPct.toDouble();
      } else if (rawPct is String) {
        final clean = rawPct.replaceAll('%', '').trim();
        pct = double.tryParse(clean);
      }
      return Grape(
        name: name,
        pct: pct,
      );
    }
    return const Grape(name: 'Inconnu');
  }

  Map<String, dynamic> toJson() => {'name': name, if (pct != null) 'pct': pct};
}

class CriticScore {
  final String source;
  final String score;
  final String? reviewer;
  final int? year;
  final String? notes;

  const CriticScore({
    required this.source,
    required this.score,
    this.reviewer,
    this.year,
    this.notes,
  });

  factory CriticScore.fromJson(Map<String, dynamic> json) => CriticScore(
    source: json['source'] as String? ?? 'Guide Sommelier',
    score: json['score'] as String? ?? '',
    reviewer: json['reviewer'] as String?,
    year: (json['year'] as num?)?.toInt(),
    notes: json['notes'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'source': source,
    'score': score,
    if (reviewer != null) 'reviewer': reviewer,
    if (year != null) 'year': year,
    if (notes != null) 'notes': notes,
  };
}

class ValuationPoint {
  final DateTime date;
  final double value;
  final String currency;
  final String? source;

  const ValuationPoint({
    required this.date,
    required this.value,
    this.currency = 'EUR',
    this.source,
  });

  factory ValuationPoint.fromJson(Map<String, dynamic> json) => ValuationPoint(
    date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
    value: (json['value'] as num?)?.toDouble() ?? 0.0,
    currency: json['currency'] as String? ?? 'EUR',
    source: json['source'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'date': date.toIso8601String(),
    'value': value,
    'currency': currency,
    if (source != null) 'source': source,
  };
}


/// La cote est retirée (Flavien, 02/12 : « on va complètement enlever le concept de cote si ça coûte
/// si cher »). La fonction `update-wine-values` ne cherche plus (`COTE_ACTIVE`, même nom) ; une cote
/// relevée en ligne ne compte plus nulle part (fiche, tris, regroupements, exports) : seule la valeur
/// saisie par la personne. Le code reste, pour le jour où elle revient : vrai ici et sur le serveur.
const bool coteActive = false;
class Wine {
  final String id;
  final String name;
  final String? producer;
  final String? cuveeParcel;
  final String type;
  final String country;
  final String region;
  final String? subRegion;
  final String? appellation;
  final String? classification;
  final int? vintage;
  final double? alcoholPct;
  final List<Grape> grapes;
  final String? tastingNotes;
  final int? drinkStart;
  final int? drinkEnd;
  final int? peakStart;
  final int? peakEnd;
  final List<String> foodPairings;
  final String? summary;
  final List<CriticScore> criticScores;
  final double? estimatedMarketValue;
  final String estimatedValueCurrency;
  final DateTime? lastValuationDate;
  final List<ValuationPoint> valuationHistory;
  final List<String> sourcesVerified;
  final bool isVerifiedOnline;
  final String? barrelAging;

  /// Contenant d'élevage, sous forme structurée : 'inox', 'beton', 'barrique',
  /// 'foudre', 'amphore', 'oeuf', 'bouteille'.
  ///
  /// `barrelAging` existait déjà, mais en texte libre (« 18 à 24 mois en barriques »),
  /// inexploitable pour raisonner. Et sur 79 vins réels, il était renseigné ZÉRO fois :
  /// aucune migration ne crée la colonne et l'enrichissement ne la remplit pas. D'où
  /// deux champs structurés, alimentés par le cahier des charges de l'appellation quand
  /// l'IA ne dit rien.
  final String? elevageType;

  /// Durée d'élevage en mois.
  final int? elevageMois;
  final String? vinificationMethod;
  final String? malolacticFermentation;
  final String? harvestMethod;
  final String? terroirSoil;
  final bool isTechnicalDataVerified;
  final String? imageUrl;
  final List<String> userOverrides;

  /// La page où la valeur de marché a été relevée (recherche Google, V2.3 · B3). Une valeur
  /// sans source ni saisie par la personne n'est plus gardée : elle était inventée.
  final String? valeurSource;

  /// `wines.external_links` tel que lu (04/12) : réécrit en entier, sans perdre une clé qu'une autre
  /// version de l'app ou le serveur y a mise (photo, source de la valeur, métadonnées d'apogée).
  final Map<String, dynamic> liensExternes;

  /// Vecteur sensoriel exact sur les 6 axes (0–10) quand renseigné en base (Palais V3).
  final Map<String, double>? sensoryVector;

  /// Signatures stylistiques clivantes issues du catalogue (`herbace_vegetal`, `salin_mineral`, etc.).
  final List<String> styleTags;

  /// D'où vient l'apogée enregistrée : 'utilisateur', 'sources_web', 'ia_sommelier', 'estimation_style'.
  String? get apogeeSource => liensExternes[Apogee.cleSource] as String?;

  /// 'haute', 'moyenne' ou 'faible'.
  String? get apogeeConfiance => liensExternes[Apogee.cleConfiance] as String?;

  /// Une phrase qui justifie la fenêtre.
  String? get apogeeNote {
    final n = liensExternes[Apogee.cleNote];
    return n is String && n.trim().isNotEmpty ? n.trim() : null;
  }

  /// Les sources œnologiques citées par la vérification en ligne.
  List<String> get apogeeSources =>
      [for (final x in (liensExternes[Apogee.cleSources] as List?) ?? const []) if (x is String && x.isNotEmpty) x];

  DateTime? get apogeeCalculeeLe => DateTime.tryParse('${liensExternes[Apogee.cleCalculeeLe] ?? ''}');

  /// La garde d'un vin sans millésime, en années après l'achat (1 à 10).
  int? get gardeNmAns => Apogee.gardeLue(liensExternes[Apogee.cleGardeNm]);

  /// La personne a écrit l'apogée elle-même : rien ne la réécrit.
  bool get apogeeSaisie => Apogee.saisieParLaPersonne(userOverrides);

  /// URL officielle vérifiée du site du domaine (lot C, 13/12), si les faits (cépages/élevage)
  /// ont été vérifiés textuellement sur le site officiel du producteur.
  String? get ficheDomaineUrl {
    final fd = liensExternes['fiche_domaine'];
    if (fd is! Map) return null;
    final url = fd['url'];
    if (url is! String) return null;
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return uri.toString();
  }

  /// Nom d'hôte lisible du site officiel du domaine (ex. `pibarnon.com`).
  String? get ficheDomaineHote {
    final url = ficheDomaineUrl;
    if (url == null) return null;
    return Uri.parse(url).host.replaceFirst(RegExp(r'^www\.'), '');
  }

  /// Une valeur qu'on peut montrer : sourcée, ou saisie par la personne elle-même.
  /// `isVerifiedOnline` n'en fait plus partie : l'app le posait après chaque
  /// enrichissement par l'IA, qui ne vérifiait rien (30/09).
  bool get valeurSourcee => valeurSource != null;
  bool get valeurSaisie => userOverrides.contains('estimated_market_value');

  /// La valeur de marché qu'on peut additionner, trier ou montrer : saisie, ou sourcée tant que la cote existe.
  /// Une estimation de l'IA sans source n'est pas une valeur.
  double? get valeurFiable => (valeurSaisie || (coteActive && valeurSourcee)) ? estimatedMarketValue : null;

  const Wine({
    required this.id,
    required this.name,
    this.producer,
    this.cuveeParcel,
    required this.type,
    required this.country,
    required this.region,
    this.subRegion,
    this.appellation,
    this.classification,
    this.vintage,
    this.alcoholPct,
    this.grapes = const [],
    this.tastingNotes,
    this.drinkStart,
    this.drinkEnd,
    this.peakStart,
    this.peakEnd,
    this.foodPairings = const [],
    this.summary,
    this.criticScores = const [],
    this.estimatedMarketValue,
    this.estimatedValueCurrency = 'EUR',
    this.lastValuationDate,
    this.valuationHistory = const [],
    this.sourcesVerified = const [],
    this.isVerifiedOnline = false,
    this.barrelAging,
    this.elevageType,
    this.elevageMois,
    this.vinificationMethod,
    this.malolacticFermentation,
    this.harvestMethod,
    this.terroirSoil,
    this.isTechnicalDataVerified = false,
    this.imageUrl,
    this.userOverrides = const [],
    this.valeurSource,
    this.liensExternes = const {},
    this.sensoryVector,
    this.styleTags = const [],
  });

  factory Wine.fromJson(Map<String, dynamic> json) {
    final rawName = json['name'] as String? ?? 'Unnamed Wine';
    final rawProducer = json['producer'] as String?;
    final rawAppellation = json['appellation'] as String?;
    final combinedLower = '$rawName ${rawProducer ?? ""} ${rawAppellation ?? ""}'.toLowerCase();
    final alcoolLu = (json['alcohol_pct'] as num?)?.toDouble();

    // Le type enregistré prime sur le nom (V2.5 · Q4) : « Grumello » n'est plus du rhum,
    // l'AOC Corse Porto-Vecchio n'est plus un porto. Voir TypeDeVin.
    final resolvedType = TypeDeVin.resoudre(
      stocke: json['wine_type'] as String? ?? json['type'] as String?,
      nom: rawName,
      producteur: rawProducer,
      appellation: rawAppellation,
      alcool: alcoolLu,
    );

    // Auto-fill alcohol content for famous spirits if missing from DB — jamais pour un vin :
    // « Château la Chartreuse » (Sauternes) n'a pas 55 %.
    double? alcohol = alcoolLu;
    if (alcohol == null && !TypeDeVin.estUnVin(resolvedType)) {
      if (combinedLower.contains('bénédictine') || combinedLower.contains('benedictine')) {
        alcohol = 40.0;
      } else if (combinedLower.contains('chartreuse')) {
        alcohol = combinedLower.contains('jaune') ? 43.0 : 55.0;
      } else if (combinedLower.contains('cointreau')) {
        alcohol = 40.0;
      }
    }

    return Wine(
      id: json['id'] as String? ?? '',
      name: rawName,
      producer: rawProducer,
      cuveeParcel: json['cuvee_parcel'] as String?,
      type: resolvedType,
      country: json['country'] as String? ?? '',
      region: json['region'] as String? ?? '',
      subRegion: json['sub_region'] as String?,
      appellation: rawAppellation,
      classification: json['classification'] as String?,
      vintage: (json['vintage'] as num?)?.toInt() ?? int.tryParse(json['vintage']?.toString() ?? ''),
      alcoholPct: alcohol,
      grapes: (json['grapes'] as List<dynamic>?)
          ?.where((g) => g != null)
          // Un cépage rangé en chaîne (« Merlot ») ne fait plus planter la fiche (05/12).
          .map((g) => Grape.fromJson(g))
          .toList() ?? const [],
      tastingNotes: json['tasting_notes'] as String?,
      drinkStart: (json['ideal_drinking_start'] as num?)?.toInt(),
      drinkEnd: (json['ideal_drinking_end'] as num?)?.toInt(),
      peakStart: (json['peak_drinking_start'] as num?)?.toInt(),
      peakEnd: (json['peak_drinking_end'] as num?)?.toInt(),
      foodPairings: (json['ai_food_pairings'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      summary: json['ai_summary'] as String?,
      criticScores: (json['critic_scores'] as List<dynamic>?)
          ?.map((s) => CriticScore.fromJson(s as Map<String, dynamic>))
          .toList() ?? const [],
      estimatedMarketValue: (json['estimated_market_value'] as num?)?.toDouble(),
      estimatedValueCurrency: json['estimated_value_currency'] as String? ?? 'EUR',
      lastValuationDate: json['last_valuation_date'] != null ? DateTime.tryParse(json['last_valuation_date'].toString()) : null,
      valuationHistory: (json['valuation_history'] as List<dynamic>?)
          ?.map((v) => ValuationPoint.fromJson(v as Map<String, dynamic>))
          .toList() ?? const [],
      sourcesVerified: (json['sources_verified'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      isVerifiedOnline: json['is_verified_online'] as bool? ?? false,
      barrelAging: json['barrel_aging'] as String?,
      elevageType: json['elevage_type'] as String?,
      elevageMois: (json['elevage_months'] as num?)?.toInt(),
      vinificationMethod: json['vinification_method'] as String?,
      malolacticFermentation: json['malolactic_fermentation'] as String?,
      harvestMethod: json['harvest_method'] as String?,
      terroirSoil: json['terroir_soil'] as String?,
      isTechnicalDataVerified: json['is_technical_data_verified'] as bool? ?? false,
      imageUrl: json['image_url'] as String? ??
          json['label_image_url'] as String? ??
          (json['external_links'] is Map ? (json['external_links'] as Map)['image_url'] as String? : null) ??
          json['imageUrl'] as String?,
      userOverrides: (json['user_overrides'] as List<dynamic>?)?.map((e) => e.toString()).toList()
          ?? (json['external_links'] is Map && (json['external_links'] as Map)['user_overrides'] is List
              ? ((json['external_links'] as Map)['user_overrides'] as List<dynamic>).map((e) => e.toString()).toList()
              : const []),
      valeurSource: json['external_links'] is Map ? (json['external_links'] as Map)['valeur_source'] as String? : null,
      liensExternes: json['external_links'] is Map ? Map<String, dynamic>.from(json['external_links'] as Map) : const {},
      sensoryVector: _parseSensoryVector(json['sensory_vector']),
      styleTags: (json['style_tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
    );
  }

  static Map<String, double>? _parseSensoryVector(Object? raw) {
    if (raw is! Map) return null;
    final out = <String, double>{};
    for (final entry in raw.entries) {
      final v = entry.value;
      if (v is num && v.isFinite) out[entry.key.toString()] = v.toDouble();
    }
    return out.isEmpty ? null : out;
  }

  /// Gardés par vin (20/10) : la cave les redemande à chaque carte affichée, à chaque
  /// statut d'apogée, et ils lisent le nom mot à mot.
  bool get isSpirit => _spiritueux[this] ??= _estUnSpiritueux();
  static final Expando<bool> _spiritueux = Expando('isSpirit');

  bool _estUnSpiritueux() {
    final t = type.toLowerCase().trim();
    if (t == 'spirit' ||
        t == 'spiritueux' ||
        t == 'whisky' ||
        t == 'whiskey' ||
        t == 'bourbon' ||
        t == 'scotch' ||
        t == 'rum' ||
        t == 'rhum' ||
        t == 'gin' ||
        t == 'vodka' ||
        t == 'tequila' ||
        t == 'mezcal' ||
        t == 'cognac' ||
        t == 'armagnac' ||
        t == 'calvados' ||
        t == 'pisco' ||
        t == 'grappa' ||
        t == 'eau-de-vie' ||
        t == 'eau de vie' ||
        t == 'aguardente' ||
        t == 'pastis' ||
        t == 'absinthe' ||
        t == 'liqueur' ||
        t == 'rosolio' ||
        t == 'aperitif' ||
        t == 'bitter' ||
        t == 'hard') {
      return true;
    }
    // Un vin enregistré comme tel n'est pas un spiritueux, quel que soit son nom (V2.5 ·
    // Q4) : « amaro » se lisait dans « Amarone », « chartreuse » dans « Château la
    // Chartreuse ».
    if (TypeDeVin.estUnVin(t)) return false;

    final n = '$name ${producer ?? ""} ${appellation ?? ""}'.toLowerCase();
    final words = n.split(RegExp(r'[\s,\.\-_]+')).toSet();
    if (words.contains('gin') ||
        words.contains('vodka') ||
        words.contains('whisky') ||
        words.contains('whiskey') ||
        words.contains('bourbon') ||
        words.contains('scotch') ||
        words.contains('rhum') ||
        words.contains('rum') ||
        words.contains('tequila') ||
        words.contains('mezcal') ||
        words.contains('cognac') ||
        words.contains('armagnac') ||
        words.contains('calvados') ||
        words.contains('pisco') ||
        words.contains('grappa') ||
        words.contains('pastis') ||
        words.contains('ricard') ||
        words.contains('absinthe') ||
        words.contains('italicus') ||
        words.contains('rosolio') ||
        words.contains('chambord') ||
        words.contains('disaronno') ||
        words.contains('amaretto') ||
        words.contains('aguardente') ||
        words.contains('liqueur') ||
        words.contains('spiritueux') ||
        words.contains('spirit')) {
      return true;
    }

    return n.contains('bénédictine') ||
        n.contains('benedictine') ||
        n.contains('chartreuse') ||
        n.contains('cointreau') ||
        n.contains('grand marnier') ||
        n.contains('amaretto') ||
        n.contains('disaronno') ||
        n.contains('campari') ||
        n.contains('aperol') ||
        n.contains('kahlúa') ||
        n.contains('kahlua') ||
        n.contains('sambuca') ||
        n.contains('limoncello') ||
        n.contains('pastis') ||
        n.contains('ricard') ||
        n.contains('absinthe') ||
        n.contains('grappa') ||
        n.contains('pisco') ||
        n.contains('italicus') ||
        n.contains('rosolio') ||
        n.contains('aguardente') ||
        n.contains('chambord') ||
        n.contains('pimm') ||
        n.contains('fleur de lavande') ||
        n.contains('eau de vie') ||
        n.contains('eau-de-vie') ||
        n.contains('crème de') ||
        n.contains('creme de') ||
        n.contains('amaro') ||
        n.contains('triple sec') ||
        n.contains('curacao') ||
        n.contains('curaçao') ||
        n.contains('genepi') ||
        n.contains('génépi') ||
        n.contains('ratafia');
  }

  /// True for fortified / muté wines (Porto, Sherry, Banyuls, Vermouth, VDN, Madeira).
  bool get isFortified => _mutes[this] ??= _estUnMute();
  static final Expando<bool> _mutes = Expando('isFortified');

  bool _estUnMute() {
    final t = type.toLowerCase().trim();
    if (t == 'fortified' || t == 'muté' || t == 'mute' || t == 'vdn' || t == 'vermouth' || t == 'porto' || t == 'sherry') return true;
    // Un vin doux naturel se reconnaît à son appellation, quelle que soit sa couleur ;
    // jamais au nom du domaine (« Clos du Maury ») ni à l'AOC Corse Porto-Vecchio (Q4).
    if (TypeDeVin.appellationMutee(appellation)) return true;
    final n = '$name ${producer ?? ""} ${appellation ?? ""}';
    // Un porto rangé parmi les moelleux reste un porto ; un rouge, un blanc, un rosé
    // restent ce qu'ils sont.
    if (const {'dessert', 'sweet', 'moelleux', 'liquoreux'}.contains(t)) {
      return TypeDeVin.spiritueuxNomme(n, sansAmbiguite: true) == 'fortified';
    }
    if (TypeDeVin.estUnVin(t)) return false;
    return TypeDeVin.spiritueuxNomme(n) == 'fortified';
  }

  /// True for spirits, liqueurs, and fortified/muté wines where bottle fill level (0-100%)
  /// is tracked instead of an oenological wine drinking window / apogée.
  bool get tracksFillLevel => isSpirit || isFortified;

  /// Un muté oxydatif : tawny, colheita, madère, xérès, marsala, rancio (04/12).
  bool get estMuteOxydatif => isFortified && Apogee.muteOxydatif('$name ${producer ?? ''} ${appellation ?? ''} ${cuveeParcel ?? ''} $type');

  /// Pas d'apogée à attendre (04/12) : un spiritueux, une liqueur, un muté sans millésime ou oxydatif. Un
  /// porto vintage ou un banyuls rimage, eux, en ont une.
  bool get sansFenetreDeGarde => isSpirit || (isFortified && (vintage == null || estMuteOxydatif));

  /// La fenêtre de garde effective de ce vin, corrigée.
  ///
  /// **Un seul chemin de calcul.** Il en existait trois : la courbe de la fiche, cette
  /// méthode, et les valeurs brutes en base. Chacun avait son propre repli, et ils ne
  /// donnaient pas le même résultat — un Margaux 1987 pouvait afficher une courbe
  /// corrigée 1991-2009 et, juste à côté, un badge « PASSÉ L'APOGÉE » calculé sur les
  /// 1989-1999 d'origine.
  ///
  /// Tout passe désormais par `WineOenologyAdvisor.computeDrinkingWindow`, qui confronte
  /// la valeur stockée à ce que la catégorie et le domaine impliquent.
  ///
  /// Calculée une fois par vin et par année (20/10) : la cave la redemandait à chaque
  /// bouteille affichée, à chaque regroupement, et des milliers de fois pour un tri par
  /// maturité — plusieurs secondes de fil principal sur une cave de trois cents vins. Un
  /// vin ne change pas (ses champs sont finaux) ; l'année, si.
  WineDrinkingWindowData get fenetreEffective {
    final annee = DateTime.now().year;
    final dejaLa = _fenetres[this];
    if (dejaLa != null && dejaLa.$1 == annee) return dejaLa.$2;
    final fenetre = fenetreEn(annee);
    _fenetres[this] = (annee, fenetre);
    return fenetre;
  }

  /// La fenêtre telle qu'elle se calcule en [annee] (les essais la figent).
  WineDrinkingWindowData fenetreEn(int annee) => WineOenologyAdvisor.computeDrinkingWindow(
        wineType: type,
        vintage: vintage,
        country: country,
        region: region,
        subRegion: subRegion,
        appellation: appellation,
        classification: classification,
        wineName: name,
        producer: producer,
        cuveeParcel: cuveeParcel,
        grapes: grapes.map((g) => g.name).toList(),
        explicitDrinkStart: drinkStart,
        explicitDrinkEnd: drinkEnd,
        explicitPeakStart: peakStart,
        explicitPeakEnd: peakEnd,
        userOverrides: userOverrides,
        apogeeSource: apogeeSource,
        apogeeConfidence: apogeeConfiance,
        apogeeNote: apogeeNote,
        gardeNmAns: gardeNmAns,
        elevageType: elevageType,
        annee: annee,
      );

  static final Expando<(int, WineDrinkingWindowData)> _fenetres = Expando('fenetreEffective');

  /// Où en est le vin cette année. Sans millésime, la fenêtre compte depuis aujourd'hui (la bouteille, elle,
  /// la recale sur son entrée en cave : `Bottle.windowStatus`).
  DrinkWindowStatus get windowStatus => statutEn(DateTime.now().year);

  DrinkWindowStatus statutEn(int annee) {
    // Les spiritueux, liqueurs et mutés oxydatifs n'ont pas de garde au sens de cet écran (04/12 : ils
    // étaient tous « à l'apogée », et gonflaient les compteurs).
    if (sansFenetreDeGarde) return DrinkWindowStatus.notApplicable;
    final f = annee == DateTime.now().year ? fenetreEffective : fenetreEn(annee);
    return f.statutEn(annee);
  }

  String get fullDisplayName {
    final buffer = StringBuffer();
    if (producer != null && producer!.isNotEmpty && !name.toLowerCase().contains(producer!.toLowerCase())) {
      buffer.write('$producer ');
    }
    buffer.write(name);
    if (cuveeParcel != null && cuveeParcel!.isNotEmpty) {
      buffer.write(' - $cuveeParcel');
    }
    if (vintage != null) {
      buffer.write(' ($vintage)');
    } else {
      buffer.write(' (NV)');
    }
    return buffer.toString();
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (producer != null) 'producer': producer,
    if (cuveeParcel != null) 'cuvee_parcel': cuveeParcel,
    'wine_type': type,
    'country': country,
    'region': region,
    if (subRegion != null) 'sub_region': subRegion,
    if (appellation != null) 'appellation': appellation,
    if (classification != null) 'classification': classification,
    if (vintage != null) 'vintage': vintage,
    if (alcoholPct != null) 'alcohol_pct': alcoholPct,
    'grapes': grapes.map((g) => g.toJson()).toList(),
    if (tastingNotes != null) 'tasting_notes': tastingNotes,
    if (drinkStart != null) 'ideal_drinking_start': drinkStart,
    if (drinkEnd != null) 'ideal_drinking_end': drinkEnd,
    if (peakStart != null) 'peak_drinking_start': peakStart,
    if (peakEnd != null) 'peak_drinking_end': peakEnd,
    'ai_food_pairings': foodPairings,
    if (summary != null) 'ai_summary': summary,
    'critic_scores': criticScores.map((s) => s.toJson()).toList(),
    if (estimatedMarketValue != null) 'estimated_market_value': estimatedMarketValue,
    'estimated_value_currency': estimatedValueCurrency,
    if (lastValuationDate != null) 'last_valuation_date': lastValuationDate!.toIso8601String(),
    'valuation_history': valuationHistory.map((v) => v.toJson()).toList(),
    'sources_verified': sourcesVerified,
    'is_verified_online': isVerifiedOnline,
    if (barrelAging != null) 'barrel_aging': barrelAging,
    if (elevageType != null) 'elevage_type': elevageType,
    if (elevageMois != null) 'elevage_months': elevageMois,
    if (vinificationMethod != null) 'vinification_method': vinificationMethod,
    if (terroirSoil != null) 'terroir_soil': terroirSoil,
    'is_technical_data_verified': isTechnicalDataVerified,
    if (imageUrl != null) 'image_url': imageUrl,
    if (userOverrides.isNotEmpty) 'user_overrides': userOverrides,
    // La source de la valeur voyage même sans champ saisi : sinon une valeur sourcée
    // disparaîtrait du cache hors ligne au premier aller-retour.
    if (userOverrides.isNotEmpty || valeurSource != null || liensExternes.isNotEmpty)
      'external_links': {
        ...liensExternes,
        if (userOverrides.isNotEmpty) 'user_overrides': userOverrides,
        if (valeurSource != null) 'valeur_source': valeurSource,
      },
    if (sensoryVector != null && sensoryVector!.isNotEmpty) 'sensory_vector': sensoryVector,
    if (styleTags.isNotEmpty) 'style_tags': styleTags,
  };

  Wine copyWith({
    String? id,
    String? name,
    String? producer,
    String? cuveeParcel,
    String? type,
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    int? vintage,
    double? alcoholPct,
    List<Grape>? grapes,
    String? tastingNotes,
    int? drinkStart,
    int? drinkEnd,
    int? peakStart,
    int? peakEnd,
    List<String>? foodPairings,
    String? summary,
    List<CriticScore>? criticScores,
    double? estimatedMarketValue,
    String? estimatedValueCurrency,
    DateTime? lastValuationDate,
    List<ValuationPoint>? valuationHistory,
    List<String>? sourcesVerified,
    bool? isVerifiedOnline,
    String? barrelAging,
    String? elevageType,
    int? elevageMois,
    String? vinificationMethod,
    String? malolacticFermentation,
    String? harvestMethod,
    String? terroirSoil,
    bool? isTechnicalDataVerified,
    String? imageUrl,
    List<String>? userOverrides,
    String? valeurSource,
    Map<String, dynamic>? liensExternes,
    Map<String, double>? sensoryVector,
    List<String>? styleTags,
  }) {
    return Wine(
      id: id ?? this.id,
      name: name ?? this.name,
      producer: producer ?? this.producer,
      cuveeParcel: cuveeParcel ?? this.cuveeParcel,
      type: type ?? this.type,
      country: country ?? this.country,
      region: region ?? this.region,
      subRegion: subRegion ?? this.subRegion,
      appellation: appellation ?? this.appellation,
      classification: classification ?? this.classification,
      vintage: vintage ?? this.vintage,
      alcoholPct: alcoholPct ?? this.alcoholPct,
      grapes: grapes ?? this.grapes,
      tastingNotes: tastingNotes ?? this.tastingNotes,
      drinkStart: drinkStart ?? this.drinkStart,
      drinkEnd: drinkEnd ?? this.drinkEnd,
      peakStart: peakStart ?? this.peakStart,
      peakEnd: peakEnd ?? this.peakEnd,
      foodPairings: foodPairings ?? this.foodPairings,
      summary: summary ?? this.summary,
      criticScores: criticScores ?? this.criticScores,
      estimatedMarketValue: estimatedMarketValue ?? this.estimatedMarketValue,
      estimatedValueCurrency: estimatedValueCurrency ?? this.estimatedValueCurrency,
      lastValuationDate: lastValuationDate ?? this.lastValuationDate,
      valuationHistory: valuationHistory ?? this.valuationHistory,
      sourcesVerified: sourcesVerified ?? this.sourcesVerified,
      isVerifiedOnline: isVerifiedOnline ?? this.isVerifiedOnline,
      barrelAging: barrelAging ?? this.barrelAging,
      elevageType: elevageType ?? this.elevageType,
      elevageMois: elevageMois ?? this.elevageMois,
      vinificationMethod: vinificationMethod ?? this.vinificationMethod,
      malolacticFermentation: malolacticFermentation ?? this.malolacticFermentation,
      harvestMethod: harvestMethod ?? this.harvestMethod,
      terroirSoil: terroirSoil ?? this.terroirSoil,
      isTechnicalDataVerified: isTechnicalDataVerified ?? this.isTechnicalDataVerified,
      imageUrl: imageUrl ?? this.imageUrl,
      userOverrides: userOverrides ?? this.userOverrides,
      valeurSource: valeurSource ?? this.valeurSource,
      liensExternes: liensExternes ?? this.liensExternes,
      sensoryVector: sensoryVector ?? this.sensoryVector,
      styleTags: styleTags ?? this.styleTags,
    );
  }
}
