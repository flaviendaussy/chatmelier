import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_world/wine_world.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../../terroir/domain/fiches_domaines_resolver.dart';

/// Nature d'une entrée dans la liste d'envies (`public.envies_vins`).
enum TypeEnvie {
  vin,
  domaine,
  appellation;

  String get cleSql => switch (this) {
        TypeEnvie.vin => 'vin',
        TypeEnvie.domaine => 'domaine',
        TypeEnvie.appellation => 'appellation',
      };

  static TypeEnvie depuisSql(Object? brut) => switch (brut?.toString().trim().toLowerCase()) {
        'domaine' => TypeEnvie.domaine,
        'appellation' => TypeEnvie.appellation,
        _ => TypeEnvie.vin,
      };

  String get libelleCourt => switch (this) {
        TypeEnvie.vin => tr('Vin', 'Wine'),
        TypeEnvie.domaine => tr('Domaine', 'Estate'),
        TypeEnvie.appellation => tr('Appellation', 'Appellation'),
      };
}

/// Un vin, un domaine ou une appellation repéré à découvrir ou acheter (`public.envies_vins`).
class EnvieVin {
  final String id;
  final String? wineId;
  final TypeEnvie typeEnvie;
  final String? terroirId;
  final String? domaineId;
  final String? pays;
  final String nomLibre;
  final String? producteur;
  final int? millesime;
  final String? couleur;
  final String? region;

  /// `'resto'`, `'consulter'`, `'angle_mort'`, `'chat'`, `'manuel'`, `'decouverte'`, `'atlas'`, `'terroir'`.
  final String source;
  final String? note;
  final double? prixCible;
  final String devise;
  final DateTime? acheteLe;
  final DateTime createdAt;

