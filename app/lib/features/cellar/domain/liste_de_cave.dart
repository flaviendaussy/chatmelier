import '../../../shared/utils/pays.dart';
import '../../recherche/domain/appellation_d_un_vin_connu.dart';
import '../../recherche/domain/couleurs_des_appellations.dart';
import '../../recherche/domain/recherche_de_vin.dart' show RechercheDeVin;
import '../../recherche/domain/region_d_une_appellation.dart';
import 'bottle.dart';
import 'carte_des_regions.dart';
import 'colonnes_de_liste.dart';
import 'lecteur_de_classeur.dart';
import 'valeurs_de_liste.dart';
import 'vin_importe.dart';
import 'vins_connus/vins_connus.dart';
import 'wine_world/wine_world.dart';

/// Pourquoi une feuille n'est pas importée d'office.
enum FeuilleAPart { bues, envies, dejaDansUneAutre, pasDesVins }

/// Une ligne qui n'a pas donné de vin : elle est montrée, jamais inventée.
class LigneNonLue {
  final int ligne;
  final String texte;

  const LigneNonLue(this.ligne, this.texte);
}

/// Une feuille du fichier, et les vins qu'on y a lus.
class FeuilleComprise {
  final FeuilleLue feuille;
  final List<ColonneDeListe> colonnes;
  final List<ImportedWineCandidate> vins;
  final List<LigneNonLue> nonLues;
  final FeuilleAPart? aPart;

  const FeuilleComprise({
    required this.feuille,
    required this.colonnes,
    required this.vins,
    this.nonLues = const [],
    this.aPart,
  });

  String get nom => feuille.nom;

  /// Rien n'y nomme un vin : un tableau de statistiques, une légende, ou une liste que l'app ne sait pas lire.
  bool get sansVin => vins.isEmpty;
}

/// D'où vient un vin : ce qu'une case, un titre ou une feuille en dit.
class _Lieu {
  final String? pays, region, sousRegion, appellation;
  const _Lieu({this.pays, this.region, this.sousRegion, this.appellation});
}

/// Les régions comme on les écrit dans une liste, avec leur pays. Plusieurs portent aussi le nom d'une appellation
/// (Languedoc, Corse, Provence, Jura) : écrites dans une colonne « Région » ou en titre, ce sont des régions.
final _regionsDites = {
  for (final (nom, pays, mots) in const [
    ('Bordeaux', 'France', 'bordeaux,bordelais,bdx,rive gauche,rive droite,libournais,sauternais'),
    ('Bourgogne', 'France', 'bourgogne,burgundy,bgne,cote de nuits,cote de beaune,cote chalonnaise,cote d or,maconnais,chablisien,yonne'),
    ('Beaujolais', 'France', 'beaujolais,crus du beaujolais,beaujolais crus'),
    ('Champagne', 'France', 'champagne,champagnes'),
    ('Alsace', 'France', 'alsace'),
    ('Vallée de la Loire', 'France', 'loire,vallee de la loire,val de loire,vallee de loire,loire valley,pays nantais,centre loire,anjou saumur'),
    ('Vallée du Rhône', 'France', 'rhone,vallee du rhone,rhone valley,rodano'),
    ('Vallée du Rhône Nord', 'France', 'rhone nord,rhone septentrional,nord rhone,vallee du rhone nord,rhone n,northern rhone'),
    ('Vallée du Rhône Sud', 'France', 'rhone sud,rhone meridional,sud rhone,vallee du rhone sud,rhone s,southern rhone'),
    ('Provence', 'France', 'provence'),
    ('Languedoc', 'France', 'languedoc,languedoc roussillon'),
    ('Roussillon', 'France', 'roussillon'),
    ('Corse', 'France', 'corse,corsica'),
    ('Sud-Ouest', 'France', 'sud ouest,sudouest,southwest,south west'),
    ('Jura', 'France', 'jura'),
    ('Savoie', 'France', 'savoie,savoie bugey'),
    ('Bugey', 'France', 'bugey'),
    ('Lorraine', 'France', 'lorraine'),
    ('Auvergne', 'France', 'auvergne'),
    ('Cognac', 'France', 'cognac'),
    ('Armagnac', 'France', 'armagnac,bas armagnac'),
    ('Piémont', 'Italie', 'piemont,piedmont,piemonte'),
    ('Toscane', 'Italie', 'toscane,toscana,tuscany'),
    ('Vénétie', 'Italie', 'venetie,veneto'),
    ('Sicile', 'Italie', 'sicile,sicilia,sicily'),
    ('Pouilles', 'Italie', 'pouilles,puglia,apulia'),
    ('Sardaigne', 'Italie', 'sardaigne,sardegna,sardinia'),
    ('Ombrie', 'Italie', 'ombrie,umbria'),
    ('Abruzzes', 'Italie', 'abruzzes,abruzzo'),
    ('Campanie', 'Italie', 'campanie,campania'),
    ('Lombardie', 'Italie', 'lombardie,lombardia,lombardy'),
    ('Marches', 'Italie', 'marches,marche'),
    ('Émilie-Romagne', 'Italie', 'emilie romagne,emilia romagna'),
    ('Haut-Adige', 'Italie', 'haut adige,alto adige,trentin haut adige,trentino alto adige'),
    ('Frioul-Vénétie Julienne', 'Italie', 'frioul,friuli,friuli venezia giulia'),
    ('Catalogne', 'Espagne', 'catalogne,catalunya,cataluna,catalonia'),
    ('Castille-et-León', 'Espagne', 'castille et leon,castilla y leon,castille leon'),
    ('Galice', 'Espagne', 'galice,galicia'),
    ('Andalousie', 'Espagne', 'andalousie,andalucia'),
    ('Californie', 'États-Unis', 'californie,california'),
  ])
    for (final m in mots.split(',')) m: _Lieu(pays: pays, region: nom),
};

/// Les coins d'une région qu'on écrit à sa place : la région, et ce coin en sous-région.
const _coins = {
  'rive gauche', 'rive droite', 'libournais', 'sauternais', 'cote de nuits', 'cote de beaune', 'cote chalonnaise', 'cote d or', //
  'maconnais', 'chablisien', 'yonne', 'pays nantais', 'centre loire', 'anjou saumur',
};

/// Comprend une liste de cave : ses colonnes, ses titres intermédiaires, puis chaque vin (24/12).
///
/// Tout se fait sur l'appareil, sans IA : la même liste donne toujours les mêmes vins, cinq cents lignes se lisent en
/// moins d'une seconde, et une ligne sans nom reste une ligne sans nom. L'IA, elle, avait fait de lignes illisibles un
/// « Château Margaux Selection 2024 » et un « Pétrus 1961 ».
class ListeDeCave {
  ListeDeCave._();

  /// Les feuilles du fichier et leurs vins. [corrections] : les colonnes que la personne a rectifiées, par feuille.
  static List<FeuilleComprise> comprendre(
    List<FeuilleLue> feuilles, {
    Map<String, Map<int, RoleDeColonne>> corrections = const {},
    int? cetteAnnee,
  }) {
    late final List<FeuilleComprise> resultat;
    for (final _ in _etapes(feuilles, corrections, cetteAnnee ?? DateTime.now().year, (r) => resultat = r)) {}
    return resultat;
  }

  /// La même lecture, qui laisse l'écran respirer entre deux lignes : sur le web, rien d'autre ne tourne pendant qu'elle
  /// travaille, et la page semblait figée.
  static Future<List<FeuilleComprise>> comprendreEnDouceur(
    List<FeuilleLue> feuilles, {
    Map<String, Map<int, RoleDeColonne>> corrections = const {},
    int? cetteAnnee,
    void Function(double part)? progres,
  }) async {
    late final List<FeuilleComprise> resultat;
    final total = feuilles.fold(1, (s, f) => s + f.lignes.length);
    final chrono = Stopwatch()..start();
    var faites = 0;
    for (final _ in _etapes(feuilles, corrections, cetteAnnee ?? DateTime.now().year, (r) => resultat = r)) {
      faites++;
      if (chrono.elapsedMilliseconds < 12) continue;
      progres?.call((faites / total).clamp(0, 1));
      await Future<void>.delayed(Duration.zero);
      chrono.reset();
    }
    return resultat;
  }

  /// Une étape par ligne lue.
  static Iterable<void> _etapes(List<FeuilleLue> feuilles, Map<String, Map<int, RoleDeColonne>> corrections, int an,
      void Function(List<FeuilleComprise>) fini) sync* {
    final lues = <FeuilleComprise>[];
    for (final f in feuilles) {
      for (final t in ColonnesDeListe.tableaux(f)) {
        final plan = ColonnesDeListe.plan(t);
        final lecture = _Lecture(plan ?? t, {if (plan != null) ...ColonnesDeListe.rolesDuPlan, ...?corrections[t.nom]}, an);
        yield* lecture.etapes();
        lues.add(lecture.resultat);
      }
    }
    fini(_misesDeCote(lues));
  }

