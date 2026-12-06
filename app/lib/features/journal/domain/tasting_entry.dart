import '../../../shared/utils/langue.dart';
import '../../cellar/domain/wine.dart';
import 'meme_verre.dart';

class TastingEntry {
  final String id;

  /// Qui a goûté. Dans une cave partagée, le journal montre aussi les dégustations des autres
  /// membres : le palais, lui, ne s'apprend que des siennes (30/11). Nul : une ligne écrite sur
  /// ce téléphone, donc la sienne.
  final String? userId;
  final String? bottleId;
  final String wineId;
  final String? wineName;

  /// Le domaine. Il arrivait de la base — la requête joint `wines` — et était jeté ici.
  ///
  /// C'est pourtant le signal le plus sûr pour reconnaître un vin : deux « Bandol Rouge »
  /// de domaines différents ne sont pas le même vin, et deux désignations d'un même
  /// domaine le sont presque toujours. Sans lui, le pont cave ↔ restaurant ne pouvait
  /// rapprocher que par recoupement de mots.
  final String? producer;
  final int? vintage;
  final String? region;
  final String? country;
  final String? appellation;
  final String? wineType;

  /// Les cépages du vin, quand sa fiche les donne : la carte des goûts place chaque vin
  /// goûté sur les axes du palais, et ses cépages en sont le premier indice.
  final List<String> cepages;

  /// Les mêmes avec leurs proportions, et le reste de ce que dit la fiche : l'élevage, le degré, la
  /// cuvée. La carte des goûts plaçait un vin goûté sans rien de tout cela (audit du 01/12) : un
  /// chardonnay en cuve et un chardonnay de dix-huit mois de barrique tombaient au même endroit.
  final List<Grape> grapes;
  final String? subRegion;
  final String? classification;
  final String? cuveeParcel;
  final double? alcoholPct;
  final String? barrelAging;
  final String? elevageType;
  final int? elevageMois;

  /// La note de dégustation de la FICHE (celle du vin), pas celle qu'on a écrite ce soir-là.
  final String? notesDeLaFiche;
  final double? rating;
  final String? occasion;
  final String? foodPaired;
  final String? tastingNotes;
  final String? photoUrl;
  final List<String> coTasters; // List of friend names or usernames who tasted together
  final String? bottleOwnerId; // Id of the user whose cellar the bottle came from
  final String? bottleOwnerName; // e.g. 'Flavien', 'Caro'
  final String? locationName; // e.g. 'Chez Dimitri', 'Restaurant Le Comptoir'
  final bool isExternal; // true if tasted outside cellar
  final DateTime consumedAt;

  /// Échelle sur laquelle [rating] a été saisi : 10 après la migration 032, 5 avant —
  /// la contrainte `rating <= 5` n'ayant jamais été élargie en production, le client
  /// divisait chaque note par deux pour réussir l'insert. Explicite plutôt que devinée.
  final int ratingScale;

  /// Coup de cœur. Était auparavant encodé par `rating = 5.0`, indistinguable d'un 5/10 tiède.
  final bool isFavorite;

  /// Dégustation à l'aveugle : la seule note non contaminée par l'étiquette, le prix ou la
  /// réputation de l'appellation. Le mode existait dans le questionnaire, l'information était jetée.
  final bool isBlind;

  /// Défaut identifié ('cork', 'oxidation', 'reduction', 'other'). Non nul ⇒ la dégustation
  /// est **exclue** de l'apprentissage du profil : une bouteille bouchonnée n'apprend rien
  /// sur les goûts de la personne, et apprendrait même le contraire de la vérité.
  final String? fault;

  /// Conditions de service réellement appliquées ('cold', 'right', 'warm'), qui confondent
  /// autrement la note avec la température de service.
  final String? servedTemp;
  final bool? wasDecanted;

  /// Signaux sensoriels structurés du questionnaire ou de la gorgée (Cycle 1 · W3, JSONB versionné).
  final Map<String, dynamic>? sensorySignals;

  /// Score « pour vous » prédit avant l'apprentissage de cette dégustation (calibration V3).
  final double? predictedMatchScore;

  /// Profil estimé du vin figé au jour de la dégustation (famille + axes 0..10 + sûrs).
  final Map<String, dynamic>? wineVectorSnapshot;

  /// Cause éventuelle d'une surprise (écart fort entre prédit et vécu).
  final String? surpriseReason;

  /// Données V3 et notes critiques issues de la fiche vin jointe (`wines(*)`).
  final Map<String, double>? wineSensoryVector;
  final List<String> wineStyleTags;
  final List<CriticScore> criticScores;

