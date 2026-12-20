import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import 'atlas_projection.dart';

/// Les 5 niveaux de lecture de « Mon Atlas », du planisphère global au domaine individuel.
enum AtlasGranularite {
  continent,
  pays,
  region,
  appellation,
  domaine,
}

extension AtlasGranulariteX on AtlasGranularite {
  String get libelle => switch (this) {
        AtlasGranularite.continent => tr('Continent', 'Continent'),
        AtlasGranularite.pays => tr('Pays', 'Country'),
        AtlasGranularite.region => tr('Région', 'Region'),
        AtlasGranularite.appellation => tr('AOP', 'PDO'),
        AtlasGranularite.domaine => tr('Domaine', 'Estate'),
      };

  String get libelleLong => switch (this) {
        AtlasGranularite.continent => tr('Continents', 'Continents'),
        AtlasGranularite.pays => tr('Pays', 'Countries'),
        AtlasGranularite.region => tr('Régions viticoles', 'Wine regions'),
        AtlasGranularite.appellation => tr('Appellations', 'Appellations'),
        AtlasGranularite.domaine => tr('Domaines', 'Estates'),
      };

  AtlasGranularite? get suivant => switch (this) {
        AtlasGranularite.continent => AtlasGranularite.pays,
        AtlasGranularite.pays => AtlasGranularite.region,
        AtlasGranularite.region => AtlasGranularite.appellation,
        AtlasGranularite.appellation => AtlasGranularite.domaine,
        AtlasGranularite.domaine => null,
      };

  /// Facteur de zoom recommandé quand on descend sur ce niveau.
  double get zoomCible => switch (this) {
        AtlasGranularite.continent => 1.0,
        AtlasGranularite.pays => 2.5,
        AtlasGranularite.region => 5.5,
        AtlasGranularite.appellation => 10.5,
        AtlasGranularite.domaine => 18.0,
      };

  /// Choix automatique de granularité selon le niveau de zoom, avec hystérésis pour éviter
  /// tout clignotement aux frontières.
  static AtlasGranularite pourZoom(double zoom, {AtlasGranularite? precedent}) {
    const tPays = 0.92;
    const tRegion = 3.0;
    const tAop = 6.5;
    const tDomaine = 12.5;
    const h = 0.10; // ±10 % d'hystérésis

    if (precedent != null) {
      switch (precedent) {
        case AtlasGranularite.continent:
          if (zoom < tPays * (1 + h)) return AtlasGranularite.continent;
        case AtlasGranularite.pays:
          if (zoom >= tPays * (1 - h) && zoom < tRegion * (1 + h)) return AtlasGranularite.pays;
        case AtlasGranularite.region:
          if (zoom >= tRegion * (1 - h) && zoom < tAop * (1 + h)) return AtlasGranularite.region;
        case AtlasGranularite.appellation:
          if (zoom >= tAop * (1 - h) && zoom < tDomaine * (1 + h)) return AtlasGranularite.appellation;
        case AtlasGranularite.domaine:
          if (zoom >= tDomaine * (1 - h)) return AtlasGranularite.domaine;
      }
    }
    if (zoom < tPays) return AtlasGranularite.continent;
    if (zoom < tRegion) return AtlasGranularite.pays;
    if (zoom < tAop) return AtlasGranularite.region;
    if (zoom < tDomaine) return AtlasGranularite.appellation;
    return AtlasGranularite.domaine;
  }
}

/// Statut « gratté » d'un territoire sur le planisphère.
enum AtlasStatut {
  inexplore,
  enCave,
  goute,
  lesDeux,
}

extension AtlasStatutX on AtlasStatut {
  bool get estExplore => this != AtlasStatut.inexplore;

  /// Indique si ce statut satisfait un filtre de légende :
  /// - `enCave` inclut `enCave` et `lesDeux` (partout où l'on a des bouteilles en cave) ;
  /// - `goute` inclut `goute` et `lesDeux` (partout où l'on a déjà goûté) ;
  /// - `lesDeux` n'inclut que les terroirs ayant les deux.
  bool correspondAuFiltre(AtlasStatut? filtre) {
    if (!estExplore) return false;
    return switch (filtre) {
      null => true,
      AtlasStatut.enCave => this == AtlasStatut.enCave || this == AtlasStatut.lesDeux,
      AtlasStatut.goute => this == AtlasStatut.goute || this == AtlasStatut.lesDeux,
      AtlasStatut.lesDeux => this == AtlasStatut.lesDeux,
      AtlasStatut.inexplore => false,
    };
  }

  String get libelle => switch (this) {
        AtlasStatut.inexplore => tr('Non exploré', 'Unexplored'),
        AtlasStatut.enCave => tr('En cave', 'In cellar'),
        AtlasStatut.goute => tr('Goûté', 'Tasted'),
        AtlasStatut.lesDeux => tr('En cave & goûté', 'Cellar & tasted'),
      };

  String get libelleCourt => switch (this) {
        AtlasStatut.inexplore => tr('À découvrir', 'To discover'),
        AtlasStatut.enCave => tr('En cave', 'In cellar'),
        AtlasStatut.goute => tr('Goûté', 'Tasted'),
        AtlasStatut.lesDeux => tr('Les deux', 'Both'),
      };
}

