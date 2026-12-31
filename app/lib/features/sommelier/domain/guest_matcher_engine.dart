import 'dart:math' as math;
import '../../menu_scan/domain/menu_wine.dart';
import '../../auth/domain/aversion.dart';
import '../../auth/domain/palais.dart';
import 'profil_du_vin.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/douceur_du_vin.dart';
import '../../cellar/domain/wine.dart';
import '../../auth/domain/taste_profile.dart';
import '../../auth/domain/wine_taste_radar.dart';
import '../../journal/domain/questionnaire_de_degustation.dart';
import '../../../shared/utils/langue.dart';
import 'profil_du_vin_de_cave.dart';

/// Représente un convive pour la recherche d'accord partagé.
class GuestProfile {
  final String id;
  final String name;
  final String? avatarUrl;
  final TasteProfile? tasteProfile;
  final List<String> favoriteTypes;
  final List<String> favoriteRegions;
  final List<String> favoriteGrapes;
  final List<String> dislikedCharacteristics;
  final String archetype;

  /// Le radar d'un convive venu d'ailleurs.
  ///
  /// Un invité qui rejoint une table depuis son téléphone n'apporte pas son `TasteProfile`
  /// entier — celui-ci est local à son appareil. Il apporte ses huit axes, qui sont tout
  /// ce dont le moteur de consensus a besoin. Sans ce champ, un convive distant retombait
  /// sur le radar grossier déduit de son archétype, et la table votait sur une caricature
  /// de son goût.
  final WineTasteRadarMetrics? radarDistant;

  /// Les palais par famille d'un convive venu d'un autre téléphone (V2.6) : ce que le sien
  /// sait des rouges et des blancs, sur six axes. Les versions d'avant n'envoient que
  /// [radarDistant].
  final Map<String, PalaisDeFamille>? palaisDistants;

  /// Venu « juste avec son prénom » : il est compté à table, mais ne pèse pas sur le
  /// classement — on ne devine pas les goûts de quelqu'un qui n'a rien dit.
  final bool sansPreferences;

  /// Ses avis au matchmaker de table : clé du vin (`MenuWine.cacheKey`) → avis
  /// (`AvisDeTable.name`). Ils voyagent dans le profil envoyé à la table, et pèsent plus
  /// que ce que le moteur devine.
  final Map<String, String> avis;

  /// « Je ne bois pas ce soir » (V2.3 · E3) : il est à table, mais sans vin à choisir. Il
  /// ne vote pas et ne compte pas parmi les buveurs à satisfaire.
  final bool neBoitPas;

  /// Ses notes au comptoir (V2.3 · J4) : clé du vin (`MenuWine.cacheKey`) → note sur 10,
  /// donnée d'un geste à chaque verre. Elles voyagent avec le profil, comme les avis.
  final Map<String, double> verres;

  /// À quel point chaque axe de son radar est connu, de 0 (deviné) à 1 (bien observé),
  /// quand le radar vient d'un vrai palais (V2.3 · K1). Nul pour un radar déclaré (curseurs
  /// de la page invité) ou déduit d'un archétype : il compte alors pleinement.
  final Map<String, double>? confianceParAxe;

  /// Ce qu'il mange ce soir, au plus proche (une catégorie de `FoodPairingEngine` :
  /// viande, poisson, volaille, fromage, pates, dessert) : son plat pèse sur son vote
  /// (« if most are having fish, white wine… could make more sense », 04/10). Nul : il
  /// n'a rien dit, seul son palais compte.
  final String? plat;

  /// Ce que son propre téléphone donne à chaque vin de la carte (31/12), de 0 à 100, sous [cleAccord].
  ///
  /// La carte et la table comptaient chacune à leur façon : un Fleurie que quelqu'un avait noté 5 valait 28 sur sa
  /// carte et 70 à table. L'app envoie maintenant les accords que son journal lui fait calculer ; à table, c'est la
  /// même note. Vide pour un invité sans compte, ou une version d'avant : la table estime comme elle le faisait.
  final Map<String, int> accords;

  /// L'hôte d'une dégustation à plusieurs a révélé les notes (31/12). Porté par sa place : chacun la relit déjà.
  final bool revele;

  const GuestProfile({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.tasteProfile,
    this.favoriteTypes = const [],
    this.favoriteRegions = const [],
    this.favoriteGrapes = const [],
    this.dislikedCharacteristics = const [],
    this.archetype = 'Curieux & Éclectique',
    this.radarDistant,
    this.palaisDistants,
    this.sansPreferences = false,
    this.avis = const {},
    this.neBoitPas = false,
    this.verres = const {},
    this.confianceParAxe,
    this.plat,
    this.accords = const {},
    this.revele = false,
  });

  /// La clé courte d'un vin dans [accords] : toute la table relit ces profils toutes les six secondes, les noms
  /// entiers y pèseraient dix fois plus. Le même calcul sur téléphone et sur le web (30 bits).
  static String cleAccord(String cacheKey) {
    var h = 7;
    for (final c in cacheKey.codeUnits) {
      h = (h * 31 + c) & 0x3FFFFFFF;
    }
    return h.toRadixString(36);
  }

  /// La note que son téléphone donne à ce vin, si elle est venue avec lui.
  double? accordAvec(MenuWine vin) => accords.isEmpty ? null : accords[cleAccord(vin.cacheKey)]?.toDouble();

