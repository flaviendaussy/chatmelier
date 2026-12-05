/// La qualité d'un millésime, région par région (04/12) : un Bordeaux 2013 ne se garde pas comme un 2016.
///
/// Elle ne sert qu'à l'estimation locale (import, hors ligne, ajout rapide), quand ni la personne, ni une
/// recherche, ni le sommelier n'ont donné de fenêtre. Trois paliers seulement, assez larges pour ne pas
/// prétendre à une précision qu'une table ne peut pas avoir :
///  - précoce ou léger (× 0,85) : millésime frais, pluvieux ou gelé, à boire plus tôt ;
///  - classique (× 1) : tout ce qui n'est pas listé ;
///  - grande garde (× 1,15) : structure et concentration hors norme.
///
/// Seuls les millésimes au consensus large des guides (RVF, Bettane & Desseauve, Jancis Robinson, Wine
/// Spectator) y figurent ; un millésime discuté reste classique.
class QualiteMillesime {
  QualiteMillesime._();

  static const double precoce = 0.85;
  static const double classique = 1.0;
  static const double grandeGarde = 1.15;

  /// Par zone : (grandes années, années précoces).
  static const Map<String, (Set<int>, Set<int>)> _table = {
    'bordeaux': (
      {1990, 1996, 2000, 2005, 2009, 2010, 2015, 2016, 2018, 2019, 2020, 2022},
      {1991, 1992, 1993, 1997, 2002, 2007, 2011, 2013, 2021, 2024},
    ),
    'bourgogne': (
      {1990, 1996, 1999, 2002, 2005, 2010, 2015, 2019, 2020},
      {1991, 1992, 1994, 1997, 2004, 2007, 2011, 2013, 2014, 2021, 2024},
    ),
    'rhone': (
      {1990, 1999, 2001, 2005, 2009, 2010, 2015, 2016, 2019},
      {1992, 1993, 2002, 2008, 2013, 2014, 2021, 2024},
    ),
    // Le Sauternes suit son botrytis, pas le millésime des rouges : 2007 et 2011 grands, 2000 et 2012
    // pluvieux (05/12).
    'sauternes': (
      {1990, 1997, 2001, 2005, 2007, 2009, 2010, 2011, 2015},
      {1991, 1992, 1993, 2000, 2012},
    ),
    // Les blancs de Bourgogne et de Chablis : 2014 et 2017 grands, quand les rouges étaient légers (05/12).
    'bourgogne_blanc': (
      {1996, 2002, 2008, 2010, 2014, 2017, 2020},
      {2003, 2021, 2024},
    ),
    'champagne': (
      {1990, 1995, 1996, 2002, 2004, 2008, 2012, 2019},
      {1991, 1993, 1994, 1997, 2001, 2003, 2011, 2017, 2021},
    ),
    'piemont': (
      {1990, 1996, 1999, 2001, 2004, 2006, 2010, 2013, 2016, 2019, 2021},
      {1991, 1992, 1994, 2002, 2014, 2024},
    ),
    'toscane': (
      {1990, 1997, 1999, 2001, 2004, 2006, 2010, 2015, 2016, 2019},
      {1991, 1992, 1994, 2002, 2014, 2024},
    ),
    'rioja': (
      {1994, 1995, 2001, 2004, 2005, 2010, 2016, 2019},
      {1992, 1993, 1997, 2002, 2013},
    ),
    'ribera': (
      {1994, 1996, 2001, 2004, 2015, 2016, 2019},
      {1997, 2002, 2013},
    ),
    'napa': (
      {1991, 1994, 1997, 2001, 2007, 2012, 2013, 2016, 2018, 2019},
      {1998, 2000, 2011, 2020},
    ),
    'barossa': (
      {1990, 1996, 1998, 2004, 2006, 2010, 2012, 2018, 2021},
      {2011},
    ),
    'moselle': (
      {1990, 2001, 2005, 2015, 2019},
      {1991, 2000, 2006, 2013, 2014},
    ),
  };

  /// La zone de la table d'une région de la base (`RegionVin.id`), ou nulle.
  static String? zoneDe(String? regionId) => switch (regionId) {
        'fr_medoc_crus' || 'fr_moulis_listrac' || 'fr_medoc_haut' || 'fr_satellites_libournais' || 'fr_saint_emilion' ||
        'fr_pomerol' || 'fr_pessac' || 'fr_graves' || 'fr_bordeaux_generique' || 'fr_sauternes' ||
        'fr_liquoreux_voisins' =>
          'bordeaux',
        'fr_cote_de_nuits' || 'fr_cote_de_beaune' || 'fr_chablis' || 'fr_bourgogne_regional' || 'fr_cote_chalonnaise' =>
          'bourgogne',
        'fr_rhone_nord_village' || 'fr_rhone_nord' || 'fr_chateauneuf' || 'fr_gigondas' || 'fr_crus_rhone_sud' ||
        'fr_rhone_villages' =>
          'rhone',
        'fr_champagne' => 'champagne',
        'it_barolo' || 'it_barbaresco' || 'it_langhe_nebbiolo' || 'it_piemonte_autres' => 'piemont',
        'it_rosso_montalcino' || 'it_brunello' || 'it_chianti' || 'it_bolgheri' => 'toscane',
        'es_rioja' => 'rioja',
        'es_ribera' => 'ribera',
        'us_napa' => 'napa',
        'au_barossa' => 'barossa',
        'de_mosel' => 'moselle',
        _ => null,
      };

  /// Le facteur de garde du [millesime] dans la région [regionId] : 0,85, 1 ou 1,15. [couleur] ('red',
  /// 'white', 'sweet'…) départage les zones où rouges, blancs et liquoreux n'ont pas les mêmes années.
  static double facteur(String? regionId, int? millesime, {String? couleur}) {
    var zone = zoneDe(regionId);
    if (regionId == 'fr_sauternes' || (zone == 'bordeaux' && couleur == 'sweet')) zone = 'sauternes';
    if (regionId == 'fr_chablis' || (zone == 'bourgogne' && (couleur == 'white' || couleur == 'sparkling'))) {
      zone = 'bourgogne_blanc';
    }
    if (zone == null || millesime == null) return classique;
    final (grandes, precoces) = _table[zone]!;
    if (grandes.contains(millesime)) return grandeGarde;
    if (precoces.contains(millesime)) return precoce;
    return classique;
  }
}