/// Ambiance visuelle de l'atlas : suit le thème clair/sombre par défaut, ou se bascule en 1 tap.
enum AtlasAmbiance {
  auto,
  parchemin,
  ardoise,
}

/// Géométrie vectorielle d'un pays (Natural Earth 110m CC0), pré-projetée en Equal Earth.
class AtlasPaysGeom {
  final String code;
  final String continent;
  final String nomFr;
  final String nomEn;
  final double lon;
  final double lat;
  final Offset centre;
  final List<List<Offset>> anneaux;

  const AtlasPaysGeom({
    required this.code,
    required this.continent,
    required this.nomFr,
    required this.nomEn,
    required this.lon,
    required this.lat,
    required this.centre,
    required this.anneaux,
  });

  String get nomAffiche => tr(nomFr, nomEn);
}

/// Géométrie vectorielle d'une AOP européenne réelle (Candiago 2022 CC0), pré-projetée.
class AtlasAopGeom {
  final String id;
  final String nom;
  final String nomNorm;
  final String codePays;
  final double lon;
  final double lat;
  final Offset centre;
  final double minLon;
  final double minLat;
  final double maxLon;
  final double maxLat;
  final List<List<Offset>> anneaux;

  const AtlasAopGeom({
    required this.id,
    required this.nom,
    required this.nomNorm,
    required this.codePays,
    required this.lon,
    required this.lat,
    required this.centre,
    required this.minLon,
    required this.minLat,
    required this.maxLon,
    required this.maxLat,
    required this.anneaux,
  });
}

/// Une grande région viticole (vraie région du vin, jamais une région administrative).
class AtlasRegionDef {
  final String id;
  final String nomFr;
  final String nomEn;
  final String codePays;
  final String continent;
  final double lon;
  final double lat;
  final double rxLon;
  final double ryLat;
  final double angleDeg;
  final List<String> alias;

  const AtlasRegionDef({
    required this.id,
    required this.nomFr,
    required this.nomEn,
    required this.codePays,
    required this.continent,
    required this.lon,
    required this.lat,
    required this.rxLon,
    required this.ryLat,
    this.angleDeg = 0,
    required this.alias,
  });

  String get nomAffiche => tr(nomFr, nomEn);

  Offset get centre => AtlasProjection.project(lon, lat);

  /// Silhouette organique déterministe du vignoble en coordonnées Equal Earth normalisées.
  List<Offset> polygoneNormalise() {
    const n = 28;
    final rad = angleDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    final seed = id.hashCode & 0xFFFF;
    return [
      for (var i = 0; i < n; i++)
        () {
          final t = (i * 2.0 * math.pi) / n;
          final w = 1.0 + 0.13 * math.sin(3 * t + seed) + 0.07 * math.cos(5 * t - seed * 0.5);
          final lx = rxLon * w * math.cos(t);
          final ly = ryLat * w * math.sin(t);
          final rLon = lon + (lx * cosA - ly * sinA);
          final rLat = lat + (lx * sinA + ly * cosA);
          return AtlasProjection.project(rLon, rLat);
        }(),
    ];
  }
}

/// Référentiel des grandes régions viticoles mondiales (48 terroirs majeurs).
class AtlasRegions {
  AtlasRegions._();

