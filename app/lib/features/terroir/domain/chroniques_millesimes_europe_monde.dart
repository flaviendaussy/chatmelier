import '../../../shared/utils/langue.dart';
import 'chroniques_millesimes.dart';

const _urlRioja = 'https://riojawine.com/es/';
const _srcRioja = 'Consejo Regulador DOCa Rioja';
const _urlRibera = 'https://www.riberadelduero.es/';
const _srcRibera = 'Consejo Regulador DO Ribera del Duero';
const _urlPorto = 'https://www.ivdp.pt/';
const _srcPorto = 'IVDP · Instituto dos Vinhos do Douro e Porto';
const _urlVdp = 'https://www.vdp.de/en/';
const _srcVdp = 'VDP · Verband Deutscher Prädikatsweingüter';
const _urlNapa = 'https://napavintners.com/';
const _srcNapa = 'Napa Valley Vintners';
const _urlBarossa = 'https://www.barossa.com/';
const _srcBarossa = 'Barossa Grape & Wine Association';

/// Chroniques climatiques vérifiées — Rioja DOCa (1970–2022).
const List<ChroniqueMillesime> chroniquesMillesimesRioja = [
  ChroniqueMillesime(
    annee: 1970,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Excelente · mythe de Rioja', 'Excelente · Rioja legend'),
    resume: Phrase(
      'Cycle régulier et vendanges parfaites : Gran Reservas encore vibrants de fraîcheur plus d\'un demi-siècle après.',
      'Even cycle and spotless picking forged Gran Reservas still glowing with freshness over 50 years later.',
    ),
    source: _srcRioja,
    sourceUrl: _urlRioja,
  ),
  ChroniqueMillesime(
    annee: 1982,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Excelente · solaire & noble', 'Excelente · sunlit & noble'),
    resume: Phrase(
      'Été chaud et raisins très sains livrant des Riojas profonds, soyeux et taillés pour des décennies.',
      'Warm summer and pristine fruit yielded deep, silky Riojas built for decades.',
    ),
    source: _srcRioja,
    sourceUrl: _urlRioja,
  ),
  ChroniqueMillesime(
    annee: 1994,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Excelente · intense & frais', 'Excelente · intense & fresh'),
    resume: Phrase(
      'Classé Excelente par le Consejo Regulador : concentration remarquable et acidité préservée en Rioja Alta et Alavesa.',
      'Rated Excelente by the Consejo Regulador: striking concentration paired with crisp Rioja Alta/Alavesa acidity.',
    ),
    source: _srcRioja,
    sourceUrl: _urlRioja,
  ),
  ChroniqueMillesime(
    annee: 2001,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Excelente · sommet moderne', 'Excelente · modern peak'),
    resume: Phrase(
      'Conditions sanitaires et thermiques idéales : référence absolue du XXIe siècle pour les Reservas et Gran Reservas.',
      'Textbook thermal and sanitary conditions — a 21st-century benchmark for Reservas and Gran Reservas.',
    ),
    source: _srcRioja,
    sourceUrl: _urlRioja,
  ),
  ChroniqueMillesime(
    annee: 2004,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Excelente · classique', 'Excelente · classic'),
    resume: Phrase(
      'Maturation lente et équilibrée offrant une grande finesse tannique et un potentiel de garde remarquable.',
      'Unhurried, balanced ripening delivered refined tannins and impressive cellar longevity.',
    ),
    source: _srcRioja,
    sourceUrl: _urlRioja,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Excelente · frais & racé', 'Excelente · cool & poised'),
    resume: Phrase(
      'Nuits fraîches et cycle long préservant une fraîcheur atlantique : Tempranillos tendus et très élégants.',
      'Cool nights and a long season preserved Atlantic freshness in taut, refined Tempranillos.',
    ),
    source: _srcRioja,
    sourceUrl: _urlRioja,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Excelente · petit rendement', 'Excelente · low yield'),
    resume: Phrase(
      'Rendements naturellement modérés et état sanitaire exemplaire : millésime classé Excelente, pur et structuré.',
      'Naturally modest yields and spotless grapes earned an official Excelente rating: pure and structured.',
    ),
    source: _srcRioja,
    sourceUrl: _urlRioja,
  ),
];