  const TastingEntry({
    required this.id,
    this.userId,
    this.bottleId,
    required this.wineId,
    this.wineName,
    this.producer,
    this.vintage,
    this.region,
    this.country,
    this.appellation,
    this.wineType,
    this.cepages = const [],
    this.grapes = const [],
    this.subRegion,
    this.classification,
    this.cuveeParcel,
    this.alcoholPct,
    this.barrelAging,
    this.elevageType,
    this.elevageMois,
    this.notesDeLaFiche,
    this.rating,
    this.occasion,
    this.foodPaired,
    this.tastingNotes,
    this.photoUrl,
    this.coTasters = const [],
    this.bottleOwnerId,
    this.bottleOwnerName,
    this.locationName,
    this.isExternal = false,
    required this.consumedAt,
    this.ratingScale = 10,
    this.isFavorite = false,
    this.isBlind = false,
    this.fault,
    this.servedTemp,
    this.wasDecanted,
    this.sensorySignals,
    this.predictedMatchScore,
    this.wineVectorSnapshot,
    this.surpriseReason,
    this.wineSensoryVector,
    this.wineStyleTags = const [],
    this.criticScores = const [],
  });

  /// Le vin tel que la dégustation le connaît, avec tout ce que sa fiche en dit. Le même partout : la
  /// carte des goûts, la correction d'une note et le détail d'une dégustation le lisent ici.
  /// Gardé : le profil d'un vin se calcule une fois par vin ([ProfilDuVin.deLaCave]).
  Wine get enVin => _vins[this] ??= Wine(
        id: wineId,
        name: wineName ?? '',
        producer: producer,
        cuveeParcel: cuveeParcel,
        type: wineType ?? 'red',
        country: country ?? '',
        region: region ?? '',
        subRegion: subRegion,
        appellation: appellation,
        classification: classification,
        vintage: vintage,
        alcoholPct: alcoholPct,
        grapes: grapes.isNotEmpty ? grapes : [for (final c in cepages) Grape(name: c)],
        tastingNotes: notesDeLaFiche,
        criticScores: criticScores,
        barrelAging: barrelAging,
        elevageType: elevageType,
        elevageMois: elevageMois,
        sensoryVector: wineSensoryVector,
        styleTags: wineStyleTags,
      );

  static final Expando<Wine> _vins = Expando('TastingEntry.enVin');

  /// Est-ce la dégustation de cette personne ? Une ligne sans auteur vient de ce téléphone.
  bool estDe(String? moi) => userId == null || moi == null || userId == moi;

  /// User-friendly label for bottle origin and ownership
  String get originDescription {
    if (isExternal) {
      if (locationName != null && locationName!.isNotEmpty) {
        return 'Hors-cave ($locationName)';
      }
      return 'Hors-cave (Restaurant / Bar / Amis)';
    }
    final cleanOwnerName = bottleOwnerName?.trim();
    if (cleanOwnerName != null &&
        cleanOwnerName.isNotEmpty &&
        cleanOwnerName.toLowerCase() != 'moi' &&
        cleanOwnerName.toLowerCase() != 'primary' &&
        cleanOwnerName.toLowerCase() != 'primary_user') {
      return 'Cave de $cleanOwnerName';
    }
    return 'Ma Cave';
  }

  /// Note ramenée sur 10, d'après l'échelle **enregistrée** et non devinée.
  ///
  /// L'ancienne version doublait toute note ≤ 5 pour rattraper les lignes héritées de
  /// l'échelle /5. Correcte pour celles-là, elle transformait un 3,5/10 « décevant » en
  /// 7,0/10 « aimé » — repliant toute la moitié basse de l'échelle sur la moitié haute et
  /// rendant tout dégoût inapprenable. C'est désormais `rating_scale` qui tranche.
  double? get displayRating {
    if (rating == null) return null;
    return ratingScale == 5 ? rating! * 2 : rating;
  }

  /// Une dégustation n'apprend quelque chose sur le palais que si le vin était sain.
  bool get isUsableForTasteModel => fault == null;

  /// Formatted rating string, e.g. "10/10" or "9.5/10"
  String get formattedRating {
    // Une bouteille défectueuse n'a pas de note : « Non noté » laissait croire à un oubli.
    if (fault != null && rating == null) return tr('Défaut', 'Faulty');
    final r = displayRating;
    if (r == null) return tr('Non noté', 'Not rated');
    return r % 1 == 0 ? '${r.toInt()}/10' : '${aUneDecimale(r)}/10';
  }

  /// Le domaine à montrer sous le nom du vin, s'il n'y figure pas déjà (Flavien, 09/10 : « je
  /// veux voir le domaine et le vin aussi ici » — « Côtes du Rhône Blanc » sans « Domaine Jamet »).
  String? get domaineAffiche {
    final p = producer?.trim();
    if (p == null || p.isEmpty) return null;
    if ((wineName ?? '').toLowerCase().contains(p.toLowerCase())) return null;
    return p;
  }