  static const List<AtlasRegionDef> toutes = [
    // 🇫🇷 France (12)
    AtlasRegionDef(
      id: 'fr_bordeaux', nomFr: 'Bordeaux', nomEn: 'Bordeaux', codePays: 'FR', continent: 'europe',
      lon: -0.58, lat: 44.88, rxLon: 0.72, ryLat: 0.52, angleDeg: -22,
      alias: ['bordeaux', 'medoc', 'haut-medoc', 'pauillac', 'margaux', 'saint-julien', 'saint-estephe', 'saint-emilion', 'pomerol', 'graves', 'pessac-leognan', 'sauternes', 'barsac', 'fronsac', 'entre-deux-mers', 'blaye', 'cotes de bourg', 'moulis', 'listrac'],
    ),
    AtlasRegionDef(
      id: 'fr_bourgogne', nomFr: 'Bourgogne', nomEn: 'Burgundy', codePays: 'FR', continent: 'europe',
      lon: 4.82, lat: 47.08, rxLon: 0.42, ryLat: 0.78, angleDeg: 14,
      alias: ['bourgogne', 'burgundy', 'cote de nuits', 'cote de beaune', 'chablis', 'gevrey', 'vosne', 'chambolle', 'nuits-saint-georges', 'meursault', 'puligny', 'chassagne', 'pommard', 'volnay', 'beaune', 'macon', 'pouilly-fuisse', 'cote chalonnaise', 'mercurey', 'givry', 'rully', 'santenay', 'aloxe', 'corton'],
    ),
    AtlasRegionDef(
      id: 'fr_rhone', nomFr: 'Vallée du Rhône', nomEn: 'Rhône Valley', codePays: 'FR', continent: 'europe',
      lon: 4.82, lat: 44.52, rxLon: 0.45, ryLat: 0.85, angleDeg: 6,
      alias: ['rhone', 'vallee du rhone', 'cotes du rhone', 'cote-rotie', 'condrieu', 'saint-joseph', 'hermitage', 'crozes-hermitage', 'cornas', 'chateauneuf-du-pape', 'gigondas', 'vacqueyras', 'tavel', 'lirac', 'ventoux', 'luberon', 'costieres', 'cairanne', 'rasteau', 'beaumes-de-venise', 'vinsobres', 'saint-peray'],
    ),
    AtlasRegionDef(
      id: 'fr_champagne', nomFr: 'Champagne', nomEn: 'Champagne', codePays: 'FR', continent: 'europe',
      lon: 3.98, lat: 49.04, rxLon: 0.68, ryLat: 0.42, angleDeg: -10,
      alias: ['champagne', 'montagne de reims', 'cote des blancs', 'vallee de la marne', 'cote des bar'],
    ),
    AtlasRegionDef(
      id: 'fr_loire', nomFr: 'Val de Loire', nomEn: 'Loire Valley', codePays: 'FR', continent: 'europe',
      lon: 0.55, lat: 47.34, rxLon: 1.55, ryLat: 0.36, angleDeg: 4,
      alias: ['loire', 'val de loire', 'vallee de la loire', 'sancerre', 'pouilly-fume', 'chinon', 'bourgueil', 'saumur', 'vouvray', 'montlouis', 'muscadet', 'anjou', 'savennieres', 'coteaux du layon', 'touraine', 'menetou-salon', 'quincy', 'reuilly', 'jasnieres'],
    ),
    AtlasRegionDef(
      id: 'fr_alsace', nomFr: 'Alsace', nomEn: 'Alsace', codePays: 'FR', continent: 'europe',
      lon: 7.36, lat: 48.20, rxLon: 0.28, ryLat: 0.58, angleDeg: 10,
      alias: ['alsace', 'cremant d\'alsace', 'grand cru alsace'],
    ),
    AtlasRegionDef(
      id: 'fr_provence', nomFr: 'Provence', nomEn: 'Provence', codePays: 'FR', continent: 'europe',
      lon: 5.95, lat: 43.46, rxLon: 0.78, ryLat: 0.34, angleDeg: -6,
      alias: ['provence', 'cotes de provence', 'bandol', 'cassis', 'palette', 'bellet', 'coteaux d\'aix', 'coteaux varois', 'les baux'],
    ),
    AtlasRegionDef(
      id: 'fr_languedoc', nomFr: 'Languedoc-Roussillon', nomEn: 'Languedoc-Roussillon', codePays: 'FR', continent: 'europe',
      lon: 3.18, lat: 43.36, rxLon: 0.98, ryLat: 0.46, angleDeg: 22,
      alias: ['languedoc', 'roussillon', 'pic saint-loup', 'terrasses du larzac', 'minervois', 'corbieres', 'faugeres', 'saint-chinian', 'fitou', 'banyuls', 'collioure', 'maury', 'rivesaltes', 'limoux', 'pays d\'oc', 'picpoul', 'la clape', 'cabardes', 'malepere'],
    ),
    AtlasRegionDef(
      id: 'fr_sud_ouest', nomFr: 'Sud-Ouest', nomEn: 'South-West France', codePays: 'FR', continent: 'europe',
      lon: 0.45, lat: 43.92, rxLon: 1.05, ryLat: 0.54, angleDeg: 18,
      alias: ['sud-ouest', 'cahors', 'madiran', 'jurancon', 'iroul', 'bergerac', 'monbazillac', 'gaillac', 'fronton', 'gascogne', 'armagnac', 'marcillac', 'buzet', 'pacherenc'],
    ),
    AtlasRegionDef(
      id: 'fr_beaujolais', nomFr: 'Beaujolais', nomEn: 'Beaujolais', codePays: 'FR', continent: 'europe',
      lon: 4.65, lat: 46.12, rxLon: 0.28, ryLat: 0.28, angleDeg: 5,
      alias: ['beaujolais', 'morgon', 'fleurie', 'moulin-a-vent', 'brouilly', 'cote de brouilly', 'julienas', 'chenas', 'chiroubles', 'regnie', 'saint-amour'],
    ),
    AtlasRegionDef(
      id: 'fr_jura_savoie', nomFr: 'Jura & Savoie', nomEn: 'Jura & Savoy', codePays: 'FR', continent: 'europe',
      lon: 5.95, lat: 46.32, rxLon: 0.42, ryLat: 0.62, angleDeg: 16,
      alias: ['jura', 'savoie', 'savoy', 'arbois', 'chateau-chalon', 'l\'etoile', 'cotes du jura', 'apremont', 'chignin', 'mondeuse', 'bugey', 'seyssel'],
    ),
    AtlasRegionDef(
      id: 'fr_corse', nomFr: 'Corse', nomEn: 'Corsica', codePays: 'FR', continent: 'europe',
      lon: 9.10, lat: 42.15, rxLon: 0.34, ryLat: 0.56, angleDeg: 0,
      alias: ['corse', 'corsica', 'patrimonio', 'ajaccio', 'figari', 'calvi'],
    ),
    // 🇮🇹 Italie (8)
    AtlasRegionDef(
      id: 'it_piemont', nomFr: 'Piémont', nomEn: 'Piedmont', codePays: 'IT', continent: 'europe',
      lon: 8.02, lat: 44.78, rxLon: 0.62, ryLat: 0.50, angleDeg: -10,
      alias: ['piemont', 'piedmont', 'piemonte', 'barolo', 'barbaresco', 'barbera', 'langhe', 'roero', 'gattinara', 'ghemme', 'asti', 'gavi', 'dolcetto', 'alto piemonte'],
    ),
    AtlasRegionDef(
      id: 'it_toscane', nomFr: 'Toscane', nomEn: 'Tuscany', codePays: 'IT', continent: 'europe',
      lon: 11.28, lat: 43.36, rxLon: 0.72, ryLat: 0.62, angleDeg: -24,
      alias: ['toscane', 'tuscany', 'toscana', 'chianti', 'brunello', 'montalcino', 'bolgheri', 'vino nobile', 'montepulciano', 'maremma', 'morellino', 'vernaccia', 'carmignano', 'supertuscan'],
    ),
    AtlasRegionDef(
      id: 'it_venetie', nomFr: 'Vénétie & Trentin', nomEn: 'Veneto & Trentino', codePays: 'IT', continent: 'europe',
      lon: 11.55, lat: 45.78, rxLon: 0.85, ryLat: 0.52, angleDeg: 12,
      alias: ['venetie', 'veneto', 'valpolicella', 'amarone', 'soave', 'prosecco', 'bardolino', 'trentino', 'alto adige', 'sudtirol', 'franciacorta', 'lugana'],
    ),
    AtlasRegionDef(
      id: 'it_frioul', nomFr: 'Frioul', nomEn: 'Friuli', codePays: 'IT', continent: 'europe',
      lon: 13.38, lat: 46.02, rxLon: 0.45, ryLat: 0.34, angleDeg: 0,
      alias: ['frioul', 'friuli', 'collio', 'colli orientali', 'carso'],
    ),
    AtlasRegionDef(
      id: 'it_lombardie', nomFr: 'Lombardie', nomEn: 'Lombardy', codePays: 'IT', continent: 'europe',
      lon: 9.85, lat: 45.72, rxLon: 0.62, ryLat: 0.42, angleDeg: 10,
      alias: ['lombardie', 'lombardy', 'lombardia', 'valtellina', 'oltrepo'],
    ),
    AtlasRegionDef(
      id: 'it_campanie', nomFr: 'Campanie & Sud', nomEn: 'Campania & South', codePays: 'IT', continent: 'europe',
      lon: 14.95, lat: 40.98, rxLon: 0.72, ryLat: 0.52, angleDeg: -20,
      alias: ['campanie', 'campania', 'taurasi', 'fiano', 'greco di tufo', 'aglianico', 'vulture', 'basilicata', 'abruzzo', 'montepulciano d\'abruzzo', 'umbria', 'ombrie', 'sagrantino'],
    ),
    AtlasRegionDef(
      id: 'it_pouilles', nomFr: 'Pouilles', nomEn: 'Puglia', codePays: 'IT', continent: 'europe',
      lon: 17.15, lat: 40.78, rxLon: 0.75, ryLat: 0.44, angleDeg: -36,
      alias: ['pouilles', 'puglia', 'primitivo', 'manduria', 'salice salentino', 'negroamaro'],
    ),
    AtlasRegionDef(
      id: 'it_sicile', nomFr: 'Sicile & Sardaigne', nomEn: 'Sicily & Sardinia', codePays: 'IT', continent: 'europe',
      lon: 14.20, lat: 37.55, rxLon: 1.05, ryLat: 0.56, angleDeg: -8,
      alias: ['sicile', 'sicily', 'sicilia', 'etna', 'marsala', 'cerasuolo di vittoria', 'nero d\'avola', 'pantelleria', 'sardaigne', 'sardinia', 'sardegna', 'cannonau', 'vermentino di gallura'],
    ),
    // 🇪🇸 Espagne (6)
    AtlasRegionDef(
      id: 'es_rioja', nomFr: 'Rioja', nomEn: 'Rioja', codePays: 'ES', continent: 'europe',
      lon: -2.45, lat: 42.42, rxLon: 0.68, ryLat: 0.34, angleDeg: -16,
      alias: ['rioja', 'la rioja', 'navarre', 'navarra', 'txakoli', 'pays basque'],
    ),
    AtlasRegionDef(
      id: 'es_ribera', nomFr: 'Ribera del Duero & Castille', nomEn: 'Ribera del Duero & Castile', codePays: 'ES', continent: 'europe',
      lon: -4.15, lat: 41.62, rxLon: 1.15, ryLat: 0.48, angleDeg: 4,
      alias: ['ribera del duero', 'castille', 'castilla', 'toro', 'rueda', 'cigales', 'bierzo', 'arlanza'],
    ),
    AtlasRegionDef(
      id: 'es_catalogne', nomFr: 'Priorat & Catalogne', nomEn: 'Priorat & Catalonia', codePays: 'ES', continent: 'europe',
      lon: 1.18, lat: 41.36, rxLon: 0.78, ryLat: 0.52, angleDeg: 22,
      alias: ['priorat', 'priorato', 'catalogne', 'catalunya', 'catalonia', 'montsant', 'penedes', 'cava', 'emporda', 'costers del segre', 'terra alta'],
    ),
    AtlasRegionDef(
      id: 'es_galice', nomFr: 'Galice', nomEn: 'Galicia', codePays: 'ES', continent: 'europe',
      lon: -8.12, lat: 42.48, rxLon: 0.68, ryLat: 0.52, angleDeg: 0,
      alias: ['galice', 'galicia', 'rias baixas', 'ribeira sacra', 'valdeorras', 'ribeiro', 'monterrei'],
    ),
    AtlasRegionDef(
      id: 'es_andalousie', nomFr: 'Andalousie & Jerez', nomEn: 'Andalusia & Sherry', codePays: 'ES', continent: 'europe',
      lon: -5.58, lat: 36.82, rxLon: 1.15, ryLat: 0.48, angleDeg: 8,
      alias: ['andalousie', 'andalusia', 'andalucia', 'jerez', 'sherry', 'manzanilla', 'montilla', 'malaga'],
    ),
    AtlasRegionDef(
      id: 'es_levante', nomFr: 'Levante & Manche', nomEn: 'Levante & La Mancha', codePays: 'ES', continent: 'europe',
      lon: -1.65, lat: 38.82, rxLon: 1.15, ryLat: 0.62, angleDeg: 10,
      alias: ['jumilla', 'yecla', 'alicante', 'valencia', 'utiel-requena', 'la mancha', 'murcie', 'murcia', 'madrid', 'canaries', 'tenerife', 'lanzarote'],
    ),
    // 🇵🇹 Portugal (3)
    AtlasRegionDef(
      id: 'pt_douro', nomFr: 'Douro & Porto', nomEn: 'Douro & Port', codePays: 'PT', continent: 'europe',
      lon: -7.52, lat: 41.18, rxLon: 0.68, ryLat: 0.34, angleDeg: 6,
      alias: ['douro', 'porto', 'port wine', 'vinho verde', 'minho', 'dao', 'bairrada'],
    ),
    AtlasRegionDef(
      id: 'pt_alentejo', nomFr: 'Alentejo & Lisbonne', nomEn: 'Alentejo & Lisbon', codePays: 'PT', continent: 'europe',
      lon: -7.95, lat: 38.52, rxLon: 0.68, ryLat: 0.62, angleDeg: -10,
      alias: ['alentejo', 'alentejano', 'lisboa', 'setubal', 'tejo', 'algarve', 'madere', 'madeira'],
    ),
    // 🇩🇪 🇦🇹 🇨🇭 🇬🇷 🇭🇺 🇬🇪 Autres Europe (6)
    AtlasRegionDef(
      id: 'de_mosel_rhin', nomFr: 'Moselle & Rhin', nomEn: 'Mosel & Rhine', codePays: 'DE', continent: 'europe',
      lon: 7.62, lat: 49.76, rxLon: 0.85, ryLat: 0.68, angleDeg: 18,
      alias: ['mosel', 'moselle', 'rheingau', 'rheinhessen', 'pfalz', 'palatinat', 'nahe', 'baden', 'franken', 'ahr', 'wurttemberg'],
    ),
    AtlasRegionDef(
      id: 'at_wachau', nomFr: 'Wachau & Basse-Autriche', nomEn: 'Wachau & Lower Austria', codePays: 'AT', continent: 'europe',
      lon: 15.85, lat: 48.28, rxLon: 0.88, ryLat: 0.46, angleDeg: -8,
      alias: ['wachau', 'kamptal', 'kremstal', 'burgenland', 'styrie', 'steiermark', 'wien', 'niederosterreich'],
    ),
    AtlasRegionDef(
      id: 'ch_suisse', nomFr: 'Valais & Lavaux', nomEn: 'Valais & Lavaux', codePays: 'CH', continent: 'europe',
      lon: 7.42, lat: 46.32, rxLon: 0.82, ryLat: 0.34, angleDeg: 14,
      alias: ['valais', 'vaud', 'lavaux', 'geneve', 'neuchatel', 'tessin', 'ticino', 'grisons'],
    ),
    AtlasRegionDef(
      id: 'gr_grece', nomFr: 'Santorin & Grèce', nomEn: 'Santorini & Greece', codePays: 'GR', continent: 'europe',
      lon: 23.45, lat: 38.22, rxLon: 1.45, ryLat: 1.25, angleDeg: -15,
      alias: ['santorin', 'santorini', 'naoussa', 'nemea', 'crete', 'macedoine', 'peloponnese', 'assyrtiko'],
    ),
    AtlasRegionDef(
      id: 'hu_tokaj', nomFr: 'Tokaj & Hongrie', nomEn: 'Tokaj & Hungary', codePays: 'HU', continent: 'europe',
      lon: 20.65, lat: 47.82, rxLon: 1.05, ryLat: 0.56, angleDeg: 10,
      alias: ['tokaj', 'tokaji', 'villany', 'eger', 'balaton', 'somlo'],
    ),
    AtlasRegionDef(
      id: 'ge_kakhetie', nomFr: 'Kakhétie', nomEn: 'Kakheti', codePays: 'GE', continent: 'asie',
      lon: 45.65, lat: 41.78, rxLon: 0.95, ryLat: 0.45, angleDeg: -18,
      alias: ['kakhetie', 'kakheti', 'georgie', 'georgia', 'kartli', 'imereti'],
    ),
    // 🇺🇸 🇨🇦 Amérique du Nord (4)
    AtlasRegionDef(
      id: 'us_napa_sonoma', nomFr: 'Napa & Sonoma', nomEn: 'Napa & Sonoma', codePays: 'US', continent: 'amerique_nord',
      lon: -122.45, lat: 38.48, rxLon: 1.35, ryLat: 1.65, angleDeg: -26,
      alias: ['napa', 'sonoma', 'californie', 'california', 'paso robles', 'santa barbara', 'santa cruz', 'russian river', 'central coast', 'lodi', 'mendocino', 'anderson valley'],
    ),
    AtlasRegionDef(
      id: 'us_oregon_wa', nomFr: 'Oregon & Washington', nomEn: 'Oregon & Washington', codePays: 'US', continent: 'amerique_nord',
      lon: -121.65, lat: 45.62, rxLon: 1.85, ryLat: 1.45, angleDeg: 8,
      alias: ['oregon', 'willamette', 'washington', 'columbia valley', 'walla walla', 'yakima'],
    ),
    AtlasRegionDef(
      id: 'us_est', nomFr: 'Finger Lakes & Côte Est', nomEn: 'Finger Lakes & East Coast', codePays: 'US', continent: 'amerique_nord',
      lon: -76.85, lat: 42.48, rxLon: 1.85, ryLat: 1.25, angleDeg: 12,
      alias: ['finger lakes', 'new york', 'virginia', 'long island', 'texas'],
    ),
    AtlasRegionDef(
      id: 'ca_okanagan', nomFr: 'Okanagan & Niagara', nomEn: 'Okanagan & Niagara', codePays: 'CA', continent: 'amerique_nord',
      lon: -119.55, lat: 49.65, rxLon: 1.65, ryLat: 0.95, angleDeg: 0,
      alias: ['okanagan', 'niagara', 'ontario', 'british columbia', 'colombie-britannique', 'quebec'],
    ),
    // 🇦🇷 🇨🇱 🇺🇾 Amérique du Sud (3)
    AtlasRegionDef(
      id: 'ar_mendoza', nomFr: 'Mendoza & Andes', nomEn: 'Mendoza & Andes', codePays: 'AR', continent: 'amerique_sud',
      lon: -68.92, lat: -33.18, rxLon: 1.35, ryLat: 2.15, angleDeg: 4,
      alias: ['mendoza', 'valle de uco', 'uco valley', 'vallee d\'uco', 'lujan de cuyo', 'salta', 'cafayate', 'patagonie', 'patagonia', 'san juan', 'cuyo'],
    ),
    AtlasRegionDef(
      id: 'cl_vallee_centrale', nomFr: 'Vallée Centrale (Chili)', nomEn: 'Central Valley (Chile)', codePays: 'CL', continent: 'amerique_sud',
      lon: -71.05, lat: -34.28, rxLon: 0.95, ryLat: 2.25, angleDeg: 6,
      alias: ['maipo', 'colchagua', 'casablanca', 'aconcagua', 'maule', 'rapel', 'curico', 'vallee centrale', 'valle central', 'central valley', 'leyda', 'san antonio', 'bio bio'],
    ),
    AtlasRegionDef(
      id: 'uy_canelones', nomFr: 'Canelones (Uruguay)', nomEn: 'Canelones (Uruguay)', codePays: 'UY', continent: 'amerique_sud',
      lon: -55.95, lat: -34.55, rxLon: 1.05, ryLat: 0.72, angleDeg: 0,
      alias: ['canelones', 'maldonado', 'garzon', 'uruguay'],
    ),
    // 🇿🇦 🇲🇦 🇱🇧 Afrique & Moyen-Orient (3)
    AtlasRegionDef(
      id: 'za_cap', nomFr: 'Stellenbosch & Cap', nomEn: 'Stellenbosch & Cape', codePays: 'ZA', continent: 'afrique',
      lon: 18.98, lat: -33.82, rxLon: 1.35, ryLat: 0.95, angleDeg: -12,
      alias: ['stellenbosch', 'western cape', 'cape winelands', 'cap occidental', 'swartland', 'franschhoek', 'paarl', 'constantia', 'walker bay', 'hemel-en-aarde', 'elgin', 'coastal region'],
    ),
    AtlasRegionDef(
      id: 'ma_meknes', nomFr: 'Meknès & Atlas', nomEn: 'Meknes & Atlas', codePays: 'MA', continent: 'afrique',
      lon: -5.55, lat: 33.85, rxLon: 1.45, ryLat: 0.85, angleDeg: 18,
      alias: ['meknes', 'guerrouane', 'benslimane', 'zenata', 'essaouira', 'maroc', 'morocco'],
    ),
    AtlasRegionDef(
      id: 'lb_bekaa', nomFr: 'Vallée de la Bekaa', nomEn: 'Bekaa Valley', codePays: 'LB', continent: 'asie',
      lon: 35.95, lat: 33.85, rxLon: 0.55, ryLat: 0.65, angleDeg: 20,
      alias: ['bekaa', 'liban', 'lebanon', 'batroun', 'mount lebanon'],
    ),
    // 🇦🇺 🇳🇿 Océanie (4)
    AtlasRegionDef(
      id: 'au_south', nomFr: 'Barossa & Australie-Méridionale', nomEn: 'Barossa & South Australia', codePays: 'AU', continent: 'oceanie',
      lon: 138.85, lat: -34.82, rxLon: 1.85, ryLat: 1.55, angleDeg: -10,
      alias: ['barossa', 'south australia', 'mclaren vale', 'clare valley', 'coonawarra', 'adelaide hills', 'eden valley', 'yarra valley', 'victoria', 'mornington', 'tasmania', 'tasmanie'],
    ),
    AtlasRegionDef(
      id: 'au_hunter', nomFr: 'Hunter Valley & Est', nomEn: 'Hunter Valley & East', codePays: 'AU', continent: 'oceanie',
      lon: 151.15, lat: -32.78, rxLon: 1.45, ryLat: 1.25, angleDeg: 16,
      alias: ['hunter valley', 'new south wales', 'mudgee', 'orange'],
    ),
    AtlasRegionDef(
      id: 'au_margaret', nomFr: 'Margaret River', nomEn: 'Margaret River', codePays: 'AU', continent: 'oceanie',
      lon: 115.22, lat: -33.95, rxLon: 1.15, ryLat: 1.15, angleDeg: -8,
      alias: ['margaret river', 'western australia', 'great southern'],
    ),
    AtlasRegionDef(
      id: 'nz_marlborough', nomFr: 'Marlborough & Otago', nomEn: 'Marlborough & Otago', codePays: 'NZ', continent: 'oceanie',
      lon: 173.45, lat: -41.95, rxLon: 1.35, ryLat: 2.35, angleDeg: 28,
      alias: ['marlborough', 'central otago', 'hawke\'s bay', 'hawkes bay', 'martinborough', 'wairarapa', 'waipara', 'gisborne', 'auckland', 'waiheke'],
    ),
  ];

