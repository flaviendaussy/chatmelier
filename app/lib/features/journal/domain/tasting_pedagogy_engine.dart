import '../../cellar/domain/wine.dart';
import 'tasting_questionnaire_result.dart';
import '../../cellar/domain/wine_world/wine_world.dart';
import '../../../shared/utils/langue.dart';
import 'tasting_pedagogy_en.dart';

enum FlavorOriginCategory { grape, oak, terroir, age }

class FlavorOriginCard {
  final String title;
  final String icon;
  final FlavorOriginCategory category;
  final String sensoryContribution;
  final String detailedWhy;
  final String? badgeText;

  const FlavorOriginCard({
    required this.title,
    required this.icon,
    required this.category,
    required this.sensoryContribution,
    required this.detailedWhy,
    this.badgeText,
  });
}

class NuanceItem {
  final String name;
  final String origin; // e.g. 'Cépage', 'Élevage barrique', 'Vieillissement', 'Terroir'
  final String explanation;

  const NuanceItem({
    required this.name,
    required this.origin,
    required this.explanation,
  });
}

class ScientificPillar {
  final String title;
  final String icon;
  final String chemicalKey;
  final String summary;
  final String detailedExplanation;

  const ScientificPillar({
    required this.title,
    required this.icon,
    required this.chemicalKey,
    required this.summary,
    required this.detailedExplanation,
  });
}

/// Le sort d'un arôme, une fois confronté à la signature du vin.
enum VerdictArome {
  /// Décelé, et attendu : bien vu.
  bienVu,

  /// Décelé, sans être ni typique ni contradictoire. Un nez n'est pas un QCM : sentir la
  /// réglisse sur un bandol n'est ni juste ni faux, et le sanctionner apprendrait à se
  /// taire plutôt qu'à sentir.
  plausible,

  /// Décelé alors que le vin va dans l'autre sens.
  aCote,

  /// Attendu, mais pas décelé. C'est la colonne qui fait progresser.
  manque,
}

/// Un arôme et ce qu'il dit de la dégustation.
class AromeCompare {
  final String id;
  final String libelle;
  final VerdictArome verdict;
  const AromeCompare({
    required this.id,
    required this.libelle,
    required this.verdict,
  });
}

/// Décomposition lisible du score d'acuité sensorielle (Nez /60 + Bouche /40 = /100),
/// pour que la personne sache toujours pourquoi elle obtient 85 % et non 100 % (Flavien, 13/12).
class DetailAcuite {
  final int scoreNez;
  final int maxNez;
  final int scoreBouche;
  final int maxBouche;
  final String resumeNez;
  final String resumeBouche;

  const DetailAcuite({
    required this.scoreNez,
    this.maxNez = 60,
    required this.scoreBouche,
    this.maxBouche = 40,
    required this.resumeNez,
    required this.resumeBouche,
  });
}

class TastingPedagogyReport {
  final Wine wine;
  final String? userAppearance;
  final List<String> userAromas;
  final String? userStructure;
  final int userCaudalies;
  final double userRating;

  final String archetypeAppearance;
  final List<String> archetypeAromas;
  final String archetypePalate;

  final List<String> matchingAromas;

  /// Ce qui a été décelé et ce qui a été manqué, arôme par arôme.
  ///
  /// L'écran montrait deux listes côte à côte — « ce que vous avez décelé » et « la
  /// signature du vin » — en laissant faire la comparaison de tête. Elle demande de
  /// croiser deux séries de pastilles dans deux vocabulaires différents, ce qui est
  /// précisément le travail que la machine sait faire.
  final List<AromeCompare> comparaisonAromes;
  final List<NuanceItem> hiddenNuancesToDiscover;
  final int acuityScore; // 0 - 100%
  final DetailAcuite? detailAcuite;
  final String sommelierPraise;
  final List<ScientificPillar> scientificPillars;
  final List<FlavorOriginCard> flavorOrigins;

  const TastingPedagogyReport({
    required this.wine,
    this.userAppearance,
    required this.userAromas,
    this.userStructure,
    required this.userCaudalies,
    required this.userRating,
    required this.archetypeAppearance,
    required this.archetypeAromas,
    required this.archetypePalate,
    required this.matchingAromas,
    this.comparaisonAromes = const [],
    required this.hiddenNuancesToDiscover,
    required this.acuityScore,
    this.detailAcuite,
    required this.sommelierPraise,
    required this.scientificPillars,
    this.flavorOrigins = const [],
  });
}

/// Le style d'un vin, déduit de ce qu'on sait de son origine.
///
/// **Pourquoi ce n'est pas qu'un détail de rangement.** La classification se faisait par
/// mots trouvés dans le nom : « bordeaux », « bandol », « cabernet »… Un Margaux nommé
/// « Margaux » n'en contient aucun — le moteur le rangeait donc parmi les rouges
/// délicats, lui prêtait des « esters du Pinot Noir » et des « terroirs calcaires de
/// Bourgogne », et attendait de lui des arômes de sous-bois et de végétal noble. Un
/// utilisateur l'a vu et l'a signalé.
///
/// La table des régions sait, elle, que Margaux est du Médoc, planté en Cabernet
/// Sauvignon et élevé dix-huit mois en barrique. Elle est déjà là, déjà testée : s'en
/// passer revenait à maintenir une seconde connaissance du vignoble, plus pauvre, dans un
/// fichier de pédagogie.
///
/// Les anciens mots-clés restent en première ligne : savoir plus ne doit jamais faire
/// perdre une réponse qu'on donnait déjà.
class StyleDuVin {
  final RegionVin? region;
  final Elevage? elevage;

  /// Rouge de structure : tanins denses, garde, boisé assumé.
  final bool rougePuissant;

  /// Blanc tendu : pas de bois, minéralité et acidité en avant.
  final bool blancTendu;

  const StyleDuVin({
    this.region,
    this.elevage,
    required this.rougePuissant,
    required this.blancTendu,
  });

  /// Cépages qui donnent de la structure. Leur seule présence dans l'encépagement d'une
  /// région suffit : un Saint-Émilion est un merlot de garde, pas un vin délicat.
  static const Set<String> cepagesDeStructure = {
    'cabernet sauvignon', 'merlot', 'petit verdot', 'carmenere', 'carménère',
    'mourvedre', 'mourvèdre', 'monastrell', 'syrah', 'shiraz', 'grenache', 'garnacha',
    'carignan', 'tannat', 'malbec', 'cot', 'côt', 'negrette', 'négrette',
    'fer servadou', 'nebbiolo', 'sangiovese', 'nielluccio', 'aglianico',
    'tempranillo', 'touriga nacional', 'petite sirah', 'zinfandel', 'primitivo',
    'mondeuse',
    // Volontairement ABSENTS : le cabernet franc et le pinot noir seuls. Un « cabernet »
    // générique rangeait le Chinon parmi les bordeaux — or la Loire en fait un vin de
    // soie. Le cabernet sauvignon, lui, est listé en toutes lettres plus haut : les
    // assemblages bordelais restent donc capturés par lui ou par le merlot.
  };

  /// Contenants qui n'apportent pas de bois. C'est le signal le plus sûr pour les blancs :
  /// un Chablis et un Meursault partagent le chardonnay et ne partagent rien d'autre.
  static const Set<ContenantElevage> sansBois = {
    ContenantElevage.inox,
    ContenantElevage.beton,
    ContenantElevage.amphore,
    ContenantElevage.oeuf,
  };

  static StyleDuVin depuis(Wine wine, String type, String nameLower) {
    final cepages = wine.grapes.map((g) => g.name).toList();
    final region = WineWorld.region(
      pays: wine.country,
      region: wine.region,
      appellation: wine.appellation,
      cepages: cepages,
    );
    final elevage = WineWorld.elevage(
      pays: wine.country,
      region: wine.region,
      appellation: wine.appellation,
      nom: wine.name,
      producteur: wine.producer,
      type: wine.type,
      cepages: cepages,
    );

    bool structurant(String c) {
      final n = c.toLowerCase();
      return cepagesDeStructure.any((x) => n.contains(x));
    }

    final motsRougePuissant = nameLower.contains('bordeaux') ||
        nameLower.contains('bandol') ||
        nameLower.contains('terrebrune') ||
        nameLower.contains('mourvèdre') ||
        nameLower.contains('mourvedre') ||
        nameLower.contains('cabernet') ||
        nameLower.contains('syrah') ||
        nameLower.contains('rioja') ||
        nameLower.contains('cahors') ||
        nameLower.contains('madiran');

    final motsBlancTendu = nameLower.contains('chablis') ||
        nameLower.contains('sancerre') ||
        nameLower.contains('sauvignon') ||
        nameLower.contains('riesling') ||
        nameLower.contains('albarino') ||
        nameLower.contains('muscadet');

    // Le cépage déclaré sur la bouteille prime sur celui de la région : un pinot noir
    // planté en Languedoc reste un pinot noir.
    final cepagesConnus = cepages.isNotEmpty ? cepages : (region?.cepages ?? const []);

    return StyleDuVin(
      region: region,
      elevage: elevage,
      rougePuissant: type.contains('red') &&
          (motsRougePuissant || cepagesConnus.any(structurant)),
      blancTendu: type.contains('white') &&
          (motsBlancTendu ||
              (elevage != null && sansBois.contains(elevage.contenant))),
    );
  }
}