  const EnvieVin({
    required this.id,
    this.wineId,
    this.typeEnvie = TypeEnvie.vin,
    this.terroirId,
    this.domaineId,
    this.pays,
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
    if (typeEnvie != TypeEnvie.vin) return base;
    return millesime != null ? '$base $millesime' : base;
  }

  String get libelleSource => switch (source) {
        'resto' => tr('Repéré au restaurant', 'Spotted at a restaurant'),
        'consulter' => tr('Scanné en magasin', 'Scanned in store'),
        'angle_mort' => tr('Suggestion de découverte', 'Discovery pick'),
        'decouverte' => tr('Depuis « À découvrir »', 'From "To discover"'),
        'atlas' => tr('Repéré sur Mon Atlas', 'Picked on My Atlas'),
        'terroir' => tr('Depuis le Carnet Terroir', 'From Terroir Notebook'),
        'chat' => tr('Proposé par le sommelier', 'Suggested by sommelier'),
        _ => tr('Ajouté manuellement', 'Added manually'),
      };

  Map<String, dynamic> toJson({String? userId}) => {
        'id': id,
        if (userId != null) 'user_id': userId,
        if (wineId != null) 'wine_id': wineId,
        'type_envie': typeEnvie.cleSql,
        if (terroirId != null && terroirId!.isNotEmpty) 'terroir_id': terroirId,
        if (domaineId != null && domaineId!.isNotEmpty) 'domaine_id': domaineId,
        if (pays != null && pays!.isNotEmpty) 'pays': pays,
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
      typeEnvie: TypeEnvie.depuisSql(json['type_envie']),
      terroirId: json['terroir_id']?.toString(),
      domaineId: json['domaine_id']?.toString(),
      pays: json['pays']?.toString(),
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
    TypeEnvie? typeEnvie,
    String? terroirId,
    String? domaineId,
    String? pays,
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
      typeEnvie: typeEnvie ?? this.typeEnvie,
      terroirId: terroirId ?? this.terroirId,
      domaineId: domaineId ?? this.domaineId,
      pays: pays ?? this.pays,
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

/// Rapprochement prudent (zéro faux positif) entre un vin scanné / de carte et `envies_vins`
/// (vins précis, domaines ou appellations).
class CorrespondanceEnvie {
  CorrespondanceEnvie._();

  static const _motsVides = {
    'chateau', 'domaine', 'maison', 'clos', 'cuvée', 'cuvee', 'vin', 'de', 'du', 'des', 'la', 'le', 'les', 'd', 'l',
    'et', 'a', 'au', 'aux', 'en', 'sur', 'sous', 'grand', 'cru', 'premier', '1er', 'reserve', 'rouge', 'blanc', 'rose',
    'aoc', 'aop', 'doc', 'docg', 'do', 'doca', 'igp', 'igt', 'ava', 'wo', 'gi', 'dac', 'vdp', 'quinta', 'bodega',
    'bodegas', 'tenuta', 'cantina', 'weingut', 'winery', 'estate', 'vineyards', 'vignobles', 'famille',
  };

  static String _normTexte(String? texte) {
    if (texte == null || texte.trim().isEmpty) return '';
    return sansAccents(texte).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  static Set<String> _motsSignificatifs(String? texte) {
    final propre = _normTexte(texte);
    if (propre.isEmpty) return const {};
    return {
      for (final m in propre.split(' '))
        if (m.length >= 3 && !_motsVides.contains(m)) m,
    };
  }

  static String _normCouleur(String? c) {
    final n = _normTexte(c);
    if (n.isEmpty) return '';
    if (n.contains('red') || n.contains('rouge')) return 'red';
    if (n.contains('white') || n.contains('blanc')) return 'white';
    if (n.contains('ros')) return 'rose';
    if (n.contains('sparkl') || n.contains('bulle') || n.contains('champagne')) return 'sparkling';
    if (n.contains('sweet') || n.contains('dessert') || n.contains('doux') || n.contains('moelleux')) return 'sweet';
    if (n.contains('fortif') || n.contains('mute')) return 'fortified';
    return n;
  }

  static bool _couleursCompatibles(String? souhait, String? vin) {
    final s = _normCouleur(souhait);
    final v = _normCouleur(vin);
    if (s.isEmpty || v.isEmpty) return true;
    return s == v;
  }

  static bool _correspondVin({
    required EnvieVin envie,
    String? wineId,
    required String nom,
    String? producteur,
    int? millesime,
  }) {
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

    final ratioEnvie = communs.length / motsEnvie.length;
    final ratioVin = communs.length / motsVin.length;
    if (ratioEnvie >= 0.7 && ratioVin >= 0.5) return true;
    if (communs.length >= 2 && ratioEnvie >= 0.65) return true;
    return false;
  }

  static bool _correspondDomaine({
    required EnvieVin envie,
    required String nom,
    String? producteur,
    String? appellation,
    String? region,
    String? pays,
    String? couleur,
  }) {
    if (!WineWorld.memePays(envie.pays, pays)) return false;
    if (!_couleursCompatibles(envie.couleur, couleur)) return false;

    // 1. Résolution canonique via la base de domaines vérifiés (anti-homonyme strict).
    if ((envie.domaineId ?? '').isNotEmpty) {
      final hit = FichesDomainesResolver.trouver(
        producteur: producteur,
        nom: nom,
        appellation: (appellation ?? '').isNotEmpty ? appellation : region,
        pays: pays,
      );
      if (hit != null) return hit.id == envie.domaineId;
      // Si un domaine officiel est identifié dans notre base mais ne correspond pas au vin,
      // on ne retombe sur le texte libre que si le domaine n'est pas connu localement.
      final ficheEnvie = FichesDomainesResolver.parId(envie.domaineId);
      if (ficheEnvie != null) return false;
    }

    // 2. Repli prudent sur le nom de domaine libre (producteur prioritaire, sinon nom).
    final cible = (envie.producteur ?? '').trim().isNotEmpty ? envie.producteur! : envie.nomLibre;
    final motsDom = _motsSignificatifs(cible);
    if (motsDom.isEmpty) return false;
    final texteVin = (producteur ?? '').trim().isNotEmpty ? '$producteur $nom' : nom;
    final motsVin = _motsSignificatifs(texteVin);
    final communs = motsDom.intersection(motsVin);
    if (communs.isEmpty) return false;
    final ratio = communs.length / motsDom.length;
    final motLong = communs.any((m) => m.length >= 5);
    return (ratio >= 0.8 && (communs.length >= 2 || motLong));
  }

  static bool _correspondAppellation({
    required EnvieVin envie,
    required String nom,
    String? appellation,
    String? region,
    String? pays,
    String? couleur,
  }) {
    if (!WineWorld.memePays(envie.pays, pays)) return false;
    if (!_couleursCompatibles(envie.couleur, couleur)) return false;

    final appVin = (appellation ?? '').trim();
    final regVin = (region ?? '').trim();

    // 1. Rapprochement canonique par terroirId (FicheAppellation ou RegionVin).
    if ((envie.terroirId ?? '').isNotEmpty) {
      final ficheVin = CarnetTerroirResolver.trouverFiche(
        appellation: appVin.isNotEmpty ? appVin : nom,
        region: regVin,
        pays: pays,
      );
      if (ficheVin != null && ficheVin.id == envie.terroirId) return true;
      final reg = WineWorld.region(
        appellation: appVin.isNotEmpty ? appVin : nom,
        region: regVin,
        pays: pays,
        parCepage: false,
      );
      if (reg != null && reg.id == envie.terroirId) return true;
      // Si l'envie porte une fiche officielle précise, vérifier aussi ses alias sur le texte du vin.
      final ficheEnvie = CarnetTerroirResolver.ficheParId(envie.terroirId);
      if (ficheEnvie != null) {
        final pad = ' ${_normTexte('$appVin $regVin $nom')} ';
        return ficheEnvie.alias.any((a) {
          final na = _normTexte(a);
          return na.length >= 3 && pad.contains(' $na ');
        });
      }
    }

    // 2. Repli texte exact en mots entiers sur le nom de l'appellation souhaitée.
    final cibleNorm = _normTexte(
      envie.nomLibre.replaceAll(RegExp(r'\b(AOC|AOP|DOCG|DOC|DO|DOCa|IGP|IGT|AVA|WO|GI|DAC)\b', caseSensitive: false), ''),
    );
    if (cibleNorm.length < 3) return false;
    final padVin = ' ${_normTexte('$appVin $nom')} ';
    return padVin.contains(' $cibleNorm ');
  }

  static bool _correspond({
    required EnvieVin envie,
    String? wineId,
    required String nom,
    String? producteur,
    int? millesime,
    String? appellation,
    String? region,
    String? pays,
    String? couleur,
  }) {
    if (envie.estAchete) return false;
    return switch (envie.typeEnvie) {
      TypeEnvie.vin => _correspondVin(
          envie: envie,
          wineId: wineId,
          nom: nom,
          producteur: producteur,
          millesime: millesime,
        ),
      TypeEnvie.domaine => _correspondDomaine(
          envie: envie,
          nom: nom,
          producteur: producteur,
          appellation: appellation,
          region: region,
          pays: pays,
          couleur: couleur,
        ),
      TypeEnvie.appellation => _correspondAppellation(
          envie: envie,
          nom: nom,
          appellation: appellation,
          region: region,
          pays: pays,
          couleur: couleur,
        ),
    };
  }

  static List<EnvieVin> _trierParSpecificite(List<EnvieVin> trouvees) {
    int rang(TypeEnvie t) => switch (t) {
          TypeEnvie.vin => 0,
          TypeEnvie.domaine => 1,
          TypeEnvie.appellation => 2,
        };
    return [...trouvees]..sort((a, b) => rang(a.typeEnvie).compareTo(rang(b.typeEnvie)));
  }

  /// Toutes les envies actives (vin, domaine et/ou appellation) correspondant à un [Wine],
  /// triées de la plus spécifique (`vin`) à la plus large (`appellation`).
  static List<EnvieVin> toutesPourVin(Wine vin, List<EnvieVin> envies) {
    final hits = <EnvieVin>[
      for (final e in envies)
        if (_correspond(
          envie: e,
          wineId: vin.id,
          nom: vin.name,
          producteur: vin.producer,
          millesime: vin.vintage,
          appellation: vin.appellation,
          region: vin.region,
          pays: vin.country,
          couleur: vin.type,
        ))
          e,
    ];
    return _trierParSpecificite(hits);
  }

  /// Toutes les envies actives correspondant à un [MenuWine] (carte de restaurant / rayon).
  static List<EnvieVin> toutesPourVinDeCarte(MenuWine vin, List<EnvieVin> envies) {
    final hits = <EnvieVin>[
      for (final e in envies)
        if (_correspond(
          envie: e,
          nom: vin.name,
          producteur: vin.producer,
          millesime: vin.vintage,
          appellation: vin.appellation,
          region: vin.region,
          pays: vin.country,
          couleur: vin.wineType,
        ))
          e,
    ];
    return _trierParSpecificite(hits);
  }

  /// Cherche l'envie active la plus précise correspondant à un [Wine] (mode Consulter / Scan).
  static EnvieVin? pourVin(Wine vin, List<EnvieVin> envies) => toutesPourVin(vin, envies).firstOrNull;

  /// Cherche l'envie active la plus précise correspondant à un [MenuWine] (carte de restaurant / rayon).
  static EnvieVin? pourVinDeCarte(MenuWine vin, List<EnvieVin> envies) => toutesPourVinDeCarte(vin, envies).firstOrNull;
}