  static final Map<String, AtlasRegionDef> parId = {for (final r in toutes) r.id: r};

  static bool _contientMot(String texte, String terme) {
    if (texte == terme) return true;
    final idx = texte.indexOf(terme);
    if (idx < 0) return false;
    var pos = idx;
    while (pos >= 0) {
      final avantOk = pos == 0 || !_estAlnum(texte.codeUnitAt(pos - 1));
      final fin = pos + terme.length;
      final apresOk = fin == texte.length || !_estAlnum(texte.codeUnitAt(fin));
      if (avantOk && apresOk) return true;
      pos = texte.indexOf(terme, pos + 1);
    }
    return false;
  }

  static bool _estAlnum(int code) =>
      (code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122);

  /// Associe un vin (région, sous-région, appellation, pays) à sa région viticole canonique
  /// par correspondance de mot entier (privilégie le pays connu et l'alias le plus précis).
  static AtlasRegionDef? trouver({
    String? region,
    String? subRegion,
    String? appellation,
    String? codePays,
  }) {
    final textes = [appellation, subRegion, region]
        .whereType<String>()
        .map((s) => sansAccents(s).trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (textes.isEmpty) return null;

    AtlasRegionDef? chercherDans(Iterable<AtlasRegionDef> liste) {
      for (final txt in textes) {
        AtlasRegionDef? meilleur;
        var meilleurLen = 0;
        for (final r in liste) {
          for (final al in r.alias) {
            if (_contientMot(txt, al) && al.length > meilleurLen) {
              meilleur = r;
              meilleurLen = al.length;
            }
          }
        }
        if (meilleur != null) return meilleur;
      }
      return null;
    }

    if (codePays != null) {
      final dansPays = chercherDans(toutes.where((r) => r.codePays == codePays));
      if (dansPays != null) return dansPays;
      return chercherDans(toutes.where((r) => r.codePays != codePays));
    }
    return chercherDans(toutes);
  }
}

/// Résumé d'un vin ou d'une dégustation affiché dans le tiroir contextuel de l'atlas.
class AtlasVinApercu {
  final String nom;
  final String? producteur;
  final int? millesime;
  final int quantite;
  final double? note;
  final bool enCave;

