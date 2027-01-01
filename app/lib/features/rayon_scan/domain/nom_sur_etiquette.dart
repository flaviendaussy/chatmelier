import 'dart:math' as math;

import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/vins_connus/vins_connus.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../data/ocr_ar_service.dart';
import 'identite_bouteille_ar.dart';

/// Rien ne les sépare ; un mot manque d'un côté ; ou deux mots se contredisent.
enum RapportDeNoms { semblables, incertains, differents }

/// Les mots d'un nom de vin, rangés par ce qu'ils valent.
///
/// Deux vins d'un même rayon partagent presque toujours une région, un cépage, un « Reserva ». Ces mots-là ne prouvent
/// rien, mais ils peuvent contredire. Ce qui prouve, c'est le nom du producteur ou de la cuvée.
class MotsDuVin {
  final Set<String> propres;
  final Set<String> communs;
  final Set<String> lieux;
  final Set<String> cepages;
  final Set<String> niveaux;
  final Set<String> couleurs;
  final Set<String> nombres;

  const MotsDuVin._(
      this.propres, this.communs, this.lieux, this.cepages, this.niveaux, this.couleurs, this.nombres);

  factory MotsDuVin(String normalise) {
    final propres = <String>{}, communs = <String>{}, lieux = <String>{}, cepages = <String>{};
    final niveaux = <String>{}, couleurs = <String>{}, nombres = <String>{};
    for (final m in _reunir(normalise.split(' '))) {
      if (m.isEmpty) continue;
      if (_canonsCepages.contains(m)) {
        cepages.add(m);
      } else if (_canonsNiveaux.contains(m)) {
        niveaux.add(m);
      } else if (_couleurs[m] case final c?) {
        couleurs.add(c);
      } else if (int.tryParse(m) case final n?) {
        if (n < 1950 || n > 2035) nombres.add(m);
      } else if (m.length < 3 || _vides.contains(m)) {
        continue;
      } else if (_motsCommuns.contains(m)) {
        communs.add(m);
      } else if (_lieux.contains(m)) {
        lieux.add(m);
      } else {
        propres.add(m);
      }
    }
    return MotsDuVin._(propres, communs, lieux, cepages, niveaux, couleurs, nombres);
  }

  /// Les lieux qui disent vraiment d'où vient le vin : ni « côtes », ni « saint ».
  Set<String> get lieuxPrecis => lieux.difference(_lieuxVagues);

  Set<String> get _versions => niveaux.intersection(_niveauxQuiSeparent);

  /// Deux étiquettes d'une même maison sont-elles le même vin ? « Campo Viejo Reserva » et « Campo Viejo Tempranillo »
  /// se ressemblent beaucoup, et sont toujours côte à côte.
  RapportDeNoms rapport(MotsDuVin b) {
    var doute = false;
    for (final (x, y) in [
      (cepages, b.cepages),
      (couleurs, b.couleurs),
      (_versions, b._versions),
      (lieuxPrecis, b.lieuxPrecis),
    ]) {
      if (x.length == y.length && x.containsAll(y)) continue;
      if (!x.containsAll(y) && !y.containsAll(x)) return RapportDeNoms.differents;
      doute = true;
    }
    return doute ? RapportDeNoms.incertains : RapportDeNoms.semblables;
  }

  /// Le même cépage, la même mention et les mêmes numéros, ni plus ni moins.
  bool memeCuvee(MotsDuVin b) {
    bool pareils(Set<String> x, Set<String> y) => x.length == y.length && x.containsAll(y);
    return pareils(cepages, b.cepages) && pareils(_versions, b._versions) && pareils(nombres, b.nombres);
  }

  /// Un nom propre en commun, à une lettre près. Deux Chablis premier cru de deux maisons sont deux vins, et
  /// « Bordeaux supérieur » tout court ne dit pas lequel c'est.
  bool memeMaison(MotsDuVin b) {
    if (propres.isEmpty || b.propres.isEmpty) return propres.isEmpty && b.propres.isEmpty;
    return propres.any((x) => b.propres.any((y) =>
        x == y || x.length >= 5 && y.length >= 5 && IdentiteBouteilleAr.distanceEditionAuPlus1(x, y)));
  }

  /// Le mot du vin qu'on a voulu écrire, à une lettre près : « Saavignon ». `null` pour un nom propre.
  static String? leMotConnu(String mot) {
    if (_vocabulaire.contains(mot)) return mot;
    if (mot.length < 6) return null;
    String? trouve;
    for (final v in _vocabulaire) {
      if (v.length < 6 || !IdentiteBouteilleAr.distanceEditionAuPlus1(v, mot)) continue;
      if (trouve != null) return null;
      trouve = v;
    }
    return trouve;
  }