/// Chroniques climatiques vérifiées — Ribera del Duero (1970–2022).
const List<ChroniqueMillesime> chroniquesMillesimesRibera = [
  ChroniqueMillesime(
    annee: 1994,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Excelente · puissant', 'Excelente · powerful'),
    resume: Phrase(
      'Fortes amplitudes thermiques sur la Meseta : Tinto Fino sombre, profond et d\'une grande longévité.',
      'Wide Meseta day-night swings produced dark, deep, long-lived Tinto Fino.',
    ),
    source: _srcRibera,
    sourceUrl: _urlRibera,
  ),
  ChroniqueMillesime(
    annee: 2004,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Excelente · équilibre d\'altitude', 'Excelente · altitude poise'),
    resume: Phrase(
      'Cycle long à 800 m d\'altitude combinant concentration noire et fraîcheur acide remarquable.',
      'Long high-altitude season uniting dark concentration with crisp natural acidity.',
    ),
    source: _srcRibera,
    sourceUrl: _urlRibera,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Excelente · tendu & pur', 'Excelente · taut & pure'),
    resume: Phrase(
      'Été modéré et nuits fraîches d\'automne : finesse aromatique et stature de grande garde.',
      'Moderate summer and cool autumn nights delivered aromatic finesse and commanding cellar life.',
    ),
    source: _srcRibera,
    sourceUrl: _urlRibera,
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Muy Buena · fraîcheur', 'Fresh & balanced'),
    resume: Phrase(
      'Récolte saine et généreuse conservant une fraîcheur remarquable sur les coteaux calcaires de la Ribera.',
      'Clean harvest preserving vibrant freshness across Ribera\'s high limestone slopes.',
    ),
    source: _srcRibera,
    sourceUrl: _urlRibera,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Excelente · concentré', 'Excelente · concentrated'),
    resume: Phrase(
      'Vendanges impeccables classées Excelente : vins profonds, droits et prometteurs pour deux décennies.',
      'Spotless Excelente harvest yielding deep, linear wines built for two decades.',
    ),
    source: _srcRibera,
    sourceUrl: _urlRibera,
  ),
];

/// Chroniques climatiques vérifiées — Porto Vintage (Douro · 1945–2022).
const List<ChroniqueMillesime> chroniquesMillesimesPorto = [
  ChroniqueMillesime(
    annee: 1945,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Déclaration mythique', 'Mythic declaration'),
    resume: Phrase(
      'Sécheresse estivale et petites baies concentrées : l\'un des plus grands Vintage Ports de toute l\'histoire.',
      'Summer drought and tiny concentrated berries forged one of the greatest Vintage Ports ever made.',
    ),
    source: _srcPorto,
    sourceUrl: _urlPorto,
  ),
  ChroniqueMillesime(
    annee: 1963,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Déclaration générale légendaire', 'Legendary general declaration'),
    resume: Phrase(
      'Automne chaud et sec après un été modéré : portos somptueux, complexes et référence absolue du XXe siècle.',
      'Warm dry autumn after a moderate summer yielded sumptuous, benchmark 20th-century Vintage Ports.',
    ),
    source: _srcPorto,
    sourceUrl: _urlPorto,
  ),
  ChroniqueMillesime(
    annee: 1977,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Puissant & longue garde', 'Powerful & long-lived'),
    resume: Phrase(
      'Cycle tardif et équilibré dans le Douro : Vintage Ports profonds, fermes et d\'une longévité remarquable.',
      'Late, balanced Douro season yielding deep, firm Vintage Ports of remarkable longevity.',
    ),
    source: _srcPorto,
    sourceUrl: _urlPorto,
  ),
  ChroniqueMillesime(
    annee: 1994,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Sommet des années 1990', '1990s benchmark'),
    resume: Phrase(
      'Déclaration quasi unanime des grandes maisons : fruit noir intense, tanins poivrés et garde multi-décennale.',
      'Near-unanimous declaration across major houses: dark fruit intensity, peppery grip and multi-decade life.',
    ),
    source: _srcPorto,
    sourceUrl: _urlPorto,
  ),
  ChroniqueMillesime(
    annee: 2007,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Aromatique & racé', 'Fragrant & poised'),
    resume: Phrase(
      'Été relativement doux sans pic caniculaire extrême : expression florale de Touriga Nacional et élégance remarquable.',
      'Relatively mild summer without extreme heat spikes highlighted floral Touriga Nacional and poised elegance.',
    ),
    source: _srcPorto,
    sourceUrl: _urlPorto,
  ),
  ChroniqueMillesime(
    annee: 2011,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Déclaration historique', 'Historic declaration'),
    resume: Phrase(
      'Pluies printanières salvatrices puis été sec et vendanges parfaites : densité, fraîcheur et potentiel cinquantenaire.',
      'Timely spring rain before a dry summer and spotless harvest: density, lift and 50-year ageing potential.',
    ),
    source: _srcPorto,
    sourceUrl: _urlPorto,
  ),
  ChroniqueMillesime(
    annee: 2017,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Sec, précoce & monumental', 'Dry, early & monumental'),
    resume: Phrase(
      'Sécheresse historique dans le Douro donnant des baies minuscules et des Vintage Ports d\'une concentration hors norme.',
      'Historic Douro drought produced tiny berries and Vintage Ports of monumental concentration.',
    ),
    source: _srcPorto,
    sourceUrl: _urlPorto,
  ),
];