  const AtlasVinApercu({
    required this.nom,
    this.producteur,
    this.millesime,
    this.quantite = 1,
    this.note,
    required this.enCave,
  });
}

/// Statistiques agrégées d'un territoire (continent, pays, région ou appellation).
class AtlasTerritoireStats {
  final String id;
  final AtlasGranularite niveau;
  final String nom;
  final String? sousTitre;
  final AtlasStatut statut;
  final int nbBouteillesCave;
  final int nbDegustations;
  final double? noteMoyenne;
  final int nbEnfants;
  final double lon;
  final double lat;
  final Offset centre;
  final List<AtlasVinApercu> vinsCave;
  final List<AtlasVinApercu> degustations;
  final List<String> nomsDomaines;

  const AtlasTerritoireStats({
    required this.id,
    required this.niveau,
    required this.nom,
    this.sousTitre,
    required this.statut,
    required this.nbBouteillesCave,
    required this.nbDegustations,
    this.noteMoyenne,
    this.nbEnfants = 0,
    required this.lon,
    required this.lat,
    required this.centre,
    this.vinsCave = const [],
    this.degustations = const [],
    this.nomsDomaines = const [],
  });
}

/// Un domaine viticole placé sur la carte au niveau « Domaine ».
class AtlasDomainePoint {
  final String id;
  final String nom;
  final String? appellation;
  final String? region;
  final String? codePays;
  final AtlasStatut statut;
  final int nbBouteillesCave;
  final int nbDegustations;
  final double? noteMoyenne;
  final double lon;
  final double lat;
  final Offset position;
  final List<int> millesimesCave;
  final List<AtlasVinApercu> vinsCave;
  final List<AtlasVinApercu> degustations;