  static List<FeuilleComprise> _misesDeCote(List<FeuilleComprise> lues) {
    // « Inventaire » puis « Rouges », « Blancs » : les mêmes vins deux fois. La plus complète est gardée.
    final cles = [for (final f in lues) {for (final v in f.vins) cleDe(v)}];
    bool enDouble(int i) => cles[i].length >= 3 &&
        [
          for (final (j, autre) in lues.indexed)
            if (j != i && autre.aPart == null && (cles[j].length > cles[i].length || (cles[j].length == cles[i].length && j < i)))
              cles[i].where(cles[j].contains).length >= cles[i].length * 0.9,
        ].any((x) => x);
    // « Fournisseurs », « Mode d'emploi » : à côté d'une cave, ce n'en est pas une autre. Seule, la liste est montrée.
    final uneCave = lues.any((f) => f.aPart == null && f.vins.isNotEmpty && !_parleDAutreChose(f));
    return [
      for (final (i, f) in lues.indexed)
        if (f.aPart ?? (uneCave && _parleDAutreChose(f) ? FeuilleAPart.pasDesVins : enDouble(i) ? FeuilleAPart.dejaDansUneAutre : null) case final raison?)
          FeuilleComprise(feuille: f.feuille, colonnes: f.colonnes, vins: f.vins, nonLues: f.nonLues, aPart: raison)
        else
          f,
    ];
  }

  static final _autreChose = RegExp(r' (fournisseurs?|cavistes?|vignerons?|producteurs?|domaines?|contacts?|adresses?|carnet|visites?|notice|mode d emploi|aide|lisez moi|'
      r'suppliers?|merchants?|growers?|producers?|addresses|help|read ?me|proveedores?|productores?|contactos?|direcciones|ayuda|fornitori|produttori|contatti|indirizzi|aiuto) ');

  /// Presque rien n'y dit un vin (une année, une couleur, une appellation, un domaine), ou son nom annonce autre chose et
  /// aucune ligne n'a de millésime : un carnet d'adresses de domaines nomme des domaines.
  static bool _parleDAutreChose(FeuilleComprise f) {
    if (f.vins.isEmpty) return false;
    bool ditUnVin(ImportedWineCandidate v) =>
        v.vintage != null || v.appellation != null || v.producer != null || !v.doutes.contains(DouteDImport.couleur);
    return f.vins.where(ditUnVin).length < f.vins.length * 0.4 ||
        f.vins.every((v) => v.vintage == null) && _autreChose.hasMatch(' ${ValeursDeListe.mots(f.nom)} ');
  }

  /// Décoche les vins déjà dans la cave : importer deux fois la même liste ne double rien.
  static void marquerDejaEnCave(Iterable<ImportedWineCandidate> vins, Iterable<Bottle> cave) {
    final dejaLa = {
      for (final b in cave)
        if (b.wine case final w?)
          _cle(nom: w.name, producteur: w.producer, cuvee: w.cuveeParcel, appellation: w.appellation, type: w.type, annee: w.vintage, format: b.bottleSize),
    };
    if (dejaLa.isEmpty) return;
    for (final v in vins) {
      if (!dejaLa.contains(cleDe(v))) continue;
      v
        ..dejaEnCave = true
        ..isSelected = false;
    }
  }

  /// Ce qui fait qu'une bouteille est « la même » : le vin, son année, sa couleur et son format.
  static String cleDe(ImportedWineCandidate v) => _cle(
      nom: v.name, producteur: v.producer, cuvee: v.cuvee, appellation: v.appellation, type: v.type, annee: v.vintage, format: v.bottleSize);

  static const _motsSansPoids = {
    'chateau', 'domaine', 'maison', 'clos', 'vin', 'vins', 'grand', 'cru', 'de', 'du', 'des', 'la', 'le', 'les', 'l', 'd', 'et', 'en', //
    'rouge', 'blanc', 'rose', 'aoc', 'aop', 'igp', 'red', 'white', 'wine', 'the', 'of',
  };

  static String _cle({
    required String nom,
    String? producteur,
    String? cuvee,
    String? appellation,
    required String type,
    int? annee,
    required String format,
  }) {
    final mots = VinsConnus.normaliser('${producteur ?? ''} $nom ${cuvee ?? ''}').split(' ').toSet();
    final lieu = VinsConnus.normaliser(appellation).split(' ').toSet();
    // « Domaine Tempier, Bandol » et « Tempier » : le lieu ne distingue rien, sauf s'il est tout ce qu'on a.
    var utiles = mots.difference(_motsSansPoids).difference(lieu).difference({'$annee'});
    if (utiles.isEmpty) utiles = mots.difference({'$annee'});
    return '${(utiles.toList()..sort()).join(' ')}|${VinsConnus.couleurDe(type) ?? ''}|${annee ?? ''}|$format';
  }

  /// Un nom qui n'en est pas un : l'ancien import a rempli une cave de « Unknown Wine ID 38-263 ».
  static bool sansNom(String? brut) {
    final m = ValeursDeListe.mots(brut);
    if (m.length < 2 || !RegExp(r'[a-z]{2}').hasMatch(m)) return true;
    return RegExp(r'^(unknown|inconnue?|non identifiee?|unidentified|non renseignee?|sans nom|a completer|n a|nc|nr|null|none|vin|wine|test)\b(?! (de|du|des|d|jaune|santo|nobile)\b)')
        .hasMatch(m);
  }

  /// Le lieu qu'un texte nomme tout entier : un pays, une région ou une appellation. Nul dès qu'un mot dit autre chose.
  static _Lieu? _lieuExact(String brut) {
    final m = VinsConnus.normaliser(brut);
    if (m.length < 3) return null;
    if (Pays.code(brut) != null) return _Lieu(pays: Pays.nom(brut, 'fr'));
    if (_regionsDites[m] case final r?) {
      return _coins.contains(m) ? _Lieu(pays: r.pays, region: r.region, sousRegion: ValeursDeListe.nom(brut)) : r;
    }
    final a = VinsConnus.appellation(appellation: brut);
    final estElle = a != null && VinsConnus.normaliser(a.nom) == m;
    if (!estElle || a.generique) {
      for (final r in CarteDesRegions.classiques) {
        if (VinsConnus.normaliser(r.nom) == m ||
            r.mots.any((x) => VinsConnus.normaliser(x) == m && (VinsConnus.appellation(appellation: x)?.generique ?? true))) {
          return _Lieu(pays: r.pays, region: r.nom);
        }
      }
    }
    if (estElle) return _Lieu(pays: a.pays, appellation: a.nom);
    if (_appellationOfficielle(brut, null) case (final nom, final pays)?) return _Lieu(pays: pays, appellation: nom);
    if (a != null && a.alias.any((x) => VinsConnus.normaliser(x) == m)) return _Lieu(pays: a.pays, appellation: ValeursDeListe.nom(brut));
    final pays = WineWorld.paysDe(region: brut);
    return pays == null ? null : _Lieu(pays: pays, region: ValeursDeListe.nom(brut));
  }

  static const _raccourcis = {
    'cdp': 'Châteauneuf-du-Pape', 'chateauneuf': 'Châteauneuf-du-Pape', 'chateauneuf du p': 'Châteauneuf-du-Pape', //
    'cdr': 'Côtes du Rhône', 'nsg': 'Nuits-Saint-Georges', 'saint jo': 'Saint-Joseph', 'crozes': 'Crozes-Hermitage',
    'saint emilion gc': 'Saint-Émilion Grand Cru', 'gevrey': 'Gevrey-Chambertin', 'chambolle': 'Chambolle-Musigny',
    'vosne': 'Vosne-Romanée', 'puligny': 'Puligny-Montrachet', 'chassagne': 'Chassagne-Montrachet', 'morey': 'Morey-Saint-Denis',
  };

  /// L'appellation telle qu'elle s'écrit officiellement (« PAUILLAC » → « Pauillac »), et son pays. Nulle quand le texte
  /// en dit plus ou moins que ce nom : on ne perd pas un « 1er cru ».
  static (String, String)? _appellationOfficielle(String brut, String? pays) {
    final m = VinsConnus.normaliser(brut);
    if (m.isEmpty) return null;
    final sansSigle = m.replaceAll(RegExp(r'\b(aoc|aop|igp|vdp|doc|docg|do|doca|ac|appellation|controlee)\b'), ' ').replaceAll(RegExp(' +'), ' ').trim();
    if (_raccourcis[sansSigle] case final nom?) return (nom, 'France');
    for (final cherche in {brut, sansSigle}) {
      final n = VinsConnus.normaliser(cherche);
      final a = VinsConnus.appellation(appellation: cherche, pays: pays);
      if (a != null && VinsConnus.normaliser(a.nom) == n) return (a.nom, a.pays);
      final e = AopEurope.trouver(appellation: cherche, pays: pays);
      if (e != null && VinsConnus.normaliser(e.nom) == n) return (e.nom, e.pays);
    }
    return null;
  }
}

/// La lecture d'une feuille, ligne après ligne.
class _Lecture {
  _Lecture(this.f, this.comme, this.an);

  FeuilleLue f;
  final Map<int, RoleDeColonne> comme;
  final int an;

  final Map<RoleDeColonne, List<ColonneDeListe>> _parRole = {};
  final Map<RoleDeColonne, bool> _groupees = {};
  final Map<RoleDeColonne, String> _dernier = {};

  /// Ce que disent la feuille et les titres intermédiaires (« VINS ROUGES », « BOURGOGNE », « Casier 3 »).
  String? _couleurDuTitre;
  _Lieu _lieuDuTitre = const _Lieu();
  String? _casierDuTitre;

