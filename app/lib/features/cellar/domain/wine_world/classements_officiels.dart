import '../../../../shared/utils/sans_accents.dart';
import 'wine_world.dart';

/// Classements viticoles officiels et publics (INAO, 1855, Graves 1959, Saint-Émilion, Pomerol,
/// VDP, etc.), en Dart pur pour tourner aussi dans `ancre_du_vin.js` côté serveur.
///
/// Permet de reconnaître le rang réel d'un vin même lorsque la mention (« Grand Cru », « Cru Classé »)
/// est absente de l'étiquette ou d'un import Vivino/Excel (ex. « Chambertin », « Montrachet »,
/// « Château Pichon Longueville Comtesse de Lalande », « Château Pontet-Canet », « Schlossberg »).
///
/// Ne contient que des faits réglementaires et classements publics officiels — aucune note critique.
class ClassementsOfficiels {
  ClassementsOfficiels._();

  static final _horsDesMots = RegExp(r'[^a-z0-9]+');
  static String _norm(String? s) =>
      sansAccents(s ?? '').replaceAll(_horsDesMots, ' ').trim();

  static bool _contientMot(String mots, String cible) =>
      cible.isNotEmpty && mots.contains(' $cible ');

  /// 24 Grands Crus de Côte de Nuits (INAO), hors cas ambigus traités avec garde-fou
  /// (`chambertin` seul vs `gevrey chambertin`, `musigny` seul vs `chambolle musigny`).
  static const List<String> grandsCrusCoteDeNuitsUnivoques = [
    'chambertin clos de beze',
    'clos de beze',
    'chapelle chambertin',
    'charmes chambertin',
    'griotte chambertin',
    'latricieres chambertin',
    'mazis chambertin',
    'mazoyeres chambertin',
    'ruchottes chambertin',
    'clos de la roche',
    'clos saint denis',
    'clos st denis',
    'clos des lambrays',
    'clos de tart',
    'bonnes mares',
    'le musigny',
    'clos de vougeot',
    'clos vougeot',
    'grands echezeaux',
    'echezeaux',
    'romanee conti',
    'la tache',
    'richebourg',
    'la romanee',
    'romanee saint vivant',
    'romanee st vivant',
    'la grande rue',
  ];

  /// 8 Grands Crus de Côte de Beaune (INAO), hors `corton` (vs `aloxe corton`) et
  /// `montrachet` seul (vs `puligny montrachet` / `chassagne montrachet`).
  static const List<String> grandsCrusCoteDeBeauneUnivoques = [
    'corton charlemagne',
    'corton bressandes',
    'corton renardes',
    'corton pougets',
    'corton perrieres',
    'corton clos du roi',
    'corton greves',
    'corton marechaudes',
    'chevalier montrachet',
    'batard montrachet',
    'bienvenues batard montrachet',
    'criots batard montrachet',
    'le montrachet',
  ];

  /// 7 climats officiels de l'AOC Chablis Grand Cru (INAO).
  static const List<String> climatsChablisGrandCru = [
    'blanchot',
    'bougros',
    'les clos',
    'grenouilles',
    'preuses',
    'valmur',
    'vaudesir',
  ];

  /// Les 51 Grands Crus d'Alsace (INAO). Les noms courts ou génériques (`brand`, `spiegel`)
  /// exigent le contexte alsacien dans [estGrandCruAlsace].
  static const List<String> grandsCrusAlsaceUnivoques = [
    'altenberg de bergbieten',
    'altenberg de bergheim',
    'altenberg de wolxheim',
    'bruderthal',
    'eichberg',
    'engelberg',
    'florimont',
    'frankstein',
    'froehn',
    'furstentum',
    'geisberg',
    'gloeckelberg',
    'goldert',
    'hatschbourg',
    'hengst',
    'kaefferkopf',
    'kanzlerberg',
    'kastelberg',
    'kessler',
    'kirchberg de barr',
    'kirchberg de ribeauville',
    'kitterle',
    'mambourg',
    'mandelberg',
    'marckrain',
    'moenchberg',
    'muenchberg',
    'ollwiller',
    'osterberg',
    'pfersigberg',
    'pfingstberg',
    'praelatenberg',
    'rangen',
    'rosacker',
    'saering',
    'schlossberg',
    'schoenenbourg',
    'sommerberg',
    'sonnenglanz',
    'sporen',
    'steingrubler',
    'steinert',
    'steinklotz',
    'vorbourg',
    'wiebelsberg',
    'wineck schlossberg',
    'winzenberg',
    'zinnkoepfle',
    'zotzenberg',
  ];