  const AtlasDomainePoint({
    required this.id,
    required this.nom,
    this.appellation,
    this.region,
    this.codePays,
    required this.statut,
    required this.nbBouteillesCave,
    required this.nbDegustations,
    this.noteMoyenne,
    required this.lon,
    required this.lat,
    required this.position,
    this.millesimesCave = const [],
    this.vinsCave = const [],
    this.degustations = const [],
  });
}

/// État agrégé complet de « Mon Atlas » sur les 5 granularités.
class AtlasSnapshot {
  final Map<String, AtlasTerritoireStats> continents;
  final Map<String, AtlasTerritoireStats> pays;
  final Map<String, AtlasTerritoireStats> regions;
  final Map<String, AtlasTerritoireStats> appellations;
  final List<AtlasDomainePoint> domaines;

  /// Appellations hors Europe (sans polygone `EU_PDO.gpkg`) rendues en silhouette organique.
  final Map<String, List<Offset>> polygonesHorsEu;

  const AtlasSnapshot({
    required this.continents,
    required this.pays,
    required this.regions,
    required this.appellations,
    required this.domaines,
    this.polygonesHorsEu = const {},
  });

  int compter(AtlasGranularite niveau, {AtlasStatut? statut}) {
    if (niveau == AtlasGranularite.domaine) {
      if (statut == null) return domaines.length;
      return domaines.where((d) => d.statut.correspondAuFiltre(statut)).length;
    }
    final map = cartePour(niveau);
    if (statut == null) return map.values.where((v) => v.statut.estExplore).length;
    return map.values.where((v) => v.statut.correspondAuFiltre(statut)).length;
  }