/// Chroniques climatiques vérifiées — Mosel & Rheingau (Riesling · 1971–2023).
const List<ChroniqueMillesime> chroniquesMillesimesMoselle = [
  ChroniqueMillesime(
    annee: 1971,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Légende du Riesling', 'Riesling legend'),
    resume: Phrase(
      'Automne long et sec sur les schistes de la Moselle : équilibre mythique entre pureté cristalline et complexité.',
      'Long dry autumn over Mosel slate forged a mythic balance of crystalline purity and complexity.',
    ),
    source: _srcVdp,
    sourceUrl: _urlVdp,
  ),
  ChroniqueMillesime(
    annee: 2001,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Acidité cristalline & pureté', 'Crystalline acidity & purity'),
    resume: Phrase(
      'Octobre radieux après un été frais : l\'un des plus grands millésimes modernes de Moselle du Kabinett à la TBA.',
      'Radiant October after a cool summer forged one of Mosel\'s finest modern vintages from Kabinett to TBA.',
    ),
    source: _srcVdp,
    sourceUrl: _urlVdp,
  ),
  ChroniqueMillesime(
    annee: 2015,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Tension & concentration', 'Tension & concentration'),
    resume: Phrase(
      'Pluies salutaires en septembre suivies d\'un automne frais : Rieslings vibrants, précis et de très longue garde.',
      'Timely September rains followed by a cool autumn delivered vibrant, precise, long-lived Rieslings.',
    ),
    source: _srcVdp,
    sourceUrl: _urlVdp,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Énergie & profondeur', 'Drive & depth'),
    resume: Phrase(
      'Petits rendements et maturité aboutie sur les schistes : Grosse Gewächse et Prädikats d\'une intensité rare.',
      'Small yields and complete ripeness on slate delivered Grosse Gewächse and Prädikats of rare intensity.',
    ),
    source: _srcVdp,
    sourceUrl: _urlVdp,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Acidité électrique & classique', 'Electric classic acidity'),
    resume: Phrase(
      'Été frais à l\'ancienne sculptant des Rieslings ciselés, légers en alcool et taillés pour des décennies.',
      'Old-school cool summer sculpted chiseled, low-alcohol Rieslings built to age for decades.',
    ),
    source: _srcVdp,
    sourceUrl: _urlVdp,
  ),
];