  /// La personne écrit-elle « blanc » quand un vin l'est ? Alors un Châteauneuf sans rien est un rouge.
  bool _ditLesBlancs = false;

  /// Beaucoup de quantités vides : elle ne l'écrit que s'il y en a plusieurs.
  bool _videVautUn = false;

  late final FeuilleComprise resultat;

  Iterable<void> etapes() sync* {
    var (:entete, :colonnes) = ColonnesDeListe.comprendre(f, comme: comme);
    // Un texte au fil de la plume (« Tempier, Bandol 2019, 6 bouteilles ») : ses virgules ne font pas des colonnes.
    // Elles en font quand l'année tient toujours la même place, seule entre deux virgules.
    if (f.phrases.isNotEmpty && entete == null && comme.isEmpty && f.largeur > 1) {
      final ici = colonnes.where((c) => c.role == RoleDeColonne.millesime).firstOrNull?.index ?? -1;
      bool datee(String c) => ValeursDeListe.annee(c, cetteAnnee: an, abregee: false) != null;
      final datees = [for (final l in f.lignes) if (l.cases.any(datee)) l];
      final rangees = datees.where((l) => datee(l[ici])).length;
      if (datees.length >= f.lignes.length * 0.5 && rangees < datees.length * 0.8) {
        f = FeuilleLue(f.nom, [
          for (final l in f.lignes) LigneLue(l.numero, [f.phrases[l.numero]!]),
        ]);
        (:entete, :colonnes) = ColonnesDeListe.comprendre(f);
      }
    }
    if (!colonnes.any((c) => c.role.nommeLeVin)) {
      resultat = FeuilleComprise(feuille: f, colonnes: colonnes, vins: const []);
      return;
    }
    for (final c in colonnes) {
      (_parRole[c.role] ??= []).add(c);
    }
    final donnees = [for (final (i, l) in f.lignes.indexed) if (i > (entete ?? -1)) l];
    for (final r in const [RoleDeColonne.pays, RoleDeColonne.region, RoleDeColonne.couleur, RoleDeColonne.appellation, RoleDeColonne.domaine]) {
      if (_parRole[r] case [final seule]) _groupees[r] = _estGroupee(donnees, seule.index, domaine: r == RoleDeColonne.domaine);
    }
    final nommantes = [for (final r in _parRole.entries) if (r.key == RoleDeColonne.vin || r.key == RoleDeColonne.cuvee || r.key == RoleDeColonne.domaine) ...r.value];
    final ditsBlancs = donnees.where((l) => nommantes.any((c) => const {'white', 'rosé'}.contains(_couleurDuNom(l[c.index]).$1))).length;
    _ditLesBlancs = ditsBlancs >= 2 && ditsBlancs >= donnees.length * 0.01;
    if (_parRole[RoleDeColonne.quantite] case [final q]) {
      _videVautUn = donnees.where((l) => l.remplies > 1 && l[q.index].isEmpty).length > donnees.length * 0.4;
    }
    final noms = [for (final l in donnees) if (_case(l, RoleDeColonne.vin) case final n when n.isNotEmpty) n];
    if (!_parRole.containsKey(RoleDeColonne.quantite)) _lireLesNombresEnTete(noms);
    if (!_parRole.containsKey(RoleDeColonne.millesime)) {
      int combien(bool Function(String n) oui) => noms.where(oui).length;
      _abrege = noms.length >= 3 &&
          combien((n) => ValeursDeListe.anneeAbregeeALaFin(n, cetteAnnee: an, habitude: true).annee != null) >= noms.length * 0.6 &&
          combien((n) => ValeursDeListe.anneeDansLeNom(n, cetteAnnee: an).annee != null) <= noms.length * 0.1;
    }
    _titre(f.nom);
    // « VINS ROUGES » écrit au-dessus du tableau vaut pour lui, s'il est seul : « Rouges 45, Blancs 23 » fait un compte.
    final audessus = {
      for (final (i, l) in f.lignes.indexed)
        if (i < (entete ?? 0) && l.remplies <= 2 && _lireTitre(l.cases.firstWhere((c) => c.isNotEmpty)) != null)
          l.cases.firstWhere((c) => c.isNotEmpty),
    };
    if (audessus.length == 1) _titre(audessus.single);

    final vins = <ImportedWineCandidate>[];
    final nonLues = <LigneNonLue>[];
    Map<RoleDeColonne, String> precedente = const {};
    for (final l in donnees) {
      yield null;
      if (entete != null && ColonnesDeListe.repeteLesTitres(l, f.lignes[entete])) continue;
      final premiere = l.cases.firstWhere((c) => c.isNotEmpty);
      if (_total.hasMatch(ValeursDeListe.mots(premiere))) continue;
      if (_estUnTitre(l)) continue;
      final (vin, lue) = _vin(l, precedente);
      if (vin == null) {
        nonLues.add(LigneNonLue(l.numero, l.cases.where((c) => c.isNotEmpty).join(' · ')));
        continue;
      }
      precedente = lue;
      vins.add(vin);
    }
    resultat = FeuilleComprise(feuille: f, colonnes: colonnes, vins: _rassembler(vins), nonLues: nonLues, aPart: _aPart(f.nom));
  }

  /// « 6 Château Talbot 2005 » : un nombre devant presque chaque nom compte les bouteilles, ou numérote les lignes.
  void _lireLesNombresEnTete(List<String> noms) {
    final nombres = [for (final n in noms) if (_enTete.firstMatch(n) case final m?) int.parse(m.group(1)!)];
    if (nombres.length < 2 || nombres.length < noms.length * 0.6) return;
    final suite = [for (var i = 1; i < nombres.length; i++) nombres[i] > nombres[i - 1]].where((x) => x).length;
    _numerote = nombres.length >= 3 && suite == nombres.length - 1;
    _compteEnTete = !_numerote;
  }

  bool _compteEnTete = false, _numerote = false;

  /// La liste écrit ses années en deux chiffres : « Meyney 10 », « Talbot 05 ».
  bool _abrege = false;
  static final _enTete = RegExp(r'^\s*(\d{1,3})\s+(?=\p{L})', unicode: true);

  static final _total = RegExp(r'^(total|totaux|sous total|s total|grand total|somme|soit|nombre (total|de)|valeur totale|moyenne|nb (total|de))\b');

  static FeuilleAPart? _aPart(String nom) {
    final m = ' ${ValeursDeListe.mots(nom)} ';
    if (RegExp(r' (bue?s?|drunk|consomm\w*|historique|sorties?|archives?|terminee?s?|finie?s?|degustee?s?|vides?|bebidos|bevuti|consumed) ').hasMatch(m)) {
      return FeuilleAPart.bues;
    }
    if (RegExp(r' (envies?|souhaits?|wish ?list|a acheter|acheter|to buy|commandes?|deseos|desideri) ').hasMatch(m)) return FeuilleAPart.envies;
    return null;
  }

  // ─────────────────────────── Les titres intermédiaires ───────────────────────────

  static const _motsDeTitre = {
    'vin', 'vins', 'wine', 'wines', 'les', 'le', 'la', 'nos', 'mes', 'de', 'des', 'du', 'd', 'region', 'regions', 'cave', 'liste', //
    'appellation', 'appellations', 'secs', 'sec', 'tranquilles', 'bouteilles', 'bt', 'btl', 'autres', 'divers', 'france', 'et', 'feuille', 'sheet',
  };
  static const _motsDeCouleur = {
    'rouge', 'rouges', 'red', 'reds', 'rosso', 'rossi', 'tinto', 'tintos', 'blanc', 'blancs', 'white', 'whites', 'bianco', 'bianchi', 'blanco', //
    'blancos', 'rose', 'roses', 'rosado', 'rosados', 'rosato', 'rosati', 'champagnes', 'bulles', 'effervescents', 'effervescent', 'mousseux',
    'petillants', 'cremants', 'sparkling', 'liquoreux', 'moelleux', 'doux', 'dessert', 'desserts', 'mutes', 'vdn', 'portos', 'spiritueux',
    'whiskies', 'whiskys', 'rhums', 'alcools', 'oranges', 'orange',
  };
  static final _rangement = RegExp(r'^(casier|etagere|clayette|colonne|armoire|caisse|rack|bac|niveau|rangee|cellier|emplacement)\b');

  /// « VINS ROUGES », « Bourgogne blancs », « Italie », « Casier 3 » : ce que le titre dit des vins qui le suivent.
  bool _titre(String brut) {
    final lu = _lireTitre(brut);
    if (lu == null) return false;
    _couleurDuTitre = lu.couleur ?? _couleurDuTitre;
    _lieuDuTitre = lu.lieu ?? _lieuDuTitre;
    _casierDuTitre = lu.casier ?? _casierDuTitre;
    return true;
  }