  /// Le poids d'un axe dans les accords : un axe deviné pèse un tiers, un axe bien observé
  /// pèse plein. Relevé le 02/10 : un palais connu à 6 % voyait trois rouges puissants
  /// choisis sur des tanins seulement devinés.
  double poidsDeLAxe(String axe) {
    final c = confianceParAxe;
    if (c == null) return 1.0;
    return 0.35 + 0.65 * (c[axe] ?? 0.0).clamp(0.0, 1.0);
  }

  /// Son palais pour une famille de vins (V2.6) : celui que son téléphone a envoyé, sinon
  /// le radar des versions d'avant (ou des curseurs de la page invité), sinon son profil,
  /// sinon son archétype. Un palais déclaré ou tiré d'un archétype compte pleinement, comme
  /// avant ; un palais appris, selon ce qu'on sait de chaque axe.
  PalaisDeFamille palaisPour(String famille) {
    final distant = palaisDistants?[famille];
    if (distant != null) return distant;
    final r = radarDistant;
    if (r != null) return _depuisLeRadar(r, famille, confianceParAxe);
    final tp = tasteProfile;
    if (tp != null) return tp.palaisPour(famille);
    return _depuisLeRadar(radar, famille, null);
  }

  static PalaisDeFamille _depuisLeRadar(WineTasteRadarMetrics r, String famille, Map<String, double>? confiance) {
    final valeurs = <String, double>{
      AxesDuPalais.fraicheur: r.acidity,
      AxesDuPalais.corps: r.body,
      AxesDuPalais.boise: r.oak,
      if (famille == FamillesDeVins.rouge) AxesDuPalais.tanins: r.tannin,
    };
    return PalaisDeFamille(
      famille: famille,
      valeurs: {
        for (final axe in AxesDuPalais.de(famille)) axe: valeurs[axe] ?? AxesDuPalais.neutre(famille, axe),
      },
      confiance: {for (final axe in valeurs.keys) axe: confiance == null ? 1.0 : (confiance[axe] ?? 0.0)},
      connus: valeurs.keys.toSet(),
    );
  }

  /// Le poids d'un axe d'une famille dans les accords : nul s'il n'en sait rien (l'écart
  /// d'ignorance le remplace), un tiers s'il est deviné, plein s'il est bien établi.
  double poidsSur(String famille, String axe) {
    final p = palaisPour(famille);
    if (!p.connait(axe)) return 0.0;
    return 0.35 + 0.65 * p.confianceDe(axe).clamp(0.0, 1.0);
  }

  /// L'écart d'un vin à ce palais sur un axe d'une famille, selon ce qu'on sait de l'axe.
  double ecartSur(String famille, String axe, double ecart) {
    final p = poidsSur(famille, axe);
    return p * ecart.abs() + (1 - p) * ecartDIgnorance;
  }

  /// Le même écart, au carré, pour la distance euclidienne de la cave.
  double ecartCarreSur(String famille, String axe, double ecart) {
    final p = poidsSur(famille, axe);
    return p * ecart * ecart + (1 - p) * ecartDIgnorance * ecartDIgnorance;
  }

  /// L'écart qu'on attend, sur un axe, entre un vin et quelqu'un dont on ignore le goût :
  /// deux points sur dix (V2.3 · K5).
  static const double ecartDIgnorance = 2.0;

  /// L'écart d'un vin à ce palais sur un axe, selon ce qu'on sait de l'axe (V2.3 · K1, K5).
  /// Observé ou déclaré : l'écart lui-même. Deviné : un tiers de l'écart au palais deviné et,
  /// pour le reste, celui qu'on attend de quelqu'un dont on ignore le goût. Ne rien savoir
  /// ne rapproche plus un vin : relevé le 02/10, un palais connu à 6 % lisait 82 % d'accord,
  /// plus que le même palais bien connu (79 %).
  double ecartSurLAxe(String axe, double ecart) {
    final p = poidsDeLAxe(axe);
    return p * ecart.abs() + (1 - p) * ecartDIgnorance;
  }

  /// Le même écart, au carré, pour la distance euclidienne de la cave.
  double ecartCarreSurLAxe(String axe, double ecart) {
    final p = poidsDeLAxe(axe);
    return p * ecart * ecart + (1 - p) * ecartDIgnorance * ecartDIgnorance;
  }

  /// À quel point son palais est connu, de 0 à 1 : la moyenne de ses huit axes, le « palais
  /// connu à … % » de son profil. Nul pour un palais déclaré (curseurs de la page invité)
  /// ou tiré d'un archétype : il compte pour connu.
  double? get connaissance {
    final tp = tasteProfile;
    if (tp != null && radarDistant == null && palaisDistants == null) {
      return FamillesDeVins.toutes.map((f) => tp.palaisPour(f).connaissance).reduce((a, b) => a > b ? a : b);
    }
    final distants = palaisDistants;
    if (distants != null && distants.isNotEmpty) {
      return distants.values.map((p) => p.connaissance).reduce((a, b) => a > b ? a : b);
    }
    final c = confianceParAxe;
    if (c == null) return null;
    const axes = TasteProfile.axisKeys;
    return axes.fold<double>(0, (somme, k) => somme + (c[k] ?? 0.0).clamp(0.0, 1.0)) / axes.length;
  }

  /// Un palais encore deviné (V2.3 · K5) : ses pourcentages s'affichent « ≈ 73 % ». Même
  /// seuil qu'un axe observé : environ trois dégustations par axe, en moyenne.
  bool get palaisDevine => (connaissance ?? 1.0) < seuilAxeObserve;

