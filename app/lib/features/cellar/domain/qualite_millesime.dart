/// La qualité d'un millésime, région par région (V3 — 46 zones, historique jusqu'à 1945 sur les grands
/// terroirs de garde) : un Bordeaux 2013 ne se garde pas comme un 2016, un Rhône Sud 2016 pas comme un
/// Rhône Nord 2017, un Bordeaux blanc sec 2021 pas comme un Bordeaux rouge 2021.
///
/// Elle sert à l'estimation locale (import Vivino/Excel, hors ligne, ajout rapide) et aux repères
/// envoyés au sommelier serveur (`ancre_du_vin.js`). Trois paliers seulement :
///  - précoce ou léger (× 0,85) : millésime frais, pluvieux, gelé ou délicat, à boire plus tôt ;
///  - classique (× 1,00) : tout ce qui n'est pas listé ;
///  - grande garde (× 1,15) : structure, équilibre et concentration hors norme.
///
/// Seuls les millésimes au consensus large des guides et interprofessions (BBR Vintage Chart, RVF,
/// Bettane & Desseauve, Jancis Robinson, Consorzi/CIVB/CIVC/CIVA) y figurent ; un millésime discuté
/// ou encore trop récent reste classique.
class QualiteMillesime {
  QualiteMillesime._();

  static const double precoce = 0.85;
  static const double classique = 1.0;
  static const double grandeGarde = 1.15;