/// Chroniques climatiques vérifiées — Napa Valley (1970–2023).
const List<ChroniqueMillesime> chroniquesMillesimesNapa = [
  ChroniqueMillesime(
    annee: 1974,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Icône historique de Napa', 'Historic Napa icon'),
    resume: Phrase(
      'Saison longue et régulière donnant des Cabernets mythiques qui ont assis la réputation mondiale de Napa.',
      'Long even season yielded iconic Cabernets that cemented Napa Valley\'s global standing.',
    ),
    source: _srcNapa,
    sourceUrl: _urlNapa,
  ),
  ChroniqueMillesime(
    annee: 1994,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Profond & classique', 'Deep & classic'),
    resume: Phrase(
      'Maturation douce sans pic caniculaire : Cabernets profonds, structurés et d\'une garde exceptionnelle.',
      'Gentle ripening without extreme heat spikes forged deep, structured, long-lived Cabernets.',
    ),
    source: _srcNapa,
    sourceUrl: _urlNapa,
  ),
  ChroniqueMillesime(
    annee: 2013,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Sec, dense & très grande garde', 'Dry, dense & built to age'),
    resume: Phrase(
      'Saison sèche aux petites baies concentrées : ossature tannique impressionnante et longévité de référence.',
      'Dry season with tiny concentrated berries forged impressive tannic architecture and benchmark longevity.',
    ),
    source: _srcNapa,
    sourceUrl: _urlNapa,
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibre & finesse', 'Balance & finesse'),
    resume: Phrase(
      'Climat tempéré et récolte sereine offrant des Cabernets harmonieux, frais et soyeux.',
      'Temperate weather and calm harvest delivered harmonious, fresh, silky Cabernets.',
    ),
    source: _srcNapa,
    sourceUrl: _urlNapa,
  ),
  ChroniqueMillesime(
    annee: 2018,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Cycle long & précision', 'Long cycle & precision'),
    resume: Phrase(
      'Été modéré et vendanges étirées jusqu\'en octobre : pureté de fruit, fraîcheur et grande garde.',
      'Mild summer and unhurried October picking yielded fruit purity, freshness and classic longevity.',
    ),
    source: _srcNapa,
    sourceUrl: _urlNapa,
  ),
  ChroniqueMillesime(
    annee: 2020,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Incendies & tri drastique', 'Wildfires & strict selection'),
    resume: Phrase(
      'Vagues de chaleur et fumées d\'incendies d\'automne obligeant de nombreux domaines à ne pas produire leurs rouges tardifs.',
      'Heatwaves and autumn wildfire smoke led many estates to skip late-ripening reds; strict selection was vital.',
    ),
    source: _srcNapa,
    sourceUrl: _urlNapa,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Petits rendements & concentration', 'Low yields & concentration'),
    resume: Phrase(
      'Sécheresse hivernale limitant la charge et été tempéré : Cabernets intenses, tendus et prometteurs.',
      'Winter drought limited crop size before a mild summer delivered intense, taut, age-worthy Cabernets.',
    ),
    source: _srcNapa,
    sourceUrl: _urlNapa,
  ),
];

/// Chroniques climatiques vérifiées — Barossa Valley (Australie · 1971–2024).
const List<ChroniqueMillesime> chroniquesMillesimesBarossa = [
  ChroniqueMillesime(
    annee: 1998,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Sommet historique de Barossa', 'Historic Barossa peak'),
    resume: Phrase(
      'Saison idéale en Australie-Méridionale produisant des Shiraz opulents, équilibrés et de très longue garde.',
      'Ideal South Australian season yielded opulent, balanced, multi-decade Shiraz.',
    ),
    source: _srcBarossa,
    sourceUrl: _urlBarossa,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Sain, profond & structuré', 'Clean, deep & structured'),
    resume: Phrase(
      'Vendanges sereines livrant des Shiraz concentrés avec une fraîcheur remarquable.',
      'Calm harvest delivering concentrated Shiraz backed by notable natural freshness.',
    ),
    source: _srcBarossa,
    sourceUrl: _urlBarossa,
  ),
  ChroniqueMillesime(
    annee: 2012,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Éclat & précision', 'Brilliance & precision'),
    resume: Phrase(
      'Été doux et régulier offrant des Shiraz denses, soyeux et parmi les plus complets de la décennie.',
      'Mild steady summer yielded dense, silky Shiraz among the decade\'s most complete.',
    ),
    source: _srcBarossa,
    sourceUrl: _urlBarossa,
  ),
  ChroniqueMillesime(
    annee: 2018,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Automne sec & harmonie', 'Dry autumn & harmony'),
    resume: Phrase(
      'Long automne sec permettant une maturité phénolique complète et des tanins veloutés.',
      'Long dry autumn achieved full phenolic ripeness with velvety tannins.',
    ),
    source: _srcBarossa,
    sourceUrl: _urlBarossa,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Fraîcheur exceptionnelle', 'Exceptional coolness'),
    resume: Phrase(
      'Saison fraîche et lente rare en Barossa : Shiraz parfumés, vibrants et promis à une garde de référence.',
      'Unusually cool, unhurried Barossa season forging fragrant, vibrant, benchmark-ageing Shiraz.',
    ),
    source: _srcBarossa,
    sourceUrl: _urlBarossa,
  ),
];