  /// Le même convive, sous un autre identifiant, un autre prénom ou avec d'autres avis.
  GuestProfile copie({
    String? id,
    String? name,
    Map<String, String>? avis,
    bool? neBoitPas,
    Map<String, double>? verres,
    String? plat,
    bool sansPlat = false,
    Map<String, int>? accords,
    bool? revele,
  }) =>
      GuestProfile(
        id: id ?? this.id,
        name: name ?? this.name,
        avatarUrl: avatarUrl,
        tasteProfile: tasteProfile,
        favoriteTypes: favoriteTypes,
        favoriteRegions: favoriteRegions,
        favoriteGrapes: favoriteGrapes,
        dislikedCharacteristics: dislikedCharacteristics,
        archetype: archetype,
        radarDistant: radarDistant,
        palaisDistants: palaisDistants,
        sansPreferences: sansPreferences,
        avis: avis ?? this.avis,
        neBoitPas: neBoitPas ?? this.neBoitPas,
        verres: verres ?? this.verres,
        confianceParAxe: confianceParAxe,
        plat: sansPlat ? null : (plat ?? this.plat),
        accords: accords ?? this.accords,
        revele: revele ?? this.revele,
      );

  /// Ce qu'un convive emporte avec lui en rejoignant une table.
  ///
  /// Volontairement maigre : un nom, des préférences déclarées, huit nombres et, pour un
  /// vrai palais, à quel point chacun est connu (au dixième près) et sa note pour les vins de cette carte. Pas
  /// l'historique de dégustations, pas la cave, pas l'identifiant de compte — rien de ce
  /// que les autres convives n'ont pas besoin de savoir pour choisir une bouteille.
  Map<String, dynamic> toJson() => {
        'name': name,
        'archetype': archetype,
        'favorite_types': favoriteTypes,
        if (favoriteRegions.isNotEmpty) 'favorite_regions': favoriteRegions,
        'favorite_grapes': favoriteGrapes,
        'disliked': dislikedCharacteristics,
        if (sansPreferences) 'sans_preferences': true,
        if (neBoitPas) 'ne_boit_pas': true,
        if (avis.isNotEmpty) 'avis': avis,
        if (verres.isNotEmpty) 'verres': verres,
        if (plat != null) 'plat': plat,
        if (accords.isNotEmpty) 'accords': accords,
        if (revele) 'revele': true,
        'radar': {
          'tannin': radar.tannin,
          'body': radar.body,
          'oak': radar.oak,
          'ripe_fruit': radar.ripeFruit,
          'spice': radar.spice,
          'fresh_fruit': radar.freshFruit,
          'minerality': radar.minerality,
          'acidity': radar.acidity,
        },
        if (tasteProfile != null || palaisDistants != null)
          'palais': {for (final f in FamillesDeVins.toutes) f: palaisPour(f).toJson()},
        if (confianceParAxe != null)
          'confiance': {
            for (final e in confianceParAxe!.entries) e.key: double.parse(e.value.toStringAsFixed(1)),
          },
      };

  factory GuestProfile.fromJson(String id, Map<String, dynamic> json) {
    final r = json['radar'];
    double axe(String cle, double defaut) => r is Map
        ? (double.tryParse(r[cle]?.toString() ?? '') ?? defaut)
        : defaut;
    List<String> liste(String cle) =>
        (json[cle] as List?)?.map((e) => e.toString()).toList() ?? const [];

    return GuestProfile(
      id: id,
      name: (json['name'] ?? 'Convive').toString(),
      archetype: (json['archetype'] ?? 'Curieux & Éclectique').toString(),
      favoriteTypes: liste('favorite_types'),
      favoriteRegions: liste('favorite_regions'),
      favoriteGrapes: liste('favorite_grapes'),
      dislikedCharacteristics: liste('disliked'),
      sansPreferences: json['sans_preferences'] == true,
      neBoitPas: json['ne_boit_pas'] == true,
      plat: _platsConnus.contains(json['plat']) ? json['plat'] as String : null,
      avis: json['avis'] is Map
          ? {for (final e in (json['avis'] as Map).entries) e.key.toString(): e.value.toString()}
          : const {},
      verres: json['verres'] is Map
          ? {
              for (final e in (json['verres'] as Map).entries)
                if (double.tryParse(e.value.toString()) case final note?) e.key.toString(): note,
            }
          : const {},
      revele: json['revele'] == true,
      accords: json['accords'] is Map
          ? {
              for (final e in (json['accords'] as Map).entries)
                if (double.tryParse(e.value.toString()) case final n? when n.isFinite)
                  e.key.toString(): n.round().clamp(0, 100),
            }
          : const {},
      confianceParAxe: json['confiance'] is Map
          ? {
              for (final e in (json['confiance'] as Map).entries)
                if (double.tryParse(e.value.toString()) case final c?) e.key.toString(): c.clamp(0.0, 1.0).toDouble(),
            }
          : null,
      palaisDistants: json['palais'] is Map
          ? {
              for (final f in FamillesDeVins.toutes)
                if (PalaisDeFamille.fromJson(f, (json['palais'] as Map)[f]) case final p?) f: p,
            }
          : null,
      radarDistant: r is Map
          ? WineTasteRadarMetrics(
              tannin: axe('tannin', 5.0),
              body: axe('body', 5.0),
              oak: axe('oak', 3.0),
              ripeFruit: axe('ripe_fruit', 5.0),
              spice: axe('spice', 4.0),
              freshFruit: axe('fresh_fruit', 5.5),
              minerality: axe('minerality', 5.0),
              acidity: axe('acidity', 5.5),
            )
          : null,
    );
  }

