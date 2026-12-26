import '../../../shared/utils/langue.dart';
import 'chroniques_millesimes.dart';

const _urlLanghe = 'https://www.langhevini.it/';
const _srcLanghe = 'Consorzio di Tutela Barolo Barbaresco Alba Langhe e Dogliani';
const _urlBrunello = 'https://www.consorziobrunellodimontalcino.it/en/vintage-chart/';
const _srcBrunello = 'Consorzio del Vino Brunello di Montalcino';
const _urlValpo = 'https://consorziovalpolicella.it/';
const _srcValpo = 'Consorzio Tutela Vini Valpolicella';

/// Chroniques climatiques vérifiées — Piémont (Barolo & Barbaresco · 1947–2024).
const List<ChroniqueMillesime> chroniquesMillesimesPiemont = [
  ChroniqueMillesime(
    annee: 1961,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Icône historique des Langhe', 'Historic Langhe icon'),
    resume: Phrase(
      'Été lumineux et automne sec : Barolos profonds et racés restés légendaires auprès des collectionneurs.',
      'Bright summer and dry autumn forged deep, aristocratic Barolos prized by collectors for decades.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 1971,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Chef-d\'œuvre de Nebbiolo', 'Nebbiolo masterpiece'),
    resume: Phrase(
      'Maturation lente et vendanges impeccables : équilibre souverain entre rose fanée, truffe et tanins de fer.',
      'Slow ripening and pristine picking balanced dried rose, truffle and iron-clad ageing tannins.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 1978,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Tannique & immortel', 'Tannic & built to endure'),
    resume: Phrase(
      'Printemps frais suivi d\'un automne splendide : Nebbiolos puissants et austères taillés pour plus de quarante ans.',
      'Cool spring followed by a glorious autumn sculpted powerful, austere Nebbiolos built for 40+ years.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 1989,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Sévère, dense & monumental', 'Structured & monumental'),
    resume: Phrase(
      'Cycle classique et long donnant des Barolos de très grande structure, plus austères et durables encore que 1990.',
      'Long classic season yielding massively structured Barolos, even more austere and long-lived than 1990.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & somptueux', 'Sunlit & sumptuous'),
    resume: Phrase(
      'Été chaud offrant un Nebbiolo charnu, parfumé et généreux tout en conservant sa noblesse tannique.',
      'Warm summer yielded fleshy, fragrant, generous Nebbiolo retaining classic tannic nobility.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 1996,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Classique & longue garde', 'Classic & long-ageing'),
    resume: Phrase(
      'Saison fraîche et tardive sculptant des tanins serrés et une acidité vive : grand millésime traditionnel.',
      'Cool late season sculpted firm tannins and crisp acidity — a quintessential traditional Langhe vintage.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 2001,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Harmonie & profondeur', 'Harmony & depth'),
    resume: Phrase(
      'Alternance idéale de soleil et nuits fraîches en septembre : complexité aromatique et grande tenue dans le temps.',
      'Ideal warm days and cool September nights forged aromatic complexity and enduring structure.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 2002,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Grêle & pluies d\'été', 'Summer hail & rain'),
    resume: Phrase(
      'Orages de grêle dévastateurs dans les Langhe et été humide : beaucoup de crus n\'ont pas été mis en bouteille.',
      'Devastating hailstorms and wet summer weather led many top estates to declassify single-vineyard Barolos.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 2004,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Parfumé & classique', 'Fragrant & classic'),
    resume: Phrase(
      'Cycle long et régulier sans excès thermique : Barolos et Barbarescos d\'une élégance florale exemplaire.',
      'Long, steady, moderate season yielding Barolo and Barbaresco of textbook floral elegance.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 2006,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Puissant & racé', 'Powerful & aristocratic'),
    resume: Phrase(
      'Tanins denses et énergie verticale : un millésime bâti pour la très longue garde.',
      'Dense tannins and vertical drive forged a vintage built for extended cellaring.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Sommet moderne des Langhe', 'Modern Langhe pinnacle'),
    resume: Phrase(
      'Printemps frais puis bel automne sec : pureté aromatique, tanins ciselés et équilibre magistral classé 5 étoiles.',
      'Cool spring followed by a dry crisp autumn: aromatic purity, chiseled tannins and 5-star balance.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 2013,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Tardif, droit & classique', 'Late, linear & classic'),
    resume: Phrase(
      'Vendanges d\'octobre préservant fraîcheur et finesse tannique : grand millésime de style traditionnel.',
      'October harvest preserved crispness and fine tannic grip in a classic traditional style.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibre magistral', 'Masterful balance'),
    resume: Phrase(
      'L\'un des cycles végétatifs les plus longs et réguliers de la décennie : intensité, parfum de rose et garde exceptionnelle.',
      'One of the longest, most even growing seasons of the decade: intensity, rose aromatics and rare longevity.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Classique & structuré', 'Classic & structured'),
    resume: Phrase(
      'Cycle long à la fraîcheur nocturne marquée : Barolos profonds, serrés et taillés pour durer vingt ans et plus.',
      'Long cycle with crisp nights yielded deep, tightly structured Barolos built for 20+ years.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Éclat & précision', 'Brilliance & precision'),
    resume: Phrase(
      'Vendanges saines sous de fortes amplitudes jour/nuit : Nebbiolos lumineux, fins et très promis à la garde.',
      'Spotless harvest with wide diurnal swings delivered luminous, precise, age-worthy Nebbiolos.',
    ),
    source: _srcLanghe,
    sourceUrl: _urlLanghe,
  ),
];

