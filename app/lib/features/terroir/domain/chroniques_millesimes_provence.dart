import '../../../shared/utils/langue.dart';
import 'chroniques_millesimes.dart';

/// Pilote témoin — Chroniques climatiques vérifiées pour Bandol & Provence (1970–2024, 34 millésimes).
///
/// Couvre les grands millésimes historiques (dès 1970), les années classiques notables (ex. canicule 2003,
/// sécheresse 2017, mildiou 2018, fraîcheur 2021) et les années précoces/délicates (ex. pluies de
/// septembre 2002, printemps froid 2013, pluies 2014).
const List<ChroniqueMillesime> chroniquesMillesimesProvence = [
  // ═══════════════ ANNÉES 1970 & 1980 ═══════════════
  ChroniqueMillesime(
    annee: 1970,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Grand classique historique', 'Historic classic'),
    resume: Phrase(
      'Cycle méditerranéen régulier et vendanges saines : rouges charpentés et équilibrés ayant démontré la capacité de garde multi-décennale du Mourvèdre à Bandol.',
      'Even Mediterranean season and healthy harvest: structured, poised reds that proved Bandol Mourvèdre\'s multi-decade ageing potential.',
    ),
    source: 'Archives Domaine Tempier · Vins de Bandol',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1978,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibre & fraîcheur', 'Poised & fresh'),
    resume: Phrase(
      'Saison classique à arrière-saison lumineuse préservant une belle acidité : grands Bandols droits, serrés et d\'une remarquable longévité.',
      'Classic growing season with a bright late autumn preserving natural acidity: linear, tightly wound Bandols of remarkable longevity.',
    ),
    source: 'Archives Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1979,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Automne frais & racé', 'Cool refined autumn'),
    resume: Phrase(
      'Automne long et tempéré permettant une maturation lente du Mourvèdre : l\'un des millésimes les plus élégants et aromatiques des années 1970.',
      'Long, temperate autumn allowing unhurried Mourvèdre ripening: one of the most refined, aromatic Bandol vintages of the 1970s.',
    ),
    source: 'Archives Domaine Tempier · Kermit Lynch',
    sourceUrl: 'https://www.domainetempier.com/',
  ),
  ChroniqueMillesime(
    annee: 1982,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Été chaud & vendanges saines', 'Warm summer & healthy harvest'),
    resume: Phrase(
      'Été chaud, ensoleillé et vendanges sereines : millésime généreux, structuré et harmonieux ayant révélé Bandol sur la scène internationale.',
      'Warm, sunny summer and clean harvest: generous, structured, long-lived reds that helped bring Bandol global acclaim.',
    ),
    source: 'Archives Vins de Bandol · Domaine Tempier',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1983,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Tannique & de très longue garde', 'Firm & built to age'),
    resume: Phrase(
      'Année de caractère donnant des Mourvèdres sombres, denses et austères dans leur jeunesse, qui s\'épanouissent sur le cuir, la truffe et la garrigue après deux décennies.',
      'Characterful vintage yielding dark, stern young Mourvèdres that unfurl leather, truffle and garrigue complexity over decades.',
    ),
    source: 'Archives Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1984,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Frais & humide', 'Cool & damp'),
    resume: Phrase(
      'Saison fraîche et tardive en Provence limitant la pleine maturité phénolique du Mourvèdre : vins plus légers et vifs, à maturité rapide.',
      'Cool, late Provençal season limiting full Mourvèdre ripeness: lighter, brisker reds built for earlier drinking.',
    ),
    source: 'Archives Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1985,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Solaire & harmonieux', 'Sunlit & harmonious'),
    resume: Phrase(
      'Grand millésime provençal combinant maturité solaire, tanins veloutés et fraîcheur calcaire : équilibre souverain et grande aptitude au vieillissement.',
      'Great Provençal vintage uniting ripe warmth, velvety tannins and limestone lift: seamless balance and decades of cellar life.',
    ),
    source: 'Archives Vins de Bandol · Domaine Tempier · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1988,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Classique & serré', 'Classic & tightly wound'),
    resume: Phrase(
      'Cycle plus frais donnant des vins droits, tendus et longuement charpentés, exigeant beaucoup de patience en cave.',
      'Cooler growing season yielding linear, tightly knit traditional Bandols requiring extended cellaring.',
    ),
    source: 'Archives Domaine Tempier · Château de Pibarnon',
    sourceUrl: 'https://www.domainetempier.com/',
  ),
  ChroniqueMillesime(
    annee: 1989,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Chaud, sec & monumental', 'Hot, dry & monumental'),
    resume: Phrase(
      'Année chaude et très sèche en Provence : raisins sains et concentrés livrant des Bandols puissants, profonds et d\'une garde exceptionnelle.',
      'Hot, very dry Provençal year: healthy concentrated fruit producing deep, powerful Bandols of immense cellar longevity.',
    ),
    source: 'Archives Vins de Bandol · Domaine Tempier · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),

  // ═══════════════ ANNÉES 1990 ═══════════════
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Millésime solaire d\'exception', 'Exceptional warm vintage'),
    resume: Phrase(
      'Deuxième année solaire consécutive après 1989 : maturité aboutie, tanins mûrs et richesse ample sans perte d\'équilibre — un sommet historique à Bandol.',
      'Second consecutive warm season after 1989: full ripeness, polished tannins and plush depth without heaviness — a Bandol landmark.',
    ),
    source: 'Vins de Bandol · Château de Pibarnon · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1991,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Automne pluvieux', 'Rainy autumn'),
    resume: Phrase(
      'Pluies automnales compliquant les vendanges tardives du Mourvèdre : tri nécessaire et vins plus souples, à boire plus tôt.',
      'Autumn rains complicated late Mourvèdre picking, requiring sorting and producing lighter, earlier-maturing reds.',
    ),
    source: 'Archives Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1992,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Vendanges humides', 'Wet harvest'),
    resume: Phrase(
      'Orages et pluies marqués sur le littoral méditerranéen à l\'approche des récoltes : profils légers et dilués hors domaines très sélectifs.',
      'Heavy Mediterranean harvest rains diluted yields, producing lighter, early-drinking styles outside strict selections.',
    ),
    source: 'Archives Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1995,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibre & charpente', 'Balanced & structured'),
    resume: Phrase(
      'Été lumineux sans excès caniculaire et vendanges saines : millésime classique et droit, mariant tension acide et tanins de longue garde.',
      'Bright summer without extreme heat and clean harvest: classic, straight-backed reds balancing brisk acidity with cellar tannins.',
    ),
    source: 'Vins de Bandol · Château de Pibarnon · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1996,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Tendu & de grande garde', 'Taut & age-worthy'),
    resume: Phrase(
      'Saison plutôt fraîche préservant une acidité tranchante et une ossature tannique solide : millésime très racé sur les meilleurs terroirs calcaires.',
      'Cooler season preserving vibrant acidity and firm tannic spine: poised, long-lived wines on top limestone slopes.',
    ),
    source: 'Archives Château de Pibarnon · Domaine Tempier',
    sourceUrl: 'https://www.domainetempier.com/',
  ),
  ChroniqueMillesime(
    annee: 1998,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Grand millésime puissant', 'Powerful benchmark year'),
    resume: Phrase(
      'Conditions idéales en Provence et Vallée du Rhône Sud : Mourvèdres profonds, épicés et serrés, taillés pour 20 ans et plus.',
      'Ideal southern French conditions: deep, spiced, tightly structured Mourvèdres built for 20+ years of cellaring.',
    ),
    source: 'Vins de Bandol · RVF · Bettane+Desseauve',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 1999,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Généreux & équilibré', 'Generous & balanced'),
    resume: Phrase(
      'Saison régulière et agréable offrant des vins charnus, expressifs et accessibles plus vite que 1998 tout en gardant une belle tenue.',
      'Steady, even season yielding fleshy, expressive reds approachable earlier than 1998 while holding cleanly.',
    ),
    source: 'Archives Vins de Bandol · Château de Pibarnon',
    sourceUrl: 'https://vinsdebandol.com/',
  ),

  // ═══════════════ ANNÉES 2000 ═══════════════
  ChroniqueMillesime(
    annee: 2000,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Chaleureux & rond', 'Warm & supple'),
    resume: Phrase(
      'Millésime chaud et généreux en Provence : fruit noir mûr, tanins souples et profil gourmand plus vite ouvert que 2001.',
      'Warm, generous Provençal year: ripe black fruit, supple tannins and earlier charm than structured 2001.',
    ),
    source: 'Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2001,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Maturation lente idéale', 'Ideal slow ripening'),
    resume: Phrase(
      'Été tempéré suivi d\'une arrière-saison sèche et ventée par le mistral : maturation lente parfaite du Mourvèdre, donnant l\'un des plus grands Bandols modernes.',
      'Temperate summer followed by a dry, Mistral-swept autumn: unhurried Mourvèdre ripening producing one of modern Bandol\'s finest vintages.',
    ),
    source: 'Vins de Bandol · Domaine Tempier · Château de Pibarnon',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2002,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Pluies de septembre', 'September storms'),
    resume: Phrase(
      'Été frais marqué par de violents orages début septembre dans le Sud-Est : vendanges exigeant un tri strict. Les meilleurs domaines ont sorti des rouges fins, frais et délicats, mais plus précoces que les grands millésimes.',
      'Cooler summer disrupted by heavy early-September storms across southern France: strict sorting yielded delicate, savoury, lighter-framed reds meant to drink earlier than blockbuster years.',
    ),
    source: 'Château de Pibarnon · Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2003,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Canicule historique', 'Historic heatwave'),
    resume: Phrase(
      'Canicule européenne exceptionnelle et sécheresse estivale : très faibles rendements, raisins très mûrs donnant des vins riches, solaires et opulents (équilibre variable selon la fraîcheur des parcelles).',
      'Historic European heatwave and drought: tiny yields and ultra-ripe fruit yielding rich, opulent, warm reds varying with site coolness.',
    ),
    source: 'Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2004,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Retour au classicisme', 'Return to classic poise'),
    resume: Phrase(
      'Températures modérées et ensoleillement régulier après l\'extrême 2003 : vins droits, frais, salins et très digestes sur le fruit pur.',
      'Moderate temperatures and steady sunshine after 2003: linear, fresh, saline reds of classic Provençal poise.',
    ),
    source: 'Château de Pibarnon · Vins de Bandol',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2005,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibre magistral', 'Masterful balance'),
    resume: Phrase(
      'Été chaud aux nuits fraîches et vendanges idéales : fruit concentré, acidité intacte et tanins fins — millésime d\'envergure taillé pour deux décennies.',
      'Warm summer with cool nights and pristine harvest: concentrated fruit, intact acidity and fine tannins built for two decades.',
    ),
    source: 'Château de Pibarnon · Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2006,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Frais, pur & structuré', 'Fresh, pure & structured'),
    resume: Phrase(
      'Bel équilibre climatique préservant la tension aromatique : rouges fermes, précis (réglisse, garrigue, mûre fraîche) et de longue garde.',
      'Balanced growing season preserving aromatic lift: firm, focused reds of liquorice, garrigue and fresh dark fruit built to age.',
    ),
    source: 'Vins de Bandol · RVF · Bettane+Desseauve',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2007,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Puissant & concentré', 'Powerful & concentrated'),
    resume: Phrase(
      'Année chaude, ventée et très saine en Provence : maturité phénolique exceptionnelle livrant des Bandols denses, profonds et de très grande garde.',
      'Warm, windy, healthy Provençal season: exceptional phenolic ripeness delivering dense, profound, long-aging Bandols.',
    ),
    source: 'Vins de Bandol · Domaine Tempier · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2008,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Printemps humide & frais', 'Wet, cool spring'),
    resume: Phrase(
      'Printemps frais et humide suivi d\'un été nuancé : vins plus tendus, herbacés et vifs, moins opulents que 2007, à l\'évolution plus rapide hors très grands terroirs.',
      'Cool, damp spring followed by a variable summer: tauter, higher-acid, classic herbal reds with less flesh than 2007.',
    ),
    source: 'Vins de Bandol · Kermit Lynch',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2009,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & velouté', 'Warm & velvety'),
    resume: Phrase(
      'Été chaud et sec sans blocage hydrique excessif : Mourvèdres charnus, mûrs et soyeux, charmeurs tôt tout en gardant un beau fond.',
      'Warm, dry summer without severe stress: plush, ripe, velvety Mourvèdres with early charm and solid depth.',
    ),
    source: 'Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),

  // ═══════════════ ANNÉES 2010 & 2020 ═══════════════
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibre absolu', 'Textbook perfection'),
    resume: Phrase(
      'Millésime de référence absolu en Provence : fraîcheur nocturne et maturité lente idéale sans excès thermique, livrant des Bandols racés taillés pour 20 à 30 ans.',
      'Benchmark modern Provençal vintage: cool nights and unhurried ripeness without heat spikes, producing regal Bandols built for 20–30 years.',
    ),
    source: 'Vins de Bandol · Domaine Tempier · Château de Pibarnon · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2011,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Classique & tendu', 'Classic & taut'),
    resume: Phrase(
      'Saison modérée donnant des vins structurés, droits et un peu réservés jeunes, évoluant sereinement sur les épices et le cuir fin.',
      'Moderate season yielding classically structured, restrained reds evolving gracefully toward spice and fine leather.',
    ),
    source: 'Vins de Bandol · Kermit Lynch',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2012,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Fin & équilibré', 'Refined & balanced'),
    resume: Phrase(
      'Saison plutôt sage et rendements modérés : rouges élégants, frais, aux notes de garrigue et d\'acidité équilibrée.',
      'Restrained season with moderate yields: poised, balanced reds highlighting wild garrigue and clean acidity.',
    ),
    source: 'Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2013,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Printemps froid & tardif', 'Cold, late spring'),
    resume: Phrase(
      'Printemps très frais et humide retardant floraison et véraison : superbes rosés et blancs vifs ; rouges plus fins, légers et acides, à ouvrir plus tôt.',
      'Cold, damp spring delaying flowering and ripening: vibrant rosés and whites; leaner, crisper, lighter reds ready earlier.',
    ),
    source: 'Vins de Bandol · RVF · Kermit Lynch',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2014,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Pluies estivales & tri', 'Summer rains & sorting'),
    resume: Phrase(
      'Épisodes pluvieux marqués imposant un tri rigoureux à la vigne : vins frais, digestes et moyennement corsés, privilégiant le fruit rouge croquant à la puissance.',
      'Notable summer rainfall demanded strict vineyard sorting: lively, medium-bodied, bright red-fruited Bandols for mid-term drinking.',
    ),
    source: 'Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2015,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Chaud, ample & généreux', 'Warm, lush & structured'),
    resume: Phrase(
      'Été chaud et ensoleillé avec pluies salutaires fin août : raisins sains donnant des Bandols charnus, profonds et structurés de belle garde.',
      'Warm, sunny summer aided by timely late-August showers: healthy fruit producing plush, deeply structured, cellar-worthy Bandols.',
    ),
    source: 'Vins de Bandol · RVF · Bettane+Desseauve',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Fraîcheur & grande garde', 'Freshness & grand stature'),
    resume: Phrase(
      'Été sec tempéré par des nuits fraîches en fin de saison : alliance remarquable de densité, de finesse tannique et de fraîcheur — un grand classique de garde.',
      'Dry summer tempered by crisp late-summer nights: rare harmony of concentration, noble tannins and freshness — a standout ageing vintage.',
    ),
    source: 'Vins de Bandol · Domaine Tempier · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2017,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Sécheresse sévère', 'Severe drought'),
    resume: Phrase(
      'Sécheresse méditerranéenne historique réduisant fortement les rendements : raisins petits, sains et concentrés donnant des rouges expressifs et profonds sur vieilles vignes.',
      'Severe Mediterranean drought cut yields sharply: small, healthy berries yielding expressive, rich reds especially from deep-rooted old vines.',
    ),
    source: 'Vins de Bandol · Kermit Lynch · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2018,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Printemps humide & mildiou', 'Wet spring & mildew'),
    resume: Phrase(
      'Printemps très pluvieux causant une forte pression mildiou (volumes réduits), suivi d\'un bel été chaud : millésime hétérogène mais réussi et profond chez les domaines exigeants.',
      'Very wet spring brought heavy mildew pressure and small crops before a sunny late summer: uneven overall, yet deep and savoury at top estates.',
    ),
    source: 'Vins de Bandol · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire, dense & intense', 'Sunlit, dense & intense'),
    resume: Phrase(
      'Saison chaude et sèche offrant un état sanitaire irréprochable : Bandols puissants, riches en fruits noirs et dotés d\'une trame taillée pour durer.',
      'Hot, dry season with immaculate fruit health: powerful, dark-fruited Bandols backed by serious ageing architecture.',
    ),
    source: 'Vins de Bandol · RVF · Bettane+Desseauve',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2020,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Complet & de longue garde', 'Complete & long-lived'),
    resume: Phrase(
      'Printemps doux, été chaud ventilé et vendanges sereines : maturité accomplie du Mourvèdre mariant profondeur, fraîcheur saline et potentiel de grande garde.',
      'Mild spring, breezy warm summer and unhurried harvest: complete Mourvèdre ripeness uniting depth, saline freshness and long cellar life.',
    ),
    source: 'Vins de Bandol · Domaine Tempier · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Gel printanier & fraîcheur', 'Spring frost & cool poise'),
    resume: Phrase(
      'Gelées d\'avril réduisant la récolte suivies d\'un été modéré : retour à des Bandols plus frais, floraux, tendus et digestes, à l\'alcool plus sage.',
      'April frost trimmed yields before a moderate summer: a welcome return to fresher, floral, classically scaled Bandols with lower alcohol.',
    ),
    source: 'Vins de Bandol · Kermit Lynch · RVF',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2022,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Chaleur & sécheresse', 'Heat & drought'),
    resume: Phrase(
      'Été très chaud et sec en Provence : grâce aux racines profondes dans le calcaire, le Mourvèdre livre des rouges mûrs, musclés et veloutés de belle garde.',
      'Very hot, dry summer: deep-rooted Mourvèdre on limestone weathered the drought to yield dense, muscular, velvety cellar reds.',
    ),
    source: 'Vins de Bandol · RVF · Wine Scholar Guild',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2023,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Sec puis pluies tardives', 'Dry then late rains'),
    resume: Phrase(
      'Sécheresse estivale suivie d\'épisodes pluvieux à l\'approche des vendanges : profils plus souples, fruités et accessibles plus tôt que 2022.',
      'Summer drought followed by pre-harvest rain: juicier, lighter-footed reds approachable earlier than muscular 2022.',
    ),
    source: 'Vins de Bandol · Kermit Lynch',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
  ChroniqueMillesime(
    annee: 2024,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Printemps pluvieux, gel & été sec', 'Wet spring, frost & dry summer'),
    resume: Phrase(
      'Hiver et printemps très arrosés rechargeant les sols, gel localisé en avril et grêle en mai, puis été sec et lumineux : faibles volumes mais vins nets, frais et équilibrés.',
      'Wet winter/spring recharged soil moisture, with localized April frost and May hail before a dry sunny summer: small crop, bright and balanced wines.',
    ),
    source: 'Wine Scholar Guild · Vins de Bandol',
    sourceUrl: 'https://vinsdebandol.com/',
  ),
];
