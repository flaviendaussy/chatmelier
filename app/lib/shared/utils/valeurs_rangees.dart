import 'langue.dart';
import 'sans_accents.dart';

/// Les valeurs rangées en français dans les profils et les fiches — couleurs, styles,
/// aversions, régions, pays, continents —, affichées dans la langue de l'écran (V2.3 · H8).
///
/// La valeur rangée ne change jamais : le moteur de consensus, les filtres, le serveur et
/// les profils déjà enregistrés la lisent telle quelle. Seul l'affichage passe par ici.
/// Une valeur inconnue (saisie libre, appellation d'une fiche) s'affiche comme rangée.
String valeurAffichee(String valeur) => trDonnee(valeur.trim(), valeursRangeesEn);

/// Synonymes français désignant la même région à l'affichage (ex. « Val de Loire » saisi
/// par le profil et « Vallée de la Loire » appris depuis une fiche vin).
const Map<String, String> _synonymesAffichage = {
  'vallee de la loire': 'val de loire',
};

/// Affiche [valeurs] dans la langue de l'écran en supprimant les doublons, y compris ceux
/// qui se rejoignent après traduction (ex. « Val de Loire » et « Vallée de la Loire »).
List<String> valeursAfficheesUniques(Iterable<String> valeurs) {
  final vus = <String>{};
  final sortie = <String>[];
  for (final v in valeurs) {
    final propre = v.trim();
    if (propre.isEmpty) continue;
    final affichee = valeurAffichee(propre);
    final cle = sansAccents(affichee).trim();
    final canonique = _synonymesAffichage[cle] ?? cle;
    if (vus.add(canonique)) sortie.add(affichee);
  }
  return sortie;
}