/// Chroniques climatiques vérifiées — Toscane (Brunello di Montalcino, Chianti Classico, Bolgheri · 1945–2024).
const List<ChroniqueMillesime> chroniquesMillesimesToscane = [
  ChroniqueMillesime(
    annee: 1945,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('5 étoiles historiques', 'Historic 5-star vintage'),
    resume: Phrase(
      'Saison sèche et concentrée ayant signé quelques-uns des plus grands Brunello di Montalcino du XXe siècle.',
      'Dry, concentrated season behind some of the 20th century\'s most legendary Brunello di Montalcino.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 1955,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('5 étoiles · grande garde', '5 stars · classic longevity'),
    resume: Phrase(
      'Millésime d\'anthologie à Montalcino, offrant une structure et une fraîcheur encore intactes après plusieurs décennies.',
      'Anthology Montalcino vintage pairing structure and freshness that endures across decades.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 1964,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('5 étoiles · classique', '5 stars · classic'),
    resume: Phrase(
      'Année très équilibrée en Toscane livrant des Sangiovese droits, fins et d\'une garde exemplaire.',
      'Superbly balanced Tuscan year delivering linear, refined, long-lived Sangiovese.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 1975,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('5 étoiles · structuré', '5 stars · structured'),
    resume: Phrase(
      'Vendanges saines et mûres à Montalcino et dans le Chianti : rouges complets et tenaces.',
      'Spotless ripe picking in Montalcino and Chianti produced complete, enduring reds.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 1985,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('5 étoiles · icône Bolgheri & Toscane', '5 stars · Tuscan icon'),
    resume: Phrase(
      'Hiver glacial puis bel été sec : millésime historique en Toscane, notamment pour les grands Bolgheri et Brunello.',
      'Freezing winter followed by a fine dry summer created a Tuscan landmark across Bolgheri and Montalcino.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('5 étoiles · solaire & riche', '5 stars · warm & rich'),
    resume: Phrase(
      'Chaleur estivale équilibrée donnant des Brunello et Chianti Classico profonds, veloutés et mémorables.',
      'Balanced summer warmth delivered deep, velvety, memorable Brunello and Chianti Classico.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 1997,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('5 étoiles · opulent', '5 stars · opulent'),
    resume: Phrase(
      'Été chaud et sec produisant une maturité généreuse et veloutée, classée 5 étoiles par le Consorzio.',
      'Warm dry summer yielding plush, velvety ripeness awarded 5 stars by the Consorzio.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 2001,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Classique & racé', 'Classic & poised'),
    resume: Phrase(
      'Grand millésime d\'équilibre et de fraîcheur en Sangiovese, à la garde plus tendue et durable que 1997.',
      'Classic poised Sangiovese vintage with tauter freshness and longevity than 1997.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 2004,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('5 étoiles · élégance pure', '5 stars · pure elegance'),
    resume: Phrase(
      'Saison régulière et modérée offrant des Sangiovese parfumés, frais et harmonieux.',
      'Moderate, steady season producing fragrant, fresh, harmonious Sangiovese.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 2006,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('5 étoiles · profond', '5 stars · profound'),
    resume: Phrase(
      'Été lumineux et septembre frais sculptant des rouges structurés et taillés pour vingt ans.',
      'Bright summer and cool September sculpted structured reds built for 20+ years.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('5 étoiles · sommet du siècle', '5 stars · century peak'),
    resume: Phrase(
      'Maturation lente et vendanges tardives parfaites : intensité aromatique, acidité tendue et garde exceptionnelle.',
      'Slow ripening and flawless late picking forged aromatic intensity, brisk acidity and rare longevity.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 2014,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Été pluvieux & frais', 'Wet cool summer'),
    resume: Phrase(
      'Pluies estivales fréquentes en Toscane : vins plus légers et vifs, à apprécier dans leur jeunesse.',
      'Frequent summer rains across Tuscany produced lighter, brisker early-drinking wines.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 2015,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('5 étoiles · charme & ampleur', '5 stars · warmth & depth'),
    resume: Phrase(
      'Été chaud ponctué de pluies mi-août : Brunello et Bolgheri riches, veloutés et très séduisants.',
      'Warm summer refreshed by mid-August rains delivered plush, alluring Brunello and Bolgheri.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('5 étoiles · équilibre parfait', '5 stars · seamless poise'),
    resume: Phrase(
      'Nuits fraîches en fin d\'été et vendanges impeccables : finesse, tension et garde magistrale en Toscane.',
      'Cool late-summer nights and spotless harvest forged finesse, tension and commanding longevity.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('5 étoiles · énergie & finesse', '5 stars · drive & finesse'),
    resume: Phrase(
      'Cycle équilibré offrant des Sangiovese vibrants, purs et promis à une longue garde.',
      'Balanced season delivering vibrant, pure, long-ageing Sangiovese.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Concentré & lumineux', 'Concentrated & radiant'),
    resume: Phrase(
      'Été sec tempéré par de belles nuits fraîches d\'automne : vins denses, précis et tendus.',
      'Dry summer balanced by crisp autumn nights produced dense, precise, taut reds.',
    ),
    source: _srcBrunello,
    sourceUrl: _urlBrunello,
  ),
];

/// Chroniques climatiques vérifiées — Vénétie (Amarone della Valpolicella · 1988–2021).
const List<ChroniqueMillesime> chroniquesMillesimesVenetie = [
  ChroniqueMillesime(
    annee: 1995,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Classique & longue garde', 'Classic & age-worthy'),
    resume: Phrase(
      'Raisins parfaitement sains pour le passerillage (appassimento) : Amarone droits, profonds et durables.',
      'Spotless berries for appassimento drying produced linear, deep, long-lived Amarone.',
    ),
    source: _srcValpo,
    sourceUrl: _urlValpo,
  ),
  ChroniqueMillesime(
    annee: 2004,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibre & finesse', 'Balance & finesse'),
    resume: Phrase(
      'Saison régulière préservant l\'acidité de la Corvina : Amarone complexes et harmonieux.',
      'Steady season preserving Corvina\'s natural acidity yielded complex, balanced Amarone.',
    ),
    source: _srcValpo,
    sourceUrl: _urlValpo,
  ),
  ChroniqueMillesime(
    annee: 2011,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & riche', 'Sunlit & rich'),
    resume: Phrase(
      'Bel automne sec favorisant un passerillage sain et intense : vins veloutés et concentrés.',
      'Dry autumn supported clean intense drying, yielding velvety, richly concentrated wines.',
    ),
    source: _srcValpo,
    sourceUrl: _urlValpo,
  ),
  ChroniqueMillesime(
    annee: 2015,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Chaud & sain', 'Warm & spotless'),
    resume: Phrase(
      'État sanitaire exceptionnel en Valpolicella : Amarone amples, profonds et structurés.',
      'Exceptional fruit health in Valpolicella yielded broad, deep, structured Amarone.',
    ),
    source: _srcValpo,
    sourceUrl: _urlValpo,
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Fraîcheur & précision', 'Freshness & precision'),
    resume: Phrase(
      'Automne ventilé idéal pour le séchage lent des grappes : Amarone tendus, élégants et de grande garde.',
      'Breezy autumn ideal for slow grape drying sculpted taut, refined, long-ageing Amarone.',
    ),
    source: _srcValpo,
    sourceUrl: _urlValpo,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibré & racé', 'Balanced & poised'),
    resume: Phrase(
      'Maturation harmonieuse et séchage sec donnant des Amarone profonds sans lourdeur.',
      'Harmonious ripening and dry appassimento delivered deep yet poised Amarone.',
    ),
    source: _srcValpo,
    sourceUrl: _urlValpo,
  ),
];