  static final Set<String> _vocabulaire = {
    for (final p in _composes.keys) ...p.split(' ').where((m) => m.length >= 3),
    ..._canonsCepages, ..._canonsNiveaux, ..._couleurs.keys, ..._lieux, 'usa',
  };

  /// Un pays, « vin », « 75cl » : ce que dit toute étiquette.
  static bool neDitRien(String mot) => mot.length < 3 || _vides.contains(mot) || _couleurs.containsKey(mot);

  static final RegExp _horsMots = RegExp(r'[^a-z0-9]+');

  static String normaliser(String? s) =>
      s == null || s.isEmpty ? '' : sansAccents(s).toLowerCase().replaceAll(_horsMots, ' ').trim();

  /// Plusieurs mots, une seule chose : « Shiraz » et « Syrah », « Pinot Grigio » et « Pinot Gris ».
  static const Map<String, String> _composes = {
    'cabernet franc': 'cabernetfranc',
    'cabernet sauvignon': 'cabernetsauvignon',
    'cab sauv': 'cabernetsauvignon',
    'cabernet': 'cabernetsauvignon',
    'sauvignon gris': 'sauvignongris',
    'sauvignon blanc': 'sauvignonblanc',
    'sauvignon bl': 'sauvignonblanc',
    'sauvignon': 'sauvignonblanc',
    'pinot noir': 'pinotnoir',
    'pinot nero': 'pinotnoir',
    'spatburgunder': 'pinotnoir',
    'blauburgunder': 'pinotnoir',
    'pinot gris': 'pinotgris',
    'pinot grigio': 'pinotgris',
    'grauburgunder': 'pinotgris',
    'pinot blanc': 'pinotblanc',
    'pinot bianco': 'pinotblanc',
    'weissburgunder': 'pinotblanc',
    'chenin blanc': 'chenin',
    'chenin': 'chenin',
    'petit verdot': 'petitverdot',
    'petite sirah': 'petitesirah',
    'durif': 'petitesirah',
    'gruner veltliner': 'gruner',
    'gruner': 'gruner',
    'syrah': 'syrah',
    'shiraz': 'syrah',
    'grenache blanc': 'grenacheblanc',
    'garnacha blanca': 'grenacheblanc',
    'grenache noir': 'grenache',
    'grenache': 'grenache',
    'garnacha tinta': 'grenache',
    'garnacha': 'grenache',
    'cannonau': 'grenache',
    'mourvedre': 'mourvedre',
    'monastrell': 'mourvedre',
    'mataro': 'mourvedre',
    'tempranillo': 'tempranillo',
    'tinta roriz': 'tempranillo',
    'aragonez': 'tempranillo',
    'tinta de toro': 'tempranillo',
    'tinto fino': 'tempranillo',
    'zinfandel': 'primitivo',
    'primitivo': 'primitivo',
    'vermentino': 'vermentino',
    'rolle': 'vermentino',
    'nero d avola': 'nerodavola',
    'touriga nacional': 'touriga',
    'touriga franca': 'touriga',
    'touriga': 'touriga',
    'albarino': 'albarino',
    'alvarinho': 'albarino',
    'gewurztraminer': 'gewurztraminer',
    'gewurz': 'gewurztraminer',
    'moscato': 'muscat',
    'moscatel': 'muscat',
    'muscat': 'muscat',
    'cinsault': 'cinsault',
    'cinsaut': 'cinsault',
    'cote rotie': 'coterotie',
    'gran reserva': 'granreserva',
    'reserva': 'reserva',
    'riserva': 'reserva',
    'vieilles vignes': 'vieillesvignes',
    'vieille vigne': 'vieillesvignes',
    'old vines': 'vieillesvignes',
    'old vine': 'vieillesvignes',
    'vinas viejas': 'vieillesvignes',
    'vigne vecchie': 'vieillesvignes',
    'alte reben': 'vieillesvignes',
    'premier cru': 'premiercru',
    '1er cru': 'premiercru',
    '1 er cru': 'premiercru',
    'grand cru classe': 'cruclasse',
    'cru classe': 'cruclasse',
    'grand cru': 'grandcru',
    'blanc de blancs': 'blancdeblancs',
    'blanc de blanc': 'blancdeblancs',
    'blanc de noirs': 'blancdenoirs',
    'blanc de noir': 'blancdenoirs',
    'extra brut': 'extrabrut',
    'brut nature': 'brutnature',
    'zero dosage': 'brutnature',
    'non dose': 'brutnature',
    'demi sec': 'demisec',
    'vendanges tardives': 'vendangestardives',
    'vendange tardive': 'vendangestardives',
    'late harvest': 'vendangestardives',
  };

