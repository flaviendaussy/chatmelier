import '../../cellar/domain/carte_des_regions.dart';
import '../../cellar/domain/vins_connus/vins_connus.dart';
import '../../cellar/domain/wine_world/wine_world.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';

/// La région d'une appellation, dans les mots de tous les jours : « Bordeaux » pour Pauillac (24/12).
///
/// En français, comme les fiches la rangent ; l'écran la montre par `valeurAffichee`.
class RegionDUneAppellation {
  RegionDUneAppellation._();

  /// Celle de son Carnet Terroir, sinon celle que son nom dit, sinon la grande région qui la contient. Nulle quand
  /// on ne la sait pas.
  static String? de(String? appellation, String pays) {
    if (appellation == null || appellation.trim().isEmpty) return null;
    // Retenue : trois millisecondes chacune, soit une seconde et demie pour une cave de cinq cents vins importée.
    final cle = '$pays|$appellation';
    return _memo.containsKey(cle) ? _memo[cle] : _memo[cle] = _chercher(appellation, pays);
  }

  static final Map<String, String?> _memo = {};

  static String? _chercher(String appellation, String pays) {
    if (_aPart[pays]?[appellation] case final r?) return r;
    final carnet = CarnetTerroirResolver.trouverFiche(appellation: appellation, pays: pays);
    if (carnet != null) {
      // « Bourgogne — Côte Chalonnaise (Cœur blanc) » : la région, pas son détail ; une liste de régions (la fiche
      // de tous les crémants) n'en est pas une.
      final region = carnet.region.replaceAll(_parentheses, '').split(' — ').first.trim();
      if (region.isNotEmpty && !region.contains(',') && region != pays) return region;
    }
    // Le nom le dit (« Crémant d'Alsace ») ; sinon la région de garde, quand elle ne tient que dans une seule.
    final dansLeNom = _nommees(appellation, pays);
    if (dansLeNom.isNotEmpty) return dansLeNom.first;
    final monde = WineWorld.region(appellation: appellation, pays: pays);
    if (monde == null) return null;
    final autour = _nommees('${monde.nom} ${monde.alias.join(' ')}', pays);
    return autour.length == 1 ? autour.single : null;
  }

  static List<String> _nommees(String texte, String pays) {
    final t = ' ${VinsConnus.normaliser(texte)} ';
    return [
      for (final r in CarteDesRegions.classiques)
        if (WineWorld.memePays(r.pays, pays) && r.mots.any((m) => t.contains(' ${VinsConnus.normaliser(m)}'))) r.nom,
    ];
  }

  static final _parentheses = RegExp(r'\s*\([^)]*\)');

