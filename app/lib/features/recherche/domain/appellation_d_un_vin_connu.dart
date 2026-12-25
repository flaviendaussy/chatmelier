import 'package:flutter/foundation.dart';

import '../../cellar/domain/vins_connus/vins_connus.dart';

/// L'appellation d'un vin connu, telle qu'on peut l'écrire sur sa fiche (24/12).
///
/// L'entrée qui le range dans la base ne suffit pas : beaucoup rassemblent des appellations voisines, qui partagent leurs
/// cépages. Sous « Arbois », il y a des côtes-du-jura et un l'étoile ; sous « Yarra Valley », la Tasmanie. L'app rangeait
/// donc le Domaine de Montbourgeau en Arbois.
class AppellationDUnVinConnu {
  AppellationDUnVinConnu._();

  /// Nulle quand son entrée en rassemble plusieurs et qu'on ne sait pas laquelle est la sienne.
  static String? de(VinConnu vin, AppellationConnue entree) =>
      _parVin['${vin.nom}|${entree.nom}'] ??
      (regroupements.contains(entree.nom) || _ontChange.contains(vin.nom) ? null : _telleQuOnLEcrit[entree.nom] ?? entree.nom);

  /// Tous les châteaux de cette entrée sont des grands crus.
  static const _telleQuOnLEcrit = {'Saint-Émilion': 'Saint-Émilion Grand Cru'};

  /// Ils ont quitté leur appellation : tout dépend du millésime.
  static const _ontChange = {'Domaine Gourt de Mautens', 'Didier Dagueneau', 'Domaine Mosse', 'Domaine Valette'};

  /// Le nom de ces entrées ne dit pas l'appellation de chacun de leurs vins.
  @visibleForTesting
  static const regroupements = {
    'Alentejo', 'Arbois', 'Baden', 'Banyuls', 'Barbera d\'Alba', 'Barossa', 'Campania', 'Campo de Borja', 'Canarias', 'Cannonau di Sardegna', //
    'Casablanca', 'Catalunya', 'Cava', 'Cerasuolo di Vittoria', 'Cirò', 'Château-Chalon', 'Coteaux du Layon', 'Crus du Beaujolais',
    'Côtes de Bordeaux', 'Côtes du Roussillon', 'Eger', 'Friuli', 'Hawke\'s Bay', 'Itata', 'Jerez', 'Jumilla', 'Kamptal', 'Langhe', 'Languedoc',
    'Les Baux-de-Provence', 'Marlborough', 'Maroc', 'Mercurey', 'Mâcon', 'Nemea', 'Ontario', 'Pays d\'Hérault', 'Primitivo di Manduria',
    'Provence (IGP)', 'Ribeiro', 'Salice Salentino', 'Sicilia', 'Trentino', 'Txakoli', 'Uruguay', 'Utiel-Requena', 'Valpolicella', 'Vaud',
    'Vinos de Madrid', 'Vinsobres', 'Yarra Valley', 'Épanomi',
  };

  static final _parVin = {
    for (final MapEntry(key: entree, value: appellations) in vins.entries)
      for (final MapEntry(key: appellation, value: noms) in appellations.entries)
        for (final nom in noms) '$nom|$entree': appellation,
  };