class TastingPedagogyEngine {
  static TastingPedagogyReport analyze({
    required Wine wine,
    String? userAppearance,
    List<String> userAromas = const [],
    String? userStructure,
    int userCaudalies = 6,
    double userRating = 8.0,
    String? userComment,
    double? userAcidity,
    double? userTannins,
    double? userBody,
    double? userLength,
    Set<String>? perceivedAromaIds,
    List<String> customAromas = const [],
  }) {
    final nameLower = '${wine.name} ${wine.producer ?? ""} ${wine.region} ${wine.appellation ?? ""} ${wine.grapes.map((g) => g.name).join(" ")}'.toLowerCase();
    final type = wine.type.toLowerCase();
    final currentYear = DateTime.now().year;
    final age = wine.vintage != null ? (currentYear - wine.vintage!) : 4;
    final isOld = age >= 8;
    final style = StyleDuVin.depuis(wine, type, nameLower);

    String archetypeAppearance;
    String archetypePalate;
    final hiddenNuances = <NuanceItem>[];
    final pillars = <ScientificPillar>[];

    // Expected structural metrics for acuity calculation
    double expectedAcidity = 0.60;
    double? expectedTannins;
    double expectedBody = 0.60;
    double expectedLength = 0.65;
    Set<String> targetAromaIds = {};
    Set<String> discordantAromaIds = {};

    // ==========================================
    // 1. CHAMPAGNE & EFFERVESCENTS
    // ==========================================
    // Les types enregistrés sont anglais (« red », « dessert »…), mais d'anciennes fiches
    // disent encore « rouge » ou « blanc » : sans ces mots, elles tombaient dans la
    // branche rosé.
    final rouge = type.contains('red') || type.contains('rouge');
    final blanc = type.contains('white') || type.contains('blanc');
    final doux = ['dessert', 'sweet', 'liquoreux', 'moelleux', 'doux'].any(type.contains) ||
        ['sauternes', 'barsac', 'loupiac', 'layon', 'bonnezeaux', 'tokaj', 'vendanges tardives', 'grains nobles']
            .any(nameLower.contains);

    if (type.contains('spark') || nameLower.contains('champagne') || nameLower.contains('crémant') || nameLower.contains('cava')) {
      // La craie n'est qu'en Champagne ; la brioche vient d'un long repos sur lies en
      // bouteille, que le Prosecco (mousse prise en cuve) n'a pas.
      final champagne = nameLower.contains('champagne');
      final cuveClose = ['prosecco', 'lambrusco', 'asti', 'moscato'].any(nameLower.contains);
      archetypeAppearance = isOld ? 'Doré éclatant aux reflets ambrés' : 'Or pâle cristallin à cordon de bulles très fin';
      archetypePalate = champagne
          ? 'Attaque vive et crémeuse, effervescence soyeuse, finale saline et crayeuse d\'une grande persistance.'
          : cuveClose
              ? 'Attaque vive et fruitée, bulle légère, finale fraîche et désaltérante.'
              : 'Attaque vive et crémeuse, bulle fine, finale fraîche et persistante.';

      expectedAcidity = 0.82;
      expectedTannins = null;
      expectedBody = 0.50;
      expectedLength = 0.75;
      targetAromaIds = {'beurre', 'mineral', 'miel', 'agrumes', 'fruits_blancs', 'fruits_rouges'};
      discordantAromaIds = {'epices_vives', 'chocolat'};

      hiddenNuances.add(cuveClose
          ? const NuanceItem(
              name: 'Poire & Fleurs blanches',
              origin: 'Prise de mousse en cuve close',
              explanation: 'La mousse prise en cuve, sans long repos sur lies, garde au vin son fruit frais plutôt que des notes de brioche.',
            )
          : const NuanceItem(
              name: 'Brioche tiède & Pain grillé',
              origin: 'Autolyse des levures',
              explanation: 'Pendant le repos sur lies en bouteille, les levures mortes se décomposent et libèrent des mannoprotéines et des acides aminés.',
            ));
      if (champagne) {
        hiddenNuances.add(const NuanceItem(
          name: 'Touche iodée & Craie vive',
          origin: 'Sous-sol Crétacé',
          explanation: 'Les racines plongent dans le calcaire actif de la craie champenoise, apportant cette fraîcheur saline inimitable.',
        ));
      }

      if (cuveClose) {
        pillars.add(const ScientificPillar(
          title: 'La Prise de Mousse en Cuve Close',
          icon: '🍾',
          chemicalKey: 'Méthode Charmat • Esters de fermentation',
          summary: 'Pourquoi ce vin garde-t-il un fruit si frais ?',
          detailedExplanation: 'La seconde fermentation a lieu dans une cuve fermée, sous pression, en quelques semaines. Le vin passe peu de temps sur ses lies : il garde le fruit croquant du raisin plutôt que les notes de brioche des méthodes en bouteille.',
        ));
      } else {
      pillars.add(ScientificPillar(
        title: 'Prise de mousse & Autolyse des Levures',
        icon: '🍾',
        chemicalKey: 'Mannoprotéines • Acides aminés',
        summary: champagne ? 'Pourquoi le Champagne sent la brioche et le pain grillé ?' : 'Pourquoi un effervescent peut-il sentir la brioche ?',
        detailedExplanation: 'La seconde fermentation en bouteille emprisonne le gaz carbonique sous 5 à 6 bars de pression. Au fil des mois sur lies, les levures s\'autolysent et enrichissent le vin en acides aminés et en mannoprotéines : d\'où les notes briochées et une bulle plus fine.',
      ));
      }

      if (champagne) {
      pillars.add(const ScientificPillar(
        title: 'Terroir de Craie & Acidité Ciselée',
        icon: '🪨',
        chemicalKey: 'Acide Tartrique • Carbonate de Calcium (CaCO3)',
        summary: 'La sensation de pureté minérale et de fraîcheur tranchante.',
        detailedExplanation: 'Le sous-sol calcaire régule parfaitement l\'eau et la température des racines. Il préserve une acidité élevée qui permet aux meilleures cuvées de vieillir longtemps sans lourdeur.',
      ));
      }
    }

    // ==========================================
    // 1 bis. LIQUOREUX, MOELLEUX & VINS MUTÉS
    // ==========================================
    else if (doux || type.contains('fortified')) {
      final mute = type.contains('fortified');
      final flor = ['xérès', 'xeres', 'jerez', 'sherry', 'fino', 'manzanilla'].any(nameLower.contains);
      archetypeAppearance = mute
          ? 'Du grenat profond (Porto, Banyuls) à l\'ambre (tawny, rancio) selon le style'
          : (isOld ? 'Ambre doré aux reflets cuivrés' : 'Or intense et lumineux');
      archetypePalate = mute
          ? 'Attaque chaleureuse et riche, alcool fondu dans le fruit, finale longue.'
          : 'Attaque onctueuse et riche, sucre équilibré par une belle acidité, finale longue sur le miel et l\'abricot.';

      expectedAcidity = mute ? 0.45 : 0.62;
      expectedTannins = null;
      expectedBody = 0.85;
      expectedLength = 0.85;
      targetAromaIds = mute ? {'fruits_noirs', 'chocolat', 'epices_douces', 'miel'} : {'miel', 'fruits_blancs', 'agrumes', 'epices_douces', 'floral'};
      discordantAromaIds = mute ? {'agrumes', 'vegetal'} : {'fruits_noirs', 'chocolat', 'vegetal'};

      hiddenNuances.add(mute
          ? (flor
              ? const NuanceItem(
                  name: 'Noix & Amande',
                  origin: 'Voile de levures (flor)',
                  explanation: 'Sous un voile de levures, le vin s\'oxyde doucement et prend ses notes de noix et d\'amande.',
                )
              : const NuanceItem(
                  name: 'Pruneau & Cacao',
                  origin: 'Mutage',
                  explanation: 'L\'ajout d\'eau-de-vie arrête la fermentation : le vin garde une partie du sucre du raisin, d\'où sa rondeur et ses notes de fruits confits.',
                ))
          : const NuanceItem(
              name: 'Miel & Abricot confit',
              origin: 'Concentration du raisin',
              explanation: 'Pourriture noble ou passerillage : le raisin perd son eau sur pied, sucres et acides se concentrent, et naissent les notes de miel et d\'abricot confit.',
            ));

      pillars.add(ScientificPillar(
        title: mute ? 'Le Mutage & l\'Équilibre de l\'Alcool' : 'L\'Équilibre du Sucre et de l\'Acidité',
        icon: '🍯',
        chemicalKey: mute ? 'Éthanol • Sucres résiduels' : 'Glucose • Fructose • Acide tartrique',
        summary: mute ? 'Pourquoi ce vin est-il à la fois doux et chaleureux ?' : 'Pourquoi un grand liquoreux n\'est-il pas écœurant ?',
        detailedExplanation: mute
            ? 'On ajoute de l\'eau-de-vie au vin avant ou après la fermentation. Avant, elle l\'arrête et garde le sucre du raisin (Porto, Banyuls) ; après, le vin reste sec (Xérès). L\'alcool, plus élevé, se fond avec le temps.'
            : 'Un vin liquoreux peut contenir plus de 100 grammes de sucre par litre. Ce qui le rend digeste, c\'est son acidité : elle équilibre le sucre et étire la finale. C\'est aussi elle qui permet aux plus grands de vieillir des décennies.',
      ));
    }

    // ==========================================
    // 2. VINS ROUGES PUISSANTS & TANNIQUES (Bordeaux, Bandol, Rhône Sud, Cahors, Madiran, Rioja)
    // ==========================================
    else if (style.rougePuissant) {
      archetypeAppearance = isOld ? 'Grenat profond avec reflets tuilés / brique' : 'Pourpre sombre et profond, reflets violacés';
      archetypePalate = 'Attaque ample et charnue, tanins denses et structurés, finale puissante imprégnée d\'épices et de bois noble.';

      expectedAcidity = 0.52;
      expectedTannins = isOld ? 0.70 : 0.85;
      expectedBody = 0.80;
      expectedLength = isOld ? 0.80 : 0.75;
      targetAromaIds = {'fruits_noirs', 'epices_vives', 'boise', 'chocolat', 'fumee'};
      if (isOld) targetAromaIds.addAll({'mineral', 'fruits_rouges'});
      discordantAromaIds = {'agrumes', 'beurre', 'fruits_blancs'};

      final poivre = ['syrah', 'shiraz', 'mourv', 'grenache', 'rhône', 'rhone', 'bandol'].any(nameLower.contains);
      final sansBoisConnu = style.elevage != null && StyleDuVin.sansBois.contains(style.elevage!.contenant);
      hiddenNuances.add(poivre
          ? const NuanceItem(
              name: 'Poivre noir moulu & Garrigue',
              origin: 'Molécule Rotundone',
              explanation: 'Présente dans la peau des cépages Syrah et Mourvèdre, la rotundone est détectable dès 16 nanogrammes par litre !',
            )
          : nameLower.contains('cabernet')
              ? const NuanceItem(
                  name: 'Cassis & Cèdre',
                  origin: 'Cabernet Sauvignon',
                  explanation: 'Le cabernet sauvignon donne le cassis et, avec l\'âge, des notes de cèdre et de mine de crayon.',
                )
              : const NuanceItem(
                  name: 'Fruits noirs mûrs & Épices douces',
                  origin: 'Maturité du raisin',
                  explanation: 'Des raisins cueillis bien mûrs donnent ces arômes de fruits noirs ; le temps y ajoute des épices douces.',
                ));
      if (isOld) {
        hiddenNuances.add(const NuanceItem(
          name: 'Cuir noble & Sous-bois humide',
          origin: 'Évolution tertiaire',
          explanation: 'La lente micro-oxydation polymérise les tanins et libère des lactones et arômes de boîte à cigares.',
        ));
      } else if (!sansBoisConnu) {
        hiddenNuances.add(const NuanceItem(
          name: 'Vanille bourbon & Cacao grillé',
          origin: 'Élevage en fûts de chêne',
          explanation: 'La chauffe du bois de chêne libère de la vanilline et du gaïacol fumé au contact du vin.',
        ));
      } else {
        hiddenNuances.add(const NuanceItem(
          name: 'Fruit croquant & Violette',
          origin: 'Élevage sans bois',
          explanation: 'Sans bois, rien ne masque le fruit : il reste croquant, et la violette peut apparaître.',
        ));
      }

      pillars.add(ScientificPillar(
        title: 'L\'Extraction Polyphénolique & les Tanins',
        icon: '🍇',
        chemicalKey: poivre ? 'Anthocyanes • Proanthocyanidines • Rotundone' : 'Anthocyanes • Proanthocyanidines',
        summary: 'D\'où viennent la couleur sombre et la structure astringente ?',
        detailedExplanation: 'Durant la cuvaison (pigeages et remontages), l\'alcool extrait les anthocyanes (pigments rouges) et les tanins concentrés dans la peau et les pépins. Les tanins se lient aux protéines de votre salive, créant cette sensation tactile d\'assèchement noble qui s\'assouplit avec le temps.',
      ));

      if (!sansBoisConnu) {
      pillars.add(const ScientificPillar(
        title: 'L\'Élevage en Fût de Chêne & Chauffe Toastée',
        icon: '🪵',
        chemicalKey: 'Vanilline (C8H8O3) • Eugénol • Gaïacol',
        summary: 'L\'alchimie entre le bois de chêne et le vin.',
        detailedExplanation: 'Pour ces vins, le séjour en barrique dure souvent 12 à 24 mois et apporte une micro-oxygénation douce à travers les pores du bois. Le toastage de la barrique caramélise les sucres du chêne, infusant des molécules de vanilline (vanille), d\'eugénol (clou de girofle) et de gaïacol (notes de grillé, café, cacao).',
      ));
      }

      pillars.add(ScientificPillar(
        title: isOld ? 'La Polymérisation & les Arômes Tertiaires' : 'Le Potentiel de Garde & la Réduction d\'Astringence',
        icon: '⏳',
        chemicalKey: 'Polymérisation Anthocyane-Tanin • Éthers',
        summary: isOld ? 'Pourquoi le vin prend des notes de sous-bois et de cuir ?' : 'Pourquoi ce vin peut-il se bonifier en cave ?',
        detailedExplanation: 'Avec les années de garde en bouteille, les molécules de tanins et d\'anthocyanes s\'agrègent en longues chaînes (polymères). Ce processus adoucit l\'amertume et fait émerger les arômes tertiaires de sous-bois, truffe, cuir et tabac blond.',
      ));
    }

    // ==========================================
    // 3. VINS ROUGES ÉLÉGANTS & DÉLICATS (Bourgogne, Pinot Noir, Loire, Beaujolais, Etna)
    // ==========================================
    else if (rouge) {
      archetypeAppearance = isOld ? 'Rubis évolué avec disque tuilé translucide' : 'Rubis brillant et limpide, d\'intensité moyenne';
      archetypePalate = 'Attaque soyeuse et dentelée, tanins fins comme de la soie, équilibre frais et finale saline très aérienne.';

      expectedAcidity = 0.72;
      expectedTannins = 0.38;
      expectedBody = 0.48;
      expectedLength = 0.68;
      targetAromaIds = {'fruits_rouges', 'floral', 'vegetal', 'boise', 'epices_douces'};
      discordantAromaIds = {'agrumes', 'fruits_blancs'};

      hiddenNuances.add(const NuanceItem(
        name: 'Cerise griotte & Framboise sauvage',
        origin: 'Esters de fermentation',
        explanation: 'La fermentation douce à température contrôlée préserve les esters de fruits frais très volatils.',
      ));
      hiddenNuances.add(const NuanceItem(
        name: 'Pétale de rose fanée & Violette',
        origin: 'β-damascénone & Terpènes',
        explanation: 'Molécules florales typiques des rouges délicats, de la Bourgogne à la Loire.',
      ));

      pillars.add(const ScientificPillar(
        title: 'La Délicatesse du Cépage & Macération Douce',
        icon: '🍒',
        chemicalKey: 'β-Damascénone • Esters Éthyliques',
        summary: 'Pourquoi le Pinot Noir / Gamay est si soyeux et aérien ?',
        detailedExplanation: 'Ces cépages possèdent une peau fine pauvre en tanins agressifs mais gorgée de précurseurs d\'arômes floraux et fruités. Une macération en vendange entière ou pré-fermentaire à froid permet de capturer la pureté du fruit sans extraire d\'amertume végétale.',
      ));

      pillars.add(const ScientificPillar(
        title: 'Le Rôle du Terroir',
        icon: '⛰️',
        chemicalKey: 'Drainage Calcaire • Équilibre Acido-Basique',
        summary: 'La sensation de verticalité minérale en bouche.',
        detailedExplanation: 'Des sols pauvres (calcaire, granite, schiste) limitent la vigueur de la vigne. L\'apport régulier en minéraux soutient une acidité naturelle éclatante qui étire la finale en bouche sans sensation de lourdeur alcoolique.',
      ));
    }

    // ==========================================
    // 4. VINS BLANCS SECS & MINÉRAUX (Chablis, Sancerre, Riesling, Muscadet, Rías Baixas)
    // ==========================================
    else if (style.blancTendu) {
      archetypeAppearance = 'Or pâle aux reflets verts scintillants';
      archetypePalate = 'Attaque droite, ciselée et tranchante, tension saline magistrale, finale vibrante d\'agrumes et de pierre à fusil.';

      expectedAcidity = 0.85;
      expectedTannins = null;
      expectedBody = 0.45;
      expectedLength = 0.70;
      targetAromaIds = {'agrumes', 'mineral', 'floral', 'vegetal', 'fruits_blancs'};
      discordantAromaIds = {'fruits_noirs', 'chocolat', 'epices_vives'};

      // Les marnes kimméridgiennes sont à Chablis et à Sancerre, pas sous un Muscadet
      // (granit) ni un Riesling (schiste) ; le buis et le pamplemousse sont la signature
      // du Sauvignon.
      final sauvignon = ['sauvignon', 'sancerre', 'pouilly-fum', 'pouilly fum', 'quincy', 'reuilly', 'menetou'].any(nameLower.contains);
      final kimmeridgien = ['chablis', 'sancerre', 'pouilly-fum', 'pouilly fum'].any(nameLower.contains);
      hiddenNuances.add(kimmeridgien
          ? const NuanceItem(
              name: 'Pierre à fusil & Coquille d\'huître',
              origin: 'Kimméridgien / Terroir',
              explanation: 'Présence de fossiles marins (Exogyra virgula) dans les marnes qui renforcent l\'impression saline et iodée.',
            )
          : const NuanceItem(
              name: 'Pierre mouillée & Agrumes',
              origin: 'Climat frais',
              explanation: 'Un climat frais garde au raisin son acidité : de là viennent la tension et cette impression de pierre mouillée.',
            ));
      hiddenNuances.add(sauvignon
          ? const NuanceItem(
              name: 'Pamplemousse rose & Buis noble',
              origin: 'Thiols Variétaux',
              explanation: 'Molécules 3-mercaptohexanol (3-MH) libérées par l\'action des levures durant la fermentation.',
            )
          : nameLower.contains('riesling')
              ? const NuanceItem(
                  name: 'Citron vert & Pétrole',
                  origin: 'Riesling (TDN)',
                  explanation: 'Avec l\'âge, le Riesling développe le TDN, une molécule aux notes de pétrole typique du cépage.',
                )
              : const NuanceItem(
                  name: 'Agrumes & Fruits blancs',
                  origin: 'Fermentation au frais',
                  explanation: 'Une fermentation à basse température préserve les arômes délicats d\'agrumes et de fruits blancs.',
                ));

      if (!sauvignon) {
        pillars.add(const ScientificPillar(
          title: 'Les Précurseurs d\'Arômes',
          icon: '🍋',
          chemicalKey: 'Précurseurs glycosylés • Esters',
          summary: 'D\'où viennent les arômes de fruits d\'un vin blanc ?',
          detailedExplanation: 'Le raisin blanc contient des précurseurs d\'arômes, liés à des sucres ou à des acides aminés, qui ne sentent rien. La fermentation au frais les libère peu à peu : c\'est là que naissent les notes d\'agrumes et de fruits blancs.',
        ));
      } else {
      pillars.add(const ScientificPillar(
        title: 'Les Thiols Variétaux & Terpènes Vifs',
        icon: '🍋',
        chemicalKey: '3-Mercaptohexanol (3-MH) • Linalol',
        summary: 'Le secret des arômes explosifs d\'agrumes et de fruits exotiques.',
        detailedExplanation: 'Le raisin blanc contient des précurseurs aromatiques liés à des acides aminés (cystéine). Durant la vinification à basse température, l\'activité enzymatique des levures rompt ces liaisons, libérant les thiols volatils responsables des notes d\'agrumes et de zeste.',
      ));
      }

      pillars.add(const ScientificPillar(
        title: 'La Salinité & la Tension de l\'Acide Malique/Tartrique',
        icon: '⚡',
        chemicalKey: 'Acide Malique • Acide Tartrique (C4H6O6)',
        summary: 'Pourquoi le vin fait-il saliver avec une telle énergie ?',
        detailedExplanation: 'Dans les blancs septentrionaux, la fermentation malolactique est souvent évitée ou partielle pour préserver l\'acide malique vif. Cette acidité stimule directement les glandes salivaires et agit comme un exhausteur de goût naturel.',
      ));
    }

    // ==========================================
    // 5. VINS BLANCS GRAS & ÉLEVÉS SOUS BOIS (Bourgogne Blanc, Meursault, Rhône Blanc, Viognier)
    // ==========================================
    else if (blanc) {
      final sansBoisConnu = style.elevage != null && StyleDuVin.sansBois.contains(style.elevage!.contenant);
      archetypeAppearance = 'Or doré brillant et profond';
      archetypePalate = sansBoisConnu
          ? 'Attaque ample et onctueuse, matière riche tapissant le palais, finale ronde et fruitée.'
          : 'Attaque ample, grasse et onctueuse, matière riche tapissant le palais, rehaussée par un boisé fin et une finale vanillée.';

      expectedAcidity = 0.58;
      expectedTannins = null;
      expectedBody = 0.75;
      expectedLength = 0.75;
      targetAromaIds = {'beurre', 'boise', 'miel', 'agrumes', 'fruits_blancs', 'floral'};
      discordantAromaIds = {'fruits_noirs', 'chocolat'};

      hiddenNuances.add(NuanceItem(
        name: 'Beurre frais & Noisette grillée',
        origin: 'Fermentation Malolactique + Bâtonnage',
        explanation: sansBoisConnu
            ? 'Le remuage régulier des lies enrichit le vin en mannoprotéines onctueuses.'
            : 'Le remuage régulier des lies en fût de chêne enrichit le vin en lipides et mannoprotéines onctueuses.',
      ));

      pillars.add(const ScientificPillar(
        title: 'La Fermentation Malolactique & le Diacétyle',
        icon: '🧈',
        chemicalKey: 'Oenococcus oeni • Diacétyle (C4H6O2)',
        summary: 'Comment un vin blanc devient-il beurré et velouté ?',
        detailedExplanation: 'Les bactéries lactiques transforment l\'acide malique pointu en acide lactique doux et crémeux. Ce métabolisme produit du diacétyle, le composé aromatique qui donne au beurre frais et à la brioche leur parfum gourmand.',
      ));

      pillars.add(const ScientificPillar(
        title: 'L\'Élevage sur Lies Fines & le Bâtonnage',
        icon: '🪵',
        chemicalKey: 'Mannoprotéines • Lactones de Chêne',
        summary: 'D\'où vient cette sensation de gras enveloppant ?',
        detailedExplanation: 'Les lies fines sont remises en suspension périodiquement à l\'aide d\'une baguette de bois (bâtonnage). En se dégradant, les enveloppes des levures libèrent des macromolécules qui enrobent l\'acidité et protègent naturellement le vin de l\'oxydation.',
      ));
    }

    // ==========================================
    // 6. VINS ROSÉS GASTRONOMIQUES
    // ==========================================
    else if (type.contains('ros')) {
      archetypeAppearance = 'Robe rose saumonée, limpide et brillante';
      archetypePalate = 'Bouche croquante et rafraîchissante, équilibre entre fruit acidulé et fine trame saline en finale.';

      expectedAcidity = 0.65;
      expectedTannins = null;
      expectedBody = 0.42;
      expectedLength = 0.55;
      targetAromaIds = {'fruits_rouges', 'agrumes', 'floral', 'epices_douces'};
      discordantAromaIds = {'chocolat', 'boise'};

      hiddenNuances.add(const NuanceItem(
        name: 'Groseille & Zeste de pamplemousse',
        origin: 'Pressurage direct doux',
        explanation: 'Une extraction très courte limite le contact entre le jus et les peaux pour garder uniquement les arômes délicats.',
      ));

      pillars.add(const ScientificPillar(
        title: 'Le Pressurage Pneumatique & la Maîtrise des Températures',
        icon: '🌸',
        chemicalKey: 'Anthocyanes libres • Esters de Fermentation',
        summary: 'Pourquoi le rosé est-il pâle et si expressif ?',
        detailedExplanation: 'Les raisins sont pressés délicatement à froid sous atmosphère inerte pour éviter tout brunissement oxydatif. Seules les premières gouttes de jus claires sont conservées pour fermenter à 14-16°C.',
      ));
    }

    // Un type inconnu (vin orange, fiche incomplète) : une grille de lecture, rien de plus.
    else {
      archetypeAppearance = 'Robe à observer : couleur, intensité, reflets';
      archetypePalate = 'Équilibre entre acidité, sucrosité, tanins et alcool, puis longueur en bouche.';
    }

    // =========================================================================
    // ORIGINE DES GOÛTS : CÉPAGE PAR CÉPAGE, TONNEAU & TERROIR
    // =========================================================================
    final flavorOrigins = _buildFlavorOrigins(wine, type, isOld, nameLower, style);

    // La signature attendue, dite dans le VOCABULAIRE DU QUESTIONNAIRE.
    //
    // Elle était écrite à la main, branche par branche, dans des mots que l'app ne
    // propose nulle part : « Sous-bois / Humus », « Végétal noble », « Cacao /
    // Torréfaction ». Un utilisateur l'a relevé — « ces choix n'étaient pas là pendant la
    // dégustation, si ? ». Non : comparer ce qu'il a coché à une liste où il n'aurait
    // jamais pu cocher rendait la comparaison à la fois injuste et incompréhensible.
    //
    // Les identifiants de cible, eux, existaient déjà et servaient au score d'acuité. La
    // liste affichée en dérive désormais : une seule source, et chaque arôme attendu est
    // une pastille que la personne aurait pu choisir.
    final archetypeAromas = libellesDesAromes(targetAromaIds);

    // La comparaison, faite ici plutôt que laissée à l'œil.
    final comparaison = _comparerAromes(
      percus: perceivedAromaIds ?? const {},
      cibles: targetAromaIds,
      discordants: discordantAromaIds,
    );

    // =========================================================================
    // CALCUL DE CONCORDANCE SENSORIELLE (NEZ /60 + BOUCHE /40 = /100 EXPLIQUÉ)
    // =========================================================================
    // Avant le 14/12, un bloc « détails » retirait silencieusement jusqu'à 10 pts sur des champs
    // jamais demandés par le questionnaire (robe, caudalies) ou sur la note de plaisir, et rien
    // n'expliquait les points perdus en bouche : un 5/5 aux arômes affichait 85 % sans explication.
    final allUserAromas = [...userAromas, ...customAromas];
    final userAromasLower = allUserAromas.map((a) => a.toLowerCase()).toList();
    final matchingAromas = <String>[];

    for (final arch in archetypeAromas) {
      final keyword = arch.split(' ').last.toLowerCase();
      if (userAromasLower.any((u) => u.contains(keyword) || keyword.contains(u.replaceAll(RegExp(r'[^\w\s]'), '').trim()))) {
        matchingAromas.add(arch);
      }
    }

    // 1. Score Nez / Arômes (sur 60 pts)
    final ciblesCount = targetAromaIds.length;
    final notesLower = (wine.tastingNotes ?? '').toLowerCase();
    final customMatches = customAromas.where((c) {
      final cl = c.toLowerCase().trim();
      if (cl.isEmpty) return false;
      return targetAromaIds.any((t) => cl.contains(t)) ||
          archetypeAromas.any((a) => a.toLowerCase().contains(cl)) ||
          notesLower.contains(cl);
    }).length;

    int matchesCount = 0;
    int discordantCount = 0;
    final bool hasPerceivedIds = perceivedAromaIds != null && perceivedAromaIds.isNotEmpty;
    if (hasPerceivedIds) {
      matchesCount = perceivedAromaIds.where((id) => targetAromaIds.contains(id)).length;
      discordantCount = perceivedAromaIds.where((id) => discordantAromaIds.contains(id)).length;
    } else {
      matchesCount = matchingAromas.length;
    }

    int aromaScore;
    String resumeNez;
    if (ciblesCount == 0) {
      aromaScore = allUserAromas.isNotEmpty ? 50 : 40;
      resumeNez = tr('Profil aromatique libre sur ce type de vin', 'Open aromatic profile for this wine style');
    } else if (!hasPerceivedIds && allUserAromas.isEmpty) {
      aromaScore = 30;
      resumeNez = tr('Arômes non renseignés', 'Aromas not filled in');
    } else {
      // Progression œnologique : sur un profil de 5-6 marqueurs possibles, en déceler 4 (ou tous s'il y en a moins)
      // sans fausse note vaut déjà 60/60 au nez (un Blanc de Blancs n'a pas à sentir les fruits rouges).
      final objectif = ciblesCount < 4 ? ciblesCount : 4;
      final int baseMatch;
      if (matchesCount >= objectif && discordantCount == 0) {
        baseMatch = 60;
      } else if (matchesCount == 0 && customMatches == 0) {
        baseMatch = 24;
      } else {
        baseMatch = switch (matchesCount) {
          0 => 26,
          1 => 40,
          2 => 50,
          3 => 56,
          _ => 60,
        };
      }
      final customBonus = customMatches * 4;
      final discordantPenalty = discordantCount * 8;
      aromaScore = (baseMatch + customBonus - discordantPenalty).clamp(10, 60);

      if (aromaScore >= 60 && discordantCount == 0) {
        resumeNez = tr(
          '{n} marqueurs typiques décelés — sans faute au nez',
          '{n} signature markers spotted — spot-on nose',
          {'n': matchesCount},
        );
      } else if (discordantCount > 0) {
        resumeNez = tr(
          '{n}/{t} typiques · {d} à côté du style',
          '{n}/{t} typical · {d} off-style',
          {'n': matchesCount, 't': ciblesCount, 'd': discordantCount},
        );
      } else if (matchesCount > 0) {
        resumeNez = tr(
          '{n}/{t} marqueurs typiques décelés',
          '{n}/{t} signature markers spotted',
          {'n': matchesCount, 't': ciblesCount},
        );
      } else if (customMatches > 0) {
        resumeNez = tr(
          'Nuances personnelles cohérentes avec le vin',
          'Personal notes aligned with the wine',
        );
      } else {
        resumeNez = tr(
          'Aucun marqueur clé du style coché ({t} attendus)',
          'No key style markers selected ({t} expected)',
          {'t': ciblesCount},
        );
      }
    }

    // 2. Score Bouche / Structure (sur 40 pts)
    int palateScore = 30;
    String resumeBouche;
    if (userAcidity != null && userBody != null) {
      // Tolérance humaine de 0.08 sur les curseurs : personne ne règle un curseur à 0.58 près.
      double erreurUtile(double userVal, double expectedVal) {
        final d = (userVal - expectedVal).abs() - 0.08;
        return d > 0 ? d : 0.0;
      }

      final erreurs = <double>[
        erreurUtile(userAcidity, expectedAcidity),
        erreurUtile(userBody, expectedBody),
        if (userLength != null) erreurUtile(userLength, expectedLength),
        if (expectedTannins != null && userTannins != null) erreurUtile(userTannins, expectedTannins),
      ];
      final avgError = erreurs.reduce((a, b) => a + b) / erreurs.length;
      palateScore = (40 * (1.0 - (avgError * 1.45))).round().clamp(8, 40);

      // Écarts lisibles axe par axe (classés du plus grand au plus petit) dès qu'un axe s'écarte d'au moins 0.16.
      final ecarts = <(double, String)>[];
      void noterEcart(double userVal, double expectedVal, String plusHaut, String plusBas) {
        final diff = userVal - expectedVal;
        if (diff.abs() >= 0.16) {
          ecarts.add((diff.abs(), diff > 0 ? plusHaut : plusBas));
        }
      }

      noterEcart(
        userAcidity,
        expectedAcidity,
        tr('acidité perçue plus vive', 'acidity felt brighter'),
        tr('acidité perçue plus douce', 'acidity felt softer'),
      );
      if (expectedTannins != null && userTannins != null) {
        noterEcart(
          userTannins,
          expectedTannins,
          tr('tanins perçus plus fermes', 'tannins felt firmer'),
          tr('tanins perçus plus souples', 'tannins felt softer'),
        );
      }
      noterEcart(
        userBody,
        expectedBody,
        tr('corps perçu plus ample', 'body felt fuller'),
        tr('corps perçu plus léger', 'body felt lighter'),
      );
      if (userLength != null) {
        noterEcart(
          userLength,
          expectedLength,
          tr('finale jugée plus longue', 'finish felt longer'),
          tr('finale jugée plus courte', 'finish felt shorter'),
        );
      }
      ecarts.sort((a, b) => b.$1.compareTo(a.$1));

      if (palateScore >= 40) {
        resumeBouche = tr('Structure en plein dans le style du vin', 'Structure right on the wine\'s style');
      } else if (ecarts.isEmpty) {
        resumeBouche = tr('Très proche du profil de bouche typique', 'Very close to the typical palate profile');
      } else {
        final topEcarts = ecarts.take(2).map((e) => e.$2).join(', ');
        resumeBouche = tr(
          'Écart vs profil typique : {ecarts}',
          'Gap vs typical profile: {ecarts}',
          {'ecarts': topEcarts},
        );
      }
    } else if (userStructure != null && userStructure.isNotEmpty) {
      // Legacy text evaluation
      final s = userStructure.toLowerCase();
      final coherent = s.contains('tanin') ||
          s.contains('vivac') ||
          s.contains('frais') ||
          s.contains('équilibr') ||
          s.contains('equilibr');
      palateScore = coherent ? 35 : 24;
      resumeBouche = coherent
          ? tr('Structure cohérente avec le style', 'Structure matches the wine\'s style')
          : tr('Structure perçue différente du profil typique', 'Perceived structure differs from typical profile');
    } else {
      palateScore = 30;
      resumeBouche = tr('Structure en bouche non renseignée', 'Palate structure not filled in');
    }

    final finalAcuity = (aromaScore + palateScore).clamp(35, 100);
    final detailAcuite = DetailAcuite(
      scoreNez: aromaScore,
      scoreBouche: palateScore,
      resumeNez: resumeNez,
      resumeBouche: resumeBouche,
    );

    String praise;
    if (finalAcuity >= 90) {
      praise = 'Nez d\'Or & Dégustateur Averti 🏆 Vous avez immédiatement identifié les marqueurs cardinaux de ce vin.';
    } else if (finalAcuity >= 80) {
      praise = 'Excellente acuité sensorielle ✨ Vous avez décelé les composantes majeures du vin et de sa structure.';
    } else if (finalAcuity >= 65) {
      praise = 'Belle intuition sensorielle 🍷 Votre perception capte de jolis traits du vin ; explorez ci-dessous les nuances subtiles.';
    } else {
      praise = 'Exploration sensorielle prometteuse 🍇 Laissez vos sens s\'aiguiser en explorant les repères aromatiques ci-dessous.';
    }

    return _dansLaLangue(TastingPedagogyReport(
      wine: wine,
      userAppearance: userAppearance,
      userAromas: userAromas,
      userStructure: userStructure,
      userCaudalies: userCaudalies,
      userRating: userRating,
      archetypeAppearance: archetypeAppearance,
      archetypeAromas: archetypeAromas,
      comparaisonAromes: comparaison,
      archetypePalate: archetypePalate,
      matchingAromas: matchingAromas,
      hiddenNuancesToDiscover: hiddenNuances,
      acuityScore: finalAcuity,
      detailAcuite: detailAcuite,
      sommelierPraise: praise,
      scientificPillars: pillars,
      flavorOrigins: flavorOrigins,
    ));
  }

