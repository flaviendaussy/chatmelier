import 'package:flutter/material.dart';
import '../../../shared/utils/currency_helper.dart';
import '../../auth/domain/taste_profile.dart';
import 'cellar_bridge.dart';
import 'explication_du_score.dart';
import '../../auth/domain/wine_taste_radar.dart';
import '../../auth/presentation/widgets/wine_taste_radar_chart.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/pays.dart';
import '../../../shared/utils/sans_accents.dart';

/// Pricing entry for wine by the glass (e.g. "125ml", "175ml", "150ml", "Verre")
class MenuWineGlassPrice {
  final String format; // e.g. "125ml", "175ml", "Verre"
  final double price;

  const MenuWineGlassPrice({
    required this.format,
    required this.price,
  });

  Map<String, dynamic> toJson() => {
        'format': format,
        'price': price,
      };

  factory MenuWineGlassPrice.fromJson(Map<String, dynamic> json) {
    return MenuWineGlassPrice(
      format: (json['format'] ?? 'Verre').toString(),
      price: (json['price'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

/// Flags / Badges for highlighting exceptional wines on restaurant menus
enum MenuWineFlagType {
  deal, // Bon plan / Grosse affaire
  gem, // Vin pépite
  tasteMatch, // Accord parfait avec le profil utilisateur
}

/// Déclaré dans `cellar_bridge.dart` : ce que la cave et le journal ont à dire d'un vin
/// de la carte. Séparé du drapeau éditorial, et non fondu dedans : « le sommelier
/// remarque » et « vous savez déjà » répondent à deux questions différentes et ne doivent
/// pas se disputer une seule place.
class MenuWineFlag {
  final MenuWineFlagType type;
  final String label;
  final String? reason;

  const MenuWineFlag({
    required this.type,
    required this.label,
    this.reason,
  });

  /// Le libellé à l'écran, dans la langue du lecteur.
  ///
  /// [label] garde la valeur enregistrée avec la carte (les cartes déjà scannées portent
  /// « Grosse Affaire », « Vin Pépite », « Match Profil 82% ») : on la reconnaît, on ne
  /// l'affiche pas telle quelle. « Grosse affaire » n'est pas du français de sommelier.
  String libelle(bool fr) {
    switch (type) {
      case MenuWineFlagType.deal:
        final tres = const {'Grosse Affaire', 'Très bonne affaire', 'Great deal'}.contains(label);
        return tres ? trSi(fr, 'Très bonne affaire', 'Great deal') : trSi(fr, 'Bonne affaire', 'Good deal');
      case MenuWineFlagType.gem:
        return trSi(fr, 'Pépite', 'Hidden gem');
      case MenuWineFlagType.tasteMatch:
        // Sans le chiffre : il est écrit à côté (« 92 % pour vous »), et celui-ci suit l'envie du moment (24/12).
        return trSi(fr, 'Taillé pour vous', 'Made for you');
    }
  }

  /// La raison à l'écran : celle du scan (déjà dans la langue de la carte), ou la raison
  /// par défaut du moteur, traduite. L'ancienne raison par défaut d'une pépite
  /// (« Domaine d'exception et référence incontournable ») affirmait ce que le moteur ne
  /// sait pas : elle se lit désormais comme ce qu'elle est.
  String? raisonAffichee(bool fr) {
    final r = reason;
    if (r == null || r.isEmpty) return null;
    const traductions = {
      'Excellent rapport prix/plaisir sur la carte': Phrase('Excellent rapport prix/plaisir sur la carte', 'Excellent value on this list'),
      'Domaine d\'exception et référence incontournable': Phrase('Repérée comme une pépite de la carte', 'Flagged as a gem on this list'),
      'Repérée comme une pépite de la carte': Phrase('Repérée comme une pépite de la carte', 'Flagged as a gem on this list'),
      'Flacon taillé sur mesure pour vos préférences': Phrase('Très proche de vos goûts', 'Very close to your taste'),
      'Très proche de vos goûts': Phrase('Très proche de vos goûts', 'Very close to your taste'),
    };
    final t = traductions[r];
    if (t == null) return r;
    return t.dans(fr);
  }

  String get iconEmoji {
    switch (type) {
      case MenuWineFlagType.deal:
        return '💎';
      case MenuWineFlagType.gem:
        return '✨';
      case MenuWineFlagType.tasteMatch:
        return '🎯';
    }
  }

  Color get color {
    switch (type) {
      case MenuWineFlagType.deal:
        return const Color(0xFF00897B); // Emerald / Teal
      case MenuWineFlagType.gem:
        return const Color(0xFFD4AF37); // Gold
      case MenuWineFlagType.tasteMatch:
        return const Color(0xFF8B1E3F); // Wine Burgundy
    }
  }

  Color get backgroundColor {
    switch (type) {
      case MenuWineFlagType.deal:
        return const Color(0xFF00897B).withValues(alpha: 0.12);
      case MenuWineFlagType.gem:
        return const Color(0xFFD4AF37).withValues(alpha: 0.16);
      case MenuWineFlagType.tasteMatch:
        return const Color(0xFF8B1E3F).withValues(alpha: 0.12);
    }
  }

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'label': label,
        'reason': reason,
      };

  factory MenuWineFlag.fromJson(Map<String, dynamic> json) {
    final typeName = (json['type'] ?? 'gem').toString();
    final type = MenuWineFlagType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => MenuWineFlagType.gem,
    );
    return MenuWineFlag(
      type: type,
      label: (json['label'] ?? '').toString(),
      reason: json['reason'] as String?,
    );
  }
}

/// 🍷 8 Sensory Dimensions for Menu Wines (encompassing both Red and White profiles)
class MenuWineRadarMetrics {
  final double tannins; // 0.0 for whites, 1.0-10.0 for reds (Tannicité & Structure)
  final double acidity; // 1.0-10.0 (Fraîcheur & Vivacité)
  final double body; // 1.0-10.0 (Puissance & Corps)
  final double fruit; // 1.0-10.0 (Fruit & Gourmandise)
  final double oak; // 1.0-10.0 (Boisé & Élevage)
  final double minerality; // 1.0-10.0 (Minéralité & Terroir / Tension)
  final double butteriness; // 0.0-10.0 (Caractère Beurré & Brioché pour les blancs)
  final double sweetness; // 1.0-10.0 (Sucre résiduel / Douceur)

  const MenuWineRadarMetrics({
    this.tannins = 0.0,
    this.acidity = 5.0,
    this.body = 5.0,
    this.fruit = 5.5,
    this.oak = 3.0,
    this.minerality = 5.0,
    this.butteriness = 0.0,
    this.sweetness = 1.5,
  });

  Map<String, dynamic> toJson() => {
        'tannins': tannins,
        'acidity': acidity,
        'body': body,
        'fruit': fruit,
        'oak': oak,
        'minerality': minerality,
        'butteriness': butteriness,
        'sweetness': sweetness,
      };

  factory MenuWineRadarMetrics.fromJson(Map<String, dynamic> json) {
    return MenuWineRadarMetrics(
      tannins: (json['tannins'] as num?)?.toDouble() ?? 0.0,
      acidity: (json['acidity'] as num?)?.toDouble() ?? 5.0,
      body: (json['body'] as num?)?.toDouble() ?? 5.0,
      fruit: (json['fruit'] as num?)?.toDouble() ?? 5.5,
      oak: (json['oak'] as num?)?.toDouble() ?? 3.0,
      minerality: (json['minerality'] as num?)?.toDouble() ?? 5.0,
      butteriness: (json['butteriness'] as num?)?.toDouble() ?? 0.0,
      sweetness: (json['sweetness'] as num?)?.toDouble() ?? 1.5,
    );
  }

  /// 7-axis dynamic values for Red Wine Comparison
  List<double> toRedValues() => [
        tannins.clamp(1.0, 10.0), // Axe 1: Tannins & Structure
        body.clamp(1.0, 10.0), // Axe 2: Puissance & Corps
        acidity.clamp(1.0, 10.0), // Axe 3: Fraîcheur & Acidité
        fruit.clamp(1.0, 10.0), // Axe 4: Fruit & Baies
        oak.clamp(1.0, 10.0), // Axe 5: Boisé & Élevage
        minerality.clamp(1.0, 10.0), // Axe 6: Minéralité & Épices
        sweetness.clamp(1.0, 10.0), // Axe 7: Persistance & Rondeur
      ];

  /// 7-axis dynamic values for White Wine Comparison
  List<double> toWhiteValues() => [
        minerality.clamp(1.0, 10.0), // Axe 1: Minéralité & Tension
        acidity.clamp(1.0, 10.0), // Axe 2: Fraîcheur & Vivacité
        fruit.clamp(1.0, 10.0), // Axe 3: Fruit & Fleurs
        butteriness.clamp(1.0, 10.0), // Axe 4: Beurré & Rondeur
        oak.clamp(1.0, 10.0), // Axe 5: Boisé & Toasté
        sweetness.clamp(1.0, 10.0), // Axe 6: Douceur & Sucre
        body.clamp(1.0, 10.0), // Axe 7: Corps & Puissance
      ];

  /// Convert to standard 8-axis metrics for Red Wine Comparison (compat)
  WineTasteRadarMetrics toRedRadarMetrics() {
    return WineTasteRadarMetrics(
      tannin: tannins.clamp(1.0, 10.0),
      body: body.clamp(1.0, 10.0),
      oak: oak.clamp(1.0, 10.0),
      ripeFruit: fruit.clamp(1.0, 10.0),
      spice: ((tannins + oak) / 2).clamp(1.0, 10.0),
      freshFruit: acidity.clamp(1.0, 10.0),
      minerality: minerality.clamp(1.0, 10.0),
      acidity: acidity.clamp(1.0, 10.0),
    );
  }

  /// Convert to standard 8-axis metrics for White Wine Comparison (compat)
  WineTasteRadarMetrics toWhiteRadarMetrics() {
    return WineTasteRadarMetrics(
      tannin: 1.0,
      body: body.clamp(1.0, 10.0),
      oak: (butteriness > 0 ? butteriness : oak).clamp(1.0, 10.0),
      ripeFruit: ((fruit + sweetness) / 2).clamp(1.0, 10.0),
      spice: 2.0,
      freshFruit: fruit.clamp(1.0, 10.0),
      minerality: minerality.clamp(1.0, 10.0),
      acidity: acidity.clamp(1.0, 10.0),
    );
  }

  static const _axesRouges = [
    Phrase('Tannins &\nStructure', 'Tannins &\nStructure'),
    Phrase('Puissance\n& Corps', 'Body &\nPower'),
    Phrase('Fraîcheur\n& Acidité', 'Freshness\n& Acidity'),
    Phrase('Fruit &\nBaies', 'Fruit &\nBerries'),
    Phrase('Boisé &\nÉlevage', 'Oak &\nComplexity'),
    Phrase('Minéralité\n& Épices', 'Minerality\n& Spices'),
    Phrase('Persistance\n& Rondeur', 'Finish &\nRoundness'),
  ];

  static const _axesBlancs = [
    Phrase('Minéralité\n& Tension', 'Minerality\n& Crispness'),
    Phrase('Fraîcheur\n& Vivacité', 'Freshness\n& Vivacity'),
    Phrase('Fruit &\nFleurs', 'Fruit &\nFloral'),
    Phrase('Beurré &\nRondeur', 'Buttery &\nRound'),
    Phrase('Boisé &\nToasté', 'Oak &\nToasted'),
    Phrase('Douceur &\nSucre', 'Sweetness\n& Sugar'),
    Phrase('Corps &\nPuissance', 'Body &\nPower'),
  ];

  static List<String> redAxisLabelsLocalized([bool isFr = true]) => [for (final a in _axesRouges) a.dans(isFr)];

  static List<String> whiteAxisLabelsLocalized([bool isFr = true]) => [for (final a in _axesBlancs) a.dans(isFr)];

  static List<String> get redAxisLabels => redAxisLabelsLocalized(true);

  static List<String> get whiteAxisLabels => whiteAxisLabelsLocalized(true);
}

/// A Wine recognized from a restaurant wine menu
class MenuWine {
  final String id;
  final String name;
  final String producer;
  final int? vintage;
  final String wineType; // 'red', 'white', 'rose', 'sparkling', 'dessert', 'fortified'
  final String? appellation;
  final String? region;
  final String? country;
  final List<String> grapes;
  final double? bottlePrice;
  final List<MenuWineGlassPrice> glassPrices;
  final MenuWineRadarMetrics metrics;
  final List<String> tags; // e.g. "minéral", "beurré", "tannique", "fruité", "léger", "puissant", "boisé"
  final String? sommelierComment;
  final List<String> foodPairings;
  final double? userMatchScore; // 0 to 100%
  final bool isGem; // Remarkable wine from cult/artisan star or insider gem
  final String? gemReason;
  final bool isDeal; // Outstanding quality-to-price ratio or unusually low markup
  final String? dealReason;
  final double? estimatedRetailPrice; // Approx wine merchant/caviste price
  final MenuWineFlag? flag; // Active badge computed by MenuFlaggingEngine

  /// Ce que VOTRE cave et VOTRE journal disent de ce vin. Voir `CellarBridgeEngine`.
  final LienAvecMaCave? pontDeCave;

  /// Devise des prix de la carte (code ISO 4217 : EUR, GBP, USD…), lue par le scan.
  ///
  /// Sans elle, `CurrencyHelper.formatPrice` retombait sur l'euro : une carte écossaise
  /// s'affichait en € (retour du 26/09). Nulle pour les cartes scannées avant le 28/09.
  final String? devise;

  /// La contenance de la bouteille dont [bottlePrice] est le prix, en millilitres, quand
  /// la carte en indique une autre que 75 cl : 187 ou 200 pour une mignonnette (avion,
  /// train), 375 pour une demi-bouteille, 1 500 pour un magnum ; nulle sinon. Sans elle,
  /// une mignonnette d'avion à 8 £ passait pour une bouteille, et son verre pour 1,60 £
  /// (retour du 13/10, carte du vol BA484).
  final int? contenanceMl;

  /// Où en est une bouteille de cave ce soir, quand la table choisit dans une cave : le nom
  /// d'un `DrinkWindowStatus` (`inPeak`, `tooYoung`…). Nul pour un vin de carte, qu'on ne
  /// garde pas. Il départage deux accords voisins sans changer le pourcentage affiché.
  final String? maturite;

  /// L'année où une bouteille de cave encore trop jeune commencera à se boire.
  final int? aBoireDes;

  /// Titre alcoométrique réel (% vol) quand la fiche le connaît (bouteille de cave ou scan).
  final double? alcoholPct;

  /// Signatures stylistiques clivantes (`herbace_vegetal`, `salin_mineral`, etc., Palais V3).
  final List<String> styleTags;

  const MenuWine({
    required this.id,
    required this.name,
    required this.producer,
    this.vintage,
    required this.wineType,
    this.appellation,
    this.region,
    this.country,
    this.grapes = const [],
    this.bottlePrice,
    this.glassPrices = const [],
    this.metrics = const MenuWineRadarMetrics(),
    this.tags = const [],
    this.sommelierComment,
    this.foodPairings = const [],
    this.userMatchScore,
    this.isGem = false,
    this.gemReason,
    this.isDeal = false,
    this.dealReason,
    this.estimatedRetailPrice,
    this.flag,
    this.pontDeCave,
    this.devise,
    this.contenanceMl,
    this.maturite,
    this.aBoireDes,
    this.alcoholPct,
    this.styleTags = const [],
  });

  /// Normalized unique lookup key to prevent re-searching in Gemini
  String get cacheKey {
    final cleanName = name.trim().toLowerCase();
    final cleanProd = producer.trim().toLowerCase();
    final v = vintage ?? 0;
    final type = wineType.trim().toLowerCase();
    return '${cleanName}__${cleanProd}__${v}__$type';
  }

  // La couleur se lit par MOTS ENTIERS et dans les langues des cartes qu'on scanne.
  //
  // `isRed` n'acceptait que « red » exact : une carte qui écrit « Red Wine » ou « rouge »
  // n'avait donc aucun rouge. Les mots entiers évitent l'excès inverse (« red » dans
  // « Sacred »). Pas de `\b` : il ignore les lettres accentuées, et « rosé » en fin de
  // mot n'était jamais lu — d'où « ni précédé ni suivi d'une lettre », en Unicode.
  static RegExp _mots(String alternatives) =>
      RegExp('(?<!\\p{L})(?:$alternatives)(?!\\p{L})', unicode: true);
  static final _motsRouge = _mots('red|rouge|tinto|rosso|rot|rotwein');
  static final _motsBlanc = _mots('white|blanc|blanco|bianco|weiss|weiß|weisswein|weißwein');
  static final _motsRose = _mots('rose|rosé|rosado|rosato');
  static final _motsBulles = RegExp(
      r'sparkling|champ|bulles|effervescent|cava|prosecco|cr[eé]mant|spumante|sekt|p[eé]tillant');

  String get _typeNormalise => wineType.toLowerCase().trim();

  bool get isSparkling => _motsBulles.hasMatch(_typeNormalise);
  bool get isRose => !isSparkling && _motsRose.hasMatch(_typeNormalise);
  bool get isRed => !isSparkling && !isRose && _motsRouge.hasMatch(_typeNormalise);
  bool get isWhite => !isSparkling && !isRose && _motsBlanc.hasMatch(_typeNormalise);

  /// Au-delà, une petite bouteille ne se boit plus d'un service : 250 ml, c'est déjà un
  /// grand verre au Royaume-Uni.
  static const contenanceDUnService = 250;

  /// Une mignonnette (187 ou 200 ml) se boit d'un service : son prix est celui du verre.
  bool get estUneMignonnette => contenanceMl != null && contenanceMl! <= contenanceDUnService;

  /// La contenance quand ce n'est pas une bouteille de 75 cl (« 187 ml », « 375 ml »,
  /// « magnum »), en unités qui se lisent dans toutes les langues ; nulle sinon.
  String? get contenanceAffichee {
    final ml = contenanceMl;
    if (ml == null || ml == 750) return null;
    if (ml == 1500) return 'magnum';
    if (ml >= 1000 && ml % 1000 == 0) return '${ml ~/ 1000} l';
    return '$ml ml';
  }

  /// Ce que paie le prix de la bouteille : « bt », ou la contenance d'une autre bouteille.
  String uniteDuPrix([bool? fr]) => contenanceAffichee ?? trSi(fr ?? Langue.estFr, 'bt', 'btl');

  /// Une contenance plausible pour une bouteille de vin, de la mignonnette au
  /// nabuchodonosor, ou nulle.
  static int? contenanceDepuis(Object? brut) {
    final n = brut is num ? brut.round() : int.tryParse('${brut ?? ''}');
    return n != null && n >= 50 && n <= 15000 ? n : null;
  }

  /// Les mots de chaque goût : le scan les rend dans la langue de la personne (`GOUTS` de la fonction
  /// scan-menu), l'app les cherche par leur mot français. « Fruity », « Mineral »… ne trouvaient aucun
  /// vin sur une carte lue en anglais, en espagnol ou en italien (01/12).
  static const _motsDuGout = <String, List<String>>{
    'minéral': ['minéral', 'mineral', 'minerale'],
    'beurré': ['beurré', 'buttery', 'mantecoso', 'burroso'],
    'tannique': ['tannique', 'tannic', 'tánico', 'tannico'],
    'fruité': ['fruité', 'fruity', 'afrutado', 'fruttato'],
    'léger': ['léger', 'light', 'ligero', 'leggero'],
    'puissant': ['puissant', 'bold', 'potente'],
    'boisé': ['boisé', 'oaky', 'oaked', 'con madera', 'legnoso'],
    'rond': ['rond', 'round', 'redondo', 'rotondo'],
    'frais': ['frais', 'fresh', 'fresco'],
  };

  /// Ce vin a-t-il ce goût (son mot français), dans quelque langue qu'ait été lue la carte ?
  bool aLeGout(String gout) {
    final mots = {for (final m in _motsDuGout[gout.toLowerCase()] ?? [gout]) sansAccents(m)};
    return tags.any((t) => mots.contains(sansAccents(t)));
  }

  bool get hasGlassPrice => glassPrices.isNotEmpty;
  double? get primaryGlassPrice => glassPrices.isNotEmpty ? glassPrices.first.price : null;

  String get countryFlag {
    final c = (country ?? '').toLowerCase().trim();
    if (c.contains('france') || c == 'fr') return '🇫🇷';
    if (c.contains('ital') || c == 'it') return '🇮🇹';
    if (c.contains('espag') || c.contains('spain') || c == 'es') return '🇪🇸';
    if (c.contains('portug') || c == 'pt') return '🇵🇹';
    if (c.contains('allemag') || c.contains('german') || c == 'de') return '🇩🇪';
    if (c.contains('usa') || c.contains('état') || c.contains('etat') || c.contains('state') || c == 'us') return '🇺🇸';
    if (c.contains('argentin') || c == 'ar') return '🇦🇷';
    if (c.contains('chili') || c.contains('chile') || c == 'cl') return '🇨🇱';
    if (c.contains('austral') || c == 'au') return '🇦🇺';
    if (c.contains('zélande') || c.contains('zealand') || c == 'nz') return '🇳🇿';
    if (c.contains('afrique') || c.contains('south africa') || c == 'za') return '🇿🇦';
    if (c.contains('suisse') || c.contains('switzer') || c == 'ch') return '🇨🇭';
    if (c.contains('autrich') || c.contains('austria') || c == 'at') return '🇦🇹';
    if (c.contains('grèce') || c.contains('greece') || c == 'gr') return '🇬🇷';
    if (c.contains('géorgie') || c.contains('georgia') || c == 'ge') return '🇬🇪';
    if (c.contains('liban') || c.contains('lebanon') || c == 'lb') return '🇱🇧';
    return '🌍';
  }

  /// Le pays avec son drapeau, dans la langue de l'écran : la carte le donne souvent dans la
  /// sienne (« Spain » sur une carte d'Édimbourg, lue par un téléphone en français).
  String get countryWithFlag {
    if (country == null || country!.trim().isEmpty) return '';
    final connu = Pays.code(country) != null;
    return '${connu ? Pays.drapeau(country) : countryFlag} ${Pays.nom(country)}';
  }

  /// Un prix de la carte, dans sa devise, avec ses centimes s'il en a : un verre à
  /// 7,50 £ ne doit pas s'afficher « £8 ».
  String formaterPrix(double prix) =>
      CurrencyHelper.formatPrice(prix, currency: devise, decimals: prix % 1 == 0 ? 0 : 2);

  /// Le vin a-t-il un prix sur la carte ? Une carte de salon, d'avion ou une formule
  /// tout compris n'en affiche aucun.
  bool get aUnPrix => (bottlePrice ?? 0) > 0 || glassPrices.isNotEmpty;

  /// Les prix du vin en une ligne, dans la langue du lecteur ; vide s'il n'en a pas.
  /// « Prix non indiqué » sous chaque vin n'était que du bruit sur une carte qui n'en
  /// affiche aucun, et il passait tel quel, en français, dans le contexte du sommelier
  /// (« (Prix non indiqué) » dans une réponse anglaise, 01/10).
  String prixAffiche(bool fr) {
    final parts = <String>[];
    if (bottlePrice != null && bottlePrice! > 0) {
      parts.add('${formaterPrix(bottlePrice!)} / ${uniteDuPrix(fr)}');
    }
    if (glassPrices.isNotEmpty) {
      final g = glassPrices.first;
      parts.add('${formaterPrix(g.price)} (${g.format})');
    }
    return parts.join(' • ');
  }

  Color get colorIndicator {
    if (isRed) return const Color(0xFF8B1E3F);
    if (isWhite) return const Color(0xFFE8D08D);
    if (isRose) return const Color(0xFFF48FB1);
    if (isSparkling) return const Color(0xFFD4AF37);
    return Colors.amber.shade700;
  }

  RadarChartDataset toRadarDataset({required Color color}) {
    final radarMetrics = (isWhite || isSparkling || isRose) ? metrics.toWhiteRadarMetrics() : metrics.toRedRadarMetrics();
    return RadarChartDataset(
      label: vintage != null ? '$name ($vintage)' : name,
      metrics: radarMetrics,
      color: color,
    );
  }

  MenuWine copyWith({
    String? id,
    String? name,
    String? producer,
    int? vintage,
    String? wineType,
    String? appellation,
    String? region,
    String? country,
    List<String>? grapes,
    double? bottlePrice,
    bool sansPrix = false,
    List<MenuWineGlassPrice>? glassPrices,
    MenuWineRadarMetrics? metrics,
    List<String>? tags,
    String? sommelierComment,
    List<String>? foodPairings,
    double? userMatchScore,
    bool sansScore = false,
    bool? isGem,
    String? gemReason,
    bool? isDeal,
    String? dealReason,
    double? estimatedRetailPrice,
    MenuWineFlag? flag,
    LienAvecMaCave? pontDeCave,
    String? devise,
    int? contenanceMl,
    String? maturite,
    int? aBoireDes,
    double? alcoholPct,
    List<String>? styleTags,
  }) {
    return MenuWine(
      id: id ?? this.id,
      name: name ?? this.name,
      producer: producer ?? this.producer,
      vintage: vintage ?? this.vintage,
      wineType: wineType ?? this.wineType,
      appellation: appellation ?? this.appellation,
      region: region ?? this.region,
      country: country ?? this.country,
      grapes: grapes ?? this.grapes,
      bottlePrice: sansPrix ? null : (bottlePrice ?? this.bottlePrice),
      glassPrices: glassPrices ?? this.glassPrices,
      metrics: metrics ?? this.metrics,
      tags: tags ?? this.tags,
      sommelierComment: sommelierComment ?? this.sommelierComment,
      foodPairings: foodPairings ?? this.foodPairings,
      userMatchScore: sansScore ? null : (userMatchScore ?? this.userMatchScore),
      isGem: isGem ?? this.isGem,
      gemReason: gemReason ?? this.gemReason,
      isDeal: isDeal ?? this.isDeal,
      dealReason: dealReason ?? this.dealReason,
      estimatedRetailPrice: estimatedRetailPrice ?? this.estimatedRetailPrice,
      flag: flag ?? this.flag,
      pontDeCave: pontDeCave ?? this.pontDeCave,
      devise: devise ?? this.devise,
      contenanceMl: contenanceMl ?? this.contenanceMl,
      maturite: maturite ?? this.maturite,
      aBoireDes: aBoireDes ?? this.aBoireDes,
      alcoholPct: alcoholPct ?? this.alcoholPct,
      styleTags: styleTags ?? this.styleTags,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'producer': producer,
        'vintage': vintage,
        'wine_type': wineType,
        'appellation': appellation,
        'region': region,
        'country': country,
        'grapes': grapes,
        'bottle_price': bottlePrice,
        'glass_prices': glassPrices.map((g) => g.toJson()).toList(),
        'metrics': metrics.toJson(),
        'tags': tags,
        'sommelier_comment': sommelierComment,
        'food_pairings': foodPairings,
        'user_match_score': userMatchScore,
        'is_gem': isGem,
        'gem_reason': gemReason,
        'is_deal': isDeal,
        'deal_reason': dealReason,
        'estimated_retail_price': estimatedRetailPrice,
        'flag': flag?.toJson(),
        if (devise != null) 'currency': devise,
        if (contenanceMl != null) 'bottle_ml': contenanceMl,
        if (maturite != null) 'maturite': maturite,
        if (aBoireDes != null) 'a_boire_des': aBoireDes,
        if (alcoholPct != null) 'alcohol_pct': alcoholPct,
        if (styleTags.isNotEmpty) 'style_tags': styleTags,
      };

  factory MenuWine.fromJson(Map<String, dynamic> json) {
    return MenuWine(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Vin sans nom').toString(),
      producer: (json['producer'] ?? 'Domaine inconnu').toString(),
      vintage: json['vintage'] as int?,
      wineType: (json['wine_type'] ?? 'red').toString(),
      appellation: json['appellation'] as String?,
      region: json['region'] as String?,
      country: json['country'] as String?,
      grapes: (json['grapes'] as List?)?.map((e) => e.toString()).toList() ?? [],
      bottlePrice: (json['bottle_price'] as num?)?.toDouble(),
      glassPrices: (json['glass_prices'] as List?)
              ?.map((e) => MenuWineGlassPrice.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          [],
      metrics: json['metrics'] != null
          ? MenuWineRadarMetrics.fromJson(Map<String, dynamic>.from(json['metrics'] as Map))
          : const MenuWineRadarMetrics(),
      tags: (json['tags'] as List?)?.map((e) => e.toString().toLowerCase()).toList() ?? [],
      sommelierComment: json['sommelier_comment'] as String?,
      foodPairings: (json['food_pairings'] as List?)?.map((e) => e.toString()).toList() ?? [],
      userMatchScore: (json['user_match_score'] as num?)?.toDouble(),
      isGem: json['is_gem'] as bool? ?? false,
      gemReason: json['gem_reason'] as String?,
      isDeal: json['is_deal'] as bool? ?? false,
      dealReason: json['deal_reason'] as String?,
      estimatedRetailPrice: (json['estimated_retail_price'] as num?)?.toDouble(),
      flag: json['flag'] != null
          ? MenuWineFlag.fromJson(Map<String, dynamic>.from(json['flag'] as Map))
          : null,
      devise: ScannedMenu.normaliserDevise(json['currency']),
      contenanceMl: contenanceDepuis(json['bottle_ml']),
      maturite: json['maturite'] as String?,
      aBoireDes: (json['a_boire_des'] as num?)?.toInt(),
      alcoholPct: (json['alcohol_pct'] as num?)?.toDouble(),
      styleTags: (json['style_tags'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    );
  }
}

/// Represents a full scanned restaurant menu
class ScannedMenu {
  final String id;
  final String restaurantName;
  final DateTime scannedAt;
  final List<String> pagePhotoPaths;
  final List<MenuWine> wines;

  /// Devise des prix de la carte (ISO 4217), ou nulle si la carte n'en montrait aucun.
  final String? currency;

  /// Pages photographiées que le scan n'a pas pu lire : l'écran de résultat le signale
  /// plutôt que de présenter une carte amputée comme complète.
  final int pagesNonLues;

  /// L'ardoise d'un bar à vins (V2.3 · J4) : des vins au verre, dont le prix au verre
  /// passe devant celui de la bouteille.
  final bool ardoise;

  /// Les bouteilles d'une cave, présentées à la table pour choisir ensemble (28/10) : pas
  /// de prix, et l'on ouvre une bouteille plutôt qu'on ne la commande.
  final bool cave;

  /// Une dégustation à plusieurs (31/12) : les notes des autres restent cachées jusqu'à ce que l'hôte les révèle
  /// ([GuestProfile.revele]).
  final bool notesCachees;

  const ScannedMenu({
    required this.id,
    required this.restaurantName,
    required this.scannedAt,
    required this.pagePhotoPaths,
    required this.wines,
    this.currency,
    this.pagesNonLues = 0,
    this.ardoise = false,
    this.cave = false,
    this.notesCachees = false,
  });

  static const _symboles = {'€': 'EUR', '£': 'GBP', r'$': 'USD', 'CHF': 'CHF', '¥': 'JPY'};

  /// Ramène ce que renvoie le scan (« GBP », « gbp », « £ ») à un code ISO 4217, ou nul.
  static String? normaliserDevise(Object? brut) {
    if (brut is! String) return null;
    final v = brut.trim();
    if (v.isEmpty) return null;
    final symbole = _symboles[v];
    if (symbole != null) return symbole;
    final code = v.toUpperCase();
    return RegExp(r'^[A-Z]{3}$').hasMatch(code) ? code : null;
  }

  /// Une carte qui n'affiche aucun prix : salon d'aéroport, avion, formule tout compris.
  /// On y choisit au goût, et ni l'écran ni le sommelier ne parlent de prix.
  bool get sansPrix => wines.isNotEmpty && !wines.any((w) => w.aUnPrix);

  /// La même carte, autrement nommée ou avec d'autres vins (annotés par la cave) : la
  /// devise, les pages non lues et l'ardoise suivent. Reconstruire la carte champ par
  /// champ les perdait, et une carte d'Édimbourg repassait en euros (29/09).
  ScannedMenu copie({String? restaurantName, List<MenuWine>? wines, bool? ardoise}) => ScannedMenu(
        id: id,
        restaurantName: restaurantName ?? this.restaurantName,
        scannedAt: scannedAt,
        pagePhotoPaths: pagePhotoPaths,
        wines: wines ?? this.wines,
        currency: currency,
        pagesNonLues: pagesNonLues,
        ardoise: ardoise ?? this.ardoise,
        cave: cave,
        notesCachees: notesCachees,
      );

  /// Un prix de cette carte, dans sa devise (voir [MenuWine.formaterPrix]).
  String formaterPrix(double prix) =>
      CurrencyHelper.formatPrice(prix, currency: currency, decimals: prix % 1 == 0 ? 0 : 2);

  List<MenuWine> get redWines => wines.where((w) => w.isRed).toList();
  List<MenuWine> get whiteWines => wines.where((w) => w.isWhite).toList();
  List<MenuWine> get roseWines => wines.where((w) => w.isRose).toList();
  List<MenuWine> get sparklingWines => wines.where((w) => w.isSparkling).toList();

  Map<String, dynamic> toJson() => {
        'id': id,
        'restaurant_name': restaurantName,
        'scanned_at': scannedAt.toIso8601String(),
        'page_photo_paths': pagePhotoPaths,
        'wines': wines.map((w) => w.toJson()).toList(),
        if (currency != null) 'currency': currency,
        if (pagesNonLues > 0) 'pages_non_lues': pagesNonLues,
        if (ardoise) 'ardoise': true,
        if (cave) 'cave': true,
        if (notesCachees) 'notes_cachees': true,
      };

  factory ScannedMenu.fromJson(Map<String, dynamic> json) {
    final devise = normaliserDevise(json['currency']);
    return ScannedMenu(
      id: (json['id'] ?? '').toString(),
      restaurantName: (json['restaurant_name'] ?? 'Restaurant').toString(),
      scannedAt: json['scanned_at'] != null
          ? DateTime.tryParse(json['scanned_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      pagePhotoPaths: (json['page_photo_paths'] as List?)?.map((e) => e.toString()).toList() ?? [],
      wines: (json['wines'] as List?)
              ?.map((e) => MenuWine.fromJson(Map<String, dynamic>.from(e as Map)))
              .map((w) => w.devise == null && devise != null ? w.copyWith(devise: devise) : w)
              .toList() ??
          [],
      currency: devise,
      pagesNonLues: (json['pages_non_lues'] as num?)?.toInt() ?? 0,
      ardoise: json['ardoise'] == true,
      cave: json['cave'] == true,
      notesCachees: json['notes_cachees'] == true,
    );
  }
}

/// 🎯 Calculator to compute Affinity Score between a [MenuWine] and a [TasteProfile]
class MenuWineMatchCalculator {
  static double? calculateMatch(MenuWine wine, TasteProfile? profile) => computeMatchScore(wine, profile);

  /// Le calcul, raison par raison, est dans [ExplicationDuScore] : la fiche d'un vin de la
  /// carte l'affiche tel quel (V2.5 · F1), et ce pourcentage en est le total.
  static double? computeMatchScore(MenuWine wine, TasteProfile? profile) =>
      ExplicationDuScore.expliquer(wine, profile)?.score;
}