  static const List<String> _grandsCrusAlsaceContextuels = [
    'brand',
    'spiegel',
  ];

  /// Grands Crus Classés 1855 (1ers, 2es et super-crus), 1ers GCC Saint-Émilion et
  /// grands Pomerol historiques → [WineTier.sommet].
  static const List<String> _bordeauxSommet = [
    // 1ers Crus 1855
    'lafite rothschild',
    'chateau latour',
    'chateau margaux',
    'haut brion',
    'mouton rothschild',
    // 2es Crus 1855 + super-crus
    'rauzan segla',
    'rauzan gassies',
    'leoville las cases',
    'leoville poyferre',
    'leoville barton',
    'durfort vivens',
    'gruaud larose',
    'lascombes',
    'brane cantenac',
    'pichon longueville baron',
    'pichon baron',
    'pichon longueville comtesse',
    'pichon comtesse',
    'pichon lalande',
    'ducru beaucaillou',
    'cos d estournel',
    'chateau montrose',
    'chateau palmer',
    'lynch bages',
    'pontet canet',
    'calon segur',
    'grand puy lacoste',
    // Pessac-Léognan sommet
    'la mission haut brion',
    'haut bailly',
    'pape clement',
    'domaine de chevalier',
    'smith haut lafitte',
    // Saint-Émilion Premiers Grands Crus Classés (A & B)
    'cheval blanc',
    'chateau ausone',
    'chateau angelus',
    'chateau pavie',
    'chateau figeac',
    'chateau canon',
    'beausejour duffau',
    'beau sejour becot',
    'belair monange',
    'canon la gaffeliere',
    'larcis ducasse',
    'pavie macquin',
    'troplong mondot',
    'trotte vieille',
    'chateau valandraud',
    'clos fourtet',
    'la gaffeliere',
    'la mondotte',
    // Pomerol historiques
    'chateau lafleur',
    'chateau le pin',
    'chateau trotanoy',
    'vieux chateau certan',
    'chateau l evangile',
    'la conseillante',
    'l eglise clinet',
    'eglise clinet',
    'la fleur petrus',
    'chateau hosanna',
    'certan de may',
    'chateau clinet',
    'chateau gazin',
    'la violette',
    'latour a pomerol',
    'petit village',
  ];

  /// 3es, 4es, 5es Crus Classés 1855 et Crus Classés de Graves 1959 → [WineTier.premierCru].
  static const List<String> _bordeauxPremierCru = [
    // 3es Crus 1855
    'chateau kirwan',
    'chateau d issan',
    'chateau lagrange',
    'langoa barton',
    'chateau giscours',
    'malescot saint exupery',
    'malescot st exupery',
    'boyd cantenac',
    'cantenac brown',
    'chateau la lagune',
    'chateau desmirail',
    'chateau ferriere',
    'marquis d alesme',
    // 4es Crus 1855
    'chateau saint pierre',
    'chateau st pierre',
    'chateau talbot',
    'branaire ducru',
    'duhart milon',
    'chateau pouget',
    'la tour carnet',
    'lafon rochet',
    'chateau beychevelle',
    'prieure lichine',
    'marquis de terme',
    // 5es Crus 1855
    'chateau batailley',
    'haut batailley',
    'grand puy ducasse',
    'lynch moussas',
    'chateau dauzac',
    'chateau d armailhac',
    'chateau du tertre',
    'haut bages liberal',
    'chateau pedesclaux',
    'chateau belgrave',
    'chateau de camensac',
    'cos labory',
    'clerc milon',
    'croizet bages',
    'chateau cantemerle',
    // Crus Classés de Graves 1959 (autres)
    'chateau bouscaut',
    'chateau carbonnieux',
    'chateau couhins',
    'couhins lurton',
    'chateau de fieuzal',
    'latour martillac',
    'laville haut brion',
    'malartic lagraviere',
    'chateau olivier',
    'la tour haut brion',
    'les carmes haut brion',
    // Crus Bourgeois Exceptionnels & grands indépendants reconnus
    'sociando mallet',
    'chasse spleen',
    'chateau potensac',
    'chateau gloria',
    'chateau phelan segur',
    'phelan segur',
    'chateau meyney',
    'chateau labegorce',
    'chateau siran',
    'chateau nenin',
    'chateau beauregard',
  ];

