import '../../../shared/utils/pays.dart';
import 'carte_des_regions.dart';
import 'lecteur_de_classeur.dart';
import 'valeurs_de_liste.dart';
import 'vins_connus/vins_connus.dart';

/// Ce que contient une colonne d'une liste de cave.
enum RoleDeColonne {
  vin,
  domaine,
  cuvee,
  appellation,
  classement,
  region,
  sousRegion,
  pays,
  millesime,
  couleur,
  quantite,
  quantiteBue,
  format,
  prix,
  prixTotal,
  devise,
  casier,
  etagere,
  position,
  dateDAchat,
  lieuDAchat,
  boireDes,
  boireAvant,
  garde,
  cepages,
  degre,
  commentaire,

  /// Une colonne à part, gardée dans la note de la bouteille avec son titre (« Accords : gibier »).
  autre,

  /// Rien pour la cave : un numéro de ligne, un total, une cote.
  ignoree;

  /// Plusieurs colonnes peuvent tenir ce rôle ; les autres n'en veulent qu'une.
  bool get plusieurs => const {commentaire, autre, ignoree, cepages, couleur, cuvee}.contains(this);

  /// Ce qui suffit à nommer un vin.
  bool get nommeLeVin => const {vin, domaine, cuvee, appellation}.contains(this);
}

/// Une colonne de la feuille, et ce qu'on y a reconnu.
class ColonneDeListe {
  final int index;
  final String titre;
  final List<String> exemples;
  final RoleDeColonne role;

  const ColonneDeListe({required this.index, required this.titre, required this.exemples, required this.role});

  ColonneDeListe avecRole(RoleDeColonne r) => ColonneDeListe(index: index, titre: titre, exemples: exemples, role: r);
}

/// Reconnaît les colonnes d'une liste de cave : d'abord à leur titre, puis à leur contenu (24/12).
///
/// Un titre ne suffit pas : « Bouteilles » compte des bouteilles ou les nomme, « Note » commente ou donne 17/20,
/// « Origine » dit un pays ou un caviste. Un rôle ne vaut donc que si les cases le confirment.
class ColonnesDeListe {
  ColonnesDeListe._();

