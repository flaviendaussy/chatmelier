import '../../../shared/utils/langue.dart';
import 'chroniques_millesimes.dart';

const _urlRhone = 'https://www.vins-rhone.com/fr';
const _srcRhone = 'Inter Rhône';
const _urlLoire = 'https://www.vinsdeloire.fr/fr';
const _srcLoire = 'InterLoire · Vins du Val de Loire';
const _urlAlsace = 'https://www.vinsalsace.com/fr/';
const _srcAlsace = 'CIVA · Vins d\'Alsace';
const _urlJura = 'https://www.jura-vins.com/';
const _srcJura = 'CIVJ · Vins du Jura';

/// Chroniques climatiques vérifiées — Vallée du Rhône Nord (Côte-Rôtie, Hermitage, Cornas · 1970–2024).
const List<ChroniqueMillesime> chroniquesMillesimesRhoneNord = [
  ChroniqueMillesime(
    annee: 1978,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Légende de la Syrah', 'Syrah legend'),
    resume: Phrase(
      'Automne long, sec et ensoleillé après un été frais : l\'un des plus grands millésimes historiques d\'Hermitage et Côte-Rôtie.',
      'Long, dry sunny autumn after a cool summer forged one of the greatest historic Hermitage and Côte-Rôtie vintages.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 1983,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Puissant & monumental', 'Powerful & monumental'),
    resume: Phrase(
      'Maturation aboutie sur les coteaux granitiques : Syrahs sombres, poivrées et bâties pour trois à quatre décennies.',
      'Full ripening on steep granite terraces delivered dark, peppery Syrahs built for 30–40 years.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & grandiose', 'Sunlit & grandiose'),
    resume: Phrase(
      'Chaleur estivale et raisins impeccables donnant des Syrahs d\'une richesse et d\'une sensualité devenues références.',
      'Warm summer and pristine berries forged benchmark Syrahs of opulent depth and sensual texture.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 1991,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Triomphe du Rhône Nord', 'Northern Rhône triumph'),
    resume: Phrase(
      'Tandis que Bordeaux subit le gel, le Rhône Nord signe un millésime mythique à Côte-Rôtie et Hermitage : violette, lard fumé et soie.',
      'While Bordeaux suffered frost, Northern Rhône forged a mythic Côte-Rôtie and Hermitage year of violet, smoke and silk.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 1999,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Dense & très grande garde', 'Dense & built to age'),
    resume: Phrase(
      'Été lumineux et vendanges saines : Syrahs complètes, structurées et profondes sur tous les crus septentrionaux.',
      'Bright summer and clean harvest yielded complete, deep, powerfully structured Syrahs across every northern cru.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2005,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Serré & racé', 'Tightly wound & poised'),
    resume: Phrase(
      'Sécheresse estivale et nuits fraîches sculptant des vins droits, poivrés et taillés pour une longue garde.',
      'Summer dryness and cool nights sculpted linear, peppery, long-ageing Syrahs.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2009,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Riche & velouté', 'Rich & velvety'),
    resume: Phrase(
      'Été chaud offrant une maturité pulpeuse et des tanins enrobés sur Côte-Rôtie, Hermitage et Cornas.',
      'Warm summer produced plush ripeness and supple tannins across Côte-Rôtie, Hermitage and Cornas.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Fraîcheur & précision', 'Freshness & precision'),
    resume: Phrase(
      'Cycle plus frais que 2009 préservant une acidité éclatante et un poivre noir ciselé : référence de garde moderne.',
      'Cooler than 2009, preserving vibrant acidity and chiseled black-pepper lift — a modern ageing benchmark.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2015,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Sommet solaire', 'Sunlit pinnacle'),
    resume: Phrase(
      'Été chaud tempéré par quelques pluies salvatrices fin août : Syrahs noires, profondes et souverainement équilibrées.',
      'Warm summer refreshed by timely late-August rains yielded inky, profound, masterfully balanced Syrahs.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Éclat floral & finesse', 'Floral lift & finesse'),
    resume: Phrase(
      'Saison équilibrée offrant des vins parfumés, frais et très accessibles tout en gardant un beau potentiel de cave.',
      'Balanced growing season delivering fragrant, fresh, refined Syrahs with strong cellar life.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2017,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Concentré & serré', 'Concentrated & intense'),
    resume: Phrase(
      'Petite récolte sèche sur les granites septentrionaux : matière intense, graphite et grande tenue dans le temps.',
      'Small dry crop on northern granite slopes yielded intense, graphite-edged, long-lived reds.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Puissant & soyeux', 'Powerful & silky'),
    resume: Phrase(
      'Été chaud produisant des Syrahs denses, profondes et veloutées avec un grand potentiel de garde.',
      'Warm summer produced dense, profound, velvety Syrahs with long cellaring potential.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Frais, poivré & digeste', 'Cool, peppery & brisk'),
    resume: Phrase(
      'Été frais donnant des Syrahs aromatiques, peu alcoolisées et poivrées, au profil classique plus précoce.',
      'Cool summer delivered aromatic, lower-alcohol, peppery Syrahs meant for earlier enjoyment.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
];

/// Chroniques climatiques vérifiées — Vallée du Rhône Sud (Châteauneuf-du-Pape, Gigondas · 1970–2024).
const List<ChroniqueMillesime> chroniquesMillesimesRhoneSud = [
  ChroniqueMillesime(
    annee: 1978,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Grand classique historique', 'Historic classic'),
    resume: Phrase(
      'Arrière-saison sèche et mistralien : Châteauneuf-du-Pape profonds, épicés et d\'une longévité exceptionnelle.',
      'Dry, mistral-swept late season forged deep, spicy Châteauneuf-du-Pape of extraordinary longevity.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 1989,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Puissant & solaire', 'Powerful & sunlit'),
    resume: Phrase(
      'Été sec et chaud donnant des Grenaches et Mourvèdres concentrés, profonds et taillés pour durer.',
      'Hot dry summer produced concentrated, deep Grenache and Mourvèdre blends built to last.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Mythe du Rhône Sud', 'Southern Rhône myth'),
    resume: Phrase(
      'Deuxième année solaire consécutive livrant des vins somptueux, complexes et veloutés sur les galets roulés.',
      'Second consecutive sunlit year delivering sumptuous, complex, velvety reds from rolled-cobble terroirs.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 1998,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Triomphe du Grenache', 'Grenache triumph'),
    resume: Phrase(
      'Mistral assainissant, été chaud sans excès et vendanges parfaites : sommet moderne de Châteauneuf-du-Pape.',
      'Cleansing mistral, warm steady summer and spotless picking forged a modern Châteauneuf-du-Pape pinnacle.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2002,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Orages de septembre', 'September cloudbursts'),
    resume: Phrase(
      'Pluies diluviennes des 8 et 9 septembre en Provence et Rhône Sud : récolte très diluée, seuls les tris drastiques sauvent quelques flacons.',
      'Torrential September 8–9 storms flooded southern vineyards; only drastic sorting saved lighter, early-drinking wines.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2005,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Structuré & frais', 'Structured & fresh'),
    resume: Phrase(
      'Été sec aux nuits fraîches préservant tension et tanins serrés : millésime de grande garde à Châteauneuf et Gigondas.',
      'Dry summer with cool nights preserved tension and firm tannins across Châteauneuf and Gigondas.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2007,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & opulent', 'Sunlit & opulent'),
    resume: Phrase(
      'Mistral constant et vendanges tardives mûres : vins amples, généreux et gourmands devenus célèbres dans le monde entier.',
      'Steady mistral and ripe late picking delivered plush, generous, internationally acclaimed reds.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibre & fraîcheur', 'Poise & freshness'),
    resume: Phrase(
      'Coulure modérée limitant la charge et automne frais : concentration pure, acidité vive et très grande longévité.',
      'Moderate coulure kept yields low before a cool autumn: pure concentration, brisk acidity and long cellar life.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Perfection méridionale', 'Southern perfection'),
    resume: Phrase(
      'Été chaud, mistral régulier et amplitude thermique idéale en septembre : fraîcheur, soie et garde exceptionnelle.',
      'Warm summer, steady mistral and ideal September day-night swings forged silk, freshness and rare longevity.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Riche & profond', 'Rich & profound'),
    resume: Phrase(
      'Saison chaude et sèche produisant des vins noirs, épicés et puissants sur les grands terroirs frais.',
      'Hot dry season produced dark, spiced, powerful reds shining on cooler limestone and sandy sites.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
  ChroniqueMillesime(
    annee: 2020,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Aromatique & harmonieux', 'Fragrant & harmonious'),
    resume: Phrase(
      'Vendanges précoces livrant des Grenaches juteux, floraux et très équilibrés, plus aériens que 2019.',
      'Early harvest yielded juicy, floral, harmoniously balanced Grenaches with more lift than 2019.',
    ),
    source: _srcRhone,
    sourceUrl: _urlRhone,
  ),
];

/// Chroniques climatiques vérifiées — Val de Loire (Chenin, Cabernet Franc, Sauvignon · 1970–2024).
const List<ChroniqueMillesime> chroniquesMillesimesLoire = [
  ChroniqueMillesime(
    annee: 1989,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Légende du Chenin & Cabernet', 'Chenin & Cabernet legend'),
    resume: Phrase(
      'Été chaud et botrytis pur en automne : millésime historique aussi bien en Vouvray/Savennières qu\'en Chinon et Saumur-Champigny.',
      'Warm summer and clean autumn botrytis created a landmark vintage across Chenin whites and Cabernet Franc reds.',
    ),
    source: _srcLoire,
    sourceUrl: _urlLoire,
  ),
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & d\'une garde inouïe', 'Sunlit & built for decades'),
    resume: Phrase(
      'Deuxième année exceptionnelle consécutive : maturité complète offrant des Chenins et rouges ligériens toujours vivants trente ans après.',
      'Second consecutive great year producing Chenins and Loire reds still thriving three decades later.',
    ),
    source: _srcLoire,
    sourceUrl: _urlLoire,
  ),
  ChroniqueMillesime(
    annee: 2005,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Structure & précision', 'Structure & precision'),
    resume: Phrase(
      'Saison sèche et lumineuse donnant des Cabernets Francs profonds et des Chenins droits de très longue garde.',
      'Dry luminous season delivering deep Cabernet Francs and linear, long-lived Chenins.',
    ),
    source: _srcLoire,
    sourceUrl: _urlLoire,
  ),
  ChroniqueMillesime(
    annee: 2014,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Tension & pureté', 'Tension & purity'),
    resume: Phrase(
      'Bel arrière-saison sec : blancs tendus et ciselés de Sancerre à Savennières, rouges croquants et droits.',
      'Fine dry late season sculpted taut, chiseled whites from Sancerre to Savennières and crisp reds.',
    ),
    source: _srcLoire,
    sourceUrl: _urlLoire,
  ),
  ChroniqueMillesime(
    annee: 2018,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Riche & généreux', 'Rich & generous'),
    resume: Phrase(
      'Été chaud et sain offrant des rouges ligériens mûrs et soyeux et des Chenins amples.',
      'Warm healthy summer delivered ripe, silky Loire reds and generous Chenins.',
    ),
    source: _srcLoire,
    sourceUrl: _urlLoire,
  ),
  ChroniqueMillesime(
    annee: 2020,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Lumineux & précis', 'Radiant & precise'),
    resume: Phrase(
      'Vendanges précoces et saines conciliant maturité aboutie et fraîcheur calcaire sur toute la vallée.',
      'Early spotless harvest united full ripeness with chalky freshness across the valley.',
    ),
    source: _srcLoire,
    sourceUrl: _urlLoire,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Gel noir & fraîcheur vive', 'Severe frost & brisk freshness'),
    resume: Phrase(
      'Gel d\'avril historique puis été frais : petite récolte au style vif, léger et digeste, à savourer plus tôt.',
      'Historic April frost and cool summer yielded small volumes of brisk, lighter, early-drinking wines.',
    ),
    source: _srcLoire,
    sourceUrl: _urlLoire,
  ),
];

/// Chroniques climatiques vérifiées — Alsace (1971–2024).
const List<ChroniqueMillesime> chroniquesMillesimesAlsace = [
  ChroniqueMillesime(
    annee: 1983,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Grand millésime botrytisé', 'Great botrytis vintage'),
    resume: Phrase(
      'Été chaud suivi d\'un automne idéal pour les Vendanges Tardives et Sélections de Grains Nobles.',
      'Warm summer and ideal autumn produced benchmark Vendanges Tardives and Sélections de Grains Nobles.',
    ),
    source: _srcAlsace,
    sourceUrl: _urlAlsace,
  ),
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Riche & de longue garde', 'Rich & age-worthy'),
    resume: Phrase(
      'Saison chaude et saine donnant des Rieslings Grands Crus d\'une profondeur et d\'une garde remarquables.',
      'Warm, spotless season yielding Grand Cru Rieslings of remarkable depth and longevity.',
    ),
    source: _srcAlsace,
    sourceUrl: _urlAlsace,
  ),
  ChroniqueMillesime(
    annee: 2001,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Rieslings cristallins', 'Crystalline Rieslings'),
    resume: Phrase(
      'Vendanges saines et acidité ciselée : grand millésime de précision pour les Rieslings secs de terroir.',
      'Clean harvest and chiseled acidity forged a benchmark vintage for dry terroir Rieslings.',
    ),
    source: _srcAlsace,
    sourceUrl: _urlAlsace,
  ),
  ChroniqueMillesime(
    annee: 2007,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Maturation lente & éclat', 'Unhurried ripening & lift'),
    resume: Phrase(
      'Long automne sec permettant une maturité aromatique aboutie tout en gardant une acidité étincelante.',
      'Long dry autumn achieved full aromatic ripeness while preserving sparkling acidity.',
    ),
    source: _srcAlsace,
    sourceUrl: _urlAlsace,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Tension électrique', 'Electric tension'),
    resume: Phrase(
      'Faibles rendements et acidité vibrante : Rieslings droits, salins et promis à une très longue évolution.',
      'Low yields and vibrant acidity sculpted linear, saline Rieslings built for decades.',
    ),
    source: _srcAlsace,
    sourceUrl: _urlAlsace,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Concentration & fraîcheur', 'Concentration & freshness'),
    resume: Phrase(
      'Saison lumineuse à la belle fraîcheur nocturne : vins secs précis et grands crus très équilibrés.',
      'Bright season with cool nights delivered precise dry wines and finely balanced grands crus.',
    ),
    source: _srcAlsace,
    sourceUrl: _urlAlsace,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Frais & délicat', 'Cool & delicate'),
    resume: Phrase(
      'Année fraîche et pluvieuse au printemps donnant des blancs vifs, élancés et aromatiques.',
      'Cool year with wet spring yielding brisk, slender, aromatic whites.',
    ),
    source: _srcAlsace,
    sourceUrl: _urlAlsace,
  ),
];

/// Chroniques climatiques vérifiées — Jura (1970–2024).
const List<ChroniqueMillesime> chroniquesMillesimesJura = [
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Grand millésime de garde', 'Great ageing vintage'),
    resume: Phrase(
      'Été chaud et sain offrant des Savagnins et Vins Jaunes d\'une intensité et d\'une longévité remarquables.',
      'Warm clean summer produced Savagnins and Vins Jaunes of remarkable intensity and lifespan.',
    ),
    source: _srcJura,
    sourceUrl: _urlJura,
  ),
  ChroniqueMillesime(
    annee: 2005,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Sain, dense & racé', 'Clean, dense & poised'),
    resume: Phrase(
      'Cycle sec et équilibré livrant des blancs minéraux profonds et des Vins Jaunes d\'une grande précision.',
      'Dry balanced season delivering deep mineral whites and sharply defined Vins Jaunes.',
    ),
    source: _srcJura,
    sourceUrl: _urlJura,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Tension & salinité', 'Tension & salinity'),
    resume: Phrase(
      'Acidité vibrante sur les marnes du Lias : Chardonnays et Savagnins d\'une énergie salivante.',
      'Vibrant acidity off Liassic marls gave Chardonnays and Savagnins mouthwatering saline drive.',
    ),
    source: _srcJura,
    sourceUrl: _urlJura,
  ),
  ChroniqueMillesime(
    annee: 2015,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & complet', 'Sunlit & complete'),
    resume: Phrase(
      'Vendanges saines et mûres donnant des blancs amples et des rouges (Poulsard, Trousseau) d\'une rare harmonie.',
      'Clean ripe harvest yielding generous whites and harmoniously structured Poulsard and Trousseau.',
    ),
    source: _srcJura,
    sourceUrl: _urlJura,
  ),
  ChroniqueMillesime(
    annee: 2018,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Généreux & lumineux', 'Generous & radiant'),
    resume: Phrase(
      'Après le gel 2017, un été radieux offre des volumes sains et des vins complets, mûrs et équilibrés.',
      'Following 2017 frosts, a radiant summer restored healthy yields of complete, balanced wines.',
    ),
    source: _srcJura,
    sourceUrl: _urlJura,
  ),
  ChroniqueMillesime(
    annee: 2020,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Précis & tendu', 'Precise & taut'),
    resume: Phrase(
      'Vendanges précoces préservant l\'acidité jurassienne : blancs salins et rouges fins promis à une belle garde.',
      'Early picking preserved signature Jura acidity, forging saline whites and fine age-worthy reds.',
    ),
    source: _srcJura,
    sourceUrl: _urlJura,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Gel extrême & rareté', 'Extreme frost & scarcity'),
    resume: Phrase(
      'Gel d\'avril détruisant une grande part de la récolte jurassienne : vins rares, tendus et aériens.',
      'April frost wiped out much of the Jura crop, yielding scarce, taut, high-acid wines.',
    ),
    source: _srcJura,
    sourceUrl: _urlJura,
  ),
];