  /// Par zone : (grandes années, années précoces).
  static const Map<String, (Set<int>, Set<int>)> _table = {
    // ═══════════════ FRANCE ═══════════════
    'bordeaux': (
      {
        1945, 1947, 1949, 1953, 1955, 1959, 1961, 1966, 1970, 1975, 1978, 1979,
        1982, 1985, 1986, 1988, 1989, 1990, 1996, 2000, 2005, 2009, 2010, 2015, 2016, 2018, 2019, 2020, 2022,
      },
      {1963, 1965, 1968, 1972, 1977, 1980, 1984, 1987, 1991, 1992, 1993, 1997, 2002, 2007, 2011, 2013, 2021, 2024},
    ),
    // Rive Droite (Pomerol, Saint-Émilion & satellites) : 1947, 1961, 1998 et 2001 historiques en Merlot/Cabernet Franc.
    'bordeaux_rive_droite': (
      {
        1945, 1947, 1949, 1950, 1953, 1955, 1959, 1961, 1964, 1970, 1971, 1975,
        1982, 1985, 1989, 1990, 1998, 2000, 2001, 2005, 2009, 2010, 2015, 2016, 2018, 2019, 2020, 2022,
      },
      {1963, 1965, 1968, 1972, 1977, 1980, 1984, 1987, 1991, 1992, 1993, 1997, 2002, 2007, 2011, 2013, 2021, 2024},
    ),
    // Bordeaux blancs secs (Pessac-Léognan, Graves) : les millésimes frais (2014, 2017, 2021, 2023) y brillent.
    'bordeaux_blanc': (
      {1989, 1990, 1996, 2000, 2001, 2007, 2009, 2010, 2014, 2017, 2020, 2021, 2023},
      {1991, 1992, 1997, 2003, 2018},
    ),
    // Sauternes & Barsac : suit son botrytis (1945, 1967, 2001, 2007, 2011, 2015 grands ; 2000, 2012 faibles).
    'sauternes': (
      {
        1945, 1947, 1949, 1955, 1959, 1967, 1971, 1975, 1976,
        1983, 1986, 1988, 1989, 1990, 1997, 2001, 2003, 2005, 2007, 2009, 2010, 2011, 2015,
      },
      {1964, 1972, 1974, 1984, 1987, 1991, 1992, 1993, 2000, 2012, 2018},
    ),
    'bourgogne': (
      {
        1945, 1947, 1949, 1953, 1955, 1959, 1961, 1962, 1966, 1969, 1971, 1976, 1978,
        1985, 1988, 1989, 1990, 1993, 1996, 1999, 2002, 2005, 2009, 2010, 2015, 2016, 2019, 2020, 2022,
      },
      {1965, 1968, 1975, 1977, 1984, 1986, 1987, 1991, 1992, 1994, 1997, 2004, 2007, 2011, 2013, 2014, 2021, 2024},
    ),
    // Blancs de Bourgogne & Chablis : 2014 et 2017 grands quand les rouges étaient légers.
    'bourgogne_blanc': (
      {1959, 1966, 1969, 1971, 1978, 1979, 1982, 1983, 1985, 1986, 1989, 1990, 1992, 1996, 2002, 2004, 2007, 2008, 2010, 2014, 2017, 2019, 2020, 2022},
      {1977, 1984, 1991, 1994, 2003, 2018, 2021, 2024},
    ),
    // Rhône Nord (Côte-Rôtie, Hermitage, Cornas, Saint-Joseph) : 1978, 1983, 1991 et 2017 très grands en Syrah.
    'rhone_nord': (
      {1970, 1971, 1976, 1978, 1979, 1982, 1983, 1985, 1988, 1989, 1990, 1991, 1995, 1998, 1999, 2001, 2005, 2009, 2010, 2015, 2016, 2017, 2019, 2020},
      {1972, 1975, 1977, 1980, 1984, 1987, 1992, 1993, 2002, 2008, 2013, 2014, 2021, 2024},
    ),
    // Rhône Sud (Châteauneuf-du-Pape, Gigondas…) : 1978, 1990, 1998, 2007, 2016, 2019, 2020 mythiques.
    'rhone_sud': (
      {1970, 1971, 1978, 1979, 1981, 1983, 1985, 1989, 1990, 1998, 2000, 2001, 2005, 2007, 2009, 2010, 2015, 2016, 2019, 2020},
      {1972, 1975, 1977, 1980, 1984, 1987, 1992, 1993, 2002, 2008, 2013, 2014, 2021, 2024},
    ),
    'champagne': (
      {
        1945, 1947, 1952, 1955, 1959, 1961, 1964, 1966, 1970, 1971, 1973, 1975, 1976, 1979,
        1982, 1985, 1988, 1989, 1990, 1995, 1996, 2002, 2004, 2008, 2012, 2013, 2018, 2019, 2022,
      },
      {1968, 1972, 1977, 1980, 1984, 1987, 1991, 1993, 1994, 1997, 2001, 2003, 2011, 2017, 2021},
    ),
    'loire': (
      {1970, 1971, 1975, 1976, 1978, 1979, 1982, 1983, 1985, 1989, 1990, 1995, 1996, 1997, 2002, 2005, 2007, 2010, 2014, 2018, 2019, 2020, 2022},
      {1972, 1974, 1977, 1980, 1984, 1992, 1993, 1994, 2001, 2013, 2021, 2024},
    ),
    'loire_doux': (
      {1970, 1971, 1975, 1976, 1978, 1979, 1982, 1983, 1985, 1989, 1990, 1995, 1996, 1997, 2002, 2005, 2007, 2009, 2010, 2015, 2018, 2020, 2022},
      {1972, 1974, 1977, 1980, 1992, 1993, 1994, 2001, 2013, 2021},
    ),
    'alsace': (
      {1971, 1975, 1976, 1979, 1981, 1983, 1985, 1988, 1989, 1990, 1995, 1997, 2001, 2002, 2005, 2007, 2008, 2010, 2019, 2020, 2022},
      {1972, 1977, 1980, 1984, 1991, 1994, 2003, 2013, 2014, 2021},
    ),
    'beaujolais': (
      {2005, 2009, 2015, 2018, 2019, 2020, 2022, 2023},
      {2004, 2007, 2008, 2012, 2013, 2021, 2024},
    ),
    'jura': (
      {1970, 1971, 1976, 1978, 1979, 1982, 1983, 1985, 1989, 1990, 1996, 2002, 2005, 2009, 2010, 2015, 2018, 2019, 2020, 2022},
      {1972, 1977, 1980, 1984, 1991, 1992, 2004, 2013, 2021, 2024},
    ),
    'savoie': (
      {2015, 2018, 2019, 2020, 2022},
      {2013, 2021, 2024},
    ),
    // Provence & Bandol (rouges uniquement : un millésime solaire n'allonge pas la garde d'un rosé).
    // Pilote historique étendu 1970–2024 (consensus Vins de Bandol, Domaine Tempier, Pibarnon, RVF).
    'provence': (
      {
        1970, 1978, 1979, 1982, 1983, 1985, 1988, 1989, 1990, 1995, 1996, 1998,
        2001, 2005, 2006, 2007, 2010, 2015, 2016, 2019, 2020, 2022,
      },
      {1984, 1987, 1991, 1992, 1993, 2002, 2008, 2013, 2014},
    ),
    'corse': (
      {2010, 2015, 2016, 2019, 2020, 2022},
      {2013, 2014, 2018},
    ),
    'languedoc': (
      {1998, 2001, 2007, 2010, 2015, 2016, 2017, 2019, 2020, 2022},
      {2002, 2004, 2013, 2021},
    ),
    'sud_ouest': (
      {1990, 1995, 2000, 2005, 2009, 2010, 2015, 2016, 2018, 2019, 2020, 2022},
      {1992, 1993, 2002, 2013, 2021, 2024},
    ),

    // ═══════════════ ITALIE ═══════════════
    'piemont': (
      {1947, 1955, 1958, 1961, 1964, 1967, 1970, 1971, 1974, 1978, 1979, 1982, 1985, 1988, 1989, 1990, 1996, 1999, 2001, 2004, 2006, 2010, 2013, 2016, 2019, 2021},
      {1972, 1976, 1977, 1981, 1984, 1991, 1992, 1994, 2002, 2014, 2024},
    ),
    'toscane': (
      {1945, 1955, 1961, 1964, 1970, 1971, 1975, 1977, 1979, 1982, 1985, 1988, 1990, 1997, 1999, 2001, 2004, 2006, 2010, 2015, 2016, 2019, 2021},
      {1972, 1976, 1984, 1991, 1992, 1994, 2002, 2014, 2024},
    ),
    'venetie': (
      {1988, 1990, 1995, 1997, 2000, 2004, 2006, 2009, 2011, 2015, 2016, 2019, 2021},
      {1992, 2002, 2014, 2024},
    ),
    'italie_sud': (
      {1999, 2001, 2006, 2007, 2010, 2014, 2016, 2019, 2020, 2021},
      {2002, 2017},
    ),

    // ═══════════════ ESPAGNE & PORTUGAL ═══════════════
    'rioja': (
      {1970, 1973, 1975, 1976, 1978, 1981, 1982, 1985, 1989, 1994, 1995, 2001, 2004, 2005, 2010, 2011, 2016, 2019, 2021},
      {1971, 1972, 1977, 1979, 1984, 1992, 1993, 1997, 2002, 2013},
    ),
    'ribera': (
      {1970, 1974, 1976, 1981, 1982, 1985, 1986, 1989, 1994, 1996, 2001, 2004, 2005, 2009, 2010, 2015, 2016, 2019, 2021, 2022},
      {1971, 1977, 1984, 1997, 2002, 2013},
    ),
    'priorat': (
      {1998, 2001, 2004, 2005, 2009, 2010, 2013, 2016, 2018, 2019, 2021},
      {2002, 2007, 2020},
    ),
    'espagne_atlantique': (
      {2010, 2015, 2016, 2019, 2020, 2021, 2022},
      {2013, 2014},
    ),
    'douro': (
      {2007, 2011, 2015, 2016, 2017, 2019, 2022},
      {1992, 1993, 1996, 1997, 2002, 2014},
    ),
    // Porto Vintage : les grandes déclarations générales (1945–2022).
    'porto': (
      {1945, 1948, 1955, 1960, 1963, 1966, 1970, 1975, 1977, 1983, 1985, 1994, 1997, 2000, 2003, 2007, 2009, 2011, 2016, 2017, 2018, 2020, 2022},
      {1971, 1972, 1984, 1993, 1998, 2002, 2014},
    ),

    // ═══════════════ EUROPE CENTRALE, NORD & MÉDITERRANÉE ═══════════════
    'moselle': (
      {1971, 1975, 1976, 1979, 1983, 1988, 1989, 1990, 2001, 2005, 2007, 2009, 2015, 2019, 2021, 2023},
      {1972, 1977, 1980, 1982, 1984, 1991, 2000, 2006, 2013, 2014},
    ),
    'allemagne_sud': (
      {2009, 2015, 2018, 2019, 2021, 2022},
      {2013, 2014},
    ),
    'autriche': (
      {1999, 2006, 2009, 2013, 2015, 2017, 2019, 2021, 2023},
      {1996, 2010, 2014},
    ),
    'tokaj': (
      {1993, 1999, 2000, 2003, 2006, 2013, 2017, 2019, 2021},
      {2010, 2014},
    ),
    'suisse': (
      {2009, 2015, 2018, 2019, 2020, 2022},
      {2013, 2021, 2024},
    ),
    'grece': (
      {2013, 2015, 2016, 2019, 2021, 2022},
      {2014, 2018},
    ),
    'angleterre': (
      {2009, 2010, 2014, 2018, 2020, 2022, 2023},
      {2012, 2021},
    ),
    'bekaa': (
      {1997, 1998, 1999, 2000, 2005, 2010, 2016, 2019, 2021},
      {2014},
    ),

    // ═══════════════ NOUVEAU MONDE ═══════════════
    'napa': (
      {1970, 1974, 1978, 1984, 1985, 1991, 1994, 1997, 2001, 2007, 2012, 2013, 2016, 2018, 2019, 2021, 2023},
      {1972, 1983, 1998, 2000, 2011, 2020},
    ),
    'sonoma': (
      {2007, 2012, 2013, 2016, 2018, 2019, 2021, 2023},
      {2011, 2020},
    ),
    'oregon_washington': (
      {2008, 2012, 2014, 2016, 2018, 2019, 2021, 2022, 2023},
      {2011, 2020},
    ),
    'barossa': (
      {1971, 1976, 1978, 1982, 1986, 1990, 1996, 1998, 2004, 2006, 2010, 2012, 2016, 2018, 2021, 2024},
      {1974, 1983, 2011, 2020},
    ),
    'australie_ouest_est': (
      {2007, 2011, 2014, 2017, 2018, 2020, 2022, 2023},
      {2006, 2021},
    ),
    'mendoza': (
      {2001, 2009, 2012, 2013, 2018, 2019, 2021, 2022, 2023},
      {2000, 2016},
    ),
    'chili': (
      {2001, 2005, 2007, 2009, 2013, 2018, 2019, 2021, 2022},
      {1998, 2000, 2002, 2016, 2017},
    ),
    'nouvelle_zelande': (
      {2009, 2013, 2014, 2018, 2019, 2020, 2021, 2024},
      {2011, 2012, 2017},
    ),
    'afrique_du_sud': (
      {2009, 2015, 2017, 2020, 2021, 2022, 2023},
      {2002, 2016},
    ),
  };