  /// Le rapport dans la langue de l'app. Il est rédigé en français ; en anglais, chaque
  /// texte passe par la table de `tasting_pedagogy_en.dart` (les arômes, eux, arrivent
  /// déjà traduits de [libellesDesAromes]).
  static TastingPedagogyReport _dansLaLangue(TastingPedagogyReport r) {
    if (Langue.estFr) return r;
    String t(String s) => trDonnee(s, pedagogieEnAnglais);
    return TastingPedagogyReport(
      wine: r.wine,
      userAppearance: r.userAppearance,
      userAromas: r.userAromas,
      userStructure: r.userStructure,
      userCaudalies: r.userCaudalies,
      userRating: r.userRating,
      archetypeAppearance: t(r.archetypeAppearance),
      archetypeAromas: r.archetypeAromas,
      comparaisonAromes: r.comparaisonAromes,
      archetypePalate: t(r.archetypePalate),
      matchingAromas: r.matchingAromas,
      hiddenNuancesToDiscover: [
        for (final n in r.hiddenNuancesToDiscover)
          NuanceItem(name: t(n.name), origin: t(n.origin), explanation: t(n.explanation)),
      ],
      acuityScore: r.acuityScore,
      detailAcuite: r.detailAcuite,
      sommelierPraise: t(r.sommelierPraise),
      scientificPillars: [
        for (final p in r.scientificPillars)
          ScientificPillar(
            title: t(p.title),
            icon: p.icon,
            chemicalKey: t(p.chemicalKey),
            summary: t(p.summary),
            detailedExplanation: t(p.detailedExplanation),
          ),
      ],
      flavorOrigins: [
        for (final c in r.flavorOrigins)
          FlavorOriginCard(
            title: t(c.title),
            icon: c.icon,
            category: c.category,
            sensoryContribution: t(c.sensoryContribution),
            detailedWhy: t(c.detailedWhy),
            badgeText: c.badgeText == null ? null : t(c.badgeText!),
          ),
      ],
    );
  }