  /// Les mots d'un titre : ceux qui font le rôle, puis ceux qui peuvent l'accompagner. L'ordre décide entre deux
  /// rôles qu'un même titre permet ; le nombre, entre deux colonnes qui se disputent un rôle.
  static final _titres = <(RoleDeColonne, int, Set<String>, Set<String>)>[
    for (final (role, force, cles, suite) in const [
      (RoleDeColonne.ignoree, 1, 'numero num nr id index ref reference code ean gtin photo photos image images lien liens url site iwine barcode rang ordre cote estimation valeur value locale category pending', 'web actuelle marche estimee courante idealwine market current plus interne article produit'),
      (RoleDeColonne.prixTotal, 1, 'total montant', 'prix valeur cout ttc ht eur euros price cost value global lot achat stock purchase depense'),
      (RoleDeColonne.boireDes, 3, 'des partir debut min mini from after begin beginconsume drinkfrom depuis', 'boire ouvrir consommer deguster garde apogee maturite optimum drink ready best consume fenetre'),
      (RoleDeColonne.boireAvant, 3, 'avant jusqu jusque fin max maxi limite before by until end endconsume drinkby', 'boire ouvrir consommer deguster garde apogee maturite optimum drink best consume fenetre qu date'),
      (RoleDeColonne.garde, 2, 'boire apogee garde maturite optimum window consommer potentiel', 'periode drinking annee annees fenetre conseillee estimee consommation date best'),
      (RoleDeColonne.dateDAchat, 2, 'date dates fecha acquis achete purchased acquisition', 'achat entree livraison reception purchase on added commande acquisto compra annee ajout cave mise'),
      (RoleDeColonne.lieuDAchat, 2, 'fournisseur fournisseurs caviste cavistes vendeur marchand magasin merchant store supplier proveedor fornitore source chez lieu origine provenance circuit boutique aupres', 'achat achete acquis purchased from at purchase'),
      (RoleDeColonne.format, 2, 'format formats contenance volume taille flacon flaconnage contenant conditionnement size capacite cl tamano formato centilitres litrage', 'bouteille bouteilles bottle btl ml litre litres'),
      (RoleDeColonne.prix, 2, 'prix pu cout tarif price cost precio prezzo eur euro euros', 'unitaire achat ttc ht p u bouteille bouteilles btl paye moyen purchase unit per bottle avg average compra acquisto unite chacune'),
      (RoleDeColonne.devise, 1, 'devise currency monnaie moneda valuta', 'achat'),
      (RoleDeColonne.quantiteBue, 2, 'bue bues bus sortie sorties consomme consommee consommees consommes ouvertes drunk consumed bebidas bevute', 'quantite qte nb nbre nombre bouteille bouteilles btl bt deja'),
      (RoleDeColonne.quantite, 4, 'reste restant restante restantes solde disponible disponibles dispo stock hand', 'quantite qte nb nbre nombre bouteille bouteilles btl btls bt en cave on actuel actuelle'),
      (RoleDeColonne.quantite, 3, 'quantite qte qt qty quantity nb nbre nbr nombre count cantidad quantita', 'bouteille bouteilles btl btls bt bts bout blles bottles bottle botellas bottiglie total en cave unites pieces'),
      (RoleDeColonne.quantite, 2, 'bouteilles btl btls bts bt bottles botellas bottiglie unites pieces blles bout', 'en cave'),
      (RoleDeColonne.quantite, 1, 'achetees achetes entree entrees initial initiale recues', 'quantite qte nb nbre nombre bouteille bouteilles btl bt stock'),
      (RoleDeColonne.cepages, 2, 'cepage cepages encepagement assemblage grape grapes varietal variety uva uvas uve vitigno', 'master principal principaux'),
      (RoleDeColonne.degre, 2, 'degre degres alcool alc abv tav vol alcohol gradation', 'volume titre'),
      (RoleDeColonne.classement, 2, 'classement classification classe', 'cru 1855'),
      (RoleDeColonne.couleur, 3, 'couleur couleurs color colour robe colore', 'type'),
      (RoleDeColonne.couleur, 2, 'type types tipo categorie categorias nature style genre', 'vino'),
      (RoleDeColonne.millesime, 3, 'millesime millesimes millesim mill vintage anada annata cosecha jahrgang recolte', 'annee'),
      (RoleDeColonne.millesime, 2, 'annee annees an year ano', ''),
      (RoleDeColonne.sousRegion, 1, 'sous sub subregion', 'region'),
      (RoleDeColonne.appellation, 3, 'appellation appellations aoc aop a o c p denominacion denominazione docg doc ava igp', 'controlee origine protegee'),
      (RoleDeColonne.appellation, 1, 'village villages commune communes', ''),
      (RoleDeColonne.region, 2, 'region regions vignoble vignobles regione zona terroir secteur', 'viticole production'),
      (RoleDeColonne.pays, 2, 'pays country pais paese nation origine provenance land', 'origine production'),
      (RoleDeColonne.domaine, 3, 'domaine domaines chateau chateaux producteur producteurs producer winery proprietaire propriete vigneron vignerons maison maisons estate bodega productor produttore cantina azienda viticulteur negociant marque weingut recoltant exploitant', 'proprietaire recoltant'),
      (RoleDeColonne.cuvee, 2, 'cuvee cuvees climat climats dit dits parcelle parcelles vineyard denomination etiquette', 'lieu lieux'),
      (RoleDeColonne.vin, 4, 'vin vins wine wines vino vini', 'name bouteille'),
      (RoleDeColonne.vin, 3, 'nom noms name nombre nome designation libelle intitule titre produit article reference', 'complet'),
      (RoleDeColonne.cuvee, 1, 'cru crus designation', ''),
      (RoleDeColonne.vin, 1, 'bouteille', ''),
      (RoleDeColonne.etagere, 2, 'etagere etageres clayette clayettes niveau tablette rangee shelf hauteur balda ripiano ligne', 'numero'),
      (RoleDeColonne.position, 2, 'position positions pos case cases place places bin slot', 'numero'),
      (RoleDeColonne.casier, 2, 'casier casiers emplacement emplacements rangement localisation loc rack location caisse caisses armoire bac ubicacion posizione scaffale cave cellier meuble zone colonne storage lieu', 'numero stockage cellar'),
      (RoleDeColonne.commentaire, 1, 'commentaire commentaires comment comments remarque remarques observation observations annotation annotations degustation avis notas nota note notes description memo info infos review divers perso', 'personnelle personnel personnelles tasting private sur moi ma mes'),
    ])
      (role, force, cles.split(' ').toSet(), suite.split(' ').toSet()),
  ];