  /// [nom] remplace le nom stocké du profil : le profil principal s'appelle « Moi » en
  /// base, il doit se lire « Me » en anglais.
  factory GuestProfile.fromTasteProfile(TasteProfile tp, {String? avatarUrl, String? nom}) {
    return GuestProfile(
      id: tp.id,
      name: nom ?? tp.name,
      avatarUrl: avatarUrl,
      tasteProfile: tp,
      favoriteTypes: tp.favoriteTypes,
      favoriteRegions: tp.favoriteRegions,
      favoriteGrapes: tp.favoriteGrapes,
      dislikedCharacteristics: tp.dislikedCharacteristics,
      archetype: _detectArchetype(tp),
      confianceParAxe: {for (final k in TasteProfile.axisKeys) k: tp.axisConfidence(k)},
    );
  }

  /// L'archétype à l'écran, dans la langue du lecteur.
  ///
  /// La valeur stockée ne change pas : pour un convive sans radar, [radar] s'en sert de
  /// clé (« Minéral », « Puissant »…), la traduire casserait la déduction. On traduit
  /// dans les deux sens : un invité qui a rejoint en anglais s'affiche en français chez
  /// un hôte francophone.
  static String archetypeAffiche(String archetype, bool fr) {
    const versAnglais = {
      'Curieux & Éclectique': 'Curious & eclectic',
      'Amateur de Grands Rouges Puissants': 'Lover of big, powerful reds',
      'Adepte de Minéralité & Fraîcheur Droite': 'Mineral & crisp lover',
      'Palais Friand & Fruit Croquant': 'Crunchy-fruit lover',
      'Amateur de Vins Épicés & Singuliers': 'Spicy & singular wines lover',
      'Amateur de Rouges': 'Red wine lover',
      'Amateur de Blancs': 'White wine lover',
      'Amateur de Rosés': 'Rosé lover',
      'Amateur de Bulles': 'Sparkling wine lover',
      'Aversion aux tanins durs': 'Dislikes firm tannins',
      'Aversion Tanins Durs': 'Dislikes firm tannins',
      'Grands Rouges Puissants': 'Big, powerful reds',
      'Blancs Minéraux & Tendus': 'Taut, mineral whites',
      'Blancs Minéraux & Frais': 'Crisp, mineral whites',
      'Rouges Fruits Croquants': 'Crunchy fruity reds',
      'Amateur de Blancs Tendres & Doux': 'Lover of off-dry and sweet whites',
      'Blancs tendres ou doux': 'Off-dry and sweet whites',
      'Fruit Croquant': 'Crunchy fruit',
      'Sans préférences déclarées': 'No stated preferences',
      'Ne boit pas ce soir': 'Not drinking tonight',
    };
    // La clé française d'abord : un invité anglophone a pu l'enregistrer en anglais.
    var francais = archetype;
    if (!versAnglais.containsKey(archetype)) {
      for (final e in versAnglais.entries) {
        if (e.value == archetype) {
          francais = e.key;
          break;
        }
      }
    }
    return trDonneeSi(fr, francais, versAnglais);
  }

  /// L'étiquette d'un palais. Elle ne se tire du radar que sur des axes observés : un
  /// palais encore deviné se résume par ce que la personne a déclaré (V2.3 · K1). Relevé le
  /// 02/10 : « Adepte de Minéralité » pour un palais connu à 6 %, déclaré « Rouge », que
  /// la table servait en Pauillac, Madiran et Crozes.
  static String _detectArchetype(TasteProfile tp) {
    // V2.6 : lue sur les palais par famille — les rouges puissants sur celui des rouges,
    // les blancs vifs sur celui des blancs.
    final r = tp.palaisPour(FamillesDeVins.rouge);
    final b = tp.palaisPour(FamillesDeVins.blanc);
    bool observe(PalaisDeFamille p, String axe) => p.confianceDe(axe) >= seuilAxeObserve;
    if (r.valeur(AxesDuPalais.tanins) >= 7.0 &&
        r.valeur(AxesDuPalais.corps) >= 7.0 &&
        (observe(r, AxesDuPalais.tanins) || observe(r, AxesDuPalais.corps))) {
      return 'Amateur de Grands Rouges Puissants';
    } else if (b.valeur(AxesDuPalais.douceur) >= 4.0 && observe(b, AxesDuPalais.douceur)) {
      return 'Amateur de Blancs Tendres & Doux';
    } else if (b.valeur(AxesDuPalais.fraicheur) >= 7.0 &&
        b.valeur(AxesDuPalais.corps) <= 5.0 &&
        observe(b, AxesDuPalais.fraicheur)) {
      return 'Adepte de Minéralité & Fraîcheur Droite';
    } else if (r.valeur(AxesDuPalais.fraicheur) >= 6.5 &&
        r.valeur(AxesDuPalais.tanins) <= 4.5 &&
        (observe(r, AxesDuPalais.fraicheur) || observe(r, AxesDuPalais.tanins))) {
      return 'Palais Friand & Fruit Croquant';
    }
    final couleurs = {
      for (final t in tp.favoriteTypes)
        if (couleurDuQuestionnaire(t) case final c when c.isNotEmpty) c,
    };
    if (couleurs.length == 1) {
      switch (couleurs.single) {
        case 'red':
          return 'Amateur de Rouges';
        case 'white':
          return 'Amateur de Blancs';
        case 'rose':
          return 'Amateur de Rosés';
        case 'sparkling':
          return 'Amateur de Bulles';
      }
    }
    return 'Curieux & Éclectique';
  }