  factory TastingEntry.fromJson(Map<String, dynamic> json) {
    final wineMap = json['wines'] is Map ? Map<String, dynamic>.from(json['wines'] as Map) : null;

    List<String> parsedCoTasters = [];
    final rawCo = json['co_tasters'];
    if (rawCo is List) {
      // « Moi » s'y lit encore sur les lignes d'avant la 89 (dégustations proposées par un ami).
      parsedCoTasters = MemeVerre.convives(rawCo.map((e) => e.toString()));
    }

    return TastingEntry(
      id: json['id'] as String? ?? '',
      userId: json['user_id'] as String?,
      bottleId: json['bottle_id'] as String?,
      wineId: json['wine_id'] as String? ?? '',
      wineName: wineMap?['name'] as String? ?? json['wine_name'] as String? ?? json['name'] as String?,
      producer: wineMap?['producer'] as String? ?? json['producer'] as String?,
      vintage: (wineMap?['vintage'] as num?)?.toInt() ?? (json['vintage'] as num?)?.toInt() ?? int.tryParse(json['vintage']?.toString() ?? ''),
      region: wineMap?['region'] as String? ?? json['region'] as String?,
      country: wineMap?['country'] as String? ?? json['country'] as String?,
      appellation: wineMap?['appellation'] as String? ?? json['appellation'] as String?,
      wineType: wineMap?['wine_type'] as String? ?? wineMap?['type'] as String? ?? json['wine_type'] as String? ?? json['type'] as String?,
      cepages: _cepages(wineMap?['grapes']),
      grapes: [
        if (wineMap?['grapes'] case final List<dynamic> l)
          for (final g in l)
            if (Grape.fromJson(g) case final x when x.name.trim().isNotEmpty && (g is String || g is Map)) x,
      ],
      subRegion: _texte(wineMap?['sub_region']),
      classification: _texte(wineMap?['classification']),
      cuveeParcel: _texte(wineMap?['cuvee_parcel']),
      alcoholPct: _nombre(wineMap?['alcohol_pct']),
      barrelAging: _texte(wineMap?['barrel_aging']),
      elevageType: _texte(wineMap?['elevage_type']),
      elevageMois: _nombre(wineMap?['elevage_months'])?.round(),
      notesDeLaFiche: _texte(wineMap?['tasting_notes']),
      rating: (json['rating'] as num?)?.toDouble(),
      occasion: json['occasion'] as String?,
      foodPaired: json['food_paired'] as String? ?? json['paired'] as String?,
      tastingNotes: json['tasting_notes'] as String? ?? json['notes'] as String?,
      photoUrl: json['photo_url'] as String? ?? json['image_url'] as String?,
      coTasters: parsedCoTasters,
      bottleOwnerId: json['bottle_owner_id'] as String?,
      bottleOwnerName: json['bottle_owner_name'] as String?,
      locationName: json['location_name'] as String?,
      isExternal: json['is_external'] == true,
      consumedAt: json['consumed_at'] != null ? DateTime.tryParse(json['consumed_at'].toString()) ?? DateTime.now() : DateTime.now(),
      ratingScale: _deduceScale(json),
      isFavorite: json['is_favorite'] == true,
      isBlind: json['is_blind'] == true,
      fault: json['fault'] as String?,
      servedTemp: json['served_temp'] as String?,
      wasDecanted: json['was_decanted'] as bool?,
      sensorySignals: json['sensory_signals'] is Map
          ? Map<String, dynamic>.from(json['sensory_signals'] as Map)
          : null,
      predictedMatchScore: _nombre(json['predicted_match_score']),
      wineVectorSnapshot: json['wine_vector_snapshot'] is Map
          ? Map<String, dynamic>.from(json['wine_vector_snapshot'] as Map)
          : null,
      surpriseReason: _texte(json['surprise_reason']),
      wineSensoryVector: wineMap?['sensory_vector'] is Map
          ? {
              for (final e in (wineMap!['sensory_vector'] as Map).entries)
                if (e.value is num) e.key.toString(): (e.value as num).toDouble(),
            }
          : null,
      wineStyleTags: wineMap?['style_tags'] is List
          ? [for (final s in wineMap!['style_tags'] as List) s.toString()]
          : const [],
      criticScores: wineMap?['critic_scores'] is List
          ? [
              for (final c in wineMap!['critic_scores'] as List)
                if (c is Map) CriticScore.fromJson(Map<String, dynamic>.from(c)),
            ]
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        if (userId != null) 'user_id': userId,
        if (bottleId != null) 'bottle_id': bottleId,
        'wine_id': wineId,
        if (rating != null) 'rating': rating,
        if (occasion != null) 'occasion': occasion,
        if (foodPaired != null) 'food_paired': foodPaired,
        if (tastingNotes != null) 'tasting_notes': tastingNotes,
        if (photoUrl != null) 'photo_url': photoUrl,
        'co_tasters': coTasters,
        if (bottleOwnerId != null) 'bottle_owner_id': bottleOwnerId,
        if (bottleOwnerName != null) 'bottle_owner_name': bottleOwnerName,
        if (locationName != null) 'location_name': locationName,
        'is_external': isExternal,
        'rating_scale': ratingScale,
        'is_favorite': isFavorite,
        'is_blind': isBlind,
        if (fault != null) 'fault': fault,
        if (servedTemp != null) 'served_temp': servedTemp,
        if (wasDecanted != null) 'was_decanted': wasDecanted,
        if (sensorySignals != null) 'sensory_signals': sensorySignals,
        if (predictedMatchScore != null) 'predicted_match_score': predictedMatchScore,
        if (wineVectorSnapshot != null) 'wine_vector_snapshot': wineVectorSnapshot,
        if (surpriseReason != null) 'surprise_reason': surpriseReason,
        'consumed_at': consumedAt.toIso8601String(),
        'wines': {
          'id': wineId,
          if (wineName != null) 'name': wineName,
          if (producer != null) 'producer': producer,
          if (vintage != null) 'vintage': vintage,
          if (region != null) 'region': region,
          if (country != null) 'country': country,
          if (appellation != null) 'appellation': appellation,
          if (wineType != null) 'type': wineType,
          if (grapes.isNotEmpty)
            'grapes': [for (final g in grapes) g.toJson()]
          else if (cepages.isNotEmpty)
            'grapes': [for (final c in cepages) {'name': c}],
          if (subRegion != null) 'sub_region': subRegion,
          if (classification != null) 'classification': classification,
          if (cuveeParcel != null) 'cuvee_parcel': cuveeParcel,
          if (alcoholPct != null) 'alcohol_pct': alcoholPct,
          if (barrelAging != null) 'barrel_aging': barrelAging,
          if (elevageType != null) 'elevage_type': elevageType,
          if (elevageMois != null) 'elevage_months': elevageMois,
          if (notesDeLaFiche != null) 'tasting_notes': notesDeLaFiche,
        },
      };

  static String? _texte(dynamic v) => v is String && v.trim().isNotEmpty ? v : null;
  static double? _nombre(dynamic v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v.replaceAll(',', '.')) : null);