  static const _liaisons = {
    'nom', 'du', 'de', 'des', 'd', 'la', 'le', 'les', 'l', 'et', 'ou', 'a', 'au', 'en', 'par', 'pour', 'the', 'of', 'vin', 'vins', //
    'wine', 'del', 'della', 'n', 'no', 'and', 'or', 'date',
  };

  /// Les rôles qu'un titre permet, du plus probable au moins probable. [strict] : tous les mots du titre doivent être
  /// du vocabulaire, pour qu'un « Château Latour » ne passe pas pour un titre de colonne.
  static List<(RoleDeColonne, int)> _roles(String titre, {required bool strict}) {
    final brut = titre.trim();
    if (const {'€', r'$', '£'}.contains(brut)) return const [(RoleDeColonne.prix, 2)];
    if (const {'%', '°', '% vol'}.contains(brut)) return const [(RoleDeColonne.degre, 1)];
    if (const {'#', 'N°', 'n°'}.contains(brut)) return const [(RoleDeColonne.ignoree, 1)];
    final m = ValeursDeListe.mots(titre).split(' ').where((x) => x.isNotEmpty && int.tryParse(x) == null).toList();
    if (m.isEmpty) return const [];
    return [
      for (final (role, force, cles, suite) in _titres)
        if (m.any(cles.contains) &&
            (!strict || m.every((x) => cles.contains(x) || suite.contains(x) || _liaisons.contains(x))) &&
            // Ces mots-là ne font un rôle qu'accompagnés : « de », « avant », « sous », « dit ».
            (!_jamaisSeuls.contains(role) || m.any(suite.contains) || m.any(_seuls.contains)))
          (role, force),
    ];
  }

  static const _jamaisSeuls = {RoleDeColonne.boireDes, RoleDeColonne.boireAvant, RoleDeColonne.sousRegion};
  static const _seuls = {'beginconsume', 'endconsume', 'drinkfrom', 'drinkby', 'subregion'};

  /// La ligne des titres, dans les quarante premières : celle où l'on reconnaît le plus de colonnes. Nulle quand la
  /// feuille commence tout de suite par ses vins.
  static int? _entete(FeuilleLue f) {
    int? meilleure;
    var score = 1;
    for (var i = 0; i < f.lignes.length && i < 40; i++) {
      final cases = [for (final c in f.lignes[i].cases) if (c.isNotEmpty) c];
      if (cases.isEmpty || cases.any((c) => c.length > 60)) continue;
      final roles = {
        for (final c in cases)
          if (_roles(c, strict: true) case [final premier, ...]) premier.$1,
      }..remove(RoleDeColonne.ignoree);
      // Une ligne d'un vin peut porter un mot de titre (« Vin de Savoie ») ; une ligne de titres n'a ni année ni nombre.
      if (cases.any((c) => ValeursDeListe.annee(c, abregee: false) != null || double.tryParse(c) != null) && roles.length < 4) continue;
      // Un seul mot de titre ne fait un en-tête que d'une liste à une colonne : « Casier 1 » ouvre un groupe.
      if (roles.length > score || (f.largeur == 1 && meilleure == null && roles.length == 1 && i == 0)) {
        score = roles.length;
        meilleure = i;
      }
    }
    return meilleure;
  }