  static final Map<String, List<(List<String>, String)>> _composesParMot = () {
    final m = <String, List<(List<String>, String)>>{};
    _composes.forEach((phrase, canon) {
      final mots = phrase.split(' ');
      (m[mots.first] ??= []).add((mots, canon));
    });
    for (final l in m.values) {
      l.sort((a, b) => b.$1.length.compareTo(a.$1.length));
    }
    return m;
  }();

  static Iterable<String> _reunir(List<String> mots) sync* {
    for (var i = 0; i < mots.length;) {
      final trouve = (_composesParMot[mots[i]] ?? const []).where((c) {
        if (i + c.$1.length > mots.length) return false;
        for (var k = 1; k < c.$1.length; k++) {
          if (mots[i + k] != c.$1[k]) return false;
        }
        return true;
      }).firstOrNull;
      yield trouve?.$2 ?? mots[i];
      i += trouve?.$1.length ?? 1;
    }
  }

  static const Set<String> _canonsCepages = {
    'cabernetfranc', 'cabernetsauvignon', 'sauvignongris', 'sauvignonblanc', 'pinotnoir', 'pinotgris', 'pinotblanc',
    'chenin', 'petitverdot', 'petitesirah', 'gruner', 'syrah', 'grenacheblanc', 'grenache', 'mourvedre', 'tempranillo',
    'primitivo', 'vermentino', 'nerodavola', 'touriga', 'albarino', 'gewurztraminer', 'muscat', 'cinsault', 'merlot',
    'malbec', 'chardonnay', 'riesling', 'viognier', 'marsanne', 'roussanne', 'semillon', 'gamay', 'carmenere',
    'sangiovese', 'nebbiolo', 'barbera', 'dolcetto', 'corvina', 'negroamaro', 'aglianico', 'fiano', 'falanghina',
    'verdicchio', 'garganega', 'trebbiano', 'verdejo', 'viura', 'macabeo', 'godello', 'mencia', 'bobal', 'pinotage',
    'colombard', 'torrontes', 'tannat', 'aligote', 'savagnin', 'assyrtiko', 'xinomavro', 'agiorgitiko', 'furmint',
    'blaufrankisch', 'zweigelt', 'dornfelder', 'silvaner', 'bacchus', 'bonarda', 'graciano', 'verdelho', 'arinto',
    'loureiro', 'trousseau', 'poulsard', 'mondeuse', 'jacquere', 'picpoul', 'carignan', 'saperavi', 'pecorino',
  };

  static String nomDuCepage(String canon) =>
      const {
        'cabernetfranc': 'Cabernet Franc', 'cabernetsauvignon': 'Cabernet Sauvignon', 'sauvignongris': 'Sauvignon Gris',
        'sauvignonblanc': 'Sauvignon Blanc', 'pinotnoir': 'Pinot Noir', 'pinotgris': 'Pinot Gris',
        'pinotblanc': 'Pinot Blanc', 'chenin': 'Chenin Blanc', 'petitverdot': 'Petit Verdot',
        'petitesirah': 'Petite Sirah', 'gruner': 'Grüner Veltliner', 'grenacheblanc': 'Grenache Blanc',
        'mourvedre': 'Mourvèdre', 'nerodavola': "Nero d'Avola", 'albarino': 'Albariño', 'semillon': 'Sémillon',
        'carmenere': 'Carménère', 'aligote': 'Aligoté',
      }[canon] ??
      canon[0].toUpperCase() + canon.substring(1);

  static const Set<String> _blancs = {
    'sauvignongris', 'sauvignonblanc', 'pinotgris', 'pinotblanc', 'chenin', 'gruner', 'grenacheblanc', 'vermentino',
    'albarino', 'gewurztraminer', 'chardonnay', 'riesling', 'viognier', 'marsanne', 'roussanne', 'semillon', 'fiano',
    'falanghina', 'verdicchio', 'garganega', 'trebbiano', 'verdejo', 'viura', 'macabeo', 'godello', 'colombard',
    'torrontes', 'aligote', 'savagnin', 'assyrtiko', 'furmint', 'silvaner', 'bacchus', 'verdelho', 'arinto',
    'loureiro', 'jacquere', 'picpoul', 'pecorino',
  };

  /// La couleur que l'étiquette dit elle-même, par ses mots ou par son cépage.
  String? get couleur {
    if (couleurs.contains('rose')) return 'rose';
    if (niveaux.any(const {'brut', 'extrabrut', 'brutnature', 'blancdeblancs', 'blancdenoirs', 'prosecco', 'cava', 'cremant'}.contains) ||
        lieux.contains('champagne')) {
      return 'sparkling';
    }
    if (couleurs.length == 1) return couleurs.first;
    final blancs = cepages.where(_blancs.contains).length;
    if (cepages.isEmpty || cepages.contains('muscat')) return null;
    return blancs == cepages.length ? 'white' : blancs == 0 ? 'red' : null;
  }

