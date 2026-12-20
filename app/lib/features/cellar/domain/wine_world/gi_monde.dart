import '../../../../shared/utils/sans_accents.dart';
import 'wine_world.dart';

/// Une Indication Géographique viticole officielle hors Union européenne :
/// - AVA américaine (Alcohol and Tobacco Tax and Trade Bureau — TTB, domaine public),
/// - GI australienne (Wine Australia Register of Protected GIs),
/// - GI néo-zélandaise (IPONZ Geographical Indications Register),
/// - DO chilienne (SAG — Servicio Agrícola y Ganadero),
/// - IG / DOC argentine (INV — Instituto Nacional de Vitivinicultura),
/// - WO sud-africaine (SAWIS — Wine of Origin),
/// - AOC suisse (OFAG),
/// - VQA canadienne, GI japonaise (NTA) et régions d'origine reconnues.
///
/// Complète [AopEurope] (1 177 AOP UE) : chaque entrée pointe vers sa région mère de
/// [WineWorld] ([regionId]) pour hériter automatiquement de son profil de garde, de son
/// élevage typique et de sa table de millésimes ([QualiteMillesime]).
class GiMondeEntree {
  /// Identifiant canonique (ex. `US-AVA-OAKVILLE`, `AU-GI-MARGARET-RIVER`, `CL-DO-APALTA`).
  final String id;

  /// Nom officiel de l'indication géographique.
  final String nom;

  /// Type officiel : `AVA`, `GI`, `DO`, `IG`, `DOC`, `WO`, `AOC`, `VQA`.
  final String type;

  /// Pays normalisé en français (`États-Unis`, `Australie`, `Chili`, `Argentine`…).
  final String pays;

  /// Identifiant de la région mère dans [WineWorld] (`us_napa`, `cl_colchagua`, etc.).
  final String regionId;

  /// Variantes d'écriture et sous-dénominations usuelles.
  final List<String> alias;

  /// Cépages rouges emblématiques de cette indication géographique.
  final List<String> cepagesRouge;

  /// Cépages blancs emblématiques de cette indication géographique.
  final List<String> cepagesBlanc;

  const GiMondeEntree(
    this.id,
    this.nom,
    this.type,
    this.pays,
    this.regionId, {
    this.alias = const [],
    this.cepagesRouge = const [],
    this.cepagesBlanc = const [],
  });

  List<String> cepagesPour(String? couleur) {
    switch (couleur) {
      case 'red' || 'rose':
        return cepagesRouge;
      case 'white' || 'orange':
        return cepagesBlanc;
      default:
        if (cepagesRouge.isNotEmpty && cepagesBlanc.isEmpty) return cepagesRouge;
        if (cepagesBlanc.isNotEmpty && cepagesRouge.isEmpty) return cepagesBlanc;
        return const [];
    }
  }
}

/// Index rapide en Dart pur des indications géographiques viticoles officielles hors UE.
class GiMonde {
  GiMonde._();

  static final _horsDesMots = RegExp(r'[^a-z0-9]+');
  static String _norm(String? s) =>
      s == null || s.isEmpty ? '' : sansAccents(s).replaceAll(_horsDesMots, ' ').trim();

  static const Set<String> _ambigusEnNomLibre = {
    'orange', 'bendigo', 'nelson', 'elgin', 'darling', 'wellington', 'aigle', 'vaud',
    'valais', 'geneve', 'pirque', 'maule', 'maipo', 'maipu', 'elqui', 'itata', 'lodi',
    'oakville', 'calistoga', 'yountville', 'chalone', 'sonoma', 'napa', 'oregon',
    'monticello', 'virginia', 'ontario', 'hokkaido', 'nagano', 'yamanashi', 'garzon',
    'mudgee', 'geelong', 'clare', 'eden', 'robertson', 'paarl', 'elim', 'fechy',
    'chablais', 'lavaux', 'salta', 'san juan', 'mendoza', 'curico', 'rapel', 'colchagua',
    'casablanca', 'san antonio', 'leyda', 'limari', 'maldonado', 'canelones',
  };