  /// La zone de la table d'une région de la base (`RegionVin.id`), ou nulle.
  static String? zoneDe(String? regionId) => switch (regionId) {
        'fr_medoc_crus' || 'fr_moulis_listrac' || 'fr_medoc_haut' ||
        'fr_pessac' || 'fr_graves' || 'fr_bordeaux_generique' || 'fr_sauternes' ||
        'fr_liquoreux_voisins' =>
          'bordeaux',
        'fr_satellites_libournais' || 'fr_saint_emilion' || 'fr_pomerol' =>
          'bordeaux_rive_droite',
        'fr_cote_de_nuits' || 'fr_cote_de_beaune' || 'fr_chablis_grand_cru' ||
        'fr_chablis' || 'fr_bourgogne_regional' || 'fr_cote_chalonnaise' =>
          'bourgogne',
        'fr_beaujolais_crus' => 'beaujolais',
        'fr_rhone_nord_village' || 'fr_rhone_nord' => 'rhone_nord',
        'fr_chateauneuf' || 'fr_gigondas' || 'fr_crus_rhone_sud' ||
        'fr_rhone_villages' || 'fr_tavel' =>
          'rhone_sud',
        'fr_jura' => 'jura',
        'fr_savoie' => 'savoie',
        'fr_bandol' || 'fr_provence' => 'provence',
        'fr_corse' => 'corse',
        'fr_languedoc' || 'fr_roussillon' => 'languedoc',
        'fr_sud_ouest' || 'fr_sud_ouest_fruite' || 'fr_jurancon' => 'sud_ouest',
        'fr_loire_sauvignon' || 'fr_loire_chenin' || 'fr_loire_layon' || 'fr_loire_rouge' || 'fr_loire_autres' ||
        'fr_muscadet' =>
          'loire',
        'fr_alsace_grand_cru' || 'fr_alsace' => 'alsace',
        'fr_champagne' => 'champagne',
        'it_barolo' || 'it_barbaresco' || 'it_langhe_nebbiolo' || 'it_piemonte_autres' || 'it_valtellina' => 'piemont',
        'it_rosso_montalcino' || 'it_brunello' || 'it_chianti_classico' || 'it_chianti' || 'it_bolgheri' => 'toscane',
        'it_amarone' || 'it_veneto' || 'it_nord_est' => 'venetie',
        'it_aglianico' || 'it_sicile' || 'it_pouilles' || 'it_abruzzes' || 'it_centre_iles' => 'italie_sud',
        'es_rioja' => 'rioja',
        'es_ribera' => 'ribera',
        'es_priorat' || 'es_montsant' || 'es_catalogne' => 'priorat',
        'es_galice' || 'es_castille' || 'es_monastrell' => 'espagne_atlantique',
        'pt_douro' || 'pt_dao_bairrada' || 'pt_alentejo' => 'douro',
        'pt_vintage_port' || 'pt_porto' => 'porto',
        'de_mosel' || 'de_rheingau' => 'moselle',
        'de_baden' => 'allemagne_sud',
        'at_wachau' || 'at_burgenland' => 'autriche',
        'hu_tokaj' || 'hu_autres' => 'tokaj',
        'ch_suisse' => 'suisse',
        'gr_santorin' || 'gr_nord' || 'gr_cretes_iles' => 'grece',
        'gb_sparkling' || 'gb_tranquille' => 'angleterre',
        'lb_bekaa' => 'bekaa',
        'us_napa' => 'napa',
        'us_sonoma' => 'sonoma',
        'us_oregon_washington' || 'us_autres' => 'oregon_washington',
        'ar_mendoza' || 'ar_salta' => 'mendoza',
        'cl_maipo' || 'cl_colchagua' || 'cl_cotier' => 'chili',
        'au_barossa' || 'au_coonawarra' => 'barossa',
        'au_margaret_victoria' => 'australie_ouest_est',
        'nz_marlborough' || 'nz_otago' => 'nouvelle_zelande',
        'za_stellenbosch' || 'za_swartland' => 'afrique_du_sud',
        _ => null,
      };