  /// Entrée de la base → appellation → ses vins.
  @visibleForTesting
  static const vins = <String, Map<String, List<String>>>{
    'Arbois': {
      'Arbois': [
        'Domaine Tissot', 'Domaine Jacques Puffeney', 'Pierre Overnoy', 'Domaine Rolet', 'Domaine de la Tournelle', 'Domaine des Bodines', //
        'Lucien Aviet', 'Henri Maire',
      ],
      'Côtes du Jura': ['Domaine Ganevat', 'Domaine Labet', 'Domaine Pignier'],
      'L\'Etoile': ['Domaine de Montbourgeau'],
    },
    'Château-Chalon': {'Château-Chalon': ['Jean Macle']},
    'Côtes de Bordeaux': {
      'Castillon Côtes de Bordeaux': ['Château d\'Aiguilhe', 'Domaine de l\'A', 'Clos Puy Arnaud'],
      'Côtes de Bourg': ['Château Roc de Cambes'],
    },
    'Morey-Saint-Denis': {'Clos de Tart': ['Clos de Tart']},
    'Mercurey': {'Mercurey': ['Château de Chamirey'], 'Givry': ['Domaine Joblot'], 'Rully': ['Domaine Vincent Dureuil-Janthial']},
    'Mâcon': {'Viré-Clessé': ['Domaine de la Bongran'], 'Mâcon': ['Héritiers du Comte Lafon', 'Domaine Guillot-Broux']},
    'Vinsobres': {'Ventoux': ['Château Pesquié'], 'Luberon': ['Château La Canorgue']},
    'Les Baux-de-Provence': {'Alpilles': ['Domaine de Trévallon'], 'Les Baux-de-Provence': ['Mas de la Dame']},
    'Banyuls': {
      'Banyuls': ['Cellier des Templiers', 'Domaine Vial-Magnères'],
      'Maury': ['Mas Amiel', 'Domaine de la Préceptorie'],
    },
    'Barbera d\'Alba': {'Barbera d\'Asti': ['Bricco dell\'Uccellone'], 'Nizza': ['La Court']},
    'Friuli': {
      'Venezia Giulia': ['Gravner', 'Radikon', 'Vintage Tunina', 'Jermann'],
      'Friuli Colli Orientali': ['Livio Felluga', 'Miani'],
      'Rosazzo': ['Terre Alte'],
      'Collio Goriziano': ['Schiopetto', 'Venica & Venica'],
      'Carso': ['Edi Kante'],
      'Friuli Isonzo': ['Vie di Romans'],
    },
    'Valpolicella': {'Valpolicella Ripasso': ['Ripassa'], 'Valpolicella': ['Ca\' La Bionda', 'Sartori', 'Cesari', 'Bolla', 'Pasqua']},
    'Campania': {
      'Fiano di Avellino': ['Ciro Picariello', 'Colli di Lapio', 'Guido Marsella'],
      'Greco di Tufo': ['Benito Ferrara'],
      'Costa d\'Amalfi': ['Fiorduva'],
    },
    'Cerasuolo di Vittoria': {
      'Cerasuolo di Vittoria': ['Azienda Agricola COS'],
      'Terre Siciliane': ['SP68', 'Il Frappato', 'Arianna Occhipinti'],
    },
    'Cannonau di Sardegna': {
      'Cannonau di Sardegna': ['Mamuthone'],
      'Carignano del Sulcis': ['Terre Brune', 'Rocca Rubia'],
      'Isola dei Nuraghi': ['Turriga', 'Barrua'],
    },
    'Cirò': {'Cirò': ['Librandi']},
    'Ribeiro': {
      'Ribeiro': ['Viña Meín'],
      'Valdeorras': ['As Sortes', 'Louro do Bolo', 'Valdesil'],
      'Ribeira Sacra': ['Guímaro', 'Algueira'],
    },
    'Txakoli': {'Getariako Txakolina': ['Ameztoi', 'Txomin Etxaniz', 'Talai Berri']},
    'Catalunya': {
      'Catalunya': ['Sangre de Toro', 'Viña Sol', 'Viña Esmeralda'],
      'Penedès': ['Gran Coronas', 'Mas La Plana', 'Jean Leon'],
      'Conca de Barberà': ['Milmanda', 'Grans Muralles'],
    },
    'Cava': {
      'Cava': [
        'Cordón Negro', 'Freixenet', 'Anna de Codorníu', 'Codorníu', 'Segura Viudas', 'Juvé & Camps', 'Castillo Perelada', //
        'Jaume Serra Cristalino', 'Agustí Torelló Mata',
      ],
    },
    'Campo de Borja': {'Campo de Borja': ['Borsao'], 'Calatayud': ['Atteca', 'Las Rocas']},
    'Jumilla': {
      'Jumilla': ['Juan Gil', 'Clio', 'El Nido', 'Casa Castillo', 'Carchelo'],
      'Yecla': ['Bodegas Castaño'],
      'Alicante': ['Enrique Mendoza'],
    },
    'Vinos de Madrid': {'Vinos de Madrid': ['Comando G', 'Bernabeleva']},
    'Jerez': {
      'Jerez-Xérès-Sherry': [
        'Tío Pepe', 'Inocente', 'La Ina', 'Fino Quinta', 'Harveys Bristol Cream', 'Dry Sack', 'Noé', 'Apóstoles', 'Matusalem', 'González Byass', //
        'Lustau', 'Equipo Navazos', 'Valdespino', 'Emilio Hidalgo', 'Fernando de Castilla', 'El Maestro Sierra', 'Bodegas Tradición',
      ],
      'Manzanilla-Sanlúcar de Barrameda': ['La Gitana', 'Solear', 'La Goya'],
    },
    'Alentejo': {
      'Alentejo': ['Pêra-Manca', 'Cartuxa', 'Marquês de Borba', 'Terrenus'],
      'Alentejano': ['Herdade do Mouchão', 'Esporão', 'Herdade dos Grous', 'Herdade do Rocim', 'Monte da Ravasqueira'],
    },
    'Baden': {'Baden': ['Bernhard Huber', 'Dr. Heger', 'Salwey', 'Franz Keller', 'Ziereisen'], 'Ahr': ['Meyer-Näkel']},
    'Kamptal': {'Kamptal': ['Bründlmayer', 'Hiedler', 'Schloss Gobelsburg', 'Weingut Hirsch', 'Fred Loimer'], 'Kremstal': ['Nigl', 'Malat']},
    'Eger': {'Eger': ['St. Andrea'], 'Villány': ['Gere Attila', 'Bock']},
    'Nemea': {'Nemea': ['Gaia Agiorgitiko'], 'Mantinia': ['Tselepos'], 'Peloponnese': ['Megas Oenos']},
    'Itata': {'Itata': ['Viejas Tinajas', 'Ungrafted Cinsault', 'Ungrafted Muscat']},
    'Casablanca': {'Leyda Valley': ['Viña Leyda'], 'San Antonio Valley': ['Casa Marín', 'Matetic']},
    'Barossa': {
      'Barossa Valley': [
        'RWT', 'RunRig', 'The Struie', 'Torbreck', 'Basket Press', 'Stonewell', 'Old Block', 'Plexus', 'Amon-Ra', 'Nine Popes', 'Greenock Creek', //
        'Grant Burge', 'Elderton', 'Saltram',
      ],
      'Eden Valley': ['Hill of Grace', 'Mount Edelstone', 'Julius', 'Henschke', 'Pewsey Vale'],
    },
    'Yarra Valley': {
      'Yarra Valley': ['Dry Red No. 1', 'Dry Red No. 2', 'Quintet', 'Giant Steps', 'Coldstream Hills', 'Oakridge'],
      'Gippsland': ['Bass Phillip'],
      'Mornington Peninsula': ['Kooyong', 'Ten Minutes by Tractor'],
      'Geelong': ['By Farr'],
      'Beechworth': ['Giaconda'],
      'Adelaide Hills': ['M3', 'Shaw + Smith', 'Ashton Hills'],
      'Tasmania': ['Tolpuddle', 'House of Arras', 'Jansz'],
      'Grampians': ['Best\'s'],
    },
    'Marlborough': {
      'Marlborough': [
        'Te Koko', 'Cloudy Bay', 'Oyster Bay', 'Kim Crawford', 'Dog Point', 'Greywacke', 'Seresin', 'Brancott Estate', 'Saint Clair', 'Stoneleigh', //
        'Allan Scott', 'Nautilus', 'Mud House', 'Whitehaven', 'Spy Valley', 'Wither Hills', 'Astrolabe', 'Fromm',
      ],
      'Nelson': ['Neudorf'],
    },
    'Hawke\'s Bay': {
      'Hawke\'s Bay': ['Coleraine', 'Bullnose', 'Elston', 'Te Mata', 'Le Sol', 'Sophia', 'Homage', 'Trinity Hill'],
      'Waiheke Island': ['Larose', 'Man O\' War'],
      'Kumeu': ['Mate\'s Vineyard', 'Kumeu River'],
    },
    'Hemel-en-Aarde': {'Elgin': ['Paul Cluver']},
    'Ontario': {
      'Niagara Peninsula': ['Inniskillin', 'Peller Estates'],
      'Prince Edward County': ['Norman Hardie'],
      'Okanagan Valley': ['Mission Hill'],
    },
  };
}