/// Les autres langues viennent des catalogues, indexés par la valeur française.
const Map<String, String> valeursRangeesEn = {
  // Couleurs : palais de départ, apprentissage, convives d'une table.
  'Rouge': 'Red',
  'Blanc': 'White',
  'Rosé': 'Rosé',
  'Bulles': 'Sparkling',
  'Bulles / Champagne': 'Sparkling / Champagne',
  'Liquoreux / Dessert': 'Sweet / Dessert',
  'Vin Orange': 'Orange wine',

  // Styles proposés par l'éditeur du profil.
  'Rouge puissant & structuré': 'Powerful, structured red',
  'Rouge soyeux & fruité': 'Silky, fruity red',
  'Blanc sec minéral & tendu': 'Dry, taut, mineral white',
  'Blanc gras & aromatique': 'Rich, aromatic white',
  'Rosé de gastronomie': 'Food-friendly rosé',
  'Champagne & Effervescents': 'Champagne & sparkling wines',
  'Moelleux / Liquoreux': 'Sweet & dessert wines',
  'Vins Nature & Biodynamie': 'Natural & biodynamic wines',

  // Aversions : palais de départ, éditeur du profil, et libellés appris depuis les dégustations.
  'Trop tannique': 'Too tannic',
  'Trop boisé': 'Too oaky',
  'Trop acide': 'Too sharp',
  'Tanins trop astringents / râpeux': 'Harsh, drying tannins',
  'Tanins trop râpeux': 'Harsh, drying tannins',
  'Boisé ou vanille excessif': 'Too much oak or vanilla',
  'Boisé / vanillé excessif': 'Too much oak or vanilla',
  'Acidité agressive': 'Aggressive acidity',
  'Alcool trop chaleureux / lourd': 'Hot, heavy alcohol',
  'Vins lourds et trop alcoolisés': 'Heavy, overly alcoholic wines',
  'Vins trop légers / dilués': 'Wines too light / watery',
  'Manque de fruit': 'Lacks fruit',
  'Vins trop sucrés': 'Wines too sweet',
  'Sucre résiduel / Vins trop doux': 'Residual sugar / wines too sweet',
  'Notes végétales / poivron vert': 'Green, bell-pepper notes',
  'Vins industriels standardisés': 'Mass-produced, standardised wines',
  'Rapport qualité-prix décevant': 'Poor value for money',

  // Régions qui portent un autre nom hors de France ; les autres (Bordeaux, Alsace,
  // Champagne…) se disent partout de même.
  'Bourgogne': 'Burgundy',
  'Vallée du Rhône': 'Rhône Valley',
  'Rhône': 'Rhône',
  'Val de Loire': 'Loire Valley',
  'Vallée de la Loire': 'Loire Valley',
  'Loire': 'Loire',
  'Sud-Ouest': 'South-West France',
  'Corse': 'Corsica',
  'Jura & Savoie': 'Jura & Savoy',
  'Savoie': 'Savoy',
  'Bandol & Provence': 'Bandol & Provence',
  'Provence & Corse': 'Provence & Corsica',
  'Beaujolais & Alpes': 'Beaujolais & Alps',
  'Languedoc-Roussillon': 'Languedoc-Roussillon',
  'Gascogne': 'Gascony',
  'Normandie': 'Normandy',
  'Pays basque': 'Basque Country',
  'Toscane (Italie)': 'Tuscany (Italy)',
  'Piémont (Italie)': 'Piedmont (Italy)',
  'Rioja (Espagne)': 'Rioja (Spain)',
  'Ribera del Duero (Espagne)': 'Ribera del Duero (Spain)',
  'Napa Valley (USA)': 'Napa Valley (USA)',
  'Mendoza (Argentine)': 'Mendoza (Argentina)',
  'Toscane': 'Tuscany',
  'Piémont': 'Piedmont',
  'Vénétie': 'Veneto',
  'Sicile': 'Sicily',
  'Sardaigne': 'Sardinia',
  'Pouilles': 'Puglia',
  'Lombardie': 'Lombardy',
  'Ombrie': 'Umbria',
  'Campanie': 'Campania',
  'Andalousie': 'Andalusia',
  'Castille-et-León': 'Castile and León',
  'Catalogne': 'Catalonia',
  'Galice': 'Galicia',
  'Îles Canaries': 'Canary Islands',
  'Navarre': 'Navarra',
  'Californie': 'California',
  'Moselle': 'Mosel',
  'Santorin': 'Santorini',

  // Régions des appellations, telles que les Carnets Terroir et la recherche les nomment (24/12).
  'Lorraine': 'Lorraine',
  'Vendée': 'Vendée',
  'Lyonnais': 'Lyon area',
  'Auvergne': 'Auvergne',
  'Charentes': 'Charentes',
  'Vallée du Rhône Nord': 'Northern Rhône',
  'Vallée du Rhône Sud': 'Southern Rhône',
  'Aragon': 'Aragon',
  'Communauté valencienne': 'Valencian Community',
  'Murcie': 'Murcia',
  'Castille-La Manche': 'Castilla-La Mancha',
  'Estrémadure': 'Extremadura',
  'Pays Basque': 'Basque Country',
  'Abruzzes': 'Abruzzo',
  'Basilicate': 'Basilicata',
  'Calabre': 'Calabria',
  'Frioul-Vénétie Julienne': 'Friuli-Venezia Giulia',
  'Latium': 'Lazio',
  'Marches': 'Marche',
  'Trentin': 'Trentino',
  'Haut-Adige': 'Alto Adige',
  'Vallée d\'Aoste': 'Aosta Valley',
  'Émilie-Romagne': 'Emilia-Romagna',
  'Vénétie & Frioul': 'Veneto & Friuli',
  'Vénétie & Lombardie': 'Veneto & Lombardy',
  'Vallée du Douro': 'Douro Valley',
  'Péninsule de Setúbal': 'Setúbal Peninsula',
  'Île de Madère': 'Madeira',
  'Archipel des Açores': 'Azores',
  'Lisbonne': 'Lisbon',
  'Macédoine': 'Macedonia',
  'Péloponnèse': 'Peloponnese',
  'Cyclades': 'Cyclades',
  'Kakhétie': 'Kakheti',
  'Bade-Wurtemberg': 'Baden-Württemberg',
  'Bavière': 'Bavaria',
  'Rhénanie-Palatinat': 'Rhineland-Palatinate',
  'Vallée du Rhin': 'Rhine Valley',
  'Saxe': 'Saxony',
  'Saxe-Anhalt': 'Saxony-Anhalt',
  'Basse-Autriche': 'Lower Austria',
  'Styrie': 'Styria',
  'Istrie': 'Istria',
  'Dalmatie': 'Dalmatia',
  'Hongrie du Nord': 'Northern Hungary',
  'Hongrie du Sud': 'Southern Hungary',
  'Transdanubie occidentale': 'Western Transdanubia',
  'Transylvanie': 'Transylvania',
  'Munténie': 'Muntenia',
  'Vallée de la Strouma': 'Struma Valley',
  'Moravie du Sud': 'South Moravia',
  'Slovaquie du Sud': 'Southern Slovakia',
  'Petites Carpates': 'Little Carpathians',
  'Massif du Troodos': 'Troodos Mountains',
  'Vallée de la Moselle': 'Moselle Valley',
  'Canton de Vaud': 'Canton of Vaud',
  'Tessin': 'Ticino',
  'Grisons': 'Graubünden',
  'Suisse romande': 'French-speaking Switzerland',
  'Valais': 'Valais',
  'Cap-Occidental': 'Western Cape',
  'Nord-Ouest argentin': 'North-West Argentina',
  'Patagonie argentine': 'Argentine Patagonia',
  'Australie-Méridionale': 'South Australia',
  'Australie-Occidentale': 'Western Australia',
  'Nouvelle-Galles du Sud': 'New South Wales',
  'Tasmanie': 'Tasmania',
  'Colombie-Britannique': 'British Columbia',
  'Vallée Centrale': 'Central Valley',
  'Vallée de Colchagua': 'Colchagua Valley',
  'Île du Nord': 'North Island',
  'Île du Sud': 'South Island',
  'Façade atlantique': 'Atlantic coast',
  'Virginie': 'Virginia',
  'État de New York': 'New York State',
  'État de Washington': 'Washington State',

  // Pays, tels que les fiches les rangent.
  'France': 'France',
  'Italie': 'Italy',
  'Espagne': 'Spain',
  'Portugal': 'Portugal',
  'Allemagne': 'Germany',
  'Autriche': 'Austria',
  'Suisse': 'Switzerland',
  'Grèce': 'Greece',
  'Hongrie': 'Hungary',
  'Liban': 'Lebanon',
  'États-Unis': 'United States',
  'Chili': 'Chile',
  'Argentine': 'Argentina',
  'Australie': 'Australia',
  'Nouvelle-Zélande': 'New Zealand',
  'Afrique du Sud': 'South Africa',

  // Continents (filtre de la cave).
  'Europe': 'Europe',
  'Amériques': 'Americas',
  'Océanie': 'Oceania',
  'Afrique': 'Africa',
};
