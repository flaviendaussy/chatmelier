import '../../cellar/domain/vins_connus/vins_connus.dart';
import '../../cellar/domain/wine_world/wine_world.dart';

/// Les couleurs que chaque appellation produit vraiment (24/12).
///
/// La base des vins connus prête des cépages à toutes les couleurs qu'une étiquette pourrait porter : c'est ce qu'il
/// faut pour lire un scan, pas pour proposer un vin. « Gevrey-Chambertin blanc » n'existe pas, et personne ne doit
/// le trouver en cherchant. Le registre européen, lui, donne des cépages autorisés, accessoires compris : il ne dit
/// pas la couleur non plus.
class CouleursDesAppellations {
  CouleursDesAppellations._();

  static const _r = ['red'];
  static const _b = ['white'];
  static const _rose = ['rose'];
  static const _bulles = ['sparkling'];
  static const _doux = ['sweet'];
  static const _mute = ['fortified'];
  static const _rb = ['red', 'white'];
  static const _br = ['white', 'red'];
  static const _rbRose = ['red', 'white', 'rose'];
  static const _rRose = ['red', 'rose'];

  /// Celles dont la base ou le registre ne donnent pas la bonne liste, dans l'ordre où on les croise.
  static const Map<String, List<String>> _vraies = {
    // Bourgogne : rouge seulement, ou les deux ; le rosé de village n'existe qu'à Marsannay.
    'Gevrey-Chambertin': _r, 'Chambolle-Musigny': _r, 'Vosne-Romanée': _r, 'Pommard': _r, 'Volnay': _r,
    'Clos de Vougeot': _r, 'Clos de la Roche': _r, 'Clos Saint-Denis': _r, 'Clos de Tart': _r, 'Clos des Lambrays': _r,
    'Fixin': _rb, 'Morey-Saint-Denis': _rb, 'Vougeot': _rb, 'Nuits-Saint-Georges': _rb, 'Côte de Nuits-Villages': _rb,
    'Corton': _rb, 'Pernand-Vergelesses': _rb, 'Savigny-lès-Beaune': _rb, 'Chorey-lès-Beaune': _rb, 'Beaune': _rb,
    'Monthelie': _rb, 'Santenay': _rb, 'Mercurey': _rb,
    'Meursault': _br, 'Puligny-Montrachet': _br, 'Chassagne-Montrachet': _br, 'Saint-Aubin': _br,
    'Côte de Beaune-Villages': _r,
    // Jura, Champagne, Loire.
    'Arbois': ['white', 'red', 'sweet'], 'L\'Etoile': _b,
    'Champagne': _bulles, 'Coteaux champenois': _rb, 'Rosé des Riceys': _rose,
    'Jasnières': _b, 'Coteaux du Loir': _rbRose, 'Anjou Villages': _r, 'Anjou Villages Brissac': _r,
    'Rosé d\'Anjou': _rose, 'Cabernet d\'Anjou': _rose, 'Cabernet de Saumur': _rose, 'Rosé de Loire': _rose,
    // Bordeaux, Sud-Ouest, Rhône, Midi.
    'Bordeaux supérieur': _r, 'Loupiac': _doux, 'Rosette': _doux, 'Pacherenc du Vic-Bilh': ['sweet', 'white'], 'Côtes du Marmandais': _rb,
    'Vinsobres': _r, 'Saint-Péray': ['white', 'sparkling'], 'Clairette de Die': _bulles,
    'Ventoux': _rbRose, 'Luberon': _rbRose, 'Grignan-les-Adhémar': _rbRose, 'Maury': ['fortified', 'red'],
    // Les autres de France, que le registre donne sans couleur.
    'Anjou-Coteaux de la Loire': _doux, 'Coteaux de Saumur': _doux, 'Cérons': _doux, 'Graves supérieures': _doux,
    'Premières Côtes de Bordeaux': _doux, 'Côtes de Montravel': _doux, 'Haut-Montravel': _doux,
    'Côtes de Bordeaux-Saint-Macaire': ['sweet', 'white'], 'Gros Plant du Pays nantais': _b, 'Côtes de Blaye': _b,
    'Coteaux de Die': _b, 'Gaillac premières côtes': _b, 'Seyssel': ['white', 'sparkling'], 'Touraine Noble Joué': _rose,
    'Blagny': _r, 'Blaye': _r, 'Orléans-Cléry': _r, 'Bourg': _rb, 'Graves de Vayres': _rb, 'Montravel': _rb,
    'Sainte-Foy-Bordeaux': _rb, 'Brulhois': _rRose, 'Cabardès': _rRose, 'Châteaumeillant': _rRose,
    'Coteaux du Quercy': _rRose, 'Côte Roannaise': _rRose, 'Côtes du Forez': _rRose, 'Malepère': _rRose,
    'Saint-Sardos': _rRose, 'Coteaux Varois en Provence': ['rose', 'red', 'white'], 'Côtes de Toul': ['rose', 'red', 'white'],
    'Béarn': ['rose', 'red', 'white'], 'Bugey': ['white', 'red', 'rose', 'sparkling'], 'Haut-Poitou': ['white', 'red', 'rose'],
    'Coteaux du Giennois': ['white', 'red', 'rose'], 'Moselle': ['white', 'red', 'rose'], 'Châtillon-en-Diois': _rbRose,
    'Coteaux d\'Ancenis': _rbRose, 'Coteaux du Lyonnais': _rbRose, 'Coteaux du Vendômois': _rbRose,
    'Côtes d\'Auvergne': _rbRose, 'Côtes de Duras': _rbRose, 'Côtes de Millau': _rbRose, 'Côtes du Vivarais': _rbRose,
    'Entraygues - Le Fel': _rbRose, 'Estaing': _rbRose, 'Fiefs Vendéens': _rbRose, 'Orléans': _rbRose,
    'Pierrevert': _rbRose, 'Tursan': _rbRose, 'Valençay': _rbRose,
    // Italie.
    'Nebbiolo d\'Alba': _r, 'Roero': _rb, 'Asti': _bulles, 'Bardolino': ['red', 'rose'],
    'Recioto della Valpolicella': _doux, 'Recioto di Soave': _doux, 'Vin Santo': _doux, 'Bolgheri Sassicaia': _r,
    'San Gimignano': _r, 'Orvieto': _b, 'Rosso Cònero': _r, 'Cònero': _r, 'Rosso Piceno': _r, 'Offida': _br,
    'Montepulciano d\'Abruzzo': _r, 'Cerasuolo d\'Abruzzo': _rose, 'Trebbiano d\'Abruzzo': _b, 'Abruzzo': _rbRose,
    'Falanghina del Sannio': _b, 'Noto': ['red', 'sweet'], 'Cannonau di Sardegna': _r,
    'Conegliano Valdobbiadene - Prosecco': _bulles, 'Colli Asolani - Prosecco': _bulles, 'Oltrepò Pavese Pinot grigio': _b,
    // Espagne, Portugal, Grèce, Autriche.
    'Jerez': ['fortified', 'sweet'], 'Ribeira Sacra': _rb, 'Monterrei': _br, 'Sierras de Málaga': _rb, 'Lanzarote': _br,
    'Valencia': _rb, 'Cigales': ['rose', 'red'], 'León': _rbRose, 'Arlanza': _rbRose, 'Arribes': _rbRose, 'Almansa': _rb,
    'Binissalem': _rbRose, 'Pla de Bages': _rbRose, 'Terra Alta': _br, 'Alella': _br, 'Abona': _br, 'La Palma': _br,
    'El Hierro': _br, 'Tacoronte-Acentejo': _r, 'Ribera del Júcar': _r, 'El Terrerazo': _r,
    'Porto': _mute, 'Setúbal': _mute, 'Palmela': _rb, 'Colares': _rb, 'Santorin': ['white', 'sweet'],
    'Leithaberg': _rb,
  };