  static ({String? couleur, _Lieu? lieu, String? casier})? _lireTitre(String brut) {
    final m = ValeursDeListe.mots(brut);
    if (m.isEmpty) return null;
    if (_rangement.hasMatch(m)) return (couleur: null, lieu: null, casier: brut.trim());
    final mots = [for (final x in m.split(' ')) if (int.tryParse(x) == null) x];
    final couleurs = [for (final x in mots) if (_motsDeCouleur.contains(x)) x];
    final reste = [for (final x in mots) if (!_motsDeCouleur.contains(x) && !_motsDeTitre.contains(x)) x];
    final couleur = couleurs.isEmpty ? null : ValeursDeListe.couleur(couleurs.join(' '));
    // Le lieu se lit dans le titre entier d'abord : « Vin de Savoie » perdrait son sens sans ses petits mots.
    final lieu = ListeDeCave._lieuExact(brut) ?? (reste.isEmpty ? null : ListeDeCave._lieuExact(_sansCouleurNiNombre(brut)));
    if (couleur == null && lieu == null) return null;
    if (reste.isNotEmpty && lieu == null) return null; // « Cave de Blanc-Mesnil »
    return (couleur: couleur, lieu: lieu, casier: null);
  }

  static String _sansCouleurNiNombre(String brut) => brut
      .split(RegExp(r'[\s:()\-–—/]+'))
      .where((x) => !_motsDeCouleur.contains(ValeursDeListe.mots(x)) && !const {'vins', 'vin', 'wines', 'les', 'bouteilles', 'bt'}.contains(ValeursDeListe.mots(x)) && int.tryParse(x) == null)
      .join(' ');

  /// Une ligne qui ne porte qu'un titre, avec parfois un compte à côté (« Rouges | 45 »).
  bool _estUnTitre(LigneLue l) {
    final pleines = [for (final c in l.cases) if (c.isNotEmpty) c];
    if (pleines.length > 2 || pleines.first.length > 60) return false;
    if (pleines.length == 2 && !RegExp(r'^\d+(\s*(bt|btl|bouteilles?|vins?))?$').hasMatch(pleines[1])) return false;
    if (ValeursDeListe.anneeDansLeNom(pleines.first, cetteAnnee: an).annee != null) return false;
    return _titre(pleines.first);
  }

  // ─────────────────────────── Une ligne ───────────────────────────

  String _case(LigneLue l, RoleDeColonne r) {
    for (final c in _parRole[r] ?? const <ColonneDeListe>[]) {
      final v = l[c.index];
      if (v.isNotEmpty && !_vide.hasMatch(v)) return v;
    }
    return '';
  }

  /// « Unknown », « 9999 », « ? » : ce que les logiciels et les gens écrivent dans une case qu'ils n'ont pas remplie.
  static final _vide = RegExp(r'^(unknown|inconnue?|n/?a|nc|9999|null|none|\?+|\.+)$', caseSensitive: false);

  /// La case, ou celle du dessus quand la colonne n'écrit chaque valeur qu'une fois par groupe.
  String _caseOuGroupe(LigneLue l, RoleDeColonne r) {
    final v = _case(l, r);
    if (_groupees[r] != true) return v;
    if (v.isNotEmpty) return _dernier[r] = v;
    return _dernier[r] ?? '';
  }

  /// « Bourgogne » écrit une fois, puis des cases vides jusqu'à « Bordeaux » : un groupe. Une liste à trous, elle,
  /// répète la même région sur deux lignes de suite.
  static bool _estGroupee(List<LigneLue> lignes, int c, {required bool domaine}) {
    final v = [for (final l in lignes) if (l.remplies > 1) l[c]];
    if (v.length < 4 || v.first.isEmpty) return false;
    final pleines = [for (final x in v) if (x.isNotEmpty) x];
    final vides = 1 - pleines.length / v.length;
    var cote = 0;
    for (var i = 1; i < v.length; i++) {
      if (v[i].isEmpty || v[i - 1].isEmpty) continue;
      if (v[i] == v[i - 1]) return false;
      cote++;
    }
    if (domaine) return vides >= 0.4 && pleines.toSet().length >= pleines.length * 0.9;
    return vides >= 0.6 || (vides >= 0.3 && cote >= 5 && v.length >= 10);
  }

  static final _prefixeDeDomaine = RegExp(
      r'^(ch[âa]teau|domaine|clos|maison|mas|cave|vignobles?|bodegas?|cantina|tenuta|fattoria|podere|castello|azienda|quinta|weingut|celler|finca|abbaye|prieur[ée])\b',
      caseSensitive: false);
  static final _chateau = RegExp(r'^ch[âa]teau\b', caseSensitive: false);
  static final _estDomaine = RegExp(r'^domaine\b', caseSensitive: false);

  /// Ce qui s'écrit à la place d'une appellation, et ne nomme pas un vin.
  static final _sansAppellation = RegExp(r'^(igp|igt|vdp|vdf|vins? de (pays|france|table)|vino da tavola)\b', caseSensitive: false);

  /// Les mots d'un nom de domaine, sans « Domaine » ni les liaisons : deux dans « Domaine Jean Fournier ».
  static int _motsPropres(String nom) => VinsConnus.normaliser(nom).split(' ').skip(1).where((m) => !_liaisons.contains(m)).length;

  /// « Mas Jullien blanc » : le domaine est Mas Jullien.
  static String _sansCouleurALaFin(String nom) {
    final mots = _mot.allMatches(nom).toList();
    if (mots.length < 3 || !_derniersMots.containsKey(VinsConnus.normaliser(mots.last.group(0)))) return nom;
    final connu = VinsConnus.trouver(nom: nom); // le domaine de Mas Blanc garde son nom entier
    if (connu != null && VinsConnus.normaliser(connu.vin.nom).endsWith(' ${VinsConnus.normaliser(mots.last.group(0))}')) return nom;
    return nom.substring(0, mots[mots.length - 2].end);
  }

  static bool _commencePar(String nom, String debut) => '${VinsConnus.normaliser(nom)} '.startsWith('${VinsConnus.normaliser(debut)} ');

  /// Où finit [debut] dans [nom], compté en mots : « Dom. Tempier » et « Domaine Tempier » n'ont pas la même longueur.
  static int _finDe(String nom, String debut) {
    final n = VinsConnus.normaliser(debut).split(' ').length;
    final mots = _mot.allMatches(nom).toList();
    return n > mots.length ? nom.length : mots[n - 1].end;
  }

  static String? _nomPropre(String brut) => ListeDeCave.sansNom(brut) ? null : ValeursDeListe.nom(brut.replaceFirst(_puce, ''));
  static final _puce = RegExp(r'^\s*(?:[-–—•*·▪>‣◦●○■□☐☑✓✔]+|\[[ xX]?\]|\d{1,3}[.)])\s+');