  static const Map<String, String> _couleurs = {
    'rouge': 'red', 'red': 'red', 'tinto': 'red', 'rosso': 'red', 'rotwein': 'red',
    'blanc': 'white', 'white': 'white', 'bianco': 'white', 'blanco': 'white', 'branco': 'white', 'weiss': 'white',
    'rose': 'rose', 'rosado': 'rose', 'rosato': 'rose', 'blush': 'rose',
  };

  static const Set<String> _canonsNiveaux = {
    'granreserva', 'reserva', 'crianza', 'roble', 'joven', 'vieillesvignes', 'premiercru', 'cruclasse', 'grandcru',
    'blancdeblancs', 'blancdenoirs', 'extrabrut', 'brutnature', 'demisec', 'brut', 'vendangestardives', 'classico',
    'superiore', 'superieur', 'villages', 'ripasso', 'amarone', 'passito', 'recioto', 'kabinett', 'spatlese', 'auslese',
    'trocken', 'prosecco', 'cava', 'cremant', 'nouveau', 'primeur',
  };

  /// Des mentions qui font un autre vin du même producteur.
  static const Set<String> niveauxQuiDistinguent = {
    'granreserva', 'crianza', 'roble', 'joven', 'vieillesvignes', 'premiercru', 'blancdeblancs', 'blancdenoirs',
    'extrabrut', 'brutnature', 'demisec', 'vendangestardives', 'classico', 'villages', 'ripasso', 'amarone', 'passito',
    'recioto', 'kabinett', 'spatlese', 'auslese', 'trocken', 'prosecco', 'cava', 'cremant', 'nouveau', 'primeur',
  };

  static final Set<String> _niveauxQuiSeparent = {...niveauxQuiDistinguent, 'reserva'};

  static const Set<String> _vides = {
    // Articles et mots de liaison
    'les', 'des', 'une', 'aux', 'sur', 'sous', 'par', 'pour', 'sans', 'avec', 'dans', 'del', 'della', 'delle', 'dello',
    'degli', 'dei', 'dos', 'das', 'los', 'las', 'the', 'and', 'from', 'von', 'und', 'der', 'die', 'est', 'son', 'its',
    'our', 'this', 'that', 'with', 'for', 'qui', 'que',
    // Ce que dit toute étiquette
    'chateau', 'domaine', 'domaines', 'maison', 'vin', 'vins', 'wine', 'wines', 'vino', 'vinho', 'vinos', 'vinhos',
    'bodega', 'bodegas', 'vina', 'vinas', 'vineyard', 'vineyards', 'winery', 'wineries', 'cellar', 'cellars', 'estate',
    'estates', 'tenuta', 'azienda', 'agricola', 'fattoria', 'cantina', 'cantine', 'weingut', 'quinta', 'cave', 'caves',
    'vignoble', 'vignobles', 'vigneron', 'vignerons', 'recoltant', 'recoltants', 'viticulteur', 'viticulteurs',
    'negociant', 'eleveur', 'proprietaire', 'proprietaires', 'propriete', 'mis', 'mise', 'bouteille', 'bouteilles',
    'appellation', 'controlee', 'protegee', 'origine', 'denominacion', 'origen', 'denominazione', 'controllata',
    'garantita', 'calificada', 'indicazione', 'geografica', 'tipica', 'indication', 'geographique', 'aop', 'aoc', 'igp',
    'doc', 'docg', 'dop', 'igt', 'vdp', 'doca', 'ava', 'product', 'produit', 'produce', 'produced', 'producer',
    'producteur', 'producteurs', 'bottled', 'bottle', 'bottles', 'embotellado', 'imbottigliato', 'engarrafado', 'alc',
    'vol', 'alcohol', 'contains', 'contient', 'sulphites', 'sulfites', 'solfiti', 'sulfitos', 'since', 'depuis',
    'founded', 'fondee', 'fonde', 'established', 'estd', 'vintage', 'millesime', 'cuvee', 'famille', 'family', 'familia',
    'famiglia', 'fils', 'freres', 'pere', 'sons', 'brothers', 'dry', 'sec', 'secco', 'seco', 'imported', 'shipped',
    'importer', 'medium', 'bodied', 'fruity', 'crisp', 'smooth', 'fresh', 'rich', 'full', 'medal', 'award', 'awards',
    'winning', 'concours', 'medaille', 'suitable', 'vegan', 'vegans', 'vegetarians', 'organic', 'biologique', 'bio',
    'handcrafted', 'crafted', 'winemaker', 'winemakers',
    // Collerettes et bandeaux de prix : « SAVE 20% » n'est pas un nom
    'save', 'saver', 'savers', 'saving', 'savings', 'saven', 'sparks', 'clubcard', 'nectar', 'offer', 'offers', 'deal',
    'deals', 'price', 'prices', 'only', 'was', 'now', 'any', 'each', 'buy', 'mix', 'match', 'new', 'promo', 'promotion',
    'offre', 'offres', 'remise', 'lot', 'lots', 'prix', 'soit', 'economisez', 'achete', 'achetes', 'gratuit',
    'gratuite', 'carte', 'fidelite', 'ahorra', 'oferta', 'precio', 'sconto', 'offerta', 'prezzo', 'under', 'per',
    'litre', 'liter', 'litro', 'chf', 'eur', 'gbp',
    // Pays : ils ne séparent pas deux vins d'un rayon
    'france', 'french', 'francais', 'espagne', 'espana', 'spain', 'spanish', 'italie', 'italia', 'italy', 'italian',
    'portugal', 'portuguese', 'allemagne', 'germany', 'deutschland', 'chili', 'chile', 'chilean', 'argentine',
    'argentina', 'argentinian', 'australie', 'australia', 'australian', 'afrique', 'africa', 'african', 'zealand',
    'zelande', 'nouvelle', 'usa', 'pays', 'europe', 'monde', 'world',
  };