  /// La ligne des titres et le rôle de chaque colonne. [comme] impose des rôles choisis par la personne.
  static ({int? entete, List<ColonneDeListe> colonnes}) comprendre(FeuilleLue f, {Map<int, RoleDeColonne> comme = const {}}) {
    final entete = _entete(f);
    final donnees = [
      for (final (i, l) in f.lignes.indexed)
        if (i > (entete ?? -1) && (l.remplies > 1 || f.largeur == 1)) l,
    ];
    final largeur = f.largeur;
    final profils = [for (var c = 0; c < largeur; c++) _Profil(donnees, c)];
    final titres = [for (var c = 0; c < largeur; c++) entete == null ? '' : f.lignes[entete][c]];
    final roles = List<RoleDeColonne>.filled(largeur, RoleDeColonne.ignoree);

    // 1. Le titre, confirmé par le contenu.
    final candidats = [
      for (var c = 0; c < largeur; c++)
        [
          for (final (r, force) in {
            for (final (role, force) in [..._roles(titres[c], strict: true), ..._roles(titres[c], strict: false)]) role: force,
          }.entries.map((e) => (e.key, e.value)))
            if (profils[c].convient(r)) (r, force),
        ],
    ];
    final tenu = <RoleDeColonne, int>{};
    final aPlacer = [for (var c = 0; c < largeur; c++) if (profils[c].n > 0) c];
    final essai = List<int>.filled(largeur, 0);
    while (aPlacer.isNotEmpty) {
      final c = aPlacer.removeAt(0);
      if (essai[c] >= candidats[c].length) {
        roles[c] = titres[c].isNotEmpty && candidats[c].isEmpty && profils[c].textes >= 0.5 ? RoleDeColonne.autre : RoleDeColonne.ignoree;
        continue;
      }
      final (r, force) = candidats[c][essai[c]];
      final rival = tenu[r];
      if (r.plusieurs || rival == null) {
        roles[c] = r;
        if (!r.plusieurs) tenu[r] = c;
        continue;
      }
      // Deux colonnes pour un rôle : la plus précise, sinon la mieux remplie, sinon la première.
      final forceRivale = candidats[rival][essai[rival]].$2;
      final gagne = force > forceRivale || (force == forceRivale && profils[c].n > profils[rival].n * 1.5);
      final perdante = gagne ? rival : c;
      if (gagne) {
        roles[c] = r;
        tenu[r] = c;
      }
      essai[perdante]++;
      aPlacer.insert(0, perdante);
    }

    // 2. Ce que les titres n'ont pas dit : le contenu parle seul.
    void deduire(RoleDeColonne role, double Function(_Profil p) note) {
      if (roles.contains(role)) return;
      var meilleure = -1;
      var score = 0.0;
      for (var c = 0; c < largeur; c++) {
        // Une colonne dont la personne a écrit le titre n'est pas « devinée » autrement, sauf si ce titre ne dit rien.
        if (profils[c].n == 0 || (roles[c] != RoleDeColonne.ignoree && roles[c] != RoleDeColonne.autre)) continue;
        if (candidats[c].isNotEmpty) continue;
        final s = note(profils[c]);
        if (s > score) {
          score = s;
          meilleure = c;
        }
      }
      if (meilleure >= 0) roles[meilleure] = role;
    }

    // Une seule colonne : elle nomme les vins (« 6 Bandol Tempier 2019 »).
    final remplies = [for (var c = 0; c < largeur; c++) if (profils[c].n > 0) c];
    if (remplies.length == 1 && candidats[remplies.single].isEmpty && profils[remplies.single].noms >= 0.6) roles[remplies.single] = RoleDeColonne.vin;

    deduire(RoleDeColonne.millesime, (p) => p.anneesSeules >= 0.6 && p.dates < 0.3 ? p.anneesSeules * p.remplissage : 0);
    deduire(RoleDeColonne.couleur, (p) => p.couleurs >= 0.7 && p.longueur < 14 ? p.couleurs : 0);
    deduire(RoleDeColonne.format, (p) => p.formatsNommes >= 0.7 ? p.formatsNommes : 0);
    deduire(RoleDeColonne.pays, (p) => p.pays >= 0.7 ? p.pays : 0);
    deduire(RoleDeColonne.appellation, (p) => p.appellations >= 0.6 && p.longueur < 34 && p.domaines < 0.3 ? p.appellations : 0);
    if (!roles.any((r) => r == RoleDeColonne.vin || r == RoleDeColonne.domaine || r == RoleDeColonne.cuvee)) {
      deduire(RoleDeColonne.region, (p) => p.textes >= 0.6 && p.regions >= 0.6 ? p.regions : 0);
      deduire(RoleDeColonne.vin, (p) => p.noms >= 0.6 && p.distincts >= 0.2 ? p.distincts * p.longueur * (1 - p.domaines / 2) : 0);
      // Une seconde colonne de noms : celle des domaines. Seule, elle est le nom du vin, et l'app y cherche le domaine.
      deduire(RoleDeColonne.domaine, (p) => p.noms >= 0.6 && p.domaines >= 0.4 ? p.domaines * p.distincts : 0);
    }
    if (entete == null) {
      deduire(RoleDeColonne.quantite, (p) => p.petitsEntiers >= 0.9 && !p.numerote ? p.petitsEntiers : 0);
      deduire(RoleDeColonne.prix, (p) => p.prixEcrits >= 0.6 ? p.prixEcrits : 0);
    }

    for (final e in comme.entries) {
      if (e.key < 0 || e.key >= largeur) continue;
      // Le rôle choisi quitte la colonne qui le tenait.
      if (!e.value.plusieurs) {
        for (var c = 0; c < largeur; c++) {
          if (roles[c] == e.value && comme[c] == null) roles[c] = RoleDeColonne.ignoree;
        }
      }
      roles[e.key] = e.value;
    }
    return (
      entete: entete,
      colonnes: [
        for (var c = 0; c < largeur; c++)
          if (profils[c].n > 0) ColonneDeListe(index: c, titre: titres[c], exemples: profils[c].exemples, role: roles[c]),
      ],
    );
  }

