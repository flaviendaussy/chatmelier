import '../../../shared/utils/langue.dart';
import 'chroniques_millesimes.dart';

const _urlBivb = 'https://www.vins-bourgogne.fr/';
const _srcBivb = 'BIVB · Bureau Interprofessionnel des Vins de Bourgogne';
const _urlCivc = 'https://www.champagne.fr/fr';
const _srcCivc = 'Comité Champagne (CIVC)';

/// Chroniques climatiques vérifiées — Bourgogne Rouge (Côte de Nuits & Côte de Beaune · 1945–2024).
const List<ChroniqueMillesime> chroniquesMillesimesBourgogne = [
  ChroniqueMillesime(
    annee: 1945,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Gel & concentration mythique', 'Frost & mythic depth'),
    resume: Phrase(
      'Gelées de printemps puis été torride : récolte minuscule donnant des Pinots Noirs d\'une densité et d\'une garde légendaires.',
      'Spring frost followed by a torrid summer forged minuscule yields of legendary depth and longevity.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 1949,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Souverain & racé', 'Sovereign & aristocratic'),
    resume: Phrase(
      'Saison chaude et saine livrant des rouges profonds, épicés et équilibrés, parmi les plus grands de l\'après-guerre.',
      'Warm, healthy season yielding deep, spiced, balanced reds among the finest post-war Burgundies.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 1959,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & opulent', 'Sunlit & opulent'),
    resume: Phrase(
      'Été chaud et précoce produisant des Pinots Noirs charnus, veloutés et remarquablement tenaces en cave.',
      'Warm early summer produced fleshy, velvety Pinot Noirs with remarkable cellar stamina.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 1969,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Frais, dense & immortel', 'Cool, dense & immortal'),
    resume: Phrase(
      'Petite récolte concentrée soutenue par une belle acidité : grands crus de Côte de Nuits d\'une longévité hors norme.',
      'Small concentrated crop backed by crisp acidity, forging Côte de Nuits grands crus of extraordinary longevity.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 1978,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Automne radieux', 'Radiant late autumn'),
    resume: Phrase(
      'Un septembre et octobre secs et ensoleillés transforment une saison fraîche en millésime racé et de grande garde.',
      'Dry, sunlit September and October turned a cool season into a poised, long-lived classic.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 1985,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Sensuel & harmonieux', 'Sensual & harmonious'),
    resume: Phrase(
      'Automne indien magnifique offrant des Pinots Noirs mûrs, parfumés et soyeux sur toute la Côte d\'Or.',
      'Glorious Indian summer delivered ripe, fragrant, silky Pinot Noirs across the entire Côte d\'Or.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Plénitude historique', 'Historic fullness'),
    resume: Phrase(
      'Saison chaude et saine livrant des vins riches, profonds et généreux, sommet incontesté de la fin du XXe siècle.',
      'Warm, clean season delivering rich, profound and generous reds — an undisputed late-20th-century peak.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 1999,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Généreux & grande garde', 'Generous & age-worthy'),
    resume: Phrase(
      'Récolte abondante mais parfaitement mûre et saine : rouges charnus, équilibrés et d\'une remarquable constance.',
      'Generous yet impeccably ripe, healthy crop yielding fleshy, balanced, reliably long-lived reds.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2002,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Vent du nord & pureté', 'North wind & purity'),
    resume: Phrase(
      'La bise sèche de septembre concentre des raisins sains : vins purs, tendus, harmonieux et très élégants.',
      'Dry north winds in September concentrated spotless berries into pure, taut, gracefully balanced reds.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2005,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Référence absolue', 'Absolute benchmark'),
    resume: Phrase(
      'Saison sèche, ventilée et saine du début à la fin : densité phénolique, acidité vibrante et garde exceptionnelle.',
      'Dry, breezy, spotless season from start to finish: phenolic density, vibrant acidity and extraordinary ageing potential.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2009,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Velours & fruit mûr', 'Velvet & ripe fruit'),
    resume: Phrase(
      'Été lumineux et chaud donnant des Pinots Noirs juteux, souples et très séduisants dès leur jeunesse sans perdre leur profondeur.',
      'Warm bright summer yielded juicy, supple, deeply alluring Pinot Noirs with generous charm.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Cristallin & racé', 'Crystalline & poised'),
    resume: Phrase(
      'Rendements réduits et fraîcheur naturelle préservée : pureté de fruit, énergie calcaire et très grande aptitude au vieillissement.',
      'Small yields and crisp natural freshness delivered pure fruit, limestone energy and towering longevity.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2015,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & structuré', 'Sunlit & structured'),
    resume: Phrase(
      'Été chaud et sec particulièrement brillant en Côte de Nuits : rouges sombres, riches et magnifiquement charpentés.',
      'Hot, dry summer shining especially in Côte de Nuits with dark, rich, powerfully structured reds.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Gel d\'avril puis bel été', 'April frost then fine summer'),
    resume: Phrase(
      'Gel historique d\'avril réduisant fortement les volumes, mais bel été sec offrant des rouges purs, frais et raffinés.',
      'Severe April frost cut volumes sharply, yet a fine dry summer delivered pure, fresh, refined reds.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Concentré & lumineux', 'Concentrated & radiant'),
    resume: Phrase(
      'Petite récolte concentrée alliant maturité solaire, fraîcheur préservée et grande précision de terroir.',
      'Small concentrated crop uniting sunlit ripeness with preserved freshness and terroir clarity.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2020,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Précoce & tendu', 'Early & taut'),
    resume: Phrase(
      'Vendanges très précoces dès août préservant une acidité étonnante sous une robe sombre et dense.',
      'Very early August picking preserved surprising natural acidity beneath dark, concentrated fruit.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Gel historique & finesse fraîche', 'Historic frost & cool finesse'),
    resume: Phrase(
      'Gel noir d\'avril et été frais : récolte minuscule donnant des Pinots Noirs délicats, digestes et au profil classique plus précoce.',
      'Devastating April frost and cool summer yielded tiny volumes of delicate, brisk, earlier-drinking Pinots.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2022,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Généreux & équilibré', 'Generous & balanced'),
    resume: Phrase(
      'Pluies salutaires de juin puis été chaud sans excès brutal : volumes revenus et rouges juteux, soyeux et harmonieux.',
      'Timely June rains before a warm steady summer restored yields and produced juicy, silky, harmonious reds.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2024,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Humide & petites quantités', 'Wet season & small crop'),
    resume: Phrase(
      'Pluies printanières et pression mildiou réduisant fortement la récolte : profils frais et légers, à apprécier plus tôt.',
      'Spring rain and mildew sharply reduced volumes, yielding fresh, lighter early-drinking wines.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
];

/// Chroniques climatiques vérifiées — Bourgogne Blanc & Chablis (1978–2024).
const List<ChroniqueMillesime> chroniquesMillesimesBourgogneBlanc = [
  ChroniqueMillesime(
    annee: 1996,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Acidité tranchante', 'Razor-sharp acidity'),
    resume: Phrase(
      'Acidité vibrante combinée à une belle maturité des raisins : blancs tendus et taillés pour une très longue garde.',
      'Vibrant acidity paired with full ripeness forged laser-focused, long-ageing white Burgundies.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2002,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibre & salinité', 'Balance & salinity'),
    resume: Phrase(
      'Vendanges saines sous la bise : Chardonnays racés, purs et équilibrés de Chablis jusqu\'à Puligny-Montrachet.',
      'Clean harvest under dry north winds delivered poised, pure Chardonnays from Chablis to Puligny.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2008,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Tendue & minérale', 'Taut & mineral'),
    resume: Phrase(
      'Septembre frais et sec sculptant des blancs droits, salins et d\'une belle précision minérale.',
      'Cool, dry September sculpted linear, saline whites of crisp mineral precision.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Pureté & profondeur', 'Purity & depth'),
    resume: Phrase(
      'Petits rendements et fraîcheur naturelle préservée : grands blancs intenses, crayeux et très persistants.',
      'Small yields and crisp freshness forged intense, chalky, deeply persistent white Burgundies.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2014,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Triomphe des blancs', 'White Burgundy triumph'),
    resume: Phrase(
      'Bel été indien sec succédant à un mois d\'août frais : précision minérale, tension d\'agrume et statut de référence moderne en blanc.',
      'Fine dry Indian summer after a cool August forged mineral precision and citrus tension — a modern white benchmark.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2017,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Éclat & fraîcheur', 'Radiance & freshness'),
    resume: Phrase(
      'Saison lumineuse sans stress hydrique excessif : Chardonnays ciselés, purs et harmonieux dès leur jeunesse comme en garde.',
      'Bright moderate season yielding chiseled, pure, harmonious Chardonnays for both early pleasure and ageing.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2020,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Vendanges d\'août & énergie', 'August harvest & drive'),
    resume: Phrase(
      'Récolte très précoce préservant une fraîcheur inattendue : blancs concentrés, tendus et salins.',
      'Very early harvest preserved surprising acidity, producing concentrated, taut, saline whites.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
  ChroniqueMillesime(
    annee: 2022,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Riche & équilibré', 'Generous & poised'),
    resume: Phrase(
      'Maturité aboutie avec une belle tension en finale : millésime complet et harmonieux sur Chablis et la Côte de Beaune.',
      'Complete ripeness backed by a crisp finish: a complete, harmonious vintage across Chablis and Côte de Beaune.',
    ),
    source: _srcBivb,
    sourceUrl: _urlBivb,
  ),
];

/// Chroniques climatiques vérifiées — Champagne (1945–2022).
const List<ChroniqueMillesime> chroniquesMillesimesChampagne = [
  ChroniqueMillesime(
    annee: 1955,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Classique historique', 'Historic classic'),
    resume: Phrase(
      'Été lumineux et vendanges très saines : champagnes profonds et racés ayant traversé les décennies.',
      'Luminous summer and spotless harvest produced deep, aristocratic Champagnes built to last decades.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 1964,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Chaud & magistral', 'Warm & majestic'),
    resume: Phrase(
      'Bel été chaud donnant une récolte abondante, mûre et d\'une richesse aromatique restée légendaire.',
      'Warm summer yielded a generous, ripe harvest whose aromatic depth became legendary.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 1979,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Frais & ciselé', 'Cool & chiseled'),
    resume: Phrase(
      'Maturation lente préservant une acidité droite et fine : référence de finesse en Blanc de Blancs.',
      'Slow ripening preserved razor-sharp acidity, creating a benchmark for refined Blanc de Blancs.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 1982,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Généreux & soyeux', 'Generous & silky'),
    resume: Phrase(
      'Vendanges abondantes et parfaitement mûres : champagnes amples, crémeux et d\'une remarquable longévité.',
      'Abundant, thoroughly ripe harvest yielding plush, creamy, long-lived Champagnes.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 1988,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Tendu & très grande garde', 'Taut & built to age'),
    resume: Phrase(
      'Ouvre la trilogie 1988–1989–1990 par un profil vif, crayeux et d\'une tenue exceptionnelle sur 30 ans.',
      'Opened the 1988–1990 trilogy with chalky, vibrant acidity capable of ageing beyond 30 years.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & somptueux', 'Sunlit & sumptuous'),
    resume: Phrase(
      'Été chaud et sec produisant des champagnes opulents, vineux et d\'une profondeur exceptionnelle.',
      'Warm, dry summer produced opulent, vinous Champagnes of extraordinary depth.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 1996,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Sucre & acidité records', 'Record ripeness & acidity'),
    resume: Phrase(
      'Alliance rarissime de maturité élevée et d\'acidité tranchante : cuvées de prestige d\'une énergie inoubliable.',
      'Ultra-rare pairing of high ripeness and razor-sharp acidity forged unforgettable prestige cuvées.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 2002,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Harmonie absolue', 'Seamless harmony'),
    resume: Phrase(
      'Septembre sec et venteux concentrant des raisins impeccables : richesse fruitée, bulle crémeuse et équilibre magistral.',
      'Dry, breezy September concentrated spotless grapes into rich, creamy, seamlessly balanced Champagnes.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 2008,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Tension crayeuse légendaire', 'Legendary chalky tension'),
    resume: Phrase(
      'Été frais suivi d\'un septembre sec et ventilé : acidité électrique, pureté de craie et garde de plusieurs décennies.',
      'Cool summer capped by a dry breezy September: electric acidity, chalky purity and multi-decade ageing potential.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 2012,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Petits rendements & intensité', 'Low yields & intensity'),
    resume: Phrase(
      'Aléas printaniers suivis d\'un août et septembre lumineux : faible récolte livrant une matière dense, vineuse et très fraîche.',
      'Spring hazards followed by bright August–September weather produced small volumes of dense, vinous yet crisp wines.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 2013,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Vendanges d\'octobre & finesse', 'October harvest & finesse'),
    resume: Phrase(
      'Cycle tardif rare au XXIe siècle offrant une acidité cristalline et un style très classique taillé pour la cave.',
      'Rare late cycle yielding crystalline acidity and a classic cellaring style.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 2018,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire, sain & abondant', 'Warm, clean & generous'),
    resume: Phrase(
      'Été chaud et état sanitaire parfait : champagnes mûrs, accessibles et fruités.',
      'Warm summer and spotless fruit produced ripe, open, generous Champagnes.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Éclat & concentration', 'Radiance & concentration'),
    resume: Phrase(
      'Été chaud tempéré par des nuits fraîches préservant l\'acidité : très grand millésime complet sur les trois cépages.',
      'Warm summer tempered by cool nights preserving acidity: a complete, standout vintage across all three grapes.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
  ChroniqueMillesime(
    annee: 2022,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Chaud, sain & équilibré', 'Warm, spotless & poised'),
    resume: Phrase(
      'Vendanges précoces et sanitaires exemplaires livrant des vins mûrs, nets et d\'un équilibre remarquable.',
      'Early, pristine harvest delivering ripe, clean and remarkably poised base wines.',
    ),
    source: _srcCivc,
    sourceUrl: _urlCivc,
  ),
];