  static const List<GiMondeEntree> toutes = [
    // ═══════════════ ÉTATS-UNIS (TTB AVA) ═══════════════
    // Napa Valley & ses 16 sous-AVA officielles
    GiMondeEntree('US-AVA-NAPA-VALLEY', 'Napa Valley', 'AVA', 'États-Unis', 'us_napa',
        cepagesRouge: ['Cabernet Sauvignon', 'Merlot'], cepagesBlanc: ['Chardonnay', 'Sauvignon Blanc']),
    GiMondeEntree('US-AVA-OAKVILLE', 'Oakville', 'AVA', 'États-Unis', 'us_napa',
        cepagesRouge: ['Cabernet Sauvignon', 'Merlot'], cepagesBlanc: ['Sauvignon Blanc']),
    GiMondeEntree('US-AVA-RUTHERFORD', 'Rutherford', 'AVA', 'États-Unis', 'us_napa',
        cepagesRouge: ['Cabernet Sauvignon', 'Merlot'], cepagesBlanc: ['Sauvignon Blanc']),
    GiMondeEntree('US-AVA-STAGS-LEAP', 'Stags Leap District', 'AVA', 'États-Unis', 'us_napa',
        alias: ['stags leap'], cepagesRouge: ['Cabernet Sauvignon', 'Merlot']),
    GiMondeEntree('US-AVA-HOWELL-MOUNTAIN', 'Howell Mountain', 'AVA', 'États-Unis', 'us_napa',
        cepagesRouge: ['Cabernet Sauvignon', 'Zinfandel']),
    GiMondeEntree('US-AVA-MOUNT-VEEDER', 'Mount Veeder', 'AVA', 'États-Unis', 'us_napa',
        alias: ['mt veeder'], cepagesRouge: ['Cabernet Sauvignon', 'Merlot'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-SPRING-MOUNTAIN', 'Spring Mountain District', 'AVA', 'États-Unis', 'us_napa',
        alias: ['spring mountain'], cepagesRouge: ['Cabernet Sauvignon', 'Merlot']),
    GiMondeEntree('US-AVA-DIAMOND-MOUNTAIN', 'Diamond Mountain District', 'AVA', 'États-Unis', 'us_napa',
        alias: ['diamond mountain'], cepagesRouge: ['Cabernet Sauvignon']),
    GiMondeEntree('US-AVA-ATLAS-PEAK', 'Atlas Peak', 'AVA', 'États-Unis', 'us_napa',
        cepagesRouge: ['Cabernet Sauvignon']),
    GiMondeEntree('US-AVA-ST-HELENA', 'St. Helena', 'AVA', 'États-Unis', 'us_napa',
        alias: ['saint helena'], cepagesRouge: ['Cabernet Sauvignon', 'Zinfandel']),
    GiMondeEntree('US-AVA-CALISTOGA', 'Calistoga', 'AVA', 'États-Unis', 'us_napa',
        cepagesRouge: ['Cabernet Sauvignon', 'Zinfandel']),
    GiMondeEntree('US-AVA-YOUNTVILLE', 'Yountville', 'AVA', 'États-Unis', 'us_napa',
        cepagesRouge: ['Cabernet Sauvignon', 'Merlot']),
    GiMondeEntree('US-AVA-OAK-KNOLL', 'Oak Knoll District of Napa Valley', 'AVA', 'États-Unis', 'us_napa',
        alias: ['oak knoll district', 'oak knoll'], cepagesRouge: ['Cabernet Sauvignon', 'Merlot'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-COOMBSVILLE', 'Coombsville', 'AVA', 'États-Unis', 'us_napa',
        cepagesRouge: ['Cabernet Sauvignon', 'Merlot']),
    GiMondeEntree('US-AVA-CHILES-VALLEY', 'Chiles Valley', 'AVA', 'États-Unis', 'us_napa',
        cepagesRouge: ['Cabernet Sauvignon', 'Zinfandel']),
    GiMondeEntree('US-AVA-WILD-HORSE-VALLEY', 'Wild Horse Valley', 'AVA', 'États-Unis', 'us_napa',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    // Sonoma & Côte Californienne
    GiMondeEntree('US-AVA-LOS-CARNEROS', 'Los Carneros', 'AVA', 'États-Unis', 'us_sonoma',
        alias: ['carneros'], cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-RUSSIAN-RIVER', 'Russian River Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir', 'Zinfandel'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-SONOMA-COAST', 'Sonoma Coast', 'AVA', 'États-Unis', 'us_sonoma',
        alias: ['west sonoma coast'], cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-FORT-ROSS-SEAVIEW', 'Fort Ross-Seaview', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-DRY-CREEK-VALLEY', 'Dry Creek Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Zinfandel', 'Cabernet Sauvignon'], cepagesBlanc: ['Sauvignon Blanc']),
    GiMondeEntree('US-AVA-ALEXANDER-VALLEY', 'Alexander Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Cabernet Sauvignon', 'Zinfandel'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-CHALK-HILL', 'Chalk Hill', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Cabernet Sauvignon'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-KNIGHTS-VALLEY', 'Knights Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Cabernet Sauvignon']),
    GiMondeEntree('US-AVA-MOON-MOUNTAIN', 'Moon Mountain District Sonoma County', 'AVA', 'États-Unis', 'us_sonoma',
        alias: ['moon mountain'], cepagesRouge: ['Cabernet Sauvignon', 'Zinfandel']),
    GiMondeEntree('US-AVA-PETALUMA-GAP', 'Petaluma Gap', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-BENNETT-VALLEY', 'Bennett Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Syrah', 'Pinot Noir', 'Merlot']),
    GiMondeEntree('US-AVA-GREEN-VALLEY-RRV', 'Green Valley of Russian River Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-ROCKPILE', 'Rockpile', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Zinfandel', 'Petite Sirah', 'Syrah']),
    GiMondeEntree('US-AVA-SONOMA-MOUNTAIN', 'Sonoma Mountain', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Cabernet Sauvignon', 'Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-SONOMA-VALLEY', 'Sonoma Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Cabernet Sauvignon', 'Zinfandel'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-ANDERSON-VALLEY', 'Anderson Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay', 'Riesling', 'Gewurztraminer']),
    GiMondeEntree('US-AVA-MENDOCINO-RIDGE', 'Mendocino Ridge', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir', 'Zinfandel']),
    GiMondeEntree('US-AVA-SANTA-CRUZ-MOUNTAINS', 'Santa Cruz Mountains', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Cabernet Sauvignon', 'Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-STA-RITA-HILLS', 'Sta. Rita Hills', 'AVA', 'États-Unis', 'us_sonoma',
        alias: ['santa rita hills'], cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-SANTA-YNEZ-VALLEY', 'Santa Ynez Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Syrah', 'Grenache', 'Cabernet Sauvignon'], cepagesBlanc: ['Sauvignon Blanc', 'Chardonnay']),
    GiMondeEntree('US-AVA-BALLARD-CANYON', 'Ballard Canyon', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Syrah', 'Grenache']),
    GiMondeEntree('US-AVA-HAPPY-CANYON', 'Happy Canyon of Santa Barbara', 'AVA', 'États-Unis', 'us_sonoma',
        alias: ['happy canyon'], cepagesRouge: ['Cabernet Sauvignon', 'Merlot'], cepagesBlanc: ['Sauvignon Blanc']),
    GiMondeEntree('US-AVA-SANTA-MARIA-VALLEY', 'Santa Maria Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-PASO-ROBLES', 'Paso Robles', 'AVA', 'États-Unis', 'us_sonoma',
        alias: ['adelaida district', 'willow creek district', 'templeton gap'],
        cepagesRouge: ['Cabernet Sauvignon', 'Syrah', 'Grenache', 'Mourvèdre', 'Zinfandel']),
    GiMondeEntree('US-AVA-EDNA-VALLEY', 'Edna Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-ARROYO-GRANDE', 'Arroyo Grande Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-SANTA-LUCIA-HIGHLANDS', 'Santa Lucia Highlands', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-CHALONE', 'Chalone', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay', 'Chenin Blanc']),
    GiMondeEntree('US-AVA-LIVERMORE-VALLEY', 'Livermore Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Cabernet Sauvignon', 'Petite Sirah'], cepagesBlanc: ['Chardonnay', 'Sauvignon Blanc']),
    GiMondeEntree('US-AVA-SIERRA-FOOTHILLS', 'Sierra Foothills', 'AVA', 'États-Unis', 'us_sonoma',
        alias: ['amador county', 'el dorado', 'shenandoah valley'], cepagesRouge: ['Zinfandel', 'Syrah', 'Barbera']),
    GiMondeEntree('US-AVA-LODI', 'Lodi', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Zinfandel', 'Cabernet Sauvignon', 'Petite Sirah']),
    GiMondeEntree('US-AVA-TEMECULA-VALLEY', 'Temecula Valley', 'AVA', 'États-Unis', 'us_sonoma',
        cepagesRouge: ['Cabernet Sauvignon', 'Syrah']),
    // Oregon (Willamette Valley & sous-AVAs)
    GiMondeEntree('US-AVA-WILLAMETTE-VALLEY', 'Willamette Valley', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay', 'Pinot Gris']),
    GiMondeEntree('US-AVA-DUNDEE-HILLS', 'Dundee Hills', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-EOLA-AMITY-HILLS', 'Eola-Amity Hills', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('US-AVA-RIBBON-RIDGE', 'Ribbon Ridge', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir']),
    GiMondeEntree('US-AVA-CHEHALEM-MOUNTAINS', 'Chehalem Mountains', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay', 'Pinot Gris']),
    GiMondeEntree('US-AVA-YAMHILL-CARLTON', 'Yamhill-Carlton', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir']),
    GiMondeEntree('US-AVA-MCMINNVILLE', 'McMinnville', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir']),
    GiMondeEntree('US-AVA-VAN-DUZER', 'Van Duzer Corridor', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir']),
    GiMondeEntree('US-AVA-ROCKS-DISTRICT', 'The Rocks District of Milton-Freewater', 'AVA', 'États-Unis', 'us_oregon_washington',
        alias: ['rocks district', 'milton freewater'], cepagesRouge: ['Syrah', 'Grenache']),
    GiMondeEntree('US-AVA-ROGUE-VALLEY', 'Rogue Valley', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir', 'Syrah', 'Tempranillo']),
    GiMondeEntree('US-AVA-UMPQUA-VALLEY', 'Umpqua Valley', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir', 'Tempranillo']),
    // Washington State
    GiMondeEntree('US-AVA-COLUMBIA-VALLEY', 'Columbia Valley', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Cabernet Sauvignon', 'Merlot', 'Syrah'], cepagesBlanc: ['Riesling', 'Chardonnay']),
    GiMondeEntree('US-AVA-WALLA-WALLA', 'Walla Walla Valley', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Syrah', 'Cabernet Sauvignon', 'Merlot']),
    GiMondeEntree('US-AVA-RED-MOUNTAIN', 'Red Mountain', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Cabernet Sauvignon', 'Syrah', 'Merlot']),
    GiMondeEntree('US-AVA-YAKIMA-VALLEY', 'Yakima Valley', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Cabernet Sauvignon', 'Merlot', 'Syrah'], cepagesBlanc: ['Chardonnay', 'Riesling']),
    GiMondeEntree('US-AVA-HORSE-HEAVEN-HILLS', 'Horse Heaven Hills', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Cabernet Sauvignon', 'Merlot', 'Syrah']),
    GiMondeEntree('US-AVA-WAHLUKE-SLOPE', 'Wahluke Slope', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Cabernet Sauvignon', 'Syrah', 'Merlot']),
    GiMondeEntree('US-AVA-COLUMBIA-GORGE', 'Columbia Gorge', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Riesling', 'Chardonnay']),
    GiMondeEntree('US-AVA-ROYAL-SLOPE', 'Royal Slope', 'AVA', 'États-Unis', 'us_oregon_washington',
        cepagesRouge: ['Syrah', 'Cabernet Sauvignon'], cepagesBlanc: ['Chardonnay']),
    // New York, Virginie, Texas
    GiMondeEntree('US-AVA-FINGER-LAKES', 'Finger Lakes', 'AVA', 'États-Unis', 'us_autres',
        alias: ['seneca lake', 'cayuga lake', 'keuka lake'],
        cepagesRouge: ['Cabernet Franc', 'Pinot Noir'], cepagesBlanc: ['Riesling', 'Chardonnay']),
    GiMondeEntree('US-AVA-LONG-ISLAND', 'Long Island', 'AVA', 'États-Unis', 'us_autres',
        alias: ['north fork of long island'], cepagesRouge: ['Merlot', 'Cabernet Franc'], cepagesBlanc: ['Chardonnay', 'Sauvignon Blanc']),
    GiMondeEntree('US-AVA-MONTICELLO', 'Monticello', 'AVA', 'États-Unis', 'us_autres',
        cepagesRouge: ['Cabernet Franc', 'Petit Verdot'], cepagesBlanc: ['Viognier', 'Chardonnay']),
    GiMondeEntree('US-AVA-TEXAS-HILL-COUNTRY', 'Texas Hill Country', 'AVA', 'États-Unis', 'us_autres',
        cepagesRouge: ['Tempranillo', 'Mourvèdre', 'Sangiovese']),
    GiMondeEntree('US-AVA-TEXAS-HIGH-PLAINS', 'Texas High Plains', 'AVA', 'États-Unis', 'us_autres',
        cepagesRouge: ['Tempranillo', 'Cabernet Sauvignon', 'Mourvèdre']),

    // ═══════════════ AUSTRALIE (Wine Australia GI) ═══════════════
    GiMondeEntree('AU-GI-BAROSSA-VALLEY', 'Barossa Valley', 'GI', 'Australie', 'au_barossa',
        cepagesRouge: ['Shiraz', 'Grenache', 'Mourvèdre'], cepagesBlanc: ['Sémillon']),
    GiMondeEntree('AU-GI-EDEN-VALLEY', 'Eden Valley', 'GI', 'Australie', 'au_barossa',
        alias: ['high eden'], cepagesRouge: ['Shiraz'], cepagesBlanc: ['Riesling']),
    GiMondeEntree('AU-GI-CLARE-VALLEY', 'Clare Valley', 'GI', 'Australie', 'au_barossa',
        alias: ['polish hill river', 'watervale'], cepagesRouge: ['Shiraz', 'Cabernet Sauvignon'], cepagesBlanc: ['Riesling']),
    GiMondeEntree('AU-GI-COONAWARRA', 'Coonawarra', 'GI', 'Australie', 'au_coonawarra',
        cepagesRouge: ['Cabernet Sauvignon', 'Shiraz']),
    GiMondeEntree('AU-GI-MCLAREN-VALE', 'McLaren Vale', 'GI', 'Australie', 'au_coonawarra',
        cepagesRouge: ['Shiraz', 'Grenache', 'Cabernet Sauvignon']),
    GiMondeEntree('AU-GI-ADELAIDE-HILLS', 'Adelaide Hills', 'GI', 'Australie', 'au_coonawarra',
        alias: ['piccadilly valley', 'lenswood'], cepagesRouge: ['Pinot Noir', 'Shiraz'], cepagesBlanc: ['Sauvignon Blanc', 'Chardonnay']),
    GiMondeEntree('AU-GI-LANGHORNE-CREEK', 'Langhorne Creek', 'GI', 'Australie', 'au_coonawarra',
        cepagesRouge: ['Cabernet Sauvignon', 'Shiraz']),
    GiMondeEntree('AU-GI-WRATTONBULLY', 'Wrattonbully', 'GI', 'Australie', 'au_coonawarra',
        cepagesRouge: ['Cabernet Sauvignon', 'Shiraz']),
    GiMondeEntree('AU-GI-PADTHAWAY', 'Padthaway', 'GI', 'Australie', 'au_coonawarra',
        cepagesRouge: ['Shiraz', 'Cabernet Sauvignon'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('AU-GI-MARGARET-RIVER', 'Margaret River', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Cabernet Sauvignon', 'Merlot'], cepagesBlanc: ['Chardonnay', 'Sauvignon Blanc', 'Sémillon']),
    GiMondeEntree('AU-GI-GREAT-SOUTHERN', 'Great Southern', 'GI', 'Australie', 'au_margaret_victoria',
        alias: ['frankland river', 'mount barker', 'porongurup', 'denmark'],
        cepagesRouge: ['Shiraz', 'Cabernet Sauvignon', 'Pinot Noir'], cepagesBlanc: ['Riesling', 'Chardonnay']),
    GiMondeEntree('AU-GI-YARRA-VALLEY', 'Yarra Valley', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Pinot Noir', 'Cabernet Sauvignon', 'Shiraz'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('AU-GI-MORNINGTON-PENINSULA', 'Mornington Peninsula', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay', 'Pinot Gris']),
    GiMondeEntree('AU-GI-GEELONG', 'Geelong', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Pinot Noir', 'Shiraz'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('AU-GI-HEATHCOTE', 'Heathcote', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Shiraz']),
    GiMondeEntree('AU-GI-MACEDON-RANGES', 'Macedon Ranges', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('AU-GI-BEECHWORTH', 'Beechworth', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Shiraz', 'Nebbiolo'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('AU-GI-GRAMPIANS', 'Grampians', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Shiraz']),
    GiMondeEntree('AU-GI-RUTHERGLEN', 'Rutherglen', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Shiraz', 'Durif'], cepagesBlanc: ['Muscat']),
    GiMondeEntree('AU-GI-HUNTER-VALLEY', 'Hunter Valley', 'GI', 'Australie', 'au_margaret_victoria',
        alias: ['hunter'], cepagesRouge: ['Shiraz'], cepagesBlanc: ['Sémillon', 'Chardonnay']),
    GiMondeEntree('AU-GI-CANBERRA-DISTRICT', 'Canberra District', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Shiraz'], cepagesBlanc: ['Riesling']),
    GiMondeEntree('AU-GI-ORANGE', 'Orange', 'GI', 'Australie', 'au_margaret_victoria',
        cepagesRouge: ['Shiraz', 'Cabernet Sauvignon'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('AU-GI-TASMANIA', 'Tasmania', 'GI', 'Australie', 'au_margaret_victoria',
        alias: ['tamar valley', 'coal river valley', 'tasmanie'],
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay', 'Riesling']),

    // ═══════════════ NOUVELLE-ZÉLANDE (IPONZ GI) ═══════════════
    GiMondeEntree('NZ-GI-MARLBOROUGH', 'Marlborough', 'GI', 'Nouvelle-Zélande', 'nz_marlborough',
        alias: ['awatere valley', 'wairau valley', 'southern valleys'],
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Sauvignon Blanc', 'Chardonnay']),
    GiMondeEntree('NZ-GI-CENTRAL-OTAGO', 'Central Otago', 'GI', 'Nouvelle-Zélande', 'nz_otago',
        alias: ['bannockburn', 'gibbston', 'bendigo', 'cromwell basin', 'wanaka'],
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay', 'Riesling', 'Pinot Gris']),
    GiMondeEntree('NZ-GI-HAWKES-BAY', "Hawke's Bay", 'GI', 'Nouvelle-Zélande', 'nz_otago',
        alias: ['gimblett gravels', 'bridge pa triangle'],
        cepagesRouge: ['Syrah', 'Cabernet Sauvignon', 'Merlot'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('NZ-GI-MARTINBOROUGH', 'Martinborough', 'GI', 'Nouvelle-Zélande', 'nz_otago',
        alias: ['wairarapa', 'gladstone'], cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay', 'Sauvignon Blanc']),
    GiMondeEntree('NZ-GI-NORTH-CANTERBURY', 'North Canterbury', 'GI', 'Nouvelle-Zélande', 'nz_otago',
        alias: ['waipara valley', 'waipara'], cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Riesling', 'Chardonnay']),
    GiMondeEntree('NZ-GI-NELSON', 'Nelson', 'GI', 'Nouvelle-Zélande', 'nz_otago',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay', 'Sauvignon Blanc']),
    GiMondeEntree('NZ-GI-WAIHEKE-ISLAND', 'Waiheke Island', 'GI', 'Nouvelle-Zélande', 'nz_otago',
        cepagesRouge: ['Syrah', 'Cabernet Sauvignon', 'Merlot'], cepagesBlanc: ['Chardonnay']),

    // ═══════════════ CHILI (SAG DO) ═══════════════
    GiMondeEntree('CL-DO-MAIPO', 'Valle del Maipo', 'DO', 'Chili', 'cl_maipo',
        alias: ['maipo valley', 'alto maipo', 'puente alto', 'pirque'],
        cepagesRouge: ['Cabernet Sauvignon', 'Carménère']),
    GiMondeEntree('CL-DO-CACHAPOAL', 'Valle del Cachapoal', 'DO', 'Chili', 'cl_maipo',
        alias: ['cachapoal valley', 'peumo'], cepagesRouge: ['Carménère', 'Cabernet Sauvignon']),
    GiMondeEntree('CL-DO-COLCHAGUA', 'Valle de Colchagua', 'DO', 'Chili', 'cl_colchagua',
        alias: ['colchagua valley', 'marchigue', 'lolol'],
        cepagesRouge: ['Carménère', 'Cabernet Sauvignon', 'Syrah']),
    GiMondeEntree('CL-DO-APALTA', 'Apalta', 'DO', 'Chili', 'cl_colchagua',
        alias: ['valle de apalta', 'do valle de apalta'],
        cepagesRouge: ['Carménère', 'Cabernet Sauvignon', 'Syrah']),
    GiMondeEntree('CL-DO-CASABLANCA', 'Valle de Casablanca', 'DO', 'Chili', 'cl_cotier',
        alias: ['casablanca valley'], cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Sauvignon Blanc', 'Chardonnay']),
    GiMondeEntree('CL-DO-SAN-ANTONIO', 'Valle de San Antonio', 'DO', 'Chili', 'cl_cotier',
        alias: ['san antonio valley', 'leyda', 'valle de leyda'],
        cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Sauvignon Blanc', 'Chardonnay']),
    GiMondeEntree('CL-DO-ACONCAGUA', 'Valle del Aconcagua', 'DO', 'Chili', 'cl_cotier',
        alias: ['aconcagua valley', 'aconcagua costa'],
        cepagesRouge: ['Cabernet Sauvignon', 'Syrah', 'Pinot Noir'], cepagesBlanc: ['Chardonnay', 'Sauvignon Blanc']),
    GiMondeEntree('CL-DO-LIMARI', 'Valle del Limarí', 'DO', 'Chili', 'cl_cotier',
        alias: ['limari valley', 'elqui'], cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('CL-DO-MAULE', 'Valle del Maule', 'DO', 'Chili', 'cl_colchagua',
        alias: ['maule valley', 'cauquenes'], cepagesRouge: ['Carignan', 'País', 'Cabernet Sauvignon']),
    GiMondeEntree('CL-DO-ITATA', 'Valle del Itata', 'DO', 'Chili', 'cl_cotier',
        alias: ['itata valley', 'bio bio', 'malleco'], cepagesRouge: ['Cinsault', 'País', 'Pinot Noir'], cepagesBlanc: ['Chardonnay']),

    // ═══════════════ ARGENTINE (INV IG / DOC) ═══════════════
    GiMondeEntree('AR-DOC-LUJAN-DE-CUYO', 'Luján de Cuyo', 'DOC', 'Argentine', 'ar_mendoza',
        alias: ['las compuertas', 'agrelo', 'vistalba', 'perdriel'],
        cepagesRouge: ['Malbec', 'Cabernet Sauvignon']),
    GiMondeEntree('AR-IG-VALLE-DE-UCO', 'Valle de Uco', 'IG', 'Argentine', 'ar_mendoza',
        alias: ['uco valley', 'tunuyan', 'tupungato', 'vista flores'],
        cepagesRouge: ['Malbec', 'Cabernet Franc'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('AR-IG-GUALTALLARY', 'Gualtallary', 'IG', 'Argentine', 'ar_mendoza',
        cepagesRouge: ['Malbec', 'Cabernet Franc', 'Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('AR-IG-PARAJE-ALTAMIRA', 'Paraje Altamira', 'IG', 'Argentine', 'ar_mendoza',
        alias: ['altamira'], cepagesRouge: ['Malbec', 'Cabernet Franc']),
    GiMondeEntree('AR-IG-LOS-CHACAYES', 'Los Chacayes', 'IG', 'Argentine', 'ar_mendoza',
        cepagesRouge: ['Malbec', 'Cabernet Franc', 'Syrah']),
    GiMondeEntree('AR-IG-SAN-PABLO', 'San Pablo', 'IG', 'Argentine', 'ar_mendoza',
        cepagesRouge: ['Malbec', 'Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('AR-IG-MAIPU', 'Maipú', 'IG', 'Argentine', 'ar_mendoza',
        cepagesRouge: ['Malbec', 'Cabernet Sauvignon', 'Bonarda']),
    GiMondeEntree('AR-IG-CAFAYATE', 'Cafayate', 'IG', 'Argentine', 'ar_salta',
        alias: ['valles calchaquies', 'salta'], cepagesRouge: ['Malbec', 'Tannat'], cepagesBlanc: ['Torrontés']),
    GiMondeEntree('AR-IG-VALLE-DE-PEDERNAL', 'Valle de Pedernal', 'IG', 'Argentine', 'ar_mendoza',
        alias: ['pedernal'], cepagesRouge: ['Malbec', 'Syrah', 'Cabernet Franc']),
    GiMondeEntree('AR-IG-PATAGONIA', 'Patagonia', 'IG', 'Argentine', 'ar_salta',
        alias: ['rio negro', 'san patricio del chanar', 'neuquen'],
        cepagesRouge: ['Pinot Noir', 'Malbec', 'Merlot'], cepagesBlanc: ['Semillón', 'Chardonnay']),

    // ═══════════════ AFRIQUE DU SUD (SAWIS WO) ═══════════════
    GiMondeEntree('ZA-WO-STELLENBOSCH', 'Stellenbosch', 'WO', 'Afrique du Sud', 'za_stellenbosch',
        alias: ['simonsberg stellenbosch', 'helderberg', 'polkadraai hills', 'banghoek', 'devon valley', 'bottelary'],
        cepagesRouge: ['Cabernet Sauvignon', 'Pinotage', 'Syrah'], cepagesBlanc: ['Chenin Blanc', 'Chardonnay']),
    GiMondeEntree('ZA-WO-PAARL', 'Paarl', 'WO', 'Afrique du Sud', 'za_stellenbosch',
        alias: ['voor paardeberg'], cepagesRouge: ['Cabernet Sauvignon', 'Syrah', 'Pinotage'], cepagesBlanc: ['Chenin Blanc']),
    GiMondeEntree('ZA-WO-FRANSCHHOEK', 'Franschhoek Valley', 'WO', 'Afrique du Sud', 'za_stellenbosch',
        cepagesRouge: ['Cabernet Sauvignon', 'Syrah'], cepagesBlanc: ['Sémillon', 'Chardonnay']),
    GiMondeEntree('ZA-WO-SWARTLAND', 'Swartland', 'WO', 'Afrique du Sud', 'za_swartland',
        alias: ['riebeekberg', 'paardeberg'], cepagesRouge: ['Syrah', 'Grenache', 'Cinsault'], cepagesBlanc: ['Chenin Blanc']),
    GiMondeEntree('ZA-WO-CONSTANTIA', 'Constantia', 'WO', 'Afrique du Sud', 'za_swartland',
        cepagesRouge: ['Cabernet Sauvignon', 'Merlot'], cepagesBlanc: ['Sauvignon Blanc', 'Muscat']),
    GiMondeEntree('ZA-WO-HEMEL-EN-AARDE', 'Hemel-en-Aarde Valley', 'WO', 'Afrique du Sud', 'za_swartland',
        alias: ['upper hemel en aarde valley', 'hemel en aarde ridge', 'walker bay'],
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('ZA-WO-ELGIN', 'Elgin', 'WO', 'Afrique du Sud', 'za_swartland',
        cepagesRouge: ['Pinot Noir', 'Syrah'], cepagesBlanc: ['Chardonnay', 'Sauvignon Blanc']),
    GiMondeEntree('ZA-WO-BOT-RIVER', 'Bot River', 'WO', 'Afrique du Sud', 'za_swartland',
        cepagesRouge: ['Pinotage', 'Syrah'], cepagesBlanc: ['Chenin Blanc']),
    GiMondeEntree('ZA-WO-ELIM', 'Elim', 'WO', 'Afrique du Sud', 'za_swartland',
        cepagesRouge: ['Syrah'], cepagesBlanc: ['Sauvignon Blanc', 'Sémillon']),
    GiMondeEntree('ZA-WO-CEDERBERG', 'Cederberg', 'WO', 'Afrique du Sud', 'za_swartland',
        cepagesRouge: ['Shiraz', 'Cabernet Sauvignon'], cepagesBlanc: ['Chenin Blanc', 'Sauvignon Blanc']),
    GiMondeEntree('ZA-WO-PIEKENIERSKLOOF', 'Piekenierskloof', 'WO', 'Afrique du Sud', 'za_swartland',
        cepagesRouge: ['Grenache'], cepagesBlanc: ['Chenin Blanc']),

    // ═══════════════ SUISSE (OFAG AOC) ═══════════════
    GiMondeEntree('CH-AOC-VALAIS', 'Valais', 'AOC', 'Suisse', 'ch_suisse',
        alias: ['wallis', 'fully', 'vetroz', 'sierre', 'salquenen', 'salgesch'],
        cepagesRouge: ['Pinot Noir', 'Cornalin', 'Syrah', 'Humagne Rouge'], cepagesBlanc: ['Petite Arvine', 'Chasselas']),
    GiMondeEntree('CH-AOC-LAVAUX', 'Lavaux', 'AOC', 'Suisse', 'ch_suisse',
        alias: ['epesses', 'saint saphorin', 'villette', 'lutry'], cepagesBlanc: ['Chasselas']),
    GiMondeEntree('CH-AOC-DEZALEY', 'Dézaley Grand Cru', 'AOC', 'Suisse', 'ch_suisse',
        alias: ['dezaley'], cepagesBlanc: ['Chasselas']),
    GiMondeEntree('CH-AOC-CALAMIN', 'Calamin Grand Cru', 'AOC', 'Suisse', 'ch_suisse',
        alias: ['calamin'], cepagesBlanc: ['Chasselas']),
    GiMondeEntree('CH-AOC-LA-COTE', 'La Côte', 'AOC', 'Suisse', 'ch_suisse',
        alias: ['fechy', 'mont sur rolle', 'morges'], cepagesBlanc: ['Chasselas'], cepagesRouge: ['Pinot Noir', 'Gamay']),
    GiMondeEntree('CH-AOC-CHABLAIS', 'Chablais', 'AOC', 'Suisse', 'ch_suisse',
        alias: ['yvorne', 'aigle', 'ollon', 'villeneuve'], cepagesBlanc: ['Chasselas'], cepagesRouge: ['Pinot Noir']),
    GiMondeEntree('CH-AOC-TICINO', 'Ticino', 'AOC', 'Suisse', 'ch_suisse',
        alias: ['tessin'], cepagesRouge: ['Merlot']),
    GiMondeEntree('CH-AOC-GRAUBUNDEN', 'Graubünden', 'AOC', 'Suisse', 'ch_suisse',
        alias: ['bundner herrschaft', 'grisons', 'maienfeld', 'malans', 'flasch'], cepagesRouge: ['Pinot Noir']),
    GiMondeEntree('CH-AOC-NEUCHATEL', 'Neuchâtel', 'AOC', 'Suisse', 'ch_suisse',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chasselas']),
    GiMondeEntree('CH-AOC-GENEVE', 'Genève', 'AOC', 'Suisse', 'ch_suisse',
        cepagesRouge: ['Gamay', 'Pinot Noir'], cepagesBlanc: ['Chasselas', 'Sauvignon Blanc']),

    // ═══════════════ CANADA (VQA) & URUGUAY ═══════════════
    GiMondeEntree('CA-VQA-NIAGARA', 'Niagara Peninsula', 'VQA', 'Canada', 'ca_canada',
        alias: ['niagara on the lake', 'twenty mile bench', 'beamsville bench', 'short hills bench'],
        cepagesRouge: ['Pinot Noir', 'Cabernet Franc'], cepagesBlanc: ['Riesling', 'Chardonnay', 'Vidal']),
    GiMondeEntree('CA-VQA-OKANAGAN', 'Okanagan Valley', 'VQA', 'Canada', 'ca_canada',
        alias: ['naramata bench', 'similkameen valley', 'golden mile bench'],
        cepagesRouge: ['Merlot', 'Pinot Noir', 'Syrah', 'Cabernet Franc'], cepagesBlanc: ['Chardonnay', 'Riesling']),
    GiMondeEntree('CA-VQA-PRINCE-EDWARD', 'Prince Edward County', 'VQA', 'Canada', 'ca_canada',
        cepagesRouge: ['Pinot Noir'], cepagesBlanc: ['Chardonnay']),
    GiMondeEntree('UY-IG-CANELONES', 'Canelones', 'IG', 'Uruguay', 'uy_uruguay',
        cepagesRouge: ['Tannat']),
    GiMondeEntree('UY-IG-MALDONADO', 'Maldonado', 'IG', 'Uruguay', 'uy_uruguay',
        alias: ['garzon'], cepagesRouge: ['Tannat'], cepagesBlanc: ['Albariño']),
  ];

  static String _motCle(String nomNorme) {
    var meilleur = '';
    for (final m in nomNorme.split(' ')) {
      if (m.length > meilleur.length) meilleur = m;
    }
    return meilleur;
  }

  static final Map<String, List<(GiMondeEntree, String)>> _parMot = () {
    final m = <String, List<(GiMondeEntree, String)>>{};
    for (final gi in toutes) {
      final noms = <String>{
        if (_norm(gi.nom) case final n when n.length >= 3) n,
        for (final al in gi.alias)
          if (_norm(al) case final n when n.length >= 3) n,
      };
      for (final n in noms) {
        (m[_motCle(n)] ??= []).add((gi, n));
      }
    }
    return m;
  }();

  static final Map<String, GiMondeEntree?> _memoTrouver = {};
  static const _memoMax = 2000;

  static GiMondeEntree? trouver({
    String? appellation,
    String? nom,
    String? region,
    String? pays,
  }) {
    final cle = '${_norm(appellation)}|${_norm(nom)}|${_norm(region)}|${_norm(pays)}';
    if (_memoTrouver.containsKey(cle)) return _memoTrouver[cle];
    final res = _chercherDans(_norm(appellation), pays, strictNomLibre: false) ??
        _chercherDans(_norm(nom), pays, strictNomLibre: true) ??
        _chercherDans(_norm(region), pays, strictNomLibre: false);
    if (_memoTrouver.length >= _memoMax) _memoTrouver.clear();
    _memoTrouver[cle] = res;
    return res;
  }

  static GiMondeEntree? _chercherDans(String texte, String? pays, {required bool strictNomLibre}) {
    if (texte.length < 3) return null;
    final t = ' $texte ';
    GiMondeEntree? meilleure;
    var meilleureLongueur = 0;
    for (final mot in texte.split(' ').toSet()) {
      for (final (gi, cible) in _parMot[mot] ?? const <(GiMondeEntree, String)>[]) {
        if (cible.length <= meilleureLongueur) continue;
        if (strictNomLibre && (cible.length < 7 || _ambigusEnNomLibre.contains(cible))) continue;
        if (!t.contains(' $cible ')) continue;
        if (!WineWorld.memePays(gi.pays, pays)) continue;
        meilleure = gi;
        meilleureLongueur = cible.length;
      }
    }
    return meilleure;
  }

  static String? paysDe({String? appellation, String? region}) {
    for (final champ in [appellation, region]) {
      final texte = _norm(champ);
      if (texte.length < 3) continue;
      final t = ' $texte ';
      final paysTrouves = <String>{};
      var maxLen = 0;
      for (final mot in texte.split(' ').toSet()) {
        for (final (gi, cible) in _parMot[mot] ?? const <(GiMondeEntree, String)>[]) {
          if (!t.contains(' $cible ')) continue;
          if (cible.length > maxLen) {
            maxLen = cible.length;
            paysTrouves
              ..clear()
              ..add(gi.pays);
          } else if (cible.length == maxLen) {
            paysTrouves.add(gi.pays);
          }
        }
      }
      if (paysTrouves.length == 1) return paysTrouves.single;
      if (paysTrouves.length > 1) return null;
    }
    return null;
  }

  static String? appellationLueDans(String? nom, {String? pays}) =>
      _chercherDans(_norm(nom), pays, strictNomLibre: true)?.nom;
}