  /// Des mots que dix producteurs mettent sur leurs étiquettes : seuls, ils ne nomment personne.
  static const Set<String> _motsCommuns = {
    'prestige', 'tradition', 'traditionnel', 'heritage', 'signature', 'classic', 'classics', 'classique', 'reserve',
    'reserves', 'special', 'speciale', 'gold', 'silver', 'black', 'blue', 'label', 'collection', 'collections',
    'origines', 'terroir', 'terroirs', 'excellence', 'grande', 'grand', 'grands', 'gran', 'petit', 'petite', 'vieille',
    'old', 'vine', 'vines', 'private', 'bin', 'premier', 'premiere', 'barrel', 'fut', 'futs', 'chene', 'oak', 'oaked',
    'unoaked', 'aged', 'first', 'single', 'limited', 'limitee', 'edition', 'selection', 'selezione', 'seleccion',
    'finest', 'premium', 'extra', 'superior', 'best', 'taste', 'difference', 'clos', 'cru', 'crus', 'imperial', 'royal',
    'cuvees', 'parcelle', 'parcelles', 'noir', 'noirs', 'gris', 'blend', 'field', 'natural', 'nature', 'naturel',
    'quality', 'qualite', 'select', 'selected', 'fine', 'estate', 'small', 'batch', 'series', 'serie',
  };

  static const Set<String> _lieuxVagues = {
    'cote', 'cotes', 'coteaux', 'costieres', 'saint', 'sainte', 'san', 'santa', 'santo', 'mont', 'monts', 'monte',
    'mount', 'mountain', 'val', 'vall', 'valle', 'vallee', 'valley', 'valleys', 'haut', 'haute', 'hautes', 'hauts',
    'bas', 'basse', 'hill', 'hills', 'county', 'river', 'coast', 'coastal', 'central', 'centre', 'south', 'north',
    'east', 'west', 'nord', 'sud', 'est', 'ouest', 'bay', 'baie', 'lake', 'lac', 'cape', 'cap', 'ridge', 'creek', 'mer',
    'mers', 'entre', 'deux', 'region', 'province', 'terra', 'terre', 'terres', 'tierra', 'villages', 'castilla',
  };

  /// Les mots des appellations et des régions du monde, tirés des fiches de l'application.
  static final Set<String> _lieux = {
    for (final f in CarnetTerroirResolver.toutesFiches)
      for (final s in [f.nomOfficiel, f.region, ...f.alias]) ..._motsDeLieu(s),
    for (final a in VinsConnus.appellations)
      for (final s in [a.nom, ...a.alias]) ..._motsDeLieu(s),
  }..removeAll(_canonsCepages);

  static Iterable<String> _motsDeLieu(String s) sync* {
    for (final m in normaliser(s).split(' ')) {
      if (m.length >= 3 && !_vides.contains(m) && !_couleurs.containsKey(m) && !_motsCommuns.contains(m)) yield m;
    }
  }

  static bool estUnLieu(String mot) => _lieux.contains(mot);
}

/// Un vin d'une base, prêt à être cherché sur des étiquettes.
class VinAChercher {
  final String producteur;
  final String nom;
  final String couleur;
  final double? prix;

