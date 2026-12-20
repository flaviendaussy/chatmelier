import '../../../shared/utils/sans_accents.dart';
import 'wine_world/wine_world.dart';

/// Rang d'un vin dans sa propre appellation.
///
/// Deux Margaux n'ont pas la même longévité : un cru classé tient trente ans là où un
/// second vin en tient douze. C'est la dimension qui manquait — l'ancienne table ne
/// reconnaissait que « grand cru » dans le NOM, et seulement pour Bordeaux et la
/// Bourgogne. Un Gran Reserva, un Riserva ou un Kabinett n'existaient pas.
enum WineTier {
  /// Entrée de gamme revendiquée : Joven, primeur, cuvée sans élevage.
  entree,

  /// Le cas courant, sans mention particulière.
  standard,

  /// Une mention qui engage : Réserve, Vieilles Vignes, Superiore.
  superieur,

  /// Le haut de gamme sans être le sommet : premier cru, Riserva, Reserva espagnole (04/12).
  premierCru,

  /// Le haut de l'appellation : grand cru, cru classé, Gran Reserva, TBA, Vintage Port.
  sommet,
}

/// Fenêtre de garde d'une catégorie, en années depuis le millésime.
class AgingProfile {
  final String id;
  final String libelle;
  final int debut;
  final int picDebut;
  final int picFin;
  final int fin;

  const AgingProfile({
    required this.id,
    required this.libelle,
    required this.debut,
    required this.picDebut,
    required this.picFin,
    required this.fin,
  });

  /// Applique le rang du vin. Les facteurs sont volontairement modestes : le rang
  /// module une longévité, il ne la transforme pas. Un Bourgogne village de haut rang
  /// ne devient pas un grand cru. Modérés le 04/12 (1,35 et 1,9 avant) : un Saint-Émilion
  /// grand cru recevait vingt-deux ans, un Gavi DOCG huit.
  AgingProfile pourRang(WineTier rang) {
    final f = switch (rang) {
      WineTier.entree => 0.6,
      WineTier.standard => 1.0,
      WineTier.superieur => 1.15,
      WineTier.premierCru => 1.3,
      WineTier.sommet => 1.55,
    };
    return fois(f, suffixe: rang.name);
  }

  /// La même fenêtre, ses durées multipliées par [f] (rang, qualité du millésime).
  AgingProfile fois(double f, {String? suffixe}) {
    if (f == 1.0) return this;
    int e(int v) => (v * f).round();
    return AgingProfile(
      id: '$id:${suffixe ?? f.toStringAsFixed(2)}',
      libelle: libelle,
      debut: e(debut).clamp(0, 30),
      picDebut: e(picDebut).clamp(1, 60),
      picFin: e(picFin).clamp(2, 90),
      fin: e(fin).clamp(3, 120),
    );
  }
}

/// Table de référence des longévités, par origine et par rang.
///
/// Remplace une chaîne de huit `if` qui ne couvrait que la France plus trois noms
/// italo-espagnols (Barolo, Brunello, Rioja, tous au même palier de trente ans), et
/// n'avait **aucune** catégorie pour les vins doux — un Sauternes y était traité comme
/// un Sancerre, sept ans, là où il en tient vingt à cent.
///
/// Les fenêtres visent le vin **représentatif** de sa catégorie, le rang se chargeant
/// de l'écart entre un village et un cru classé.
class AgingReference {
  static String _norm(String? s) => sansAccents(s ?? '');