  /// Des tiroirs de la base, pas des noms qu'une bouteille porte seuls : pas de ligne à eux.
  static const regroupements = {
    'Satellites de Saint-Émilion', 'Crus du Beaujolais', 'Provence (IGP)', 'Vin de France', 'Vin Mousseux de France', //
    'Vino de España', 'Portugal', 'Österreich',
  };

  /// Le nom du registre pour une appellation que la base connaît déjà sous un autre.
  static const memeAppellation = {'Corse', 'Moulis', 'Santorini', 'Madeira', 'Cataluña', 'Jerez-Xérès-Sherry', 'Charlemagne'};

  /// Une appellation de la base.
  static List<String> de(AppellationConnue a) {
    if (_vraies[a.nom] case final c?) return c;
    final couleurs = [for (final c in a.cepages.keys) if (c != '*') c];
    if (!a.cepages.containsKey('*')) return couleurs;
    // « Toute autre couleur » : la plus fréquente de ses vins connus.
    final compte = <String, int>{};
    for (final v in a.vins) {
      if (!a.cepages.containsKey(v.couleur)) compte[v.couleur] = (compte[v.couleur] ?? 0) + 1;
    }
    if (compte.isEmpty) return couleurs;
    return [(compte.entries.toList()..sort((x, y) => y.value - x.value)).first.key, ...couleurs];
  }