  /// Grandes années recensées pour cette zone (utile aussi pour la fiche Terroir / Appellation).
  static List<int> grandesAnnees(String? regionId, {String? couleur}) {
    final zone = _zoneEffective(regionId, couleur: couleur);
    if (zone == null) return const [];
    final list = _table[zone]!.$1.toList()..sort();
    return list;
  }

  /// Millésimes précoces ou délicats recensés pour cette zone (pour la frise du Carnet Terroir).
  static List<int> anneesPrecoces(String? regionId, {String? couleur}) {
    final zone = _zoneEffective(regionId, couleur: couleur);
    if (zone == null) return const [];
    final list = _table[zone]!.$2.toList()..sort();
    return list;
  }

  /// Zone effective (tenant compte de la couleur : blanc, doux, rouge…), exposée pour
  /// associer exactement les chroniques météo/style des millésimes du Carnet Terroir.
  static String? zoneEffectiveDe(String? regionId, {String? couleur}) =>
      _zoneEffective(regionId, couleur: couleur);

  static String? _zoneEffective(String? regionId, {String? couleur}) {
    var zone = zoneDe(regionId);
    if (regionId == 'fr_sauternes' ||
        ((zone == 'bordeaux' || zone == 'bordeaux_rive_droite') && couleur == 'sweet')) {
      zone = 'sauternes';
    } else if (zone == 'bordeaux' && couleur == 'white') {
      zone = 'bordeaux_blanc';
    }
    if (regionId == 'fr_chablis' ||
        regionId == 'fr_chablis_grand_cru' ||
        (zone == 'bourgogne' && (couleur == 'white' || couleur == 'sparkling'))) {
      zone = 'bourgogne_blanc';
    }
    if (regionId == 'fr_loire_layon' || (zone == 'loire' && couleur == 'sweet')) zone = 'loire_doux';
    // Un millésime solaire ne prolonge pas un rosé de Provence, Corse ou Languedoc, ni un blanc de la Bekaa.
    if ((zone == 'provence' || zone == 'languedoc' || zone == 'corse' || zone == 'bekaa') &&
        couleur != null &&
        couleur != 'red') {
      return null;
    }
    if (zone == 'porto' && couleur != null && couleur != 'fortified') return null;
    return zone;
  }

  /// Le facteur de garde du [millesime] dans la région [regionId] : 0,85, 1 ou 1,15. [couleur] ('red',
  /// 'white', 'sweet'…) départage les zones où rouges, blancs et liquoreux n'ont pas les mêmes années.
  static double facteur(String? regionId, int? millesime, {String? couleur}) {
    final zone = _zoneEffective(regionId, couleur: couleur);
    if (zone == null || millesime == null) return classique;
    final (grandes, precoces) = _table[zone]!;
    if (grandes.contains(millesime)) return grandeGarde;
    if (precoces.contains(millesime)) return precoce;
    return classique;
  }
}