  /// Deux tableaux côte à côte (les rouges à gauche, les blancs à droite) : la même ligne porte deux fois les mêmes
  /// titres. Lus comme un seul, la moitié de la cave se perdait sans un mot.
  static List<FeuilleLue> tableaux(FeuilleLue f) {
    for (final l in f.lignes.take(40)) {
      final t = [for (final c in l.cases) ValeursDeListe.mots(c)];
      final premier = t.indexWhere((x) => x.isNotEmpty);
      final debuts = [for (var c = 0; c < t.length; c++) if (premier >= 0 && t[c] == t[premier]) c];
      if (debuts.length < 2 || debuts[1] - debuts[0] < 2) continue;
      final gauche = [for (var c = debuts[0]; c < debuts[1]; c++) if (t[c].isNotEmpty) t[c]];
      final droite = {for (var c = debuts[1]; c < (debuts.elementAtOrNull(2) ?? t.length); c++) t[c]};
      final roles = {for (final x in gauche) if (_roles(x, strict: true) case [final r, ...]) r.$1};
      if (roles.length < 2 || !roles.any((r) => r.nommeLeVin) || gauche.where(droite.contains).length < gauche.length * 0.6) continue;
      final bornes = [0, ...debuts.skip(1), f.largeur];
      return [
        for (var i = 0; i < bornes.length - 1; i++)
          FeuilleLue('${f.nom} · ${i + 1}', [
            for (final x in f.lignes)
              if ([for (var c = bornes[i]; c < bornes[i + 1]; c++) x[c]] case final cases when cases.any((c) => c.isNotEmpty))
                LigneLue(x.numero, cases, barree: x.barree),
          ]),
      ];
    }
    return [f];
  }

  static const rolesDuPlan = {0: RoleDeColonne.vin, 1: RoleDeColonne.quantite, 2: RoleDeColonne.position};
  static const _placesVides = {'vide', 'vides', 'libre', 'libres', 'empty', 'free', 'vuoto', 'vacio', 'dispo', 'disponible'};

  /// Un plan de cave : chaque case est une bouteille (« Talbot 2005 »), à sa place dans la feuille. Chaque vin y devient
  /// une ligne, avec le nombre de ses cases et leurs places (« B3, B4 »). Nul quand la feuille est un tableau.
  static FeuilleLue? plan(FeuilleLue f) {
    if (f.largeur < 3) return null;
    final lettres = RegExp(r'\p{L}{3}', unicode: true);
    final textes = [
      for (final l in f.lignes)
        for (final (c, texte) in l.cases.indexed)
          if (lettres.hasMatch(texte)) (ligne: l, colonne: c, texte: texte),
    ];
    final parColonne = <int, int>{};
    for (final x in textes) {
      final a = ValeursDeListe.anneeDansLeNom(x.texte);
      if (a.annee != null && lettres.hasMatch(a.nom)) parColonne[x.colonne] = (parColonne[x.colonne] ?? 0) + 1;
    }
    final nombre = parColonne.values.fold(0, (s, n) => s + n);
    if (nombre < 6 || nombre < textes.length * 0.6 || parColonne.values.where((n) => n >= 2).length < 3) return null;
    // Les repères écrits au bord (« A », « 1 ») sont ceux de ses casiers ; à défaut, l'adresse du tableur.
    final haut = f.lignes.first;
    final reperesEnHaut = haut.remplies >= 3 && [for (final (c, t) in haut.cases.indexed) if (c > 0 && t.isNotEmpty) t].every(_repere.hasMatch);
    String place(LigneLue l, int c) {
      final ligne = l[0], colonne = reperesEnHaut ? haut[c] : '';
      if (c == 0 || !_repere.hasMatch(ligne) || colonne.isEmpty) return '${_lettres(c)}${l.numero}';
      final enChiffres = int.tryParse(ligne) != null;
      if (enChiffres && int.tryParse(colonne) != null) return '$ligne-$colonne';
      return enChiffres ? '$colonne$ligne' : '$ligne$colonne';
    }

    final vins = <String, ({LigneLue ligne, String texte, List<String> places})>{};
    for (final x in textes) {
      final m = ValeursDeListe.mots(x.texte);
      if (_placesVides.contains(m)) continue;
      (vins['$m|${x.ligne.barree}'] ??= (ligne: x.ligne, texte: x.texte, places: [])).places.add(place(x.ligne, x.colonne));
    }
    return FeuilleLue(f.nom, [
      for (final v in vins.values) LigneLue(v.ligne.numero, [v.texte, '${v.places.length}', v.places.join(', ')], barree: v.ligne.barree),
    ]);
  }