  /// Les cépages d'une fiche : des noms, ou des objets `{name, pct}`.
  static List<String> _cepages(dynamic brut) => brut is List
      ? [
          for (final g in brut)
            if ((g is Map ? (g['name'] ?? g['grape'] ?? g['variety']) : g)?.toString().trim() case final n?
                when n.isNotEmpty)
              n,
        ]
      : const [];

  /// Déduit l'échelle d'une ligne qui ne la porte pas explicitement.
  ///
  /// L'absence de `rating_scale` n'est pas une information manquante : c'est la preuve que
  /// la migration 032 n'a pas tourné, donc que la contrainte `rating <= 5` tient encore,
  /// donc que le client a divisé la note par deux pour réussir l'insert. Le défaut est
  /// donc 5, et non 10. Deux exceptions, toutes deux démontrables :
  ///
  ///  1. **Une note > 5 était impossible côté serveur** sous cette contrainte. Une telle
  ///     valeur ne peut donc venir que du cache local, qui conserve la note pleine.
  ///  2. **Les charges locales du questionnaire et du checkout portent un identifiant
  ///     horodaté**, pas un UUID : elles n'ont jamais transité par la base, et stockent
  ///     elles aussi la note pleine.
  ///
  /// Reste un cas indécidable : une entrée locale non synchronisée, écrite par une version
  /// antérieure de l'app avec un identifiant UUID *et* une note ≤ 5/10. Aucune information
  /// disponible ne permet de trancher ; elle sera lue sur 5. Le cas se referme dès que la
  /// migration 032 est appliquée, puisque toute ligne porte alors son échelle.
  static int _deduceScale(Map<String, dynamic> json) {
    final explicite = (json['rating_scale'] as num?)?.toInt();
    if (explicite != null) return explicite;

    final note = (json['rating'] as num?)?.toDouble();
    if (note != null && note > 5.0) return 10;

    final id = json['id']?.toString() ?? '';
    final estUuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(id);
    if (id.isNotEmpty && !estUuid) return 10;

    return 5;
  }

}