  /// Une confiance de 0,35 : environ trois dégustations sur l'axe.
  static const double seuilAxeObserve = 0.35;

  /// Les plats qu'un convive peut annoncer (les catégories de `FoodPairingEngine`).
  static const _platsConnus = {'viande', 'poisson', 'volaille', 'fromage', 'pates', 'dessert'};

  WineTasteRadarMetrics get radar {
    // Le radar transmis prime : il vient d'un vrai profil, mesuré sur l'appareil de son
    // propriétaire, là où l'archétype n'est qu'une étiquette.
    if (radarDistant != null) return radarDistant!;
    if (tasteProfile != null) {
      return tasteProfile!.radarMetrics;
    }
    if (archetype.contains('Minéral') || archetype.contains('Blanc')) {
      return const WineTasteRadarMetrics(
        tannin: 0.0,
        body: 5.0,
        oak: 2.0,
        ripeFruit: 4.5,
        spice: 3.0,
        freshFruit: 7.0,
        minerality: 7.5,
        acidity: 7.0,
      );
    }
    if (archetype.contains('Puissant') || archetype.contains('Tannique')) {
      return const WineTasteRadarMetrics(
        tannin: 8.0,
        body: 8.0,
        oak: 6.0,
        ripeFruit: 7.0,
        spice: 6.5,
        freshFruit: 5.0,
        minerality: 5.0,
        acidity: 4.5,
      );
    }
    // Fallback radar selon archétype
    return const WineTasteRadarMetrics(
      tannin: 4.0,
      body: 5.0,
      oak: 3.5,
      ripeFruit: 5.0,
      spice: 4.5,
      freshFruit: 6.0,
      minerality: 5.5,
      acidity: 5.5,
    );
  }
}

/// Résultat du calcul d'accord pour une bouteille donnée.
class GuestMatchResult {
  final Bottle bottle;
  final double consensusScore; // 0 à 100 %
  final Map<String, double> guestScores; // guestId -> score
  final List<String> aversionAlerts; // Liste des alertes d'aversions détectées
  final String sommelierRationale;

  /// Où en est la bouteille ce soir : elle départage deux accords voisins.
  final DrinkWindowStatus? maturite;

  const GuestMatchResult({
    required this.bottle,
    required this.consensusScore,
    required this.guestScores,
    required this.aversionAlerts,
    required this.sommelierRationale,
    this.maturite,
  });
}