  /// Builds pedagogical breakdown cards explaining where the tastes come from:
  /// grape varieties, oak aging, bottle age, and terroir.
  /// Confronte ce qui a été décelé à ce que le vin annonce.
  ///
  /// Trois colonnes et non deux : entre « juste » et « faux » il y a le plausible, et
  /// c'est le plus grand des trois. Sentir la réglisse sur un bandol n'est ni typique ni
  /// contradictoire ; le compter comme une erreur apprendrait à se taire plutôt qu'à
  /// sentir. Seul ce que le vin contredit vraiment est marqué à côté.
  static List<AromeCompare> _comparerAromes({
    required Set<String> percus,
    required Set<String> cibles,
    required Set<String> discordants,
  }) {
    if (percus.isEmpty && cibles.isEmpty) return const [];
    final out = <AromeCompare>[];

    String? libelle(String id) {
      final l = libellesDesAromes([id]);
      return l.isEmpty ? null : l.first;
    }

    for (final id in percus) {
      final l = libelle(id);
      if (l == null) continue;
      out.add(AromeCompare(
        id: id,
        libelle: l,
        verdict: cibles.contains(id)
            ? VerdictArome.bienVu
            : (discordants.contains(id)
                ? VerdictArome.aCote
                : VerdictArome.plausible),
      ));
    }
    for (final id in cibles) {
      if (percus.contains(id)) continue;
      final l = libelle(id);
      if (l == null) continue;
      out.add(AromeCompare(id: id, libelle: l, verdict: VerdictArome.manque));
    }
    return out;
  }