  (ImportedWineCandidate?, Map<RoleDeColonne, String>) _vin(LigneLue l, Map<RoleDeColonne, String> precedente) {
    String lire(RoleDeColonne r) => _case(l, r);
    final lue = {
      for (final r in const [
        RoleDeColonne.vin, RoleDeColonne.domaine, RoleDeColonne.cuvee, RoleDeColonne.appellation, RoleDeColonne.region, //
        RoleDeColonne.sousRegion, RoleDeColonne.pays, RoleDeColonne.couleur, RoleDeColonne.classement, RoleDeColonne.cepages,
      ])
        r: _caseOuGroupe(l, r),
    };
    // Un nom déjà dit au-dessus, une autre année : « Domaine Tempier | 2015 », puis « | 2016 ».
    if (![RoleDeColonne.vin, RoleDeColonne.domaine, RoleDeColonne.cuvee].any((r) => lire(r).isNotEmpty) &&
        lire(RoleDeColonne.appellation).isEmpty &&
        precedente.isNotEmpty &&
        [RoleDeColonne.millesime, RoleDeColonne.quantite, RoleDeColonne.format].any((r) => lire(r).isNotEmpty)) {
      for (final e in precedente.entries) {
        if (lue[e.key]!.isEmpty) lue[e.key] = e.value;
      }
    }
    var vin = _nomPropre(lue[RoleDeColonne.vin]!);
    var domaine = _nomPropre(lue[RoleDeColonne.domaine]!);
    var cuvee = _nomPropre(lue[RoleDeColonne.cuvee]!);
    // Une colonne « Domaine » écrite par groupes ne vaut pas pour un vin qui nomme déjà le sien.
    if (lire(RoleDeColonne.domaine).isEmpty && vin != null && _prefixeDeDomaine.hasMatch(vin)) domaine = null;

    // Ce qu'un nom porte en plus : le nombre, le format, l'année.
    int? qDuNom;
    String? formatDuNom;
    int? anneeDuNom;
    String? prixDuNom;
    final ecrite = ValeursDeListe.annee(lire(RoleDeColonne.millesime), cetteAnnee: an);
    String alleger(String nom) {
      final p = ValeursDeListe.prixDansLeNom(nom);
      prixDuNom ??= p.prix;
      final q = ValeursDeListe.quantiteDansLeNom(p.nom);
      qDuNom ??= q.quantite;
      // « 19 Crimes » garde son nombre ; « 6 Château Talbot » non.
      var net = q.nom;
      final tete = _enTete.firstMatch(net);
      if (tete != null && (_numerote || (q.quantite == null && (_compteEnTete || _prefixeDeDomaine.hasMatch(ValeursDeListe.nom(net.substring(tete.end))))))) {
        if (!_numerote) qDuNom ??= int.parse(tete.group(1)!);
        net = net.substring(tete.end);
      }
      final t = ValeursDeListe.formatDansLeNom(net);
      final a = ValeursDeListe.anneeDansLeNom(t.nom, cetteAnnee: an);
      formatDuNom ??= t.format;
      // « Cuvée 1900 », millésime 2015 : l'année du nom reste la sienne.
      if (ecrite != null && a.annee != ecrite) return t.nom;
      anneeDuNom ??= a.annee;
      // Le nombre se cachait derrière l'année : « Latour 2005 x3 ».
      final encore = ValeursDeListe.quantiteDansLeNom(a.nom);
      qDuNom ??= encore.quantite;
      if (a.annee != null || ecrite != null || _parRole.containsKey(RoleDeColonne.millesime)) return encore.nom;
      final courte = ValeursDeListe.anneeAbregeeALaFin(encore.nom, cetteAnnee: an, habitude: _abrege);
      anneeDuNom ??= courte.annee;
      return courte.nom;
    }

    // Relu une fois allégé : « 2010 Ch. Talbot » ne commençait pas par « Ch. ».
    if (vin != null) vin = ValeursDeListe.nom(alleger(vin));
    if (domaine != null) domaine = ValeursDeListe.nom(alleger(domaine));
    if (cuvee != null) cuvee = alleger(cuvee);
    // « Domaine | Cuvée » sans colonne « Vin » : la cuvée est le vin (« Chablis La Forest »).
    if (vin == null) (vin, cuvee) = (cuvee, null);

    // « Bandol 2019 » dans la colonne des appellations : l'année est là.
    for (final r in const [RoleDeColonne.appellation, RoleDeColonne.region]) {
      final a = ValeursDeListe.anneeDansLeNom(lue[r]!, cetteAnnee: an);
      if (a.annee == null) continue;
      anneeDuNom ??= a.annee;
      lue[r] = a.nom;
    }

    // Le lieu : les colonnes, puis les titres.
    var (:pays, :region, :appellation, :sousRegion, :deLaRegion) = _lieu(lue);
    // « Médoc » ou « Touraine » dans la colonne des régions : un coin de pays, qui ne contredit pas un pauillac.
    String? coin;
    if (deLaRegion && _larges.contains(VinsConnus.normaliser(appellation))) (coin, appellation) = (appellation, null);
    appellation ??= vin == null && cuvee == null && domaine == null ? null : _lieuDuTitre.appellation;

    // L'appellation que le nom dit (« Gevrey-Chambertin 1er Cru Les Cazetiers ») passe avant celle où l'app range
    // d'ordinaire ce domaine.
    var lueDansLeNom = appellation;
    if ((appellation == null || deLaRegion) && vin != null) {
      final du = _appellationDuNom(vin, domaine, cuvee, region, pays);
      if (du != null) (appellation, pays, lueDansLeNom) = du;
    }
    // « Domaine Tempier Bandol La Migoua » dans une seule case : le domaine, l'appellation, la cuvée.
    if (vin != null && domaine == null && lueDansLeNom != null) {
      final d = _decouper(vin, lueDansLeNom, appellation!);
      vin = d.nom;
      domaine = d.domaine;
    }
    if (vin == null) {
      vin = domaine == null || (appellation != null && !_chateau.hasMatch(domaine) && !_sansAppellation.hasMatch(appellation)) ? appellation : domaine;
    } else if (domaine != null && _chateau.hasMatch(domaine) && VinsConnus.normaliser(vin) == VinsConnus.normaliser(appellation)) {
      vin = domaine; // « Château Latour | Pauillac » : le vin porte le nom du château
    }
    if (vin == null || ListeDeCave.sansNom(vin)) return (null, precedente);
    if (cuvee != null && VinsConnus.normaliser(cuvee) == VinsConnus.normaliser(vin)) cuvee = null;

    // Ce que l'app sait de ce vin.
    final titre = '$vin ${cuvee ?? ''}'.trim();
    final couleurEcrite = _couleurEcrite(l, lue, titre);
    final typeDit = couleurEcrite.$1;
    var connu = VinsConnus.trouver(
        nom: vin, producteur: domaine, cuvee: cuvee, appellation: appellation, region: region, pays: pays, type: typeDit);
    if (connu == null && !_prefixeDeDomaine.hasMatch(vin) && VinsConnus.normaliser(vin) != VinsConnus.normaliser(appellation)) {
      // « Latour », Pauillac : Château Latour. Sans appellation aussi, sauf dans une autre région : « Bourgogne, Latour »
      // est la maison Louis Latour.
      final essai = VinsConnus.trouver(nom: 'Château $vin', appellation: appellation, region: region, pays: pays, type: typeDit);
      if (essai != null &&
          VinsConnus.normaliser(essai.vin.nom) == 'chateau ${VinsConnus.normaliser(vin)}' &&
          (appellation != null || region == null || RegionDUneAppellation.de(essai.appellation.nom, essai.appellation.pays) == region)) {
        connu = essai;
        vin = essai.vin.nom;
      }
    }
    // Le même nom, mais mieux écrit : « chateau latour » → « Château Latour ».
    if (connu != null && VinsConnus.normaliser(connu.vin.nom) == VinsConnus.normaliser(vin)) vin = connu.vin.nom;
    if (connu != null && domaine != null && VinsConnus.normaliser(connu.vin.nom) == VinsConnus.normaliser(domaine)) domaine = connu.vin.nom;
    // « Domaine Tempier La Migoua » : le domaine que l'app connaît, puis la cuvée. Même quand la liste lui donne une autre
    // appellation que d'ordinaire.
    final maison = connu ?? VinsConnus.trouver(nom: vin, pays: pays);
    final tete = [
      for (final n in [maison?.vin.nom, ...?maison?.vin.alias, maison?.vin.de].nonNulls)
        for (final x in [n, 'Domaine $n'])
          if (_prefixeDeDomaine.hasMatch(x) && _commencePar(vin, x)) x == maison?.vin.nom || x == maison?.vin.de ? x : vin.substring(0, _finDe(vin, x)),
    ].firstOrNull;
    // « Penfolds Grange », « Clos Sainte Hune Trimbach » : la maison est ailleurs dans le nom.
    if (tete == null || VinsConnus.normaliser(tete) == VinsConnus.normaliser(maison?.vin.nom)) domaine ??= maison?.vin.de;
    // « Clos de Vougeot Méo-Camuzet », « Château-Chalon Macle » : le nom commence par l'appellation, pas par un domaine.
    final parSonAppellation = [appellation, lueDansLeNom].nonNulls.any((x) => _commencePar(vin!, x));
    if (domaine == null && !parSonAppellation && _prefixeDeDomaine.hasMatch(vin)) {
      final reste = tete == null ? '' : vin.substring(_finDe(vin, tete)).replaceAll(RegExp(r'^[\s,;:/\-–—•·()]+|[\s()]+$'), '').trim();
      domaine = tete ?? _sansCouleurALaFin(vin);
      if (_estDomaine.hasMatch(vin)) {
        // « Domaine Tempier », Bandol : un bandol. Le Domaine de Chevalier, lui, signe comme un château, et une IGP ne
        // nomme pas un vin. Un domaine que l'app ne connaît pas garde sa cuvée : elle ne sait pas où il finit.
        final bordelais = region == 'Bordeaux' || (pays == 'France' && RegionDUneAppellation.de(appellation, 'France') == 'Bordeaux');
        final entier = bordelais || appellation == null || _sansAppellation.hasMatch(appellation) || (tete == null && _motsPropres(vin) > 2);
        vin = reste.isNotEmpty ? reste : (entier ? vin : appellation);
      }
    }

    var fiche = VinsConnus.appellation(appellation: appellation, nom: vin, pays: pays);
    if (appellation == null || (fiche != null && fiche.generique && VinsConnus.normaliser(fiche.nom) == VinsConnus.normaliser(appellation))) {
      // Celle du vin connu, plus précise que « Bordeaux » : un château n'en a qu'une, une cuvée aussi, et « Domaine
      // Tempier » tout court est un bandol. Un vigneron en fait plusieurs : « Yves Cuilleron Les Pierres Sèches » n'est
      // pas son condrieu. La liste ne le dit pas, l'import non plus. En Bourgogne, seuls les domaines de Chablis n'en
      // ont qu'une.
      String nu(String nom) => VinsConnus.normaliser(nom).replaceFirst(RegExp(r'^domaine '), '');
      final seul = connu != null &&
          (_chateau.hasMatch(connu.vin.nom) ||
              connu.vin.de != null ||
              // Pétrus, Vieux Château Certan : à Bordeaux, un nom est un cru.
              (appellation == null &&
                  [connu.vin.nom, ...connu.vin.alias].map(VinsConnus.normaliser).contains(VinsConnus.normaliser(vin)) &&
                  RegionDUneAppellation.de(connu.appellation.nom, connu.appellation.pays) == 'Bordeaux') ||
              (appellation == null && connu.appellation.nom == 'Chablis' && !VinsConnus.normaliser(titre).contains('aligote')) ||
              (appellation == null &&
                  _prefixeDeDomaine.hasMatch(connu.vin.nom) &&
                  [connu.vin.nom, ...connu.vin.alias].map(nu).contains(nu(vin)) &&
                  !const {'Bourgogne', 'Vallée du Rhône Nord'}.contains(RegionDUneAppellation.de(connu.appellation.nom, connu.appellation.pays))));
      if (connu != null && seul && !connu.appellation.generique) {
        if (AppellationDUnVinConnu.de(connu.vin, connu.appellation) case final sienne?) {
          appellation = sienne;
          fiche = VinsConnus.appellation(appellation: sienne, pays: connu.appellation.pays);
        }
      }
    }
    if (connu != null && appellation == null) {
      // Un domaine de Bourgogne et ses dix appellations : on ne sait pas laquelle, mais on sait d'où il est.
      pays ??= connu.appellation.pays;
      region ??= RegionDUneAppellation.de(connu.appellation.nom, connu.appellation.pays);
    }
    // Rien d'autre ne l'a dite : le coin de la colonne des régions, ou la région qui n'en a qu'une.
    if (appellation == null) {
      appellation = coin ?? const {'Champagne': 'Champagne', 'Alsace': 'Alsace'}[region ?? _lieuDuTitre.region];
      if (appellation != null) fiche = VinsConnus.appellation(appellation: appellation, pays: pays ?? 'France');
    }
    final aop = appellation == null ? null : AopEurope.trouver(appellation: appellation, pays: pays);
    final monde = appellation == null || aop != null ? null : GiMonde.trouver(appellation: appellation, pays: pays);
    pays ??= fiche?.pays ?? aop?.pays ?? monde?.pays ?? _lieuDuTitre.pays ?? WineWorld.paysDe(appellation: appellation, region: region);
    // La région du titre ne vaut que dans son pays : un chianti rangé sous « BORDEAUX » reste toscan.
    region ??= (pays == null ? null : RegionDUneAppellation.de(appellation, pays)) ??
        (WineWorld.memePays(_lieuDuTitre.pays, pays) ? _lieuDuTitre.region : null);

    // La couleur : ce que la liste écrit ; sinon ce que l'app sait ; sinon on demande.
    final doutes = <DouteDImport>{};
    final cepages = _cepages(lue[RoleDeColonne.cepages]!);
    final (type, sur, possibles) = _couleur(couleurEcrite, connu, fiche, aop, appellation, region ?? _lieuDuTitre.region, pays, [titre, ...cepages]);
    if (!sur) doutes.add(DouteDImport.couleur);

    // Les bouteilles.
    final celluleQ = lire(RoleDeColonne.quantite), celluleF = lire(RoleDeColonne.format);
    var quantite = ValeursDeListe.quantite(celluleQ);
    qDuNom ??= ValeursDeListe.quantiteDansLeNom(celluleF).quantite; // « 2 magnums » dans la colonne des formats
    if (_parRole.containsKey(RoleDeColonne.quantite) && quantite == null && qDuNom == null && !(celluleQ.isEmpty && _videVautUn)) {
      doutes.add(DouteDImport.quantite);
    }
    quantite ??= qDuNom ?? 1;
    quantite = _moinsLesBues(quantite, l, doutes);
    final format = ValeursDeListe.format(celluleF) ??
        ValeursDeListe.format(celluleQ, nomme: true) ??
        formatDuNom ??
        '75cl';

    final celluleM = lire(RoleDeColonne.millesime);
    final millesime = ecrite ?? anneeDuNom;
    if (millesime == null && !ValeursDeListe.sansMillesime(celluleM)) doutes.add(DouteDImport.millesime);

    // Le prix, dans la monnaie de sa case ou de son titre.
    final colonneP = lire(RoleDeColonne.prix), celluleP = colonneP.isEmpty ? prixDuNom ?? '' : colonneP, celluleT = lire(RoleDeColonne.prixTotal);
    final total = ValeursDeListe.prix(celluleT);
    final prix = ValeursDeListe.prix(celluleP) ?? (total == null || quantite == 0 ? null : double.parse((total / quantite).toStringAsFixed(2)));
    final monnaie = [celluleP, lire(RoleDeColonne.devise), celluleT, for (final c in _parRole[RoleDeColonne.prix] ?? const <ColonneDeListe>[]) c.titre]
        .map(ValeursDeListe.monnaie)
        .nonNulls
        .firstOrNull;

    // La garde écrite dans la liste, quand elle dit un début et une fin ; sinon elle reste en toutes lettres.
    final garde = ValeursDeListe.garde(lire(RoleDeColonne.garde));
    final debut = ValeursDeListe.annee(lire(RoleDeColonne.boireDes), cetteAnnee: 2200, abregee: false) ?? garde.debut;
    final fin = ValeursDeListe.annee(lire(RoleDeColonne.boireAvant), cetteAnnee: 2200, abregee: false) ?? garde.fin;
    final fenetre = debut != null && fin != null && fin >= debut && (millesime == null || debut >= millesime);

    final achat = lire(RoleDeColonne.dateDAchat);
    final jourDAchat = ValeursDeListe.date(achat);
    final notes = <String>[
      for (final c in _parRole[RoleDeColonne.commentaire] ?? const <ColonneDeListe>[])
        if (l[c.index] case final t when t.isNotEmpty)
          RegExp(r'\p{L}{3}', unicode: true).hasMatch(t) || c.titre.isEmpty ? t : '${c.titre} : $t',
      for (final c in _parRole[RoleDeColonne.autre] ?? const <ColonneDeListe>[])
        if (l[c.index] case final t when t.isNotEmpty) '${c.titre} : $t',
      if (achat.isNotEmpty && jourDAchat == null) '${_parRole[RoleDeColonne.dateDAchat]!.first.titre} : $achat',
      if (!fenetre)
        for (final r in const [RoleDeColonne.garde, RoleDeColonne.boireDes, RoleDeColonne.boireAvant])
          if (RegExp(r'[1-9]').hasMatch(lire(r))) '${_parRole[r]!.first.titre} : ${lire(r)}',
    ];

    String? texte(RoleDeColonne r) => lire(r).isEmpty ? null : lire(r);
    return (
      ImportedWineCandidate(
        name: vin,
        producer: domaine,
        cuvee: cuvee,
        vintage: millesime,
        type: type,
        region: region,
        subRegion: sousRegion,
        country: pays,
        appellation: appellation,
        classification: lue[RoleDeColonne.classement]!.isEmpty ? null : lue[RoleDeColonne.classement],
        quantity: quantite == 0 ? 1 : quantite,
        bottleSize: format,
        purchasePrice: prix,
        currency: monnaie ?? 'EUR',
        purchaseDate: jourDAchat,
        purchaseLocation: texte(RoleDeColonne.lieuDAchat),
        rack: _sansSonNom(texte(RoleDeColonne.casier) ?? _casierDuTitre, _motCasier),
        shelf: _sansSonNom(texte(RoleDeColonne.etagere), _motEtagere),
        position: texte(RoleDeColonne.position),
        notes: notes.isEmpty ? null : notes.join('\n'),
        alcoholPct: ValeursDeListe.degre(lire(RoleDeColonne.degre)),
        cepages: cepages,
        drinkStart: fenetre ? debut : null,
        drinkEnd: fenetre ? fin : null,
        feuille: f.nom,
        ligne: l.numero,
        doutes: doutes,
        couleursPossibles: possibles,
        epuise: quantite == 0,
        barre: l.barree,
      ),
      lue,
    );
  }