  /// Le rang déduit des mentions portées par le vin.
  ///
  /// L'ordre compte : on cherche d'abord le sommet, puis on redescend. « Gran Reserva »
  /// contient « reserva », donc tester « reserva » d'abord classerait tous les Gran
  /// Reserva en supérieur.
  static WineTier rangDe({
    String? nom,
    String? classification,
    String? appellation,
    String? producteur,
    String? region,
    String? sousRegion,
    String? cuvee,
    String? pays,
    String? type,
  }) {
    // Les mots du producteur ne disent rien du rang de la cuvée : « Réserve des
    // Hospitaliers » est une cave coopérative, pas une réserve. Son Cairanne recevait la
    // garde d'une cuvée de réserve (× 1,35), 01/10.
    var n = '${_norm(nom)} ${_norm(cuvee)}';
    final p = _norm(producteur).trim();
    if (p.length >= 4 && n.contains(p)) n = n.replaceAll(p, ' ');
    final t = '$n ${_norm(classification)} ${_norm(appellation)} ${_norm(sousRegion)}';
    final couleur = _couleurDe(type);

    // Un second vin se boit AVANT le grand vin, pas après : il est vinifié pour être
    // accessible. Cherché EN PREMIER, avant les classements officiels et « Saint-Émilion Grand Cru ».
    // Sans « la petite », « fleur de », « moulin de » (04/12) : « Château La Fleur de Boüard », « Moulin
    // de la Lagune », « Château La Petite Église » sont des vins à part entière, pas des seconds vins.
    const secondVin = [
      'les hauts de', 'le petit', 'esprit de', 'second vin',
      'reserve de la', 'pagodes de', 'clarence de', 'carruades',
      'chapelle de', 'chapelle d\'', 'alter ego',
      'sarget de', 'pavillon rouge', 'pavillon blanc', 'forts de latour', 'dame de montrose',
      'fiefs de lagrange', 'tourelles de longueville', 'croix de beaucaillou',
      'petit lion', 'petit cheval', 'blason d\'issan', 'segla', 'connetable', 'marquis de calon',
      'la parde de', 'benjamin de', 'petit chablis', 'carillon', 'amiral de beychevelle',
      'lacoste-borie', 'lacoste borie', 'moulin de duhart', 'pastourelle de clerc',
      'duluc de branaire', 'brio de cantenac', 'sirene de giscours', 'baron de brane',
      'dame de gaffeliere', 'croix canon', 'virginie de valandraud', 'dragon de quintus',
      'guidalberto', 'le difese', 'le serre nuove', 'le volte',
      'pignan', 'musar jeune', 'hochar',
    ];
    for (final m in secondVin) {
      if (t.contains(m)) return WineTier.entree;
    }

    // Un porto « Late Bottled Vintage » n'est pas un vintage : prêt à sa sortie, il se garde bien moins (04/12).
    if (t.contains('late bottled') || RegExp(r'\blbv\b').hasMatch(t)) return WineTier.entree;

    // Un cru classé de Côtes de Provence (1955) en blanc ou en rosé reste un vin de l'année ou presque :
    // le classement dit le domaine, pas la garde de ses rosés (04/12).
    final provence = t.contains('cotes de provence') || t.contains('provence');
    final sommetPermis = !(provence && (couleur == 'rose' || couleur == 'white'));

    // Classements officiels publics (33 Grands Crus Bourgogne, 51 Grands Crus Alsace, 1855 Bordeaux,
    // Graves 1959, 1ers GCC Saint-Émilion, grands Pomerol) même si « Grand Cru » ou « Cru Classé »
    // est absent de la fiche (ex. import Vivino ou étiquette minimaliste).
    final officiel = ClassementsOfficiels.rangOfficiel(
      nom: nom,
      producteur: producteur,
      appellation: appellation,
      region: region,
      sousRegion: sousRegion,
      cuvee: cuvee,
      pays: pays,
      couleur: couleur,
    );
    if (officiel != null) {
      return officiel == WineTier.sommet && !sommetPermis ? WineTier.standard : officiel;
    }

    // « Saint-Émilion grand cru » est une APPELLATION, pas un classement : sans ce cas,
    // tout Saint-Émilion grand cru passait au rang des grands crus classés (× 1,9).
    if ((t.contains('saint-emilion grand cru') || t.contains('saint emilion grand cru')) &&
        !t.contains('classe') &&
        !t.contains('premier grand cru')) {
      return WineTier.superieur;
    }

    const sommet = [
      'grand cru', 'gran reserva', 'premier grand cru', '1er grand cru',
      'grand cru classe', 'cru classe', 'gran seleccion', 'gran selezione',
      'vendanges tardives', 'selection de grains',
      'trockenbeerenauslese', 'beerenauslese', 'eiswein', 'icewine',
      'vintage port', 'porto vintage', 'garrafeira',
      'vin jaune', 'chateau-chalon', 'chateau chalon',
      'grosses gewachs', 'grosse lage', 'vinedo singular', 'vino de pago',
      '6 puttonyos', '5 puttonyos', 'eszencia', 'dac reserve', 'grosse reserve',
      'barolo riserva', 'barbaresco riserva', 'brunello riserva', 'amarone riserva',
    ];
    for (final m in sommet) {
      if (t.contains(m)) return sommetPermis ? WineTier.sommet : WineTier.standard;
    }
    if (RegExp(r'\b(gg|tba)\b').hasMatch(t)) return sommetPermis ? WineTier.sommet : WineTier.standard;

    // Le premier cru, la Riserva italienne, l'Auslese, le Smaragd (Wachau) et l'Erste Lage (VDP) :
    // au-dessus du vin courant, sous le sommet (× 1,3). La Reserva espagnole reste « supérieure ».
    const premierCru = [
      'premier cru', '1er cru', 'riserva', 'auslese', 'erste lage', 'smaragd',
      'cru bourgeois exceptionnel', 'cru bourgeois superieur', 'single vineyard',
    ];
    for (final m in premierCru) {
      if (t.contains(m)) return WineTier.premierCru;
    }

    // « DOCG », « Classico », « Kabinett » sont des mentions d'appellation ou de maturité, pas de rang
    // de garde : un Gavi DOCG ou un Chianti Classico de base se boivent dans leurs cinq ans, un Kabinett
    // est le plus léger des Prädikat (04/12).
    const superieur = [
      'reserva', 'reserve', 'vieilles vignes', 'old vine', 'old vines', 'superiore',
      'superior', 'spatlese', 'vieille vigne', 'grande cuvee', 'tete de cuvee',
      'ripasso', 'federspiel', 'gran vino',
    ];

    for (final m in superieur) {
      if (t.contains(m)) return WineTier.superieur;
    }

    // « Crianza » n'est ni un rang supérieur ni une entrée de gamme : c'est le premier échelon
    // de vieillissement espagnol, la garde ordinaire de son appellation (04/12 : il réduisait
    // un Ribera Crianza à sept ans).
    const entree = [
      'joven', 'primeur', 'nouveau', 'novello', 'vin de soif', 'glou',
    ];
    for (final m in entree) {
      if (t.contains(m)) return WineTier.entree;
    }

    return WineTier.standard;
  }