  /// Ce que l'élevage a fait à ce vin — ou rien, si on ne le sait pas.
  ///
  /// Ordre des sources :
  /// 1. le domaine ou l'appellation, quand la table les connaît (un Barolo est élevé
  ///    dix-huit mois sous bois parce que son cahier des charges l'impose) ;
  /// 2. le texte libre d'élevage ou les notes de dégustation, s'ils parlent de bois ;
  /// 3. rien. Ne pas savoir est un état légitime, et le taire vaut mieux que l'inventer.
  static FlavorOriginCard? _carteElevage(
      Wine wine, bool isRed, String nameLower, StyleDuVin style) {
    const carteBois = FlavorOriginCard(
      title: 'Élevage en Fût de Chêne (Temps en Tonneau)',
      icon: '🪵',
      category: FlavorOriginCategory.oak,
      badgeText: 'Micro-oxygénation & Vanilline',
      sensoryContribution: 'Assouplissement des tanins rugueux, apport d\'arômes de vanille bourbon, pain grillé, cacao et clou de girofle.',
      detailedWhy: 'Le temps passé en tonneau opère deux métamorphoses capitales :\n1. L\'assouplissement tactile : la porosité naturelle du chêne assure une micro-oxygénation lente qui polymérise les tanins, les rendant fondus au lieu d\'être agressifs.\n2. L\'empreinte aromatique : la chauffe du bois au feu de tonnelier libère de la vanilline (vanille), du gaïacol (notes grillées/fumées) et de l\'eugénol (épices douces).',
    );
    const carteSansBois = FlavorOriginCard(
      title: 'Élevage en Cuve Inox (Sans contact boisé)',
      icon: '✨',
      category: FlavorOriginCategory.oak,
      badgeText: 'Pureté du fruit',
      sensoryContribution: 'Préservation intégrale du fruit frais, vivacité intacte et franchise absolue du terroir.',
      detailedWhy: 'La cuve thermo-régulée protège le vin de toute oxydation et n\'apporte aucun tanin extérieur, assurant une pureté cristalline des arômes primaires du raisin.',
    );

    // 1. Ce que la table sait du domaine ou de l'appellation.
    final e = style.elevage;
    if (e != null) {
      final boise = !StyleDuVin.sansBois.contains(e.contenant);
      final duree = e.mois > 0
          ? tr('{mois} mois', '{mois} months', {'mois': e.mois})
          : tr('une durée que le cahier des charges ne fixe pas', 'a length the appellation rules don\'t set');
      final source = e.impose
          ? tr('Durée imposée par le cahier des charges de l\'appellation', 'Length required by the appellation rules')
          : tr('Élevage usuel de l\'appellation', 'The appellation\'s usual ageing');
      final contenant = trDonnee(_nomContenant(e.contenant), pedagogieEnAnglais);
      return FlavorOriginCard(
        title: boise
            ? tr('Élevage en {contenant} ({duree})', 'Aged in {contenant} ({duree})', {'contenant': contenant, 'duree': duree})
            : tr('Élevage en {contenant} (sans contact boisé)', 'Aged in {contenant} (no oak contact)', {'contenant': contenant}),
        icon: boise ? '🪵' : '✨',
        category: FlavorOriginCategory.oak,
        badgeText: e.impose ? 'Cahier des charges' : 'Usage de l\'appellation',
        sensoryContribution: boise
            ? carteBois.sensoryContribution
            : carteSansBois.sensoryContribution,
        detailedWhy: tr('{source} : {duree} en {v1}.\n\n', '{source}: {duree} in {v1}.\n\n', {'source': source, 'duree': duree, 'v1': contenant.toLowerCase()}) +
            trDonnee(boise ? carteBois.detailedWhy : carteSansBois.detailedWhy, pedagogieEnAnglais),
      );
    }

    // 2. Ce que le texte libre laisse entendre.
    final texte = '${wine.barrelAging ?? ""} ${wine.tastingNotes ?? ""} $nameLower'.toLowerCase();
    const motsDuBois = ['fût', 'fut ', 'barrique', 'oak', 'bois', 'chêne', 'chene', 'tonneau'];
    if (motsDuBois.any(texte.contains)) return carteBois;

    const motsSansBois = ['cuve inox', 'inox', 'béton', 'beton', 'amphore', 'sans bois'];
    if (motsSansBois.any(texte.contains)) return carteSansBois;

    // 3. On ne sait pas. On ne dit rien : mieux vaut une carte de moins qu'une
    //    affirmation fausse sur la bouteille qu'on a dans le verre.
    return null;
  }