  static final _repere = RegExp(r'^[A-Za-z0-9]{1,2}$');

  /// 0 → A, 27 → AB : la colonne comme le tableur la nomme.
  static String _lettres(int c) => '${c < 26 ? '' : _lettres(c ~/ 26 - 1)}${String.fromCharCode(0x41 + c % 26)}';

  /// Une ligne qui répète les titres, en haut de chaque page d'une longue liste.
  static bool repeteLesTitres(LigneLue ligne, LigneLue titres) {
    final pareils = [
      for (var c = 0; c < titres.cases.length; c++)
        if (titres[c].isNotEmpty) ligne[c].toLowerCase() == titres[c].toLowerCase(),
    ];
    return pareils.isNotEmpty && pareils.where((x) => x).length >= (pareils.length * 0.6).ceil();
  }
}

/// Ce que contiennent les cases d'une colonne, en parts de celles qui sont remplies.
class _Profil {
  final List<String> _cases;
  final int _lignes;

  _Profil(List<LigneLue> lignes, int colonne)
      : _lignes = lignes.length,
        _cases = [
          for (final l in lignes.length <= 400 ? lignes : [for (var i = 0; i < 400; i++) lignes[i * lignes.length ~/ 400]])
            if (l[colonne].isNotEmpty) l[colonne],
        ];

  int get n => _cases.length;
  double get remplissage => _lignes == 0 ? 0 : n / (_lignes < 400 ? _lignes : 400);

  double _part(bool Function(String c) oui) => n == 0 ? 0 : _cases.where(oui).length / n;

  static final _debutChiffre = RegExp(r'^[-–—/]$|^\D{0,3}\d');
  static final _estDomaine = RegExp(r'^(ch[âa]teau|ch\.?|domaine|dom\.?|clos|maison|mas|vignobles?|bodegas?|cantina|tenuta|weingut)\b', caseSensitive: false);

  late final double annees = _part((c) => ValeursDeListe.annee(c) != null && c.length <= 12);
  /// Une année et rien d'autre : « Bandol 2019 » en porte une, sans être une colonne de millésimes.
  late final double anneesSeules = _part((c) => ValeursDeListe.annee(c) != null && c.length <= 12 && !RegExp(r'\p{L}{3}', unicode: true).hasMatch(c.replaceFirst(_motDAnnee, '')));
  static final _motDAnnee = RegExp(r'^\s*(mill[ée]simes?|mill?\.?|vintage|ann[ée]e|a[ñn]ada|annata|r[ée]colte)\b', caseSensitive: false);
  late final double anneesOuSans = _part((c) => (ValeursDeListe.annee(c) != null && c.length <= 14) || ValeursDeListe.sansMillesime(c));
  late final double anneesLongues = _part((c) => RegExp(r'(?<!\d)(19|20|21)\d{2}(?!\d)').hasMatch(c));
  late final double dates = _part((c) => ValeursDeListe.date(c) != null);
  late final double couleurs = _part((c) => ValeursDeListe.couleur(c, lettres: true) != null);
  late final double formats = _part((c) => ValeursDeListe.format(c) != null);
  late final double formatsNommes =
      _part((c) => ValeursDeListe.format(c) != null && RegExp(r'[a-zA-Z]').hasMatch(c) && c.length < 22);
  late final double pays = _part((c) => Pays.code(c) != null);
  late final double nombres = _part((c) => _debutChiffre.hasMatch(c) && ValeursDeListe.quantite(c) != null && c.length <= 18);
  late final double petitsEntiers = _part(_compte.hasMatch);
  static final _compte = RegExp('^x?\\s*(\\d{1,2}|1[01]\\d|120)\\s*(x|${ValeursDeListe.unites}|${ValeursDeListe.formats})?\$', caseSensitive: false, unicode: true);
  late final double regions = _part((c) => _noms.contains(VinsConnus.normaliser(c)));
  static final _noms = {
    for (final r in CarteDesRegions.classiques) ...[VinsConnus.normaliser(r.nom), for (final m in r.mots) VinsConnus.normaliser(m)],
    'languedoc', 'roussillon', 'languedoc roussillon', 'provence', 'jura', 'savoie', 'corse', 'sud ouest', 'beaujolais', 'rhone', //
    'vallee de la loire', 'val de loire', 'rhone nord', 'rhone sud', 'bugey', 'lorraine',
  };
  late final double prix = _part((c) => RegExp(r'^\D{0,4}\d').hasMatch(c) && ValeursDeListe.prix(c) != null || c == '0');
  late final double prixEcrits = _part((c) => ValeursDeListe.prix(c) != null && (ValeursDeListe.monnaie(c) != null || RegExp(r'\d[.,]\d').hasMatch(c)));
  late final double textes = _part((c) => RegExp(r'\p{L}{2}', unicode: true).hasMatch(c));