  /// « Casier 3 » → « 3 » : l'app écrit déjà « Casier » devant.
  static String? _sansSonNom(String? place, RegExp mot) {
    final court = place?.replaceFirst(mot, '').trim();
    return court == null || court.isEmpty ? place : court;
  }

  static final _motCasier = RegExp(r'^\s*(casier|rack)\b\s*(n[°o]\.?|#)?\s*[:.\-–]?\s*', caseSensitive: false);
  static final _motEtagere = RegExp(r'^\s*([ée]tag[èe]re|tablette|shelf)(?![\p{L}])\s*(n[°o]\.?|#)?\s*[:.\-–]?\s*', caseSensitive: false, unicode: true);

  /// « Achetées 12, bues 5 » : il en reste 7. Une colonne qui dit déjà ce qui reste ne se diminue pas.
  int _moinsLesBues(int quantite, LigneLue l, Set<DouteDImport> doutes) {
    final bues = ValeursDeListe.quantite(_case(l, RoleDeColonne.quantiteBue));
    final colonne = _parRole[RoleDeColonne.quantite]?.first;
    if (bues == null || bues == 0 || colonne == null) return quantite;
    final titre = ValeursDeListe.mots(colonne.titre);
    if (RegExp(r'\b(reste|restant\w*|solde|stock|dispo\w*|cave|actuel\w*|hand)\b').hasMatch(titre)) return quantite;
    if (bues > quantite) return quantite;
    if (!RegExp(r'\b(achet\w*|initial\w*|entree?s?|recues?)\b').hasMatch(titre)) doutes.add(DouteDImport.quantite);
    return quantite - bues;
  }