  /// 1ers et 2es Crus Classés 1855 de Sauternes & Barsac (registre officiel public).
  static const List<String> sauternesCrusClasses1855 = [
    'la tour blanche',
    'lafaurie peyraguey',
    'clos haut peyraguey',
    'rayne vigneau',
    'chateau suduiraut',
    'chateau coutet',
    'chateau climens',
    'chateau guiraud',
    'chateau rieussec',
    'rabaud promis',
    'sigalas rabaud',
    'chateau de myrat',
    'doisy daene',
    'doisy dubroca',
    'doisy vedrines',
    'chateau d arche',
    'chateau filhot',
    'chateau broustet',
    'chateau nairac',
    'chateau caillou',
    'chateau suau',
    'chateau de malle',
    'chateau romer',
    'romer du hayot',
    'chateau lamothe guignard',
  ];

  static const Set<String> _motsBordeaux = {
    'bordeaux', 'medoc', 'haut', 'pauillac', 'margaux', 'julien', 'estephe',
    'moulis', 'listrac', 'pomerol', 'emilion', 'pessac', 'leognan', 'graves',
    'sauternes', 'barsac', 'fronsac', 'libournais',
  };

  /// Vrai si le texte nomme un Grand Cru de Bourgogne (hors noms de villages homonymes).
  static bool estGrandCruBourgogne(String texteNorme, {String? pays}) {
    if (!WineWorld.memePays('France', pays)) return false;
    final m = ' $texteNorme ';
    for (final gc in grandsCrusCoteDeNuitsUnivoques) {
      if (_contientMot(m, gc)) return true;
    }
    for (final gc in grandsCrusCoteDeBeauneUnivoques) {
      if (_contientMot(m, gc)) return true;
    }
    // Cas nommés homonymes de villages : seulement si le village n'est pas devant.
    if (_contientMot(m, 'chambertin') && !_contientMot(m, 'gevrey chambertin')) {
      return true;
    }
    if (_contientMot(m, 'musigny') && !_contientMot(m, 'chambolle musigny')) {
      return true;
    }
    if (_contientMot(m, 'montrachet') &&
        !_contientMot(m, 'puligny montrachet') &&
        !_contientMot(m, 'chassagne montrachet')) {
      return true;
    }
    if (_contientMot(m, 'corton') && !_contientMot(m, 'aloxe corton') &&
        !_contientMot(m, 'pernand vergelesses')) {
      return true;
    }
    if (_contientMot(m, 'chablis')) {
      for (final c in climatsChablisGrandCru) {
        if (_contientMot(m, c)) return true;
      }
    }
    return false;
  }

  /// Vrai si le texte nomme l'un des 51 Grands Crus d'Alsace (INAO).
  static bool estGrandCruAlsace(String texteNorme, {String? pays}) {
    if (!WineWorld.memePays('France', pays)) return false;
    final m = ' $texteNorme ';
    for (final gc in grandsCrusAlsaceUnivoques) {
      if (_contientMot(m, gc)) return true;
    }
    if (_contientMot(m, 'alsace') || _contientMot(m, 'riesling') ||
        _contientMot(m, 'gewurztraminer') || _contientMot(m, 'pinot gris')) {
      for (final gc in _grandsCrusAlsaceContextuels) {
        if (_contientMot(m, gc)) return true;
      }
    }
    return false;
  }

  /// Vrai si le texte nomme un Chablis Grand Cru (mention explicite ou l'un des 7 climats).
  static bool estChablisGrandCru(String texteNorme, {String? pays}) {
    if (!WineWorld.memePays('France', pays)) return false;
    final m = ' $texteNorme ';
    if (!_contientMot(m, 'chablis')) return false;
    if (_contientMot(m, 'chablis grand cru') || _contientMot(m, 'grand cru')) return true;
    for (final c in climatsChablisGrandCru) {
      if (_contientMot(m, c)) return true;
    }
    return false;
  }