  /// Du texte qui peut nommer un vin : « 6 bouteilles », « 45 euros » et « 2 magnums » n'en sont pas.
  late final double noms = _part((c) => RegExp(r'\p{L}{2}', unicode: true).hasMatch(c) && !_debutChiffreEtUnite.hasMatch(c));
  static final _debutChiffreEtUnite =
      RegExp('^x?\\s*\\d+([.,]\\d+)?\\s*(${ValeursDeListe.unites}|${ValeursDeListe.formats}|cl|ml|l|litres?|eur|euros?|chf|usd)\$', caseSensitive: false, unicode: true);
  late final double domaines = _part(_estDomaine.hasMatch);
  late final double appellations = _part((c) => VinsConnus.appellation(appellation: c) != null);
  late final double distincts = n == 0 ? 0 : _cases.toSet().length / n;
  late final double longueur = n == 0 ? 0 : _cases.fold(0, (s, c) => s + c.length) / n;

  /// 1, 2, 3, 4… : le numéro des lignes, pas un nombre de bouteilles.
  late final bool numerote = () {
    if (n < 5) return false;
    final v = [for (final c in _cases) int.tryParse(c)];
    var suite = 0;
    for (var i = 1; i < v.length; i++) {
      if (v[i] != null && v[i - 1] != null && v[i]! > v[i - 1]!) suite++;
    }
    return suite >= (n - 1) * 0.95;
  }();

  late final List<String> exemples = _cases.toSet().take(3).toList();

  /// Les cases confirment-elles ce que dit le titre ?
  bool convient(RoleDeColonne role) => switch (role) {
        _ when n == 0 => false,
        RoleDeColonne.vin ||
        RoleDeColonne.domaine ||
        RoleDeColonne.cuvee ||
        RoleDeColonne.appellation ||
        RoleDeColonne.region ||
        RoleDeColonne.sousRegion ||
        RoleDeColonne.cepages =>
          textes >= 0.5,
        RoleDeColonne.pays => pays >= 0.4,
        RoleDeColonne.millesime => anneesOuSans >= 0.5 && annees > 0,
        RoleDeColonne.couleur => couleurs >= 0.5,
        RoleDeColonne.quantite || RoleDeColonne.quantiteBue => nombres >= 0.6 && anneesLongues < 0.5 && dates < 0.3,
        RoleDeColonne.format => formats >= 0.5,
        RoleDeColonne.prix || RoleDeColonne.prixTotal => prix >= 0.5 && dates < 0.3,
        RoleDeColonne.dateDAchat => dates >= 0.4 || anneesLongues >= 0.5,
        RoleDeColonne.boireDes || RoleDeColonne.boireAvant || RoleDeColonne.garde => anneesLongues >= 0.4,
        RoleDeColonne.degre => _part((c) => ValeursDeListe.degre(c) != null) >= 0.5,
        RoleDeColonne.etagere || RoleDeColonne.position || RoleDeColonne.casier => !numerote,
        RoleDeColonne.lieuDAchat || RoleDeColonne.classement => textes >= 0.4,
        _ => true,
      };
}