  static String _nomContenant(ContenantElevage c) => switch (c) {
        ContenantElevage.inox => 'Cuve Inox',
        ContenantElevage.beton => 'Cuve Béton',
        ContenantElevage.barrique => 'Barrique de Chêne',
        ContenantElevage.foudre => 'Foudre de Chêne',
        ContenantElevage.amphore => 'Amphore',
        ContenantElevage.oeuf => 'Œuf Béton',
        ContenantElevage.bouteille => 'Bouteille (sur lattes)',
      };

  static List<FlavorOriginCard> _buildFlavorOrigins(Wine wine, String type, bool isOld, String nameLower, StyleDuVin style) {
    final cards = <FlavorOriginCard>[];
    final isRed = type.contains('red') || type.contains('rouge');
    final isWhite = type.contains('white') || type.contains('blanc');

    // Collect all grapes mentioned either in wine.grapes or deduced from text
    final recognizedGrapes = <String>{};
    for (final g in wine.grapes) {
      recognizedGrapes.add(g.name.toLowerCase().trim());
    }

    // Deduction from appellation or wine name if grapes list is empty
    if (recognizedGrapes.isEmpty) {
      if (nameLower.contains('bandol') || nameLower.contains('terrebrune')) {
        recognizedGrapes.addAll(['mourvèdre', 'grenache', 'cinsault']);
      } else if (nameLower.contains('bordeaux') || nameLower.contains('pauillac') || nameLower.contains('médoc') || nameLower.contains('saint-émilion') || nameLower.contains('pomerol')) {
        recognizedGrapes.addAll(['cabernet sauvignon', 'merlot', 'cabernet franc']);
      } else if (nameLower.contains('bourgogne') || nameLower.contains('burgundy') || nameLower.contains('beaune') || nameLower.contains('nuits')) {
        recognizedGrapes.add(isRed ? 'pinot noir' : 'chardonnay');
      } else if (nameLower.contains('chablis')) {
        recognizedGrapes.add('chardonnay');
      } else if (nameLower.contains('sancerre') || nameLower.contains('pouilly')) {
        recognizedGrapes.add(isRed ? 'pinot noir' : 'sauvignon blanc');
      } else if (nameLower.contains('rhône') || nameLower.contains('rhone') || nameLower.contains('châteauneuf') || nameLower.contains('chateauneuf') || nameLower.contains('gigondas')) {
        recognizedGrapes.addAll(['grenache', 'syrah', 'mourvèdre']);
      } else if (nameLower.contains('beaujolais') || nameLower.contains('morgon') || nameLower.contains('fleurie')) {
        recognizedGrapes.add('gamay');
      } else if (nameLower.contains('cahors')) {
        recognizedGrapes.add('malbec');
      } else if (nameLower.contains('rioja')) {
        recognizedGrapes.addAll(['tempranillo', 'garnacha']);
      } else if (nameLower.contains('barolo') || nameLower.contains('barbaresco') || nameLower.contains('nebbiolo')) {
        recognizedGrapes.add('nebbiolo');
      } else if (nameLower.contains('chianti') || nameLower.contains('brunello') || nameLower.contains('sangiovese')) {
        recognizedGrapes.add('sangiovese');
      }
    }

    // --- 1. GRAPE VARIETY EXPLANATIONS ---
    for (final grape in recognizedGrapes) {
      final g = grape.toLowerCase();
      if (g.contains('mourvèdre') || g.contains('mourvedre')) {
        cards.add(const FlavorOriginCard(
          title: 'Mourvèdre (Cépage Roi)',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Structure & Cuir',
          sensoryContribution: 'Structure tannique puissante, notes profondes de fruits noirs sauvages (mûre, myrtille), de cuir noble, de garrigue et de sous-bois.',
          detailedWhy: 'Cépage phare de Bandol et de Méditerranée, le Mourvèdre mûrit lentement face à la mer. Sa peau très épaisse est gorgée de polyphénols nobles qui lui donnent cette mâche dense en bouche et son exceptionnel potentiel de garde.',
        ));
      } else if (g.contains('carignan')) {
        cards.add(const FlavorOriginCard(
          title: 'Carignan (Cépage de Terroir)',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Fraîcheur & Épices',
          sensoryContribution: 'Robe sombre et éclatante, vivacité acide désaltérante, notes de petits fruits noirs acidulés, thym et romarin.',
          detailedWhy: 'Issu de vieilles vignes de schistes ou de calcaire, le Carignan apporte la fraîcheur acide indispensable qui équilibre la puissance solaire des vins du Sud, avec une trame épicée racée.',
        ));
      } else if (g.contains('syrah') || g.contains('shiraz')) {
        cards.add(const FlavorOriginCard(
          title: 'Syrah (Cépage Aromatique)',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Couleur & Poivre (Rotundone)',
          sensoryContribution: 'Robe sombre aux reflets violacés intenses, arômes emblématiques de poivre noir moulu, violette fraîche, tapenade et fruits noirs.',
          detailedWhy: 'La pellicule de la Syrah concentre de la rotundone, une molécule ultra-aromatique détectable dès 16 nanogrammes/L qui donne cette signature poivrée inimitable. Elle enrichit le vin en anthocyanes violettes et en tanins soyeux.',
        ));
      } else if (g.contains('grenache') || g.contains('garnacha')) {
        cards.add(const FlavorOriginCard(
          title: 'Grenache (Cépage de Rondeur)',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Rondeur & Cerise confite',
          sensoryContribution: 'Attaque ronde et veloutée, chaleur gourmande en alcool, arômes séducteurs de cerise kirschée, pruneau confit et cannelle.',
          detailedWhy: 'Gorgé de sucres naturels qui se transforment en alcool soyeux, le Grenache enrobe les tanins plus fermes de ses partenaires d\'assemblage et apporte cette générosité chaleureuse typique des grands rouges méditerranéens.',
        ));
      } else if (g.contains('cabernet sauvignon')) {
        cards.add(const FlavorOriginCard(
          title: 'Cabernet Sauvignon',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Armature & Cassis',
          sensoryContribution: 'Armature tannique droite et ferme, cassis intense, boîte à cigares (cèdre) et fraîcheur mentholée.',
          detailedWhy: 'Ses petites baies à peau épaisse apportent une concentration polyphénolique hors du commun. Il bâtit la colonne vertébrale tannique du vin, qui peut traverser les décennies.',
        ));
      } else if (g.contains('merlot')) {
        cards.add(const FlavorOriginCard(
          title: 'Merlot',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Velouté & Cacao',
          sensoryContribution: 'Texture suave et veloutée, tanins fondus dès l\'attaque, arômes charmeurs de prune noire mûre, cerise burlat et chocolat.',
          detailedWhy: 'Mûrissant précocement sur des sols argileux frais, le Merlot apporte la chair et la gourmandise en milieu de bouche, rendant le vin caressant.',
        ));
      } else if (g.contains('cabernet franc')) {
        cards.add(const FlavorOriginCard(
          title: 'Cabernet Franc',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Élégance & Graphite',
          sensoryContribution: 'Finesse aérienne, croquant de framboise et groseille, iris floral et touche minérale de graphite/crayon.',
          detailedWhy: 'Père génétique du Cabernet Sauvignon et du Merlot, il privilégie l\'élégance aromatique et la fraîcheur végétale noble plutôt que l\'opulence brute.',
        ));
      } else if (g.contains('pinot noir')) {
        cards.add(const FlavorOriginCard(
          title: 'Pinot Noir',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Dentelle & Griotte',
          sensoryContribution: 'Robe rubis translucide, dentelle tannique ultra-fine, cerise griotte, framboise sauvage, rose fanée et sous-bois.',
          detailedWhy: 'Cépage de grande délicatesse, sa peau fine produit des tanins doux comme de la soie et une palette d\'esters aromatiques floraux d\'une pureté inégalée.',
        ));
      } else if (g.contains('gamay')) {
        cards.add(const FlavorOriginCard(
          title: 'Gamay',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Croquant & Fruit frais',
          sensoryContribution: 'Fruit rouge croquant et juteux (fraise, framboise), pivoine florale et acidité désaltérante sans tanins agressifs.',
          detailedWhy: 'Idéal en macération semi-carbonique, il exhale des arômes de fruits frais très friands avec une teneur en tanins faible et digeste.',
        ));
      } else if (g.contains('malbec') || g.contains('côt')) {
        cards.add(const FlavorOriginCard(
          title: 'Malbec',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Densité & Mûre',
          sensoryContribution: 'Robe d\'un pourpre presque noir, bouche dense et charnue, mûre sauvage, violette et cacao amer.',
          detailedWhy: 'Très riche en polyphénols, le Malbec donne des vins sombres à la trame serrée, d\'une grande concentration en bouche.',
        ));
      } else if (g.contains('cinsault')) {
        cards.add(const FlavorOriginCard(
          title: 'Cinsault',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Légèreté & Pêche',
          sensoryContribution: 'Fraîcheur aérienne, faible astringence, notes de grenade, pêche de vigne et pétales de rose.',
          detailedWhy: 'Cépage à gros grains peu coloré, il allège les assemblages rouges et constitue la base soyeuse des plus grands rosés de Provence.',
        ));
      } else if (g.contains('chardonnay') && style.blancTendu) {
        cards.add(const FlavorOriginCard(
          title: 'Chardonnay',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Tension & Pomme verte',
          sensoryContribution: 'Acidité vive, pomme verte, citron, fleurs blanches et notes crayeuses.',
          detailedWhy: 'Cépage caméléon : en climat frais et sans bois, il ne fait pas de gras, il laisse parler le terroir.',
        ));
      } else if (g.contains('chardonnay')) {
        cards.add(const FlavorOriginCard(
          title: 'Chardonnay',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Gras & Beurre noisette',
          sensoryContribution: 'Corps ample et crémeux, pomme golden, agrumes mûrs, beurre frais, noisette grillée et brioche.',
          detailedWhy: 'Caméléon de l\'œnologie, il absorbe admirablement le travail sur lies (bâtonnage) et l\'élevage en fûts pour gagner son opulence gourmande.',
        ));
      } else if (g.contains('sauvignon')) {
        cards.add(const FlavorOriginCard(
          title: 'Sauvignon Blanc',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Tension & Thiols vifs',
          sensoryContribution: 'Vivacité tranchante, pamplemousse rose, citron vert, buis noble, pierre à fusil et bourgeon de cassis.',
          detailedWhy: 'Extrêmement riche en thiols variétaux (3-mercaptohexanol), ses arômes jaillissent du verre dès l\'agitation avec une sensation de fraîcheur éclatante.',
        ));
      } else if (g.contains('chenin')) {
        cards.add(const FlavorOriginCard(
          title: 'Chenin Blanc',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Minéralité & Coing',
          sensoryContribution: 'Acidité ciselée et vibrante, minéralité crayeuse, pomme reinette, coing mûr et miel d\'acacia.',
          detailedWhy: 'L\'un des cépages blancs les plus nobles et polyvalents au monde, son acidité exceptionnelle permet aux plus grands de vieillir très longtemps.',
        ));
      } else if (g.contains('riesling')) {
        cards.add(const FlavorOriginCard(
          title: 'Riesling',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Pureté & Ciselé',
          sensoryContribution: 'Pureté cristalline, acidité tranchante, citron vert, fleurs blanches et notes minérales/pétrolées fascinantes en vieillissant.',
          detailedWhy: 'Le Riesling retranscrit la géologie du sol avec une précision chirurgicale sans jamais être masqué par l\'élevage en bois neuf.',
        ));
      } else if (g.contains('viognier')) {
        cards.add(const FlavorOriginCard(
          title: 'Viognier',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Abricot & Opulence',
          sensoryContribution: 'Texture grasse et enveloppante, faible acidité, parfum capiteux d\'abricot mûr, pêche blanche et chèvrefeuille.',
          detailedWhy: 'Ses terpènes abondants s\'expriment à pleine maturité dans la Vallée du Rhône Nord (Condrieu), créant un velouté floral en bouche.',
        ));
      } else if (g.contains('gewurztraminer')) {
        cards.add(const FlavorOriginCard(
          title: 'Gewurztraminer',
          icon: '🍇',
          category: FlavorOriginCategory.grape,
          badgeText: 'Litchi & Épices',
          sensoryContribution: 'Bouquet exubérant de litchi, eau de rose, gingembre, cannelle et zeste d\'orange confite.',
          detailedWhy: 'Ses baies rosées concentrent des précurseurs terpéniques et épicés d\'une intensité aromatique unique parmi tous les cépages blancs.',
        ));
      }
    }

    // Fallback if no specific grape was matched: add a general varietal card
    if (cards.isEmpty) {
      // Le modèle rosé servait aussi aux liquoreux et aux vins mutés (« robe saumonée »
      // pour un Sauternes) : chacun a désormais le sien.
      final doux = type.contains('dessert') || type.contains('sweet');
      final mute = type.contains('fortified');
      final rose = type.contains('ros');
      cards.add(FlavorOriginCard(
        title: isRed
            ? 'Cépages Rouges & Polyphénols'
            : doux
                ? 'Cépages & Concentration'
                : mute
                    ? 'Cépages & Mutage'
                    : (isWhite ? 'Cépages Blancs & Terpènes' : (rose ? 'Cépages & Pressurage Doux' : 'Cépages')),
        icon: '🍇',
        category: FlavorOriginCategory.grape,
        badgeText: 'Expression Variétale',
        sensoryContribution: isRed
            ? 'Fruit rouge ou noir, structure tannique et reflets pourpres.'
            : doux
                ? 'Sucre, acidité et arômes de fruits confits.'
                : mute
                    ? 'Fruit concentré, douceur et chaleur de l\'alcool.'
                    : (isWhite
                        ? 'Fraîcheur fruitée, éclat minéral et acidité ciselée.'
                        : (rose ? 'Fraîcheur acidulée et robe saumonée délicate.' : 'Le caractère du raisin, avant l\'élevage.')),
        detailedWhy: 'Les composants aromatiques primaires du raisin sont préservés par la fermentation à température maîtrisée.',
      ));
    }

    // --- 2. ÉLEVAGE ---
    //
    // La branche « sinon » de ce bloc AFFIRMAIT l'inox : faute d'avoir trouvé le mot
    // « barrique » quelque part, elle annonçait « aucun tanin extérieur, pureté
    // cristalline » — sur un Margaux. L'absence de preuve était présentée comme la preuve
    // du contraire, et un utilisateur l'a relevé : « tu parles d'élevage en cuve inox
    // (sans bois) pour ce margaux. c'est vrai ???? ». Non.
    //
    // Trois sources, de la plus sûre à la plus faible, et le silence en dernier recours.
    final carteElevage = _carteElevage(wine, isRed, nameLower, style);
    if (carteElevage != null) cards.add(carteElevage);

    // --- 3. BOTTLE AGE & TERTIARY BOUQUET ---
    if (isOld) {
      cards.add(const FlavorOriginCard(
        title: 'Évolution & Garde en Cave (Arômes Tertiaires)',
        icon: '⏳',
        category: FlavorOriginCategory.age,
        badgeText: 'Bouquet tertiaire',
        sensoryContribution: 'Teinte grenat aux nuances tuilées/brique, arômes patinés de sous-bois, truffe, cuir et tabac blond.',
        detailedWhy: 'Le vieillissement en bouteille sous bouchon scellé provoque une polymérisation lente en milieu réducteur. Les arômes fruités primaires se subliment en notes tertiaires de grande complexité.',
      ));
    }

    // --- 4. TERROIR & CLIMAT ---
    final regionDisplay = wine.region.isNotEmpty ? wine.region : (wine.appellation ?? 'Terroir');
    cards.add(FlavorOriginCard(
      title: tr('Empreinte du Terroir & Climat ({regionDisplay})', 'Terroir & climate ({regionDisplay})', {'regionDisplay': regionDisplay}),
      icon: '⛰️',
      category: FlavorOriginCategory.terroir,
      badgeText: regionDisplay,
      sensoryContribution: 'Équilibre subtil entre maturité solaire, concentration en sucre et fraîcheur minérale saline.',
      detailedWhy: 'La composition du sol (calcaire, argiles, galets ou schistes) régule l\'alimentation en eau de la vigne, tandis que l\'ensoleillement et les nuits fraîches forgent la vivacité et la signature aromatique du cru.',
    ));

    return cards;
  }
}