  final String _producteurNorm;
  final MotsDuVin _duProducteur;
  final MotsDuVin _duNom;

  /// Les mots du nom qui ne sont pas déjà dans le producteur.
  final Set<String> _cuvee;

  VinAChercher._(this.producteur, this.nom, this.couleur, this.prix, this._producteurNorm, this._duProducteur,
      this._duNom, this._cuvee);

  factory VinAChercher({required String nom, String? producteur, String? couleur, double? prix}) {
    final pn = MotsDuVin.normaliser(producteur), p = MotsDuVin(pn), n = MotsDuVin(MotsDuVin.normaliser(nom));
    return VinAChercher._(
      producteur ?? '',
      nom,
      (couleur ?? '').toLowerCase().trim(),
      prix,
      pn,
      p,
      n,
      n.propres.difference(p.propres).difference(p.lieux),
    );
  }

  /// Tout ce qui, dans le nom du producteur, doit se lire : un lieu ou un mot commun y est un nom.
  Set<String> get _motsDuProducteur =>
      {..._duProducteur.propres, ..._duProducteur.lieux, ..._duProducteur.communs, ..._duProducteur.nombres};

  /// Le producteur d'un seul tenant : « yellow tail » s'écrit souvent « yellowtail ».
  String get _producteurSerre => _producteurNorm.replaceAll(' ', '');

  /// Les mots par lesquels on le retrouve dans une base.
  Iterable<String> get motsCles =>
      {..._duProducteur.propres, ..._duProducteur.lieux, ..._duProducteur.communs, ..._cuvee, _producteurSerre};
}

/// Ce qui est écrit sur une étiquette, et la question qu'on lui pose : ce vin de la base, est-ce lui ?
///
/// Oui seulement si son nom y est vraiment écrit, et que rien ne le contredit. Dans le doute, non : montrer l'étiquette
/// à l'IA prend deux secondes, un faux nom fait rater un achat.
class NomSurEtiquette {
  final String texte;
  final MotsDuVin mots;

  /// Les noms écrits en grand : le vin qu'on propose doit les expliquer tous.
  final Set<String> grands;
  final double? prix;

  /// Un mot que la base connaît est lui-même, jamais une faute de lecture d'un autre (« Thevenot », « Thevenet »).
  final bool Function(String mot)? motConnu;

  final Set<String> _tous;
  final String _serre;

  NomSurEtiquette._(this.texte, this.mots, this.grands, this.prix, this.motConnu, this._tous)
      : _serre = texte.replaceAll(' ', '');

  factory NomSurEtiquette(
    String brut, {
    List<LigneOcrAr> lignes = const [],
    double? prix,
    bool Function(String mot)? motConnu,
  }) {
    final t = MotsDuVin.normaliser(brut), m = MotsDuVin(t);
    final max = lignes.isEmpty ? 0.0 : lignes.map((l) => l.hauteur).reduce(math.max);
    final grands = <String>{
      for (final l in lignes)
        if (l.hauteur >= 0.62 * max)
          for (final mot in MotsDuVin(MotsDuVin.normaliser(l.texte)).propres)
            if (mot.length >= 4) mot,
    };
    return NomSurEtiquette._(t, m, grands, prix, motConnu, {
      ...m.propres, ...m.communs, ...m.lieux, ...m.nombres, //
    });
  }

  String? get couleur => mots.couleur;

  /// Assez de mots pour nommer ce vin sans montrer l'image : un cépage ou une région seuls ne suffisent pas.
  bool get assezRiche {
    final p = mots.propres.where((m) => m.length >= 4).length;
    return p >= 2 || p == 1 && (mots.cepages.isNotEmpty || mots.lieuxPrecis.isNotEmpty);
  }

  bool _lu(String mot, {required bool tolerant}) {
    if (_tous.contains(mot)) return true;
    if (!tolerant || mot.length < 5) return false;
    return mots.propres.any((e) =>
        e.length >= 5 && !(motConnu?.call(e) ?? false) && IdentiteBouteilleAr.distanceEditionAuPlus1(e, mot));
  }