  /// Centre normalisé du territoire exploré le plus riche à [niveau] (utile quand on verrouille
  /// un niveau fin depuis la vue monde afin d'y zoomer automatiquement).
  Offset? centrePrincipalPour(AtlasGranularite niveau, {AtlasStatut? filtreStatut}) {
    if (niveau == AtlasGranularite.domaine) {
      final elig = [
        for (final d in domaines)
          if (d.statut.correspondAuFiltre(filtreStatut)) d,
      ];
      if (elig.isEmpty) return null;
      elig.sort((a, b) => (b.nbBouteillesCave + b.nbDegustations).compareTo(a.nbBouteillesCave + a.nbDegustations));
      return elig.first.position;
    }
    final elig = [
      for (final v in cartePour(niveau).values)
        if (v.statut.correspondAuFiltre(filtreStatut)) v,
    ];
    if (elig.isEmpty) return null;
    elig.sort((a, b) => (b.nbBouteillesCave + b.nbDegustations).compareTo(a.nbBouteillesCave + a.nbDegustations));
    return elig.first.centre;
  }

  Map<String, AtlasTerritoireStats> cartePour(AtlasGranularite niveau) => switch (niveau) {
        AtlasGranularite.continent => continents,
        AtlasGranularite.pays => pays,
        AtlasGranularite.region => regions,
        AtlasGranularite.appellation => appellations,
        AtlasGranularite.domaine => const {},
      };
}

/// Résultat d'un regroupement visuel au niveau « Domaine » (un domaine isolé ou un cluster).
class AtlasDomaineCluster {
  final Offset centre;
  final List<AtlasDomainePoint> domaines;

