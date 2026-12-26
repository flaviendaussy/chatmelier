import '../../../shared/utils/langue.dart';
import 'chroniques_millesimes.dart';

const _urlCivb = 'https://www.bordeaux.com/fr/millesimes/';
const _srcCivb = 'CIVB · Conseil Interprofessionnel du Vin de Bordeaux';

/// Chroniques climatiques vérifiées — Bordeaux Rive Gauche (Médoc, Pessac-Léognan, Graves · 1945–2024).
const List<ChroniqueMillesime> chroniquesMillesimesBordeaux = [
  ChroniqueMillesime(
    annee: 1945,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Gel & concentration légendaire', 'Frost & legendary depth'),
    resume: Phrase(
      'Gelées de mai réduisant drastiquement la récolte puis été torride et sec : raisins minuscules donnant l\'un des plus grands millésimes du XXe siècle.',
      'May frosts slashed yields before a scorching dry summer: tiny berries forged one of the 20th century\'s most monumental vintages.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1947,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Été torride & opulence', 'Torrid & opulent'),
    resume: Phrase(
      'Chaleur estivale exceptionnelle livrant des vins riches, veloutés et très concentrés, particulièrement mythiques sur la Rive Droite mais mémorables en Médoc.',
      'Extraordinary summer heat yielded plush, concentrated reds — mythic on the Right Bank and memorable across the Left Bank.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1949,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Chaud & d\'une élégance rare', 'Warm & superbly poised'),
    resume: Phrase(
      'Été chaud tempéré par quelques pluies bienvenues en septembre : rouges profonds, fins et d\'une longévité remarquable.',
      'Warm summer refreshed by timely September rain: deep, refined reds of remarkable longevity.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1953,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Gracieux & aromatique', 'Graceful & fragrant'),
    resume: Phrase(
      'Été lumineux sans excès : un modèle d\'élégance bordelaise au toucher soyeux et au bouquet floral persistant.',
      'Luminous, moderate summer producing textbook Bordeaux elegance with silky tannins and fragrant poise.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1959,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & monumental', 'Sun-drenched & monumental'),
    resume: Phrase(
      'Saison chaude et sèche donnant des Cabernets opulents, charnus et mûrs, dotés d\'une tenue exceptionnelle sur plusieurs décennies.',
      'Hot, dry season delivering sumptuous, fleshy Cabernets capable of ageing effortlessly for decades.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1961,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Coulure & concentration absolue', 'Tiny crop & absolute depth'),
    resume: Phrase(
      'Gel printanier puis coulure suivis d\'un été sec et chaud : rendements minuscules produisant des vins d\'une densité légendaire.',
      'Spring frost and poor fruit set followed by a warm dry summer produced microscopic yields of legendary density.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1966,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Classique & racé', 'Classic & aristocratic'),
    resume: Phrase(
      'Beau mois de septembre achevant une maturation régulière : Bordeaux droits, structurés et longilignes dans le plus pur style classique.',
      'Fine September completed an even ripening cycle: linear, structured, aristocratic classic Bordeaux.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1970,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Généreux & grande garde', 'Generous & long-lived'),
    resume: Phrase(
      'Récolte abondante mais parfaitement mûre sous un bel automne : vins amples, harmonieux et solides, référence des années 1970.',
      'Generous yet thoroughly ripe crop under a fine autumn: harmonious, sturdy wines defining the 1970s.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1975,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Très tannique & austère', 'Firmly tannic & stern'),
    resume: Phrase(
      'Été sec et peaux épaisses produisant des Cabernets très charpentés et longtemps austères, réservés aux amateurs de garde extrême.',
      'Dry summer and thick skins forged deeply tannic, stern Cabernets demanding decades in the cellar.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1978,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Automne salvateur', 'Miracle autumn rescue'),
    resume: Phrase(
      'Après un été froid, un arrière-saison radieux sauve la vendange : vins élégants, droits et nerveux.',
      'After a cold summer, a radiant Indian summer rescued the harvest, yielding crisp, refined reds.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1982,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & historique', 'Sunlit & historic'),
    resume: Phrase(
      'Été chaud, vendanges précoces et sanitaires idéales : maturité pulpeuse et tanins veloutés ayant marqué l\'histoire moderne de Bordeaux.',
      'Warm summer and spotless early harvest: opulent fruit and velvety tannins that reshaped modern Bordeaux.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1985,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Charmeur & équilibré', 'Charming & balanced'),
    resume: Phrase(
      'Automne chaud et sec après un hiver glacial : vins souples, parfumés et séduisants dès leur maturité moyenne.',
      'Warm dry autumn following a severe winter produced supple, fragrant and seamlessly balanced wines.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1986,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Puissant en Cabernet', 'Powerhouse Cabernet year'),
    resume: Phrase(
      'Été très sec favorable au Cabernet Sauvignon du Médoc : ossature tannique monumentale et très longue aptitude au vieillissement.',
      'Very dry summer favoured Médoc Cabernet Sauvignon, building massive tannic architecture for multi-decade cellaring.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1989,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Précoce & opulent', 'Early & opulent'),
    resume: Phrase(
      'Printemps très chaud et vendanges les plus précoces depuis 1893 : richesse intense, fruit mûr et grande profondeur (sommet à Pessac-Léognan et Pomerol).',
      'Torrid spring and earliest harvest since 1893: rich, intense and profound (iconic in Pessac-Léognan and Pomerol).',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1990,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Chaleur & velours absolu', 'Warmth & seamless velvet'),
    resume: Phrase(
      'Deuxième millésime solaire d\'affilée : maturité complète, chair généreuse et équilibre magistral sur les deux rives.',
      'Second consecutive sunlit year: complete ripeness, generous flesh and seamless poise across both banks.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1991,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Gel noir d\'avril', 'April black frost'),
    resume: Phrase(
      'Gel historique du 21 avril détruisant une grande partie du vignoble, suivi de pluies de vendanges : profils légers à boire tôt.',
      'Devastating April 21 frost destroyed much of the crop before wet harvest weather yielded light, early-drinking reds.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1996,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Triomphe du Médoc', 'Left Bank Cabernet triumph'),
    resume: Phrase(
      'Bel arrière-saison favorable au Cabernet Sauvignon tardif : vins droits, racés et très structurés sur la Rive Gauche.',
      'Fine late autumn rewarded late-ripening Cabernet Sauvignon with structured, linear Left Bank classics.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2000,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Millésime du millénaire', 'Millennium benchmark'),
    resume: Phrase(
      'Août et septembre secs et lumineux après un printemps humide : maturité phénolique aboutie et tanins nobles de très longue garde.',
      'Dry, sunlit August and September after a damp spring yielded complete phenolic ripeness and aristocratic longevity.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2005,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Sec, tendu & magistral', 'Dry, taut & majestic'),
    resume: Phrase(
      'Sécheresse maîtrisée, nuits fraîches et état sanitaire irréprochable : équilibre souverain entre concentration, acidité et tanins ciselés.',
      'Controlled drought, cool nights and spotless fruit forged a towering balance of concentration, freshness and chiseled tannins.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2009,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Généreux & soyeux', 'Sumptuous & silky'),
    resume: Phrase(
      'Été chaud et ensoleillé aux nuits fraîches en fin de cycle : vins pulpeux, séduisants et riches sans lourdeur.',
      'Warm, sunlit summer with cool late-season nights yielded plush, alluring wines combining opulence with balance.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Concentration & tension', 'Density & vibrant tension'),
    resume: Phrase(
      'Été sec mais plus frais qu\'en 2009 : peaux épaisses, acidité préservée et stature de très grande garde sur les deux rives.',
      'Dry yet cooler than 2009: thick skins, bright acidity and towering structure built for multi-decade ageing.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2013,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Printemps froid & pluies', 'Cold spring & harvest rain'),
    resume: Phrase(
      'Floraison tardive, coulure et humidité automnale imposant des tris sévères : rouges plus légers et vifs, à déguster dans leur jeunesse.',
      'Late flowering, poor set and autumn rain forced strict sorting: lighter, brisker reds meant for early enjoyment.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2015,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Charme solaire & velours', 'Warm charm & velvet'),
    resume: Phrase(
      'Été chaud et sec dans le sud de Bordeaux (Margaux, Pessac-Léognan, Saint-Émilion, Pomerol) : fruit juteux, tanins polis et grand charme.',
      'Warm dry summer shining especially in Margaux, Pessac-Léognan and Right Bank: lush fruit and polished tannins.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Équilibre souverain', 'Sovereign balance'),
    resume: Phrase(
      'Printemps très arrosé rechargeant les réserves suivi d\'un été sec et d\'un septembre salvateur : pureté aromatique, alcool modéré et garde immense.',
      'Wet spring recharged water reserves before a dry summer and mild September: pure fruit, moderate alcohol and immense longevity.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2018,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Mildiou puis été radieux', 'Wet spring then sunny summer'),
    resume: Phrase(
      'Printemps pluvieux exigeant puis été très sec et chaud : rendements réduits donnant des vins sombres, riches et concentrés.',
      'Challenging wet spring followed by a hot, dry summer produced dark, richly concentrated wines.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Lumineux & harmonieux', 'Radiant & harmonious'),
    resume: Phrase(
      'Été chaud ponctué de pluies salutaires fin juillet et fin septembre : fruit éclatant, toucher soyeux et grande précision.',
      'Warm summer punctuated by well-timed rain in late July and September: vibrant fruit, silky texture and fine precision.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2020,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Droit, profond & classique', 'Linear, deep & classic'),
    resume: Phrase(
      'Vendanges précoces après un été sec : vins denses, frais et structurés qui complètent une trilogie historique 2018–2019–2020.',
      'Early harvest after a dry summer yielded dense, fresh, structured reds completing the historic 2018–2020 trilogy.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Gel printanier & fraîcheur', 'Spring frost & cool finesse'),
    resume: Phrase(
      'Gel d\'avril puis été frais : rouges plus élancés, digestes et aromatiques à boire plus tôt, tandis que les blancs secs sont superbes.',
      'April frost and cool summer produced lighter, brisker reds for earlier drinking alongside outstanding dry whites.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2022,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Canicule & fraîcheur inattendue', 'Heatwave & surprising lift'),
    resume: Phrase(
      'Été parmi les plus chauds et secs jamais mesurés, mais des vignes adaptées livrent des vins sombres, veloutés et étonnamment équilibrés.',
      'One of Bordeaux\'s hottest, driest summers ever, yet resilient vines delivered dark, velvety and remarkably poised wines.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2024,
    climat: ProfilClimatMillesime.pluvieux,
    badge: Phrase('Printemps humide & frais', 'Wet spring & cool season'),
    resume: Phrase(
      'Pluviométrie soutenue et fraîcheur imposant des tris rigoureux : profils souples et tendus, plus précoces en garde.',
      'Persistent rainfall and cool conditions required strict sorting, producing lighter, brisker early-maturing styles.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
];

/// Chroniques climatiques vérifiées — Bordeaux Rive Droite (Pomerol & Saint-Émilion · 1945–2024).
const List<ChroniqueMillesime> chroniquesMillesimesBordeauxRiveDroite = [
  ChroniqueMillesime(
    annee: 1947,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Légende de la Rive Droite', 'Right Bank legend'),
    resume: Phrase(
      'Chaleur extrême sur les argiles fraîches de Pomerol et Saint-Émilion : maturité inouïe ayant signé des flacons mythiques.',
      'Extreme heat tempered by cool Pomerol and Saint-Émilion clays forged some of wine history\'s most legendary bottles.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1961,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Rendement infime & sommet', 'Tiny yield & iconic peak'),
    resume: Phrase(
      'Petite récolte ultra-concentrée sur les plateaux argilo-calcaires : intensité de truffe et de velours à la garde multi-décennale.',
      'Minute, ultra-concentrated harvest on clay-limestone plateaus yielding truffle-scented, multi-decade icons.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1982,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Merlots opulents & veloutés', 'Opulent velvety Merlots'),
    resume: Phrase(
      'Été chaud et sec parfaitement encaissé par les argiles de Pomerol et Saint-Émilion : ampleur, soie et garde remarquable.',
      'Warm dry summer absorbed effortlessly by Right Bank clays, producing plush, silky, long-lived reds.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1998,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Triomphe historique du Merlot', 'Historic Merlot triumph'),
    resume: Phrase(
      'Les Merlots rentrés secs et mûrs avant les pluies d\'octobre signent l\'un des sommets absolus de Pomerol et Saint-Émilion.',
      'Merlots harvested spotless and ripe before October rains forged one of the greatest modern Right Bank vintages.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2000,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Plénitude & grande garde', 'Fullness & long ageing'),
    resume: Phrase(
      'Arrière-saison sèche et lumineuse donnant des Merlots et Cabernets Francs profonds, veloutés et taillés pour durer.',
      'Dry luminous late season produced deep, velvety Merlots and Cabernet Francs built for decades.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2001,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Finesse & éclat sur Rive Droite', 'Right Bank finesse & lift'),
    resume: Phrase(
      'Millésime plus frais brillant particulièrement à Pomerol et Saint-Émilion : élégance aromatique, truffe et tension remarquable.',
      'Cooler year shining especially in Pomerol and Saint-Émilion with aromatic lift, poise and subtle truffle depth.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2005,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Architecture & fraîcheur', 'Structure & freshness'),
    resume: Phrase(
      'Saison sèche aux nuits fraîches offrant une intensité rare et un grain de tanin remarquable sur les calcaires et argiles.',
      'Dry season with cool nights yielded rare intensity and finely grained tannins across limestone and clay.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2009,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Solaire & soyeux', 'Sunlit & silky'),
    resume: Phrase(
      'Générosité solaire et maturité somptueuse des Merlots, préservées par les sols frais des plateaux.',
      'Sunlit generosity and sumptuous Merlot ripeness balanced by the cool clay-limestone plateaus.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2010,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Dense & très grande garde', 'Dense & built to age'),
    resume: Phrase(
      'Concentration intense soutenue par une acidité franche : millésime monumental sur les grands terroirs calcaires.',
      'Deep concentration carried by crisp natural acidity: a towering vintage on prime limestone and clay sites.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2015,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Éclat du Libournais', 'Libournais brilliance'),
    resume: Phrase(
      'Pomerol et Saint-Émilion bénéficient d\'un été chaud et sain : fruit noir éclatant, tanins fondus et grande harmonie.',
      'Pomerol and Saint-Émilion enjoyed warm, spotless weather, yielding vibrant dark fruit and seamless tannins.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2016,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Pureté & équilibre parfait', 'Purity & seamless poise'),
    resume: Phrase(
      'Réserves hydriques printanières puis sécheresse estivale tempérée : fraîcheur calcaire, profondeur et garde exemplaire.',
      'Spring water reserves followed by mild late-summer dryness delivered limestone freshness, depth and classic longevity.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2019,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Velours & précision', 'Velvet & precision'),
    resume: Phrase(
      'Saison lumineuse à la maturité juste : vins aromatiques, profonds et d\'un équilibre naturel remarquable.',
      'Bright season with spot-on ripeness producing fragrant, deep and naturally balanced wines.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2020,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Tendu & concentré', 'Taut & concentrated'),
    resume: Phrase(
      'Vendanges précoces et raisins sains donnant des Merlots et Cabernets Francs droits, salins et taillés pour la garde.',
      'Early clean harvest delivered linear, saline, age-worthy Merlots and Cabernet Francs.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2022,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Canicule & argiles fraîches', 'Heatwave tamed by clay'),
    resume: Phrase(
      'Les argiles bleues et plateaux calcaires amortissent la sécheresse estivale : densité soyeuse et tension surprenante.',
      'Cool blue clays and limestone plateaus buffered summer drought, yielding silky density with surprising freshness.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
];

/// Chroniques climatiques vérifiées — Bordeaux Blancs secs (Pessac-Léognan, Graves · 1989–2023).
const List<ChroniqueMillesime> chroniquesMillesimesBordeauxBlanc = [
  ChroniqueMillesime(
    annee: 2007,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Fraîcheur & éclat', 'Crisp & radiant'),
    resume: Phrase(
      'Été frais suivi d\'un septembre sec idéal pour Sauvignon et Sémillon : blancs tendus, aromatiques et de grande garde.',
      'Cool summer followed by a dry September suited Sauvignon and Sémillon perfectly: taut, fragrant, long-lived whites.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2014,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Tension & précision', 'Tension & precision'),
    resume: Phrase(
      'Maturation lente et septembre ensoleillé sans excès : acidité ciselée, pureté d\'agrume et très beau potentiel de garde.',
      'Slow ripening and bright moderate September produced chiseled acidity, citrus purity and strong cellaring potential.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2017,
    climat: ProfilClimatMillesime.gelGrele,
    badge: Phrase('Petits rendements & vivacité', 'Small crop & lively lift'),
    resume: Phrase(
      'Sur les parcelles épargnées par le gel d\'avril, l\'été modéré livre des blancs secs vifs, salins et très équilibrés.',
      'On frost-spared sites, the moderate summer yielded lively, saline and finely balanced dry whites.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2021,
    climat: ProfilClimatMillesime.frais,
    badge: Phrase('Grand millésime blanc frais', 'Great cool white vintage'),
    resume: Phrase(
      'La fraîcheur estivale qui a retenu les rouges réussit brillamment aux blancs secs : tension cristalline et aromatique éclatante.',
      'The cool summer that challenged reds proved a triumph for dry whites: crystalline tension and vibrant aromatics.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2023,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Éclatant & équilibré', 'Vibrant & balanced'),
    resume: Phrase(
      'Vendanges précoces et saines préservant une acidité fraîche sur les Sauvignons et une belle ampleur sur les Sémillons.',
      'Early clean picking preserved brisk Sauvignon acidity alongside poised Sémillon texture.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
];

/// Chroniques climatiques vérifiées — Sauternes & Barsac (1945–2022).
const List<ChroniqueMillesime> chroniquesMillesimesSauternes = [
  ChroniqueMillesime(
    annee: 1945,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Botrytis mythique', 'Mythic botrytis'),
    resume: Phrase(
      'Petite récolte intensément concentrée par la pourriture noble : liquoreux d\'une profondeur et d\'une longévité presque éternelles.',
      'Tiny crop intensely concentrated by noble rot, producing sweet wines of near-immortal longevity.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1967,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Chef-d\'œuvre de Sauternes', 'Sauternes masterpiece'),
    resume: Phrase(
      'Alternance idéale de brumes matinales du Ciron et d\'après-midis chauds : référence absolue du XXe siècle à Sauternes.',
      'Ideal rhythm of morning Ciron mists and warm sunny afternoons forged a 20th-century Sauternes benchmark.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 1988,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Tension & noblesse', 'Tension & nobility'),
    resume: Phrase(
      'Ouvre la célèbre trilogie 1988–1989–1990 avec un équilibre vif, ciselé et d\'une grande pureté de botrytis.',
      'Opened the celebrated 1988–1990 trilogy with crisp, chiseled acidity and pure noble rot.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2001,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Sommet contemporain', 'Modern benchmark'),
    resume: Phrase(
      'Développement parfait du botrytis en octobre : richesse extraordinaire équilibrée par une acidité électrique — référence moderne de Sauternes.',
      'Textbook October noble rot uniting extraordinary richness with electric acidity — Sauternes\' modern benchmark.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2007,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Aérien & ciselé', 'Lifted & chiseled'),
    resume: Phrase(
      'Botrytis pur et acidité étincelante donnant des liquoreux très aériens, d\'une fraîcheur et d\'une précision exemplaires.',
      'Pure noble rot and sparkling acidity yielded remarkably lifted, precise sweet wines.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2009,
    climat: ProfilClimatMillesime.solaire,
    badge: Phrase('Riche & somptueux', 'Rich & sumptuous'),
    resume: Phrase(
      'Automne chaud favorisant un botrytis intense : liquoreux opulents, confits et veloutés.',
      'Warm autumn fostered intense botrytis, delivering opulent, candied, velvety Sauternes.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2011,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Grand millésime botrytisé', 'Great botrytis vintage'),
    resume: Phrase(
      'Installation rapide et homogène de la pourriture noble dès septembre : liqueur dense et belle fraîcheur d\'agrume.',
      'Swift, even noble rot in September forged dense nectar balanced by crisp citrus zest.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
  ChroniqueMillesime(
    annee: 2015,
    climat: ProfilClimatMillesime.equilibre,
    badge: Phrase('Éclat & harmonie', 'Radiance & harmony'),
    resume: Phrase(
      'Pluies fin août suivies d\'un automne sec et lumineux : botrytis sain offrant ampleur, finesse et grande garde.',
      'Late-August rain followed by a bright dry autumn produced clean botrytis with grace and long ageing potential.',
    ),
    source: _srcCivb,
    sourceUrl: _urlCivb,
  ),
];