  /// La force de la preuve que [v] est le vin de cette étiquette ; `null` : rien ne le prouve, ou quelque chose le
  /// contredit.
  double? preuve(VinAChercher v) {
    // ── Le nom y est-il ? ──
    final p = v._motsDuProducteur;
    // Un nom d'un seul mot doit être écrit sans faute : à une lettre près, c'est le voisin.
    bool lusAssez(Set<String> ms, {required int total}) {
      final lus = ms.where((m) => _lu(m, tolerant: total >= 2)).length;
      return ms.length <= 2 ? lus == ms.length : lus * 3 >= ms.length * 2;
    }

    final phrase = v._producteurSerre;
    final phraseLue = phrase.length >= 8 && _serre.contains(phrase);
    final total = p.length + v._cuvee.length;
    // « Château Margaux » ne tient que par ses deux mots ensemble : « Margaux » seul est un village.
    final producteurLu =
        p.isNotEmpty && (phraseLue || v._duProducteur.propres.isNotEmpty && lusAssez(p, total: total));
    final cuveeLue = v._cuvee.isNotEmpty && lusAssez(v._cuvee, total: total);
    if (v._cuvee.isEmpty) {
      if (!producteurLu) return null;
    } else if (!cuveeLue || !producteurLu && v._cuvee.length < 2 && v._cuvee.first.length < 8) {
      return null;
    }
    if (!v._duNom.nombres.every(_tous.contains)) return null;
    // Un mot commun du nom (« Black Label », « Private Bin ») distingue deux vins de la même maison.
    if (!v._duNom.communs.difference(p).every((m) => _tous.contains(m) || m == 'noir' || m == 'gris')) return null;

    // ── Rien ne le contredit ? ──
    if (!_accordCepages(v._duNom, avecLieu: _partage(v._duNom.lieuxPrecis, mots.lieuxPrecis), cuveeLue: cuveeLue)) {
      return null;
    }
    if (!_accordNiveaux(v._duNom)) return null;
    final couleurDuVin = v._duNom.couleur ?? (v.couleur.isEmpty ? null : v.couleur);
    if (couleur != null && couleurDuVin != null && couleur != couleurDuVin) return null;
    // « Bandol Rosé » : le mot doit être sur l'étiquette, sinon c'est peut-être le rouge.
    if (v._duNom.couleurs.isNotEmpty && couleur == null) return null;
    final lieux = v._duNom.lieuxPrecis.difference(p);
    if (lieux.isNotEmpty) {
      final ici = mots.lieuxPrecis;
      if (ici.isEmpty ? !cuveeLue : !_partage(lieux, ici)) return null;
    }
    final attendus = {...p, ...v._duNom.propres, ...v._duNom.lieux, ...v._duNom.communs};
    for (final g in grands) {
      if (g == phrase) continue;
      if (!attendus.any((a) => a == g || a.length >= 5 && g.length >= 5 && IdentiteBouteilleAr.distanceEditionAuPlus1(a, g))) {
        return null;
      }
    }
    final a = prix, b = v.prix;
    if (a != null && b != null && b > 0 && (a / b > 4 || b / a > 4)) return null;

    var force = 0.0;
    for (final m in {...attendus, ...v._duNom.cepages}) {
      final vu = _tous.contains(m) || mots.cepages.contains(m);
      force += vu ? m.length + 2 : _lu(m, tolerant: true) ? m.length : -2;
    }
    return math.max(0.1, force);
  }

  /// Un vin sans maison, « Merlot USA » ou « Primitivo Puglia » : les grandes surfaces en vendent beaucoup. Tout son nom
  /// est écrit là, et rien d'écrit en grand ne lui échappe.
  bool nommeSansMaison(VinAChercher v) {
    final n = v._duNom;
    if (v._duProducteur.propres.isNotEmpty || n.cepages.isEmpty && n.propres.isEmpty && n.lieuxPrecis.length < 2) return false;
    final attendus = {...n.propres, ...n.lieux, ...n.communs, ...n.nombres};
    if (!attendus.every((m) => _lu(m, tolerant: true))) return false;
    if (n.cepages.length != mots.cepages.length || !n.cepages.containsAll(mots.cepages) || !_accordNiveaux(n)) return false;
    final c = n.couleur ?? (v.couleur.isEmpty ? null : v.couleur);
    if (couleur != null && c != null && couleur != c) return false;
    return grands.every((g) => attendus.any((a) =>
        a == g || a.length >= 5 && g.length >= 5 && IdentiteBouteilleAr.distanceEditionAuPlus1(a, g)));
  }