  /// Celles que leur Carnet Terroir range avec une voisine (« Sicile & Sardaigne »), ou dont le nom en rappelle une
  /// autre : la Vernaccia de Serrapetrona n'est pas toscane.
  static const Map<String, Map<String, String>> _aPart = {
    'France': {
      'Châteaumeillant': 'Vallée de la Loire', 'Côtes du Forez': 'Vallée de la Loire', 'Côte Roannaise': 'Vallée de la Loire', //
      'Crémant de Loire': 'Vallée de la Loire', 'Côtes d\'Auvergne': 'Auvergne', 'Pineau des Charentes': 'Charentes',
      'Floc de Gascogne': 'Gascogne', 'Rosette': 'Sud-Ouest', 'Macvin du Jura': 'Jura', 'L\'Etoile': 'Jura',
      'Crémant du Jura': 'Jura', 'Provence (IGP)': 'Provence',
      'Seyssel': 'Savoie', 'Moselle': 'Lorraine', 'Côtes de Toul': 'Lorraine', 'Fiefs Vendéens': 'Vendée',
      'Coteaux du Lyonnais': 'Lyonnais', 'Luberon': 'Vallée du Rhône Sud', 'Pierrevert': 'Provence',
    },
    'Italie': {
      'Valle d\'Aosta': 'Vallée d\'Aoste', 'Vernaccia di Serrapetrona': 'Marches', 'Vernaccia di Oristano': 'Sardaigne', //
      'Umbria': 'Ombrie', 'Orvieto': 'Ombrie', 'Marche': 'Marches', 'Campania': 'Campanie', 'Puglia': 'Pouilles',
      'Salento': 'Pouilles', 'Salice Salentino': 'Pouilles', 'Castel del Monte': 'Pouilles',
      'Montepulciano d\'Abruzzo': 'Abruzzes', 'Montepulciano d’Abruzzo': 'Abruzzes',
      'Montepulciano d\'Abruzzo Colline Teramane': 'Abruzzes',
      'Primitivo di Manduria': 'Pouilles', 'Primitivo di Manduria Dolce Naturale': 'Pouilles', 'Aleatico di Puglia': 'Pouilles',
      'Sicilia': 'Sicile', 'Terre Siciliane': 'Sicile', 'Marsala': 'Sicile', 'Sambuca di Sicilia': 'Sicile',
      'Cannonau di Sardegna': 'Sardaigne', 'Sardegna Semidano': 'Sardaigne', 'Moscato di Sardegna': 'Sardaigne',
      'Monica di Sardegna': 'Sardaigne', 'Vermentino di Sardegna': 'Sardaigne',
      'Alto Adige': 'Haut-Adige', 'Friuli': 'Frioul-Vénétie Julienne', 'Friuli Annia': 'Frioul-Vénétie Julienne',
      'Friuli Aquileia': 'Frioul-Vénétie Julienne', 'Friuli Grave': 'Frioul-Vénétie Julienne',
      'Friuli Isonzo': 'Frioul-Vénétie Julienne', 'Friuli Latisana': 'Frioul-Vénétie Julienne',
      'Colli Asolani - Prosecco': 'Vénétie', 'Bardolino': 'Vénétie', 'Bardolino Superiore': 'Vénétie',
      'Venezia Giulia': 'Frioul-Vénétie Julienne', 'Rosazzo': 'Frioul-Vénétie Julienne', 'Carso': 'Frioul-Vénétie Julienne',
      'Nizza': 'Piémont', 'Costa d\'Amalfi': 'Campanie', 'Isola dei Nuraghi': 'Sardaigne', 'Carignano del Sulcis': 'Sardaigne',
    },
    'Espagne': {
      'Somontano': 'Aragon', 'Campo de Borja': 'Aragon', 'Cariñena': 'Aragon', 'Calatayud': 'Aragon', 'Empordà': 'Catalogne', //
      'La Mancha': 'Castille-La Manche', 'Castilla': 'Castille-La Manche', 'Castilla y León': 'Castille-et-León', 'Málaga': 'Andalousie',
      'Canarias': 'Îles Canaries', 'Terra Alta': 'Catalogne', 'Catalunya': 'Catalogne', 'Cataluña': 'Catalogne', 'Alicante': 'Communauté valencienne', 'Utiel-Requena': 'Communauté valencienne',
      'El Terrerazo': 'Communauté valencienne', 'Manchuela': 'Castille-La Manche', 'Almansa': 'Castille-La Manche',
      'Méntrida': 'Castille-La Manche', 'Ribera del Júcar': 'Castille-La Manche', 'Jumilla': 'Murcie',
      'Vinos de Madrid': 'Madrid', 'Cebreros': 'Castille-et-León', 'Cigales': 'Castille-et-León',
      'Ribeira Sacra': 'Galice', 'Valdeorras': 'Galice', 'Ribera del Guadiana': 'Estrémadure',
    },
    'Autriche': {
      'Kamptal': 'Basse-Autriche', 'Kremstal': 'Basse-Autriche', 'Weinviertel': 'Basse-Autriche', 'Burgenland': 'Burgenland', //
      'Mittelburgenland': 'Burgenland', 'Eisenberg': 'Burgenland', 'Leithaberg': 'Burgenland', 'Neusiedlersee': 'Burgenland',
    },
    'Allemagne': {'Saale-Unstrut': 'Saxe-Anhalt', 'Sachsen': 'Saxe'},
    'Grèce': {'Naoussa': 'Macédoine', 'Amynteo': 'Macédoine', 'Nemea': 'Péloponnèse', 'Peloponnese': 'Péloponnèse', 'Épanomi': 'Macédoine'},
    'Suisse': {'Ticino': 'Tessin'},
    'Hongrie': {'Eger': 'Hongrie du Nord', 'Szekszárd': 'Hongrie du Sud', 'Villány': 'Hongrie du Sud'},
    'Croatie': {'Dingač': 'Dalmatie', 'Hrvatska Istra': 'Istrie'},
    'Roumanie': {'Târnave': 'Transylvanie', 'Dealu Mare': 'Munténie'},
    'Slovaquie': {'Južnoslovenská': 'Slovaquie du Sud', 'Malokarpatská': 'Petites Carpates'},
    'Bulgarie': {'Melnik': 'Vallée de la Strouma'},
    'Canada': {'Ontario': 'Ontario', 'Niagara Peninsula': 'Ontario', 'Prince Edward County': 'Ontario', 'Okanagan Valley': 'Colombie-Britannique'},
    'Australie': {'Gippsland': 'Victoria', 'Grampians': 'Victoria'},
    'États-Unis': {'Central Coast': 'Californie', 'Sonoma': 'Californie', 'Washington': 'État de Washington'},
    'Chili': {
      'Aconcagua': 'Valparaíso', 'Valle del Aconcagua': 'Valparaíso', 'Casablanca': 'Valparaíso', //
      'Valle de Casablanca': 'Valparaíso', 'Valle de San Antonio': 'Valparaíso', 'Valle del Limarí': 'Coquimbo',
      'Valle Central': 'Vallée Centrale', 'Valle del Maule': 'Vallée Centrale', 'Itata': 'Ñuble', 'Valle del Itata': 'Ñuble',
    },
  };
}