  /// Une appellation du registre que la base range sous une autre (« Rully » sous Mercurey) : les couleurs de cette
  /// autre, moins celles que ses propres cépages ou sa catégorie excluent.
  static List<String> sousUneAutre(AopEuropeenne aop, List<String> dessus) {
    if (_vraies[aop.nom] case final c?) return c;
    final rouge = aop.cepagesRouge.isNotEmpty, blanc = aop.cepagesBlanc.isNotEmpty;
    final gardees = [
      for (final c in dessus)
        if (switch (c) {
          'red' || 'rose' => rouge || !blanc,
          'white' || 'orange' => blanc || !rouge,
          'sparkling' => (aop.categories & AopEuropeenne.catEffervescent) != 0,
          'sweet' => (aop.categories & AopEuropeenne.catDoux) != 0,
          _ => true,
        })
          c,
    ];
    if (aop.estEffervescentSeulement && dessus.contains('sparkling')) return _bulles;
    return gardees.isEmpty ? dessus : gardees;
  }

  /// Une appellation que seul le registre connaît : sa couleur si on en est sûr, sinon rien — on la demandera.
  static List<String> duRegistre(AopEuropeenne aop) {
    if (_vraies[aop.nom] case final c?) return c;
    final nom = VinsConnus.normaliser(aop.nom);
    // « Savennières Coulée de Serrant », « Alsace grand cru Schlossberg » : comme celle dont elle porte le nom.
    for (final (debut, couleur) in _uneSeuleCouleur) {
      if (nom.startsWith('$debut ')) return [couleur];
    }
    if (aop.estEffervescentSeulement) return _bulles;
    if (aop.estDouxSeulement) return _doux;
    if (aop.estMuteSeulement) return _mute;
    final mots = nom.split(' ').toSet();
    for (final (motsDeLaCouleur, couleurs) in const [
      ({'cremant', 'mousseux', 'spumante', 'espumoso'}, _bulles),
      ({'rose', 'rosato', 'rosado', 'chiaretto'}, _rose),
      ({'blanc', 'bianco', 'blanco', 'clairette', 'roussette'}, _b),
      ({'rosso', 'rouge', 'tinto', 'barbera', 'dolcetto', 'nebbiolo'}, _r),
    ]) {
      if (mots.any(motsDeLaCouleur.contains)) return couleurs;
    }
    return const [];
  }

  static final List<(String, String)> _uneSeuleCouleur = [
    ('alsace grand cru', 'white'),
    for (final a in VinsConnus.appellations)
      if (!regroupements.contains(a.nom))
        if (de(a) case [final seule]) (VinsConnus.normaliser(a.nom), seule),
  ];
}