  /// Rang déduit d'un classement officiel public (appelé par `AgingReference.rangDe` APRÈS
  /// avoir écarté les seconds vins). Renvoie nul si aucun classement connu ne s'applique.
  static WineTier? rangOfficiel({
    String? nom,
    String? producteur,
    String? appellation,
    String? region,
    String? sousRegion,
    String? cuvee,
    String? pays,
    required String couleur,
  }) {
    final lieu = _norm('${appellation ?? ''} ${region ?? ''} ${sousRegion ?? ''}');
    final tout = _norm('${nom ?? ''} ${cuvee ?? ''} ${producteur ?? ''} $lieu');
    if (tout.isEmpty) return null;

    if (estGrandCruBourgogne(tout, pays: pays)) return WineTier.sommet;
    if (estGrandCruAlsace(tout, pays: pays) && (couleur == 'white' || couleur == 'sweet')) {
      return WineTier.sommet;
    }

    // Bordeaux : exiger soit un lieu bordelais, soit un pays compatible (France/vide) et
    // la présence de « chateau » ou d'un lieu bordelais pour éviter les homonymes étrangers.
    if (WineWorld.memePays('France', pays)) {
      final motsLieu = lieu.split(' ').toSet();
      final contexteBordeaux = motsLieu.any(_motsBordeaux.contains) ||
          tout.contains('chateau') ||
          tout.contains('pomerol') ||
          tout.contains('pauillac') ||
          tout.contains('margaux') ||
          tout.contains('saint julien') ||
          tout.contains('saint estephe') ||
          tout.contains('saint emilion') ||
          tout.contains('pessac leognan') ||
          tout.contains('sauternes') ||
          tout.contains('barsac');
      if (contexteBordeaux) {
        final m = ' $tout ';
        if (couleur == 'red' || couleur == 'white') {
          for (final c in _bordeauxSommet) {
            if (_contientMot(m, c)) {
              // Un blanc sec de cru classé rouge ne doit pas hériter d'un facteur sommet excessif
              // sauf Pessac-Léognan où le blanc est lui aussi classé.
              if (couleur == 'white' &&
                  !_contientMot(m, 'pessac') &&
                  !_contientMot(m, 'graves') &&
                  !_contientMot(m, 'haut brion') &&
                  !_contientMot(m, 'chevalier') &&
                  !_contientMot(m, 'smith haut lafitte') &&
                  !_contientMot(m, 'pape clement') &&
                  !_contientMot(m, 'mission haut brion')) {
                continue;
              }
              return WineTier.sommet;
            }
          }
          // 3es–5es Crus Classés & Graves : la base Médoc communal vaut déjà 23 ans, « superieur » (× 1,15)
          // cale les 26–30 ans réels (Batailley, Saint-Pierre, Pédesclaux…) sans survieillir.
          for (final c in _bordeauxPremierCru) {
            if (_contientMot(m, c)) return WineTier.superieur;
          }
        }
      }
    }

    return null;
  }

  /// Délai minimal légal de mise sur le marché (en années après la vendange) imposé par
  /// certains cahiers des charges officiels (DOCG, DOCa, AOC) : évite de proposer d'ouvrir
  /// un Rioja Gran Reserva 3 ans après la vendange ou un Champagne millésimé à 2 ans.
  static int delaiLegalMinimum({
    required String? regionId,
    required String couleur,
    required String texteNorme,
    required WineTier rang,
  }) {
    final m = ' $texteNorme ';
    // Vin Jaune / Château-Chalon : 6 ans et 3 mois minimum sous voile (AOC).
    if ((_contientMot(m, 'vin jaune') || _contientMot(m, 'chateau chalon')) &&
        couleur == 'white') {
      return 7;
    }
    // Grands Crus de Bourgogne & Chablis Grand Cru : ouverture rarement avant 4 ans (blanc) / 5 ans (rouge).
    if (estGrandCruBourgogne(texteNorme) || regionId == 'fr_chablis_grand_cru') {
      return couleur == 'white' ? 4 : 5;
    }
    // Champagne millésimé : 36 mois minimum sur lattes après tirage (souvent 4+ ans après vendange).
    if (regionId == 'fr_champagne' && couleur == 'sparkling') {
      return 4;
    }
    // Rioja & Ribera del Duero (DOCa / DO) : Gran Reserva 60 mois (5 ans), Reserva 36 mois (3 ans).
    if ((regionId == 'es_rioja' || regionId == 'es_ribera') && couleur == 'red') {
      if (_contientMot(m, 'gran reserva')) return 5;
      if (_contientMot(m, 'reserva')) return 3;
    }
    // Barolo DOCG : 38 mois (Riserva : 62 mois).
    if (regionId == 'it_barolo' && couleur == 'red') {
      if (_contientMot(m, 'riserva')) return 5;
      return 4;
    }
    // Brunello di Montalcino DOCG : 5 ans (Riserva : 6 ans).
    if (regionId == 'it_brunello' && couleur == 'red') {
      if (_contientMot(m, 'riserva')) return 6;
      return 5;
    }
    // Amarone della Valpolicella DOCG : 24 mois mini (Riserva : 48 mois).
    if (regionId == 'it_amarone' && couleur == 'red') {
      if (_contientMot(m, 'riserva')) return 5;
      return 4;
    }
    return 0;
  }
}