  /// L'IA a vu l'image, et lit parfois ce que le téléphone n'a pas su lire. Mais elle parle d'une autre bouteille si
  /// l'étiquette porte en grand deux noms que sa réponse ignore ; ou un seul, quand le cépage, la couleur ou la région
  /// ne sont pas les mêmes non plus.
  bool dement(VinAChercher v) {
    final longs = grands.where((g) => g.length >= 5).toList();
    if (longs.isEmpty) return false;
    final dits = {
      for (final m in [v._duProducteur, v._duNom]) ...{...m.propres, ...m.communs, ...m.lieux},
      v._producteurSerre,
    };
    bool proches(String a, String b) =>
        a == b || a.length >= 5 && b.length >= 5 && IdentiteBouteilleAr.distanceEditionAuPlus1(a, b);
    if (longs.any((g) => dits.any((d) => proches(d, g)))) return false;
    if (longs.length >= 2) return true;
    final nomsDits = {...v._duProducteur.propres, ...v._duNom.propres};
    return mots.propres.any((g) => g.length >= 5) &&
        !nomsDits.any((d) => _tous.any((m) => proches(d, m))) &&
        mots.rapport(MotsDuVin('${v._producteurNorm} ${MotsDuVin.normaliser(v.nom)}')) == RapportDeNoms.differents;
  }

  static bool _partage(Set<String> a, Set<String> b) => a.any(b.contains);

  bool _accordCepages(MotsDuVin ref, {required bool avecLieu, required bool cuveeLue}) {
    final a = ref.cepages, b = mots.cepages;
    if (a.isEmpty) return b.isEmpty || avecLieu || cuveeLue;
    // La même marque existe en cinq cépages : sans le sien sur l'étiquette, on ne sait pas lequel c'est.
    return a.length == b.length && a.containsAll(b);
  }

  bool _accordNiveaux(MotsDuVin ref) {
    final a = ref.niveaux.intersection(MotsDuVin.niveauxQuiDistinguent);
    final b = mots.niveaux.intersection(MotsDuVin.niveauxQuiDistinguent);
    if (a.length != b.length || !a.containsAll(b)) return false;
    // « Reserva » est une classe en Espagne, un simple mot de vente ailleurs.
    if (ref.niveaux.contains('reserva') && !mots.niveaux.contains('reserva')) return false;
    if (mots.niveaux.contains('reserva') && !ref.niveaux.contains('reserva')) {
      return !{...mots.lieux, ...ref.lieux}.any(_lieuxAReserva.contains);
    }
    return true;
  }

  static const Set<String> _lieuxAReserva = {
    'rioja', 'ribera', 'duero', 'navarra', 'penedes', 'valdepenas', 'carinena', 'somontano', 'toro', 'priorat', 'utiel',
    'chianti', 'brunello', 'montalcino', 'barolo', 'barbaresco', 'montepulciano', 'douro', 'dao', 'alentejo', 'bairrada',
  };
}

/// Les vins de la cave, du journal et de la mémoire collective, rangés par les mots de leur nom.
class IndexDesNoms<T> {
  final List<(VinAChercher, T)> _vins;
  final Map<String, List<int>> _parMot = {};
  final Map<int, List<String>> _motsParLongueur = {};

  IndexDesNoms(Iterable<(VinAChercher, T)> vins) : _vins = vins.toList() {
    for (var i = 0; i < _vins.length; i++) {
      for (final m in _vins[i].$1.motsCles) {
        final l = _parMot[m];
        if (l == null) {
          _parMot[m] = [i];
          (_motsParLongueur[m.length] ??= []).add(m);
        } else {
          l.add(i);
        }
      }
    }
  }

  bool connait(String mot) => _parMot.containsKey(mot);

  /// Le vin dont le nom est le mieux écrit sur l'étiquette. Deux vins différents aussi bien écrits l'un que l'autre :
  /// aucun des deux.
  ({T vin, double force})? chercher(NomSurEtiquette e) {
    final ids = <int>{};
    for (final m in {...e.mots.propres, ...e.mots.lieuxPrecis, ...e.mots.communs}) {
      final exact = _parMot[m];
      if (exact != null) {
        ids.addAll(exact);
      } else if (m.length >= 5) {
        for (var n = m.length - 1; n <= m.length + 1; n++) {
          for (final k in _motsParLongueur[n] ?? const <String>[]) {
            if (IdentiteBouteilleAr.distanceEditionAuPlus1(k, m)) ids.addAll(_parMot[k]!);
          }
        }
      }
    }
    int? best;
    var force = 0.0;
    var ambigu = false;
    for (final i in ids.toList()..sort()) {
      final f = e.preuve(_vins[i].$1);
      if (f == null || best != null && f < force) continue;
      if (best != null && f == force) {
        ambigu = ambigu || !_memeVin(_vins[best].$1, _vins[i].$1);
        continue;
      }
      best = i;
      force = f;
      ambigu = false;
    }
    return best == null || ambigu ? null : (vin: _vins[best].$2, force: force);
  }

  static bool _memeVin(VinAChercher a, VinAChercher b) =>
      MotsDuVin.normaliser('${a.producteur} ${a.nom}') == MotsDuVin.normaliser('${b.producteur} ${b.nom}') &&
      a.couleur == b.couleur;
}