  /// Le lieu que disent les colonnes ; [deLaRegion] : son appellation vient de la colonne des régions.
  ({String? pays, String? region, String? appellation, String? sousRegion, bool deLaRegion}) _lieu(Map<RoleDeColonne, String> lue) {
    // « Pessac-Léognan blanc » : l'appellation est Pessac-Léognan ; la couleur se lit de son côté.
    String sansCouleur(String brut) {
      final (couleur, seule) = _couleurDuNom(brut);
      if (seule) return '';
      if (couleur == null || !_derniersMots.containsKey(ValeursDeListe.mots(brut).split(' ').last)) return brut;
      return brut.replaceFirst(RegExp(r'[\s,\-–(]+[\p{L}]+\)?\s*$', unicode: true), '');
    }

    final cPays = lue[RoleDeColonne.pays]!, cRegion = sansCouleur(lue[RoleDeColonne.region]!), cApp = sansCouleur(lue[RoleDeColonne.appellation]!);
    var pays = cPays.isEmpty ? null : (Pays.code(cPays) == null ? ValeursDeListe.nom(cPays) : Pays.nom(cPays, 'fr'));
    String? region, appellation, coin;
    var deLaRegion = false;
    if (cApp.isNotEmpty) {
      final exact = ListeDeCave._lieuExact(cApp);
      final m = VinsConnus.normaliser(cApp);
      if (_regionsDites.containsKey(m) ? !_aussiAppellations.contains(m) : exact?.region != null && VinsConnus.appellation(appellation: cApp) == null) {
        region = exact!.region; // « Rhône » dans la colonne des appellations
      } else {
        appellation = ListeDeCave._appellationOfficielle(cApp, pays)?.$1 ?? ValeursDeListe.nom(cApp);
      }
      pays ??= exact?.pays;
    }
    if (cRegion.isNotEmpty) {
      // « Bordeaux - Pauillac », « Bourgogne / Côte de Nuits » : chaque morceau dit ce qu'il est.
      final morceaux = [cRegion, ...cRegion.split(RegExp(r'\s+[-–—/>]\s+|\s*[/>,;]\s*'))];
      for (final m in morceaux.length == 2 ? [cRegion] : morceaux) {
        final x = ListeDeCave._lieuExact(m);
        if (x == null) continue;
        pays ??= x.pays;
        region = x.region ?? region;
        coin = x.sousRegion ?? coin;
        // « Bandol » dans la colonne des régions est l'appellation, si aucune autre n'est écrite.
        if (x.appellation != null && appellation == null) {
          appellation = x.appellation;
          deLaRegion = true;
        }
      }
      if (region == null && !_pasUneRegion.contains(VinsConnus.normaliser(cRegion)) && (appellation == null || VinsConnus.normaliser(appellation) != VinsConnus.normaliser(cRegion)) && Pays.code(cRegion) == null) {
        region = ValeursDeListe.nom(cRegion);
      }
    }
    final sous = lue[RoleDeColonne.sousRegion]!;
    return (
      pays: pays,
      region: region,
      appellation: appellation,
      sousRegion: sous.isEmpty ? coin : ValeursDeListe.nom(sous),
      deLaRegion: deLaRegion,
    );
  }

  /// Les régions dont le nom, dans une colonne « Appellation », est bien une appellation. « Loire » n'en est pas une.
  static const _aussiAppellations = {
    'bordeaux', 'bourgogne', 'beaujolais', 'champagne', 'alsace', 'languedoc', 'corse', 'savoie', 'bugey', 'cognac', 'armagnac', //
  };

  /// Des appellations dont le nom, dans une colonne « Région », désigne tout un coin de vignoble.
  static const _larges = {
    'medoc', 'haut medoc', 'graves', 'touraine', 'anjou', 'saumur', 'macon', 'cotes du rhone', 'cotes de provence', 'chablis', //
    'entre deux mers', 'cotes du jura', 'vin de savoie',
  };

  static const _pasUneRegion = {'divers', 'autre', 'autres', 'monde', 'vins du monde', 'etranger', 'reste du monde', 'varia', 'other', 'others'};
  static final _mot = RegExp(r'[\p{L}\p{N}]+', unicode: true);
  static const _liaisons = {'de', 'du', 'des', 'la', 'le', 'les', 'l', 'd', 'en', 'et', 'aux', 'au', 'sur', 'di', 'del', 'della', 'haut', 'vieux'};

  /// L'appellation écrite dans un nom, son pays, et le texte où on l'a lue.
  static (String, String?, String?)? _appellationDuNom(String nom, String? domaine, String? cuvee, String? region, String? pays) {
    final lue = WineWorld.appellationLueDans(nom, pays: pays);
    final officielle = lue == null ? null : ListeDeCave._appellationOfficielle(lue, pays);
    if (officielle == null) return null;
    // Vega Sicilia n'est pas de Sicile : quand le nom d'un vin connu contient ce mot, c'est lui qui le porte.
    final porteur = VinsConnus.trouver(nom: nom, producteur: domaine, cuvee: cuvee, region: region, pays: pays);
    if (porteur != null &&
        !porteur.appellation.generique &&
        ' ${VinsConnus.normaliser('${porteur.vin.de ?? ''} ${porteur.vin.nom}')} '.contains(' ${VinsConnus.normaliser(lue)} ')) {
      final sienne = AppellationDUnVinConnu.de(porteur.vin, porteur.appellation);
      return sienne == null ? null : (sienne, porteur.appellation.pays, null);
    }
    return (officielle.$1, pays ?? officielle.$2, lue);
  }

  /// Sépare un nom qui dit tout d'un trait, quand il commence (ou finit) par un domaine et contient l'appellation [lue].
  static ({String? domaine, String nom}) _decouper(String nom, String lue, String appellation) {
    final cible = [for (final x in VinsConnus.normaliser(lue).split(' ')) if (x.isNotEmpty) x];
    final mots = [for (final m in _mot.allMatches(nom)) (VinsConnus.normaliser(m.group(0)), m.start, m.end)];
    var ici = -1;
    for (var i = mots.length - cible.length; i >= 0 && ici < 0 && cible.isNotEmpty; i--) {
      if ([for (var j = 0; j < cible.length; j++) mots[i + j].$1 == cible[j]].every((x) => x)) ici = i;
    }
    if (ici < 0) return (domaine: null, nom: nom);
    final debut = mots[ici].$2, fin = mots[ici + cible.length - 1].$3;
    String net(String s) => s.replaceAll(RegExp(r'^[\s,;:/\-–—•·()]+|[\s,;:/\-–—•·()]+$'), '').trim();
    final avant = net(nom.substring(0, debut)), apres = net(nom.substring(fin));
    final colle = debut > 0 && const {'-', "'", '’'}.contains(nom[debut - 1]);
    if (!colle && _prefixeDeDomaine.hasMatch(avant) && ici >= 2 && !_liaisons.contains(mots[ici - 1].$1)) {
      final (couleur, seule) = _couleurDuNom(apres);
      final suite = apres.isEmpty || (couleur != null && seule) ? (_chateau.hasMatch(avant) ? avant : appellation) : apres;
      return (domaine: avant, nom: couleur != null && seule ? '$suite $apres' : suite);
    }
    // « Marcel Lapierre, Morgon » : la virgule sépare l'appellation du reste. Un domaine que l'app connaît est le domaine.
    if (apres.isEmpty && avant.isNotEmpty && RegExp(r',\s*$').hasMatch(nom.substring(0, debut))) {
      final x = VinsConnus.trouver(nom: avant, appellation: appellation)?.vin;
      final maison = x != null &&
          x.de == null &&
          RegionDUneAppellation.de(appellation, 'France') != 'Bordeaux' &&
          [x.nom, ...x.alias].map(VinsConnus.normaliser).contains(VinsConnus.normaliser(avant));
      return maison ? (domaine: avant, nom: appellation) : (domaine: null, nom: avant);
    }
    if (avant.isEmpty && _prefixeDeDomaine.hasMatch(apres) && _mot.allMatches(apres).length >= 2) {
      return (domaine: apres, nom: _chateau.hasMatch(apres) ? apres : appellation);
    }
    return (domaine: null, nom: nom);
  }

  // ─────────────────────────── La couleur ───────────────────────────

  static const _derniersMots = {
    'rouge': 'red', 'rge': 'red', 'red': 'red', 'rosso': 'red', 'tinto': 'red', 'blanc': 'white', 'blc': 'white', 'white': 'white', //
    'bianco': 'white', 'blanco': 'white', 'rose': 'rosé', 'rosado': 'rosé', 'rosato': 'rosé', 'moelleux': 'dessert', 'liquoreux': 'dessert',
  };

  /// La couleur qu'un nom dit à la fin ou entre parenthèses (« Carbonnieux blanc »), et s'il ne dit qu'elle. Pas au
  /// milieu : « Clos Blanc de Vougeot » ou « Blanc de blancs » ont d'autres raisons.
  static (String?, bool) _couleurDuNom(String nom) {
    final entre = RegExp(r'\(([^)]*)\)').firstMatch(nom)?.group(1);
    if (entre != null && _derniersMots[ValeursDeListe.mots(entre)] != null) return (_derniersMots[ValeursDeListe.mots(entre)], false);
    final sansAnnee = ValeursDeListe.anneeDansLeNom(nom).nom;
    final mots = ValeursDeListe.mots(sansAnnee);
    final m = mots.split(' ');
    if (_derniersMots[m.last] case final c?) return (c, m.length == 1);
    // Où qu'ils soient dans le nom, ceux-là ne trompent pas.
    if (_moelleux.hasMatch(mots)) return ('dessert', false);
    if (!_prefixeDeDomaine.hasMatch(nom) && _alcool.hasMatch(mots)) {
      return (ValeursDeListe.couleur(_alcool.firstMatch(mots)!.group(0)!) ?? 'spirit', false);
    }
    return (null, false);
  }