  /// La catégorie qui correspond, ou nul si rien ne colle.
  ///
  /// L'ordre des règles vaut priorité : du plus spécifique au plus général. Une
  /// appellation nommée l'emporte sur une région, qui l'emporte sur un pays.
  static AgingProfile? chercher({
    String? pays,
    String? region,
    String? sousRegion,
    String? appellation,
    String? type,
    List<String> cepages = const [],
  }) {
    final couleur = _couleurDe(type);
    final reg = regionDe(pays: pays, region: region, sousRegion: sousRegion, appellation: appellation, cepages: cepages);
    if (reg != null) {
      final p = reg.longevitePour(couleur);
      if (p != null) return p;
    }
    // Repli réglementaire européen (1 177 AOP UE) : catégorie officielle + rendement maximal du cahier des charges.
    final aop = AopEurope.trouver(appellation: appellation, region: '${region ?? ''} ${sousRegion ?? ''}', pays: pays);
    if (aop != null) return AopEurope.profilDeGarde(aop, couleur);
    return _parCouleur[couleur];
  }

  /// La région de la base où se range ce vin, sans jamais la deviner par le cépage (04/12) : un IGP du
  /// Mont-Caume en grenache-syrah n'est pas un Châteauneuf-du-Pape, un Ribera sans pays n'est pas un Médoc.
  static RegionVin? regionDe({
    String? pays,
    String? region,
    String? sousRegion,
    String? appellation,
    List<String> cepages = const [],
  }) =>
      WineWorld.region(
        pays: pays,
        region: '${region ?? ''} ${sousRegion ?? ''}',
        appellation: appellation,
        cepages: cepages,
        parCepage: false,
      );

  /// La longévité d'un vin ordinaire de chaque couleur, faute de mieux.
  static const Map<String, AgingProfile> _parCouleur = {
    'red': AgingProfile(id: 'generique_rouge', libelle: 'Rouge', debut: 1, picDebut: 2, picFin: 6, fin: 9),
    'white': AgingProfile(id: 'generique_blanc', libelle: 'Blanc', debut: 0, picDebut: 1, picFin: 3, fin: 5),
    'rose': AgingProfile(id: 'generique_rose', libelle: 'Rosé', debut: 0, picDebut: 1, picFin: 2, fin: 3),
    'sparkling': AgingProfile(id: 'generique_bulles', libelle: 'Effervescent', debut: 0, picDebut: 1, picFin: 3, fin: 5),
    'sweet': AgingProfile(id: 'generique_doux', libelle: 'Vin doux', debut: 1, picDebut: 3, picFin: 10, fin: 15),
    // 04/12 : un vin orange (macération) se boit de un à sept ans ; un muté millésimé (porto vintage,
    // banyuls rimage) se garde longtemps. Sans eux, ils tombaient dans l'ancienne chaîne de règles.
    'orange': AgingProfile(id: 'generique_orange', libelle: 'Vin orange', debut: 1, picDebut: 2, picFin: 5, fin: 7),
    'fortified': AgingProfile(id: 'generique_mute', libelle: 'Vin muté', debut: 3, picDebut: 8, picFin: 20, fin: 30),
  };

  /// La couleur d'un vin telle que la base la décrit : 'red', 'white', 'rose',
  /// 'sparkling', 'sweet', 'fortified' ou 'orange'.
  static String couleurDe(String? type) => _couleurDe(type);

  /// Normalise le type en une couleur connue de la table.
  static String _couleurDe(String? type) {
    final t = _norm(type);
    if (t.contains('fortifi') || t.contains('mute') || t.contains('vdn') || t.contains('porto') || t.contains('sherry')) {
      return 'fortified';
    }
    if (t.contains('moelleux') ||
        t.contains('liquoreux') ||
        t.contains('sweet') ||
        t.contains('dessert')) {
      return 'sweet';
    }
    if (t.contains('bulle') || t.contains('sparkl') || t.contains('effervesc')) {
      return 'sparkling';
    }
    if (t.contains('orange')) return 'orange';
    if (t.contains('ros')) return 'rose';
    if (t.contains('blanc') || t.contains('white')) return 'white';
    return 'red';
  }

}