class GuestMatcherEngine {
  /// Calcule et classe les bouteilles de la cave pour maximiser le plaisir de l'ensemble des convives.
  @Deprecated('Utiliser MenuTableMatcherEngine via CarteDeLaCave')
  static List<GuestMatchResult> rankBottlesForGuests({
    required List<Bottle> bottles,
    required List<GuestProfile> guests,
    int maxResults = 10,
    String? idLecteur,
  }) {
    if (bottles.isEmpty || guests.isEmpty) return const [];

    final results = <GuestMatchResult>[];

    for (final bottle in bottles) {
      final wine = bottle.wine;
      if (wine == null) continue;

      final wineRadar = ProfilDuVinDeCave.estimer(wine);
      final guestScores = <String, double>{};
      final aversionAlerts = <String>[];

      for (final guest in guests) {
        double score = _calculateCompatibility(wine, wineRadar, guest);

        // Détection des aversions critiques. Le profil du vin est estimé (cépages,
        // région) : l'alerte dit « risque », pas « a ».
        final vous = idLecteur != null && guest.id == idLecteur;
        // Progressif comme à table (03/12, Aversion.partReveillee) : un vin un peu tannique coûte un peu, un vin
        // très tannique beaucoup (jusqu'aux anciens ×0,4 / ×0,45 au plein) ; l'alerte, seulement pour un vin
        // qui en a vraiment. Les tanins ne se reprochent qu'à un rouge.
        final aversions = Aversion.lire(guest.dislikedCharacteristics);
        final rouge = TasteProfile.familleDe(wine.type) == FamillesDeVins.rouge;
        double part(Aversion a, double v) => aversions.contains(a) ? a.partDansLeVin(v, rouge: rouge) : 0.0;
        final tanins = part(Aversion.tanins, wineRadar.tannin);
        final acidite = part(Aversion.acidite, wineRadar.acidity);
        final boise = part(Aversion.boise, wineRadar.oak);
        final douceurEcrite = DouceurDuVin.estimer(
            type: wine.type, nom: wine.name, appellation: wine.appellation, region: wine.region, pays: wine.country,
            classification: wine.classification, cepages: [for (final g in wine.grapes) g.name]);
        final douceur = part(Aversion.douceur, douceurEcrite.valeur * 10);
        score *= (1 - 0.6 * tanins) * (1 - 0.55 * acidite) * (1 - 0.55 * boise) * (1 - 0.55 * douceur);
        if (tanins >= 0.75) {
          aversionAlerts.add(vous
              ? tr('Vous n\'aimez pas les tanins fermes : celui-ci risque d\'en avoir trop', 'You dislike firm tannins: this one may have too much')
              : tr('{guest_name} n\'aime pas les tanins fermes : celui-ci risque d\'en avoir trop', '{guest_name} dislikes firm tannins: this one may have too much', {'guest_name': guest.name}));
        }
        if (acidite >= 0.75) {
          aversionAlerts.add(vous
              ? tr('Vous n\'aimez pas les vins très vifs : celui-ci risque de l\'être trop', 'You dislike very crisp wines: this one may be too sharp')
              : tr('{guest_name} n\'aime pas les vins très vifs : celui-ci risque de l\'être trop', '{guest_name} dislikes very crisp wines: this one may be too sharp', {'guest_name': guest.name}));
        }
        if (boise >= 0.75) {
          aversionAlerts.add(vous
              ? tr('Vous n\'aimez pas le boisé : celui-ci risque d\'en avoir trop', 'You dislike oak: this one may have too much')
              : tr('{guest_name} n\'aime pas le boisé : celui-ci risque d\'en avoir trop', '{guest_name} dislikes oak: this one may have too much', {'guest_name': guest.name}));
        }
        // Le sucre aussi, comme les tanins, l'acidité et le bois (03/12) : un Sauternes ou un Porto le dit.
        if (douceur >= 0.75) {
          aversionAlerts.add(vous
              ? tr('Vous n\'aimez pas les vins sucrés : celui-ci risque de l\'être trop', 'You dislike sweet wines: this one may be too sweet')
              : tr('{guest_name} n\'aime pas les vins sucrés : celui-ci risque de l\'être trop', '{guest_name} dislikes sweet wines: this one may be too sweet', {'guest_name': guest.name}));
        }

        guestScores[guest.id] = score.clamp(10.0, 100.0);
      }

      // Calcul du consensus global :
      // Utilisation d'une moyenne pondérée qui pénalise fortement les désaccords (écart-type)
      // pour favoriser un vin que TOUT LE MONDE apprécie plutôt qu'un vin 100% pour l'un et 20% pour l'autre.
      final scores = guestScores.values.toList();
      final mean = scores.reduce((a, b) => a + b) / scores.length;
      final variance = scores.map((s) => math.pow(s - mean, 2)).reduce((a, b) => a + b) / scores.length;
      final stdDev = math.sqrt(variance);

      // Pénalité proportionnelle à l'hétérogénéité des avis
      final consensusScore = (mean - (stdDev * 0.45)).clamp(5.0, 99.0);

      // La maturité de la bouteille servie (format, entrée en cave d'un vin sans millésime, 04/12).
      final maturite = bottle.windowStatus;
      final rationale = _generateSommelierRationale(guests, guestScores, aversionAlerts, idLecteur);
      final quand = _phraseDeMaturite(wine, maturite, bottle);

      results.add(GuestMatchResult(
        bottle: bottle,
        consensusScore: double.parse(consensusScore.toStringAsFixed(1)),
        guestScores: guestScores,
        aversionAlerts: aversionAlerts.toSet().toList(),
        sommelierRationale: quand == null ? rationale : '$rationale $quand',
        maturite: maturite,
      ));
    }

    // Ce soir, une bouteille à son apogée passe devant une bouteille trop jeune au même
    // accord : la maturité départage, sans changer le pourcentage affiché, qui ne parle
    // que des goûts. À égalité parfaite, le moins d'alertes, puis le nom, pour un ordre
    // stable d'une fois sur l'autre.
    results.sort((a, b) {
      final c = (b.consensusScore + _bonusDeMaturite(b.maturite)).compareTo(a.consensusScore + _bonusDeMaturite(a.maturite));
      if (c != 0) return c;
      final d = b.consensusScore.compareTo(a.consensusScore);
      if (d != 0) return d;
      final e = a.aversionAlerts.length.compareTo(b.aversionAlerts.length);
      if (e != 0) return e;
      return (a.bottle.wine?.name ?? '').compareTo(b.bottle.wine?.name ?? '');
    });
    return results.take(maxResults).toList();
  }

  /// Ce que la maturité pèse dans l'ordre de la soirée (pas dans l'accord affiché).
  static double _bonusDeMaturite(DrinkWindowStatus? m) => switch (m) {
        DrinkWindowStatus.inPeak => 3.0,
        DrinkWindowStatus.drinkSoon => 2.0,
        DrinkWindowStatus.aging || DrinkWindowStatus.notApplicable || null => 0.0,
        DrinkWindowStatus.pastPeak => -5.0,
        DrinkWindowStatus.tooYoung => -6.0,
      };

  /// La phrase qui dit pourquoi elle passe devant, ou derrière, ce soir.
  static String? _phraseDeMaturite(Wine wine, DrinkWindowStatus m, [Bottle? bouteille]) {
    // Un porto vintage a sa phrase ; un tawny ou un spiritueux, non (05/12).
    if (wine.sansFenetreDeGarde) return null;
    return switch (m) {
      DrinkWindowStatus.inPeak => tr('À son apogée.', 'At its peak.'),
      DrinkWindowStatus.drinkSoon => tr('À boire sans trop attendre.', 'Best drunk soon.'),
      DrinkWindowStatus.tooYoung => tr('Encore jeune : il gagnerait à attendre {annee}.', 'Still young: worth waiting until {annee}.',
          {'annee': bouteille?.fenetreEffective?.drinkStart ?? wine.fenetreEffective.drinkStart}),
      DrinkWindowStatus.pastPeak => tr('Passé son apogée : à ouvrir sans trop en attendre.', 'Past its peak: open it without expecting too much.'),
      DrinkWindowStatus.aging || DrinkWindowStatus.notApplicable => null,
    };
  }