  static final _moelleux = RegExp(r'\b(moelleux|liquoreux|vendanges? tardives?|grains nobles|sgn|vin de paille|vin doux|vino dolce|late harvest|eiswein|ice ?wine|beerenauslese|trockenbeerenauslese)\b');
  static final _alcool = RegExp(
      r'\b(whisk(e)?y|bourbon|scotch|rhum|gin|vodka|cognac|armagnac|calvados|chartreuse|liqueur|tequila|mezcal|eau de vie|limoncello|absinthe|pastis|genepi)\b');

  /// Ce que la liste écrit de la couleur, et si c'est elle qui le dit : sa colonne, un nom, un titre.
  (String?, bool) _couleurEcrite(LigneLue l, Map<RoleDeColonne, String> lue, String titre) {
    final lues = [
      for (final c in _parRole[RoleDeColonne.couleur] ?? const <ColonneDeListe>[]) ValeursDeListe.couleur(l[c.index], lettres: true),
    ].nonNulls.toList();
    if (lues.isEmpty && lue[RoleDeColonne.couleur]!.isNotEmpty) {
      if (ValeursDeListe.couleur(lue[RoleDeColonne.couleur]!, lettres: true) case final c?) lues.add(c);
    }
    // « White - Sweet » et « White » : la plus précise des deux.
    if (lues.isNotEmpty) return (lues.firstWhere((c) => c != 'red' && c != 'white', orElse: () => lues.first), true);
    // Cheval Blanc est un rouge : un vin connu passe avant le dernier mot de son nom.
    final duNom = _couleurDuNom(titre).$1;
    if (duNom != null) {
      final connu = VinsConnus.trouver(nom: titre);
      if (connu == null || !VinsConnus.normaliser(connu.vin.nom).endsWith(ValeursDeListe.mots(titre).split(' ').last)) return (duNom, true);
    }
    // « Pessac-Léognan blanc », « Bourgogne rouge » : la case du lieu la dit aussi. « Cognac » y est un alcool.
    for (final r in const [RoleDeColonne.appellation, RoleDeColonne.region]) {
      final dite = _couleurDuNom(lue[r]!).$1;
      if (dite != null && lue[r]!.isNotEmpty) return (dite, true);
    }
    return (_couleurDuTitre, false);
  }

  /// Des appellations de blancs où le rouge est une curiosité : sans rien d'écrit, c'est un blanc.
  static const _presqueToujoursBlanches = {'meursault', 'puligny montrachet', 'sancerre', 'pessac leognan blanc', 'cassis', 'alsace'};

  (String, bool, List<String>) _couleur((String?, bool) ecrite, VinTrouve? connu, AppellationConnue? fiche, AopEuropeenne? aop,
      String? appellation, String? region, String? pays, List<String> cepages) {
    final (dite, parLaLigne) = ecrite;
    final couleurs = <String>[
      for (final c in switch ((fiche, aop)) {
        (final f?, _) when VinsConnus.normaliser(f.nom) == VinsConnus.normaliser(appellation) => CouleursDesAppellations.de(f),
        (final f?, final a?) => CouleursDesAppellations.sousUneAutre(a, CouleursDesAppellations.de(f)),
        (final f?, null) => CouleursDesAppellations.de(f),
        (null, final a?) => CouleursDesAppellations.duRegistre(a),
        _ => const <String>[],
      })
        RechercheDeVin.typeDeCouleur(c),
    ];
    if (dite != null && parLaLigne) {
      // « Blanc » pour un champagne ou un sauternes, « Rouge » pour un porto : la couleur est juste, la famille est celle
      // de l'appellation, qui n'en fait pas d'autre.
      final seule = couleurs.length == 1 && const {'sparkling', 'dessert', 'fortified'}.contains(couleurs.single);
      return (seule && const {'red', 'white', 'rosé'}.contains(dite) ? couleurs.single : dite, true, const []);
    }
    if (dite != null) {
      // Un titre vaut pour tout ce qui le suit, sauf pour une appellation qui n'a jamais cette couleur : la liste a
      // sans doute changé de sujet sans le dire.
      if (couleurs.isEmpty || couleurs.contains(dite) || !const {'red', 'white'}.contains(dite)) return (dite, true, const []);
      return (couleurs.first, false, [...couleurs, dite]);
    }
    if (couleurs.length == 1) return (couleurs.single, true, const []);
    // Le cépage la dit : un aligoté est blanc, un riesling aussi.
    for (final c in cepages) {
      final m = ValeursDeListe.mots(c);
      final duCepage = _cepagesBlancs.hasMatch(m) && !_cepagesRouges.hasMatch(m) ? 'white' : _cepagesRouges.hasMatch(m) ? 'red' : null;
      if (duCepage != null && (couleurs.isEmpty || couleurs.contains(duCepage))) return (duCepage, true, const []);
    }
    if (connu != null) {
      final sienne = RechercheDeVin.typeDeCouleur(connu.vin.couleur);
      // Ce vin-là, ou seulement son domaine ? « Stéphane Tissot DD » est d'un domaine connu pour ses blancs, et c'est
      // un rouge.
      final precis = connu.vin.de != null || VinsConnus.normaliser(cepages.first).split(' ').toSet().difference(ListeDeCave._motsSansPoids).difference({
        for (final n in [connu.vin.nom, ...connu.vin.alias, appellation]) ...VinsConnus.normaliser(n).split(' '),
      }).isEmpty;
      final autres = {
        for (final v in connu.appellation.vins)
          if (v.de == connu.vin.de && VinsConnus.normaliser(v.nom) == VinsConnus.normaliser(connu.vin.nom)) RechercheDeVin.typeDeCouleur(v.couleur),
      };
      if (precis && (autres.length <= 1 || (_ditLesBlancs && sienne == 'red'))) return (sienne, true, const []);
      if (couleurs.isEmpty || !couleurs.contains(sienne)) return (sienne, precis && autres.length <= 1, {sienne, ...autres, 'red', 'white'}.toList());
      return (sienne, sienne == 'red' && _ditLesBlancs, {sienne, ...couleurs}.toList());
    }
    if (couleurs.isNotEmpty) {
      // Qui écrit « blanc » pour ses blancs laisse ses rouges sans rien : un Châteauneuf nu est rouge. Un Arbois nu,
      // lui, peut être l'un ou l'autre.
      final sur = couleurs.first == 'red' ? _ditLesBlancs : _presqueToujoursBlanches.contains(VinsConnus.normaliser(appellation)) || !couleurs.contains('red');
      return (couleurs.first, sur, couleurs);
    }
    // Rien que la région : ses vins les plus courants d'abord (un jura est blanc, un provence rosé), et on demande.
    final deRegion = region == null ? null : VinsConnus.appellation(appellation: region, pays: 'France');
    final habituelles = [
      if (const {'Allemagne', 'Autriche'}.contains(pays)) 'white',
      if (deRegion != null)
        for (final c in CouleursDesAppellations.de(deRegion)) RechercheDeVin.typeDeCouleur(c),
    ];
    if (habituelles.isEmpty || habituelles.first == 'red') return ('red', _ditLesBlancs, {...habituelles, 'red', 'white', 'rosé'}.toList());
    return (habituelles.first, false, {...habituelles, 'red', 'white'}.toList());
  }

  static final _cepagesBlancs = RegExp(r'\b(chardonnay|sauvignon|riesling|chenin|viognier|marsanne|roussanne|gewurz\w*|pinot (gris|blanc|grigio|bianco)|'
      r'grenache (blanc|gris)|semillon|aligote|savagnin|vermentino|rolle|albarino|verdejo|gruner|sylvaner|melon de bourgogne|petit manseng|'
      r'gros manseng|jacquere|mauzac|viura|godello|furmint|assyrtiko|silvaner|garganega|fiano|macabeu|picpoul|altesse|romorantin)\b');
  static final _cepagesRouges = RegExp(r'\b(merlot|cabernet|pinot (noir|nero|meunier)|syrah|shiraz|grenache(?! (blanc|gris))|garnacha|mourvedre|gamay|malbec|carignan|cinsault|'
      r'nebbiolo|sangiovese|tempranillo|tannat|zinfandel|barbera|dolcetto|poulsard|ploussard|trousseau|mondeuse|negrette|touriga|spatburgunder|pinotage)\b');

  static List<String> _cepages(String brut) => brut.isEmpty
      ? const []
      : [
          for (final m in brut.split(RegExp(r'[,;/+&]|\bet\b|\band\b|\d+(?:[.,]\d+)?\s*%')))
            if (m.replaceAll(RegExp(r'[()\d%:]'), '').trim() case final c when c.length >= 4) ValeursDeListe.nom(c[0].toUpperCase() + c.substring(1)),
        ];

  /// Une ligne par bouteille, ou le même vin deux fois au même endroit : un seul vin, et leur nombre.
  static List<ImportedWineCandidate> _rassembler(List<ImportedWineCandidate> vins) {
    final vus = <String, ImportedWineCandidate>{};
    for (final v in vins) {
      final cle = [
        v.name, v.producer, v.cuvee, v.appellation, v.vintage, v.type, v.bottleSize, v.purchasePrice, v.currency, v.purchaseDate, //
        v.purchaseLocation, v.rack, v.shelf, v.position, v.notes, v.epuise, v.barre,
      ].join('|').toLowerCase();
      final deja = vus[cle];
      if (deja == null) {
        vus[cle] = v;
      } else {
        deja.quantity += v.quantity;
      }
    }
    return vus.values.toList();
  }
}