  const AtlasDomaineCluster({required this.centre, required this.domaines});

  bool get estUnique => domaines.length == 1;

  AtlasStatut get statutDominant {
    var aCave = false;
    var aGoute = false;
    for (final d in domaines) {
      if (d.statut == AtlasStatut.lesDeux) return AtlasStatut.lesDeux;
      if (d.statut == AtlasStatut.enCave) aCave = true;
      if (d.statut == AtlasStatut.goute) aGoute = true;
    }
    if (aCave && aGoute) return AtlasStatut.lesDeux;
    if (aCave) return AtlasStatut.enCave;
    if (aGoute) return AtlasStatut.goute;
    return AtlasStatut.inexplore;
  }
}

/// Résultat d'un toucher sur la mappemonde.
sealed class AtlasSelection {
  const AtlasSelection();
}

class AtlasSelectionTerritoire extends AtlasSelection {
  final AtlasTerritoireStats stats;
  const AtlasSelectionTerritoire(this.stats);
}

class AtlasSelectionDomaine extends AtlasSelection {
  final AtlasDomainePoint domaine;
  const AtlasSelectionDomaine(this.domaine);
}

class AtlasSelectionCluster extends AtlasSelection {
  final AtlasDomaineCluster cluster;
  const AtlasSelectionCluster(this.cluster);
}

/// Résultat d'une recherche rapide dans « Mon Atlas » (tous niveaux confondus).
class AtlasRechercheResultat {
  final String id;
  final String nom;
  final String sousTitre;
  final AtlasGranularite niveau;
  final AtlasStatut statut;
  final Offset centre;
  final AtlasSelection selection;

  const AtlasRechercheResultat({
    required this.id,
    required this.nom,
    required this.sousTitre,
    required this.niveau,
    required this.statut,
    required this.centre,
    required this.selection,
  });
}