  static double _calculateCompatibility(Wine wine, WineTasteRadarMetrics wineRadar, GuestProfile guest) {
    // Le palais de la famille du vin (V2.6) : un rouge face au palais des rouges, un blanc
    // face à celui des blancs, sur six axes. Chaque écart pèse selon ce qu'on sait de l'axe
    // (V2.3 · K1, K5), comme à la table du restaurant. Un muté ou un spiritueux n'a pas de
    // palais de vins de table où se comparer : il part du milieu.
    final famille = TasteProfile.familleDe(wine.type);
    double baseScore;
    if (famille == null) {
      baseScore = 55.0;
    } else {
      final vin = ProfilDuVin.deLaCave(wine);
      final palais = guest.palaisPour(famille);
      var somme = 0.0;
      var n = 0;
      for (final axe in AxesDuPalais.de(famille)) {
        final v = vin.sur10(axe);
        if (v == null) continue;
        somme += guest.ecartCarreSur(famille, axe, palais.ecartA(axe, v));
        n++;
      }
      // La même échelle qu'à huit axes : 22 points d'écart vidaient le score.
      baseScore = (1.0 - math.sqrt(somme) / (22.0 * math.sqrt(math.max(n, 1) / 8))) * 100.0;
    }

    // Bonus de cépages favoris
    if (guest.favoriteGrapes.isNotEmpty && wine.grapes.isNotEmpty) {
      final hasFavGrape = wine.grapes.any((g) =>
          guest.favoriteGrapes.any((fav) => fav.toLowerCase() == g.name.toLowerCase()));
      if (hasFavGrape) baseScore += 12.0;
    }

    // Bonus de type favori (ex: Rouge, Blanc sec, Champagne). Les deux côtés passent par
    // la même lecture de la couleur : le profil range « Rouge », la fiche `red`, et la
    // comparaison des textes ne les rapprochait jamais.
    if (guest.favoriteTypes.isNotEmpty) {
      final couleur = couleurDuQuestionnaire(wine.type);
      final matchesType = couleur.isNotEmpty && guest.favoriteTypes.any((t) => couleurDuQuestionnaire(t) == couleur);
      if (matchesType) baseScore += 8.0;
    }

    return baseScore.clamp(15.0, 100.0);
  }

  /// Le « pourquoi » d'une bouteille : qui l'aimera, qui risque de moins l'aimer, tiré des
  /// seuls scores des convives. Les trois phrases fixes d'avant prêtaient à n'importe quel
  /// vin « l'élégance » et « une ouverture préalable de 30 minutes » — le défaut corrigé
  /// sur la table du restaurant le 28/09.
  static String _generateSommelierRationale(
    List<GuestProfile> guests,
    Map<String, double> guestScores,
    List<String> aversionAlerts,
    String? idLecteur,
  ) {
    final fr = Langue.estFr;
    final notes = [
      for (final g in guests)
        if (guestScores.containsKey(g.id)) (g, guestScores[g.id]!)
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    if (notes.isEmpty) return tr('Une bouteille pour la table', 'A bottle for the table');

    String phrase;
    if (notes.length == 1) {
      final (g, s) = notes.single;
      final vous = idLecteur == null || g.id == idLecteur;
      phrase = s >= 85
          ? (vous ? tr('Taillé pour vos goûts', 'Made for your taste') : tr('Taillé pour les goûts de {g_name}', 'Made for {g_name}\'s taste', {'g_name': g.name}))
          : s >= 65
              ? (vous ? tr('Dans vos goûts', 'Close to your taste') : tr('Dans les goûts de {g_name}', 'Close to {g_name}\'s taste', {'g_name': g.name}))
              : (vous
                  ? tr('Un pas de côté par rapport à vos goûts', 'A step away from your usual taste')
                  : tr('Un pas de côté pour {g_name}', 'A step away from {g_name}\'s usual taste', {'g_name': g.name}));
    } else {
      // Celui qui lit se lit « vous », en dernier, et le verbe s'accorde.
      bool estLecteur(GuestProfile g) => idLecteur != null && g.id == idLecteur;
      (List<String>, bool) groupe(bool Function(double) dedans) {
        final autres = [for (final n in notes) if (dedans(n.$2) && !estLecteur(n.$1)) n.$1.name];
        final lecteur = notes.any((n) => dedans(n.$2) && estLecteur(n.$1));
        return ([...autres, if (lecteur) tr('vous', 'you')], lecteur);
      }

      String verbe((List<String>, bool) g, FormesDuVerbe formes) =>
          '${_liste(g.$1, fr)} ${formes.pour(fr: fr, lecteur: g.$2, plusieurs: g.$1.length > 1)}';
      final fans = groupe((s) => s >= 85);
      final contents = groupe((s) => s >= 65 && s < 85);
      final tiedes = groupe((s) => s >= 55 && s < 65);
      final reticents = groupe((s) => s < 55);
      final parts = [
        if (fans.$1.isNotEmpty) verbe(fans, FormesDuVerbe.adorer),
        if (contents.$1.isNotEmpty) verbe(contents, FormesDuVerbe.apprecier),
        if (tiedes.$1.isNotEmpty) verbe(tiedes, FormesDuVerbe.sAccommoder),
        if (reticents.$1.isNotEmpty) verbe(reticents, FormesDuVerbe.moinsAimer),
      ];
      phrase = parts.join(trSi(fr, ' ; ', '; '));
    }
    phrase = phrase[0].toUpperCase() + phrase.substring(1);
    return aversionAlerts.isEmpty ? '$phrase.' : '$phrase. ${aversionAlerts.first}.';
  }

  static String _liste(List<String> noms, bool fr) {
    if (noms.length <= 1) return noms.join();
    return '${noms.sublist(0, noms.length - 1).join(', ')} ${trSi(fr, 'et', 'and')} ${noms.last}';
  }
}

/// Les formes d'un verbe selon le groupe qui l'emploie, par langue.
/// Un verbe qui s'accorde avec le groupe de convives qu'il suit, dans chaque langue.
/// En français, « vous » vaut pour la personne seule comme pour le groupe où elle figure ;
/// en espagnol, « tú » seul (« lo vas a adorar ») et le groupe (« lo van a adorar »)
/// diffèrent ; en italien, il en faut quatre : « tu lo adorerai », « Caro lo adorerà »,
/// « Caro e Paul lo adoreranno », « Caro e tu lo adorerete ». Une clé de catalogue ne
/// suffit pas : les formes sont données ici.
class FormesDuVerbe {
  final String vous, un, plusieurs, en, esTu, esUn, esPlusieurs, itTu, itUn, itPlusieurs, itVoi;

  const FormesDuVerbe(this.vous, this.un, this.plusieurs, this.en, this.esTu, this.esUn, this.esPlusieurs, this.itTu,
      this.itUn, this.itPlusieurs, this.itVoi);

  /// [lecteur] : celui qui lit fait partie du groupe ; [plusieurs] : plus d'une personne.
  String pour({required bool fr, required bool lecteur, required bool plusieurs}) {
    if (fr) return lecteur ? vous : (plusieurs ? this.plusieurs : un);
    if (Langue.code == 'es') return plusieurs ? esPlusieurs : (lecteur ? esTu : esUn);
    if (Langue.code == 'it') return lecteur ? (plusieurs ? itVoi : itTu) : (plusieurs ? itPlusieurs : itUn);
    return en;
  }

  static const adorer = FormesDuVerbe('allez l\'adorer', 'va l\'adorer', 'vont l\'adorer', 'will love it',
      'lo vas a adorar', 'lo va a adorar', 'lo van a adorar',
      'lo adorerai', 'lo adorerà', 'lo adoreranno', 'lo adorerete');
  static const apprecier = FormesDuVerbe('l\'apprécierez', 'l\'appréciera', 'l\'apprécieront', 'will enjoy it',
      'lo disfrutarás', 'lo disfrutará', 'lo disfrutarán',
      'lo apprezzerai', 'lo apprezzerà', 'lo apprezzeranno', 'lo apprezzerete');
  static const sAccommoder = FormesDuVerbe('vous en accommoderez', 's\'en accommodera', 's\'en accommoderont',
      'will be fine with it', 'lo aceptarás', 'lo aceptará', 'lo aceptarán',
      'lo troverai accettabile', 'lo troverà accettabile', 'lo troveranno accettabile', 'lo troverete accettabile');
  static const moinsAimer = FormesDuVerbe('risquez de moins l\'aimer', 'risque de moins l\'aimer',
      'risquent de moins l\'aimer', 'may like it less', 'quizá lo disfrutes menos', 'quizá lo disfrute menos',
      'quizá lo disfruten menos',
      'rischi di apprezzarlo meno', 'rischia di apprezzarlo meno', 'rischiano di apprezzarlo meno', 'rischiate di apprezzarlo meno');
}

/// Ce que l'écran dit d'un palais encore deviné (V2.3 · K5) : un accord calculé sur un
/// palais connu à 6 % ne se lit pas comme une certitude.
class PalaisDevine {
  /// « ≈73% » pour un palais encore deviné, « 73% » sinon.
  static String pourcentage(GuestProfile g, double score) => '${g.palaisDevine ? '≈' : ''}${score.round()}%';

  /// « ≈ » devant l'accord de toute la table quand un palais deviné y vote.
  static String prefixe(Iterable<GuestProfile> convives) =>
      convives.any((g) => g.palaisDevine && !g.neBoitPas) ? '≈' : '';

  /// La ligne qui l'explique sous les convives, ou nul si aucun palais n'est deviné.
  /// [idLecteur] : à lui, on dit « votre palais ». [nom] : le prénom à l'écran.
  static String? legende(
    List<GuestProfile> convives, {
    required bool fr,
    String? idLecteur,
    String Function(GuestProfile)? nom,
  }) {
    final devines = [for (final g in convives) if (g.palaisDevine && !g.neBoitPas) g];
    if (devines.isEmpty) return null;
    int pct(GuestProfile g) => ((g.connaissance ?? 0) * 100).round();
    if (devines.length == 1 && devines.single.id == idLecteur) {
      return trSi(fr, '≈ : votre palais est encore deviné (connu à {pct} %). Vos accords restent prudents et se précisent à chaque vin noté.',
          '≈: your palate is still guessed ({pct}% known). Your matches stay cautious and sharpen with every wine you rate.',
          {'pct': pct(devines.single)});
    }
    final liste = devines
        .map((g) => trSi(fr, '{nom} (connu à {pct} %)', '{nom} ({pct}% known)', {'nom': nom?.call(g) ?? g.name, 'pct': pct(g)}))
        .join(', ');
    return devines.length == 1
        ? trSi(fr, '≈ : palais encore deviné, {liste}. Ses accords restent prudents et se précisent à chaque vin noté.',
            '≈: palate still guessed, {liste}. Its matches stay cautious and sharpen with every wine rated.', {'liste': liste})
        : trSi(fr, '≈ : palais encore devinés, {liste}. Leurs accords restent prudents et se précisent à chaque vin noté.',
            '≈: palates still guessed, {liste}. Their matches stay cautious and sharpen with every wine rated.', {'liste': liste});
  }
}
