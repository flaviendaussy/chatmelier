import 'dart:math' as math;

import '../../../shared/utils/langue.dart';
import '../../../shared/utils/pays.dart';
import '../../../shared/utils/valeurs_rangees.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/vins_connus/vins_connus.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_world/wine_world.dart';
import '../../envies/domain/envie_vin.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../scan/domain/scan_result.dart';
import '../../terroir/domain/fiche_terroir_models.dart';
import '../../terroir/domain/fiches_cuvees_resolver.dart';
import '../../terroir/domain/fiches_domaines_resolver.dart';
import 'appellation_d_un_vin_connu.dart';
import 'couleurs_des_appellations.dart';
import 'region_d_une_appellation.dart';

/// D'où vient un résultat : ce qu'on a d'abord, ce que l'app sait ensuite.
enum OrigineDuResultat { cave, journal, envie, appellation, vin, domaine }

/// Un vin, une appellation ou un domaine trouvé.
class ResultatDeRecherche {
  final OrigineDuResultat origine;
  final String titre;

  /// « Rouge · Domaine Tempier · Bandol · France » : écrit quand la ligne se montre.
  late final String detail = _detail();
  final String Function() _detail;

  /// 'red', 'rosé'… comme l'app écrit le type d'un vin ; nul quand il ne se sait pas.
  final String? type;
  final double score;
  final Bottle? bouteille;
  final TastingEntry? degustation;
  final FicheDomaineEmbarquee? domaine;
  final ScanResult Function(String type)? _fiche;

  ResultatDeRecherche({
    required this.origine,
    required this.titre,
    required String Function() detail,
    required this.score,
    this.type,
    this.bouteille,
    this.degustation,
    this.domaine,
    ScanResult Function(String type)? fiche,
  })  : _detail = detail,
        _fiche = fiche;

  /// La fiche à consulter, comme si l'étiquette venait d'être lue : pour mon palais, sa garde, son service. Nulle
  /// sans couleur connue ni dite, et pour ce qui a sa propre page (une bouteille, une dégustation, un domaine).
  ScanResult? fiche([String? typeDit]) => switch (typeDit ?? type) { final t? => _fiche?.call(t), _ => null };
}

/// Les résultats d'une même origine.
typedef GroupeDeResultats = (OrigineDuResultat, List<ResultatDeRecherche>);

/// Chercher un vin, un domaine, une appellation ou un cépage (24/12), sans réseau et sans IA : dans la cave, le
/// journal et les envies, puis dans ce que l'app embarque — 2 200 vins connus, les fiches de cuvées, les
/// appellations d'Europe et du reste du monde, 700 domaines.
///
/// Tous les mots tapés doivent se retrouver, dans le nom, le domaine, l'appellation, les cépages, la couleur ou le
/// pays ; le début d'un mot suffit. Une année n'écarte rien : elle passe devant, et date la fiche. Sans aucun
/// résultat, une seconde passe pardonne une ou deux lettres.
class RechercheDeVin {
  RechercheDeVin._();

  static final _quatreChiffres = RegExp(r'^(19|20)\d\d$');
  static const _motsVides = {
    'le', 'la', 'les', 'l', 'de', 'du', 'des', 'd', 'un', 'une', 'the', 'of', 'el', 'il', 'del', 'della', 'di', 'vin', 'wine', 'vino', //
  };

  /// Les mots qui disent la couleur, dans les quatre langues : « bandol rouge », « rioja blanco ».
  static const _motsDeCouleur = {
    'red': ['rouge', 'rouges', 'red', 'tinto', 'rosso'],
    'white': ['blanc', 'blancs', 'white', 'blanco', 'bianco'],
    'rose': ['rose', 'roses', 'rosado', 'rosato'],
    'sparkling': ['bulles', 'effervescent', 'petillant', 'mousseux', 'sparkling', 'espumoso', 'spumante'],
    'sweet': ['doux', 'liquoreux', 'moelleux', 'sweet', 'dulce', 'dolce', 'dessert'],
    'fortified': ['mute', 'fortified', 'generoso'],
    'orange': ['orange'],
  };
  static final _toutesLesCouleurs = {for (final l in _motsDeCouleur.values) ...l};
  static const _aussiUneRobe = {'sparkling', 'sweet', 'fortified'};
  static final _robes = [for (final c in const ['red', 'white', 'rose']) ..._motsDeCouleur[c]!];

  static bool _annee(String mot) => _quatreChiffres.hasMatch(mot) && int.parse(mot) <= DateTime.now().year;

  /// Le millésime tapé, s'il y en a un.
  static int? millesimeDe(String requete) {
    for (final m in VinsConnus.normaliser(requete).split(' ')) {
      if (_annee(m)) return int.parse(m);
    }
    return null;
  }

  static List<String> _mots(String requete) {
    final tous = [for (final m in VinsConnus.normaliser(requete).split(' ')) if (m.isNotEmpty && !_annee(m)) m];
    final pleins = [for (final m in tous) if (!_motsVides.contains(m)) m];
    return pleins.isEmpty ? tous : pleins;
  }

  /// Les groupes de résultats : ce qu'on a d'abord (cave, journal, envies), puis ce que l'app sait, le groupe qui
  /// répond le mieux en tête — l'appellation pour « bandol », le vin pour « musar ».
  static List<GroupeDeResultats> chercher(
    String requete, {
    List<Bottle> cave = const [],
    List<TastingEntry> journal = const [],
    List<EnvieVin> envies = const [],
    int parGroupe = 40,
  }) {
    final mots = _mots(requete);
    final millesime = millesimeDe(requete);
    // Une seule lettre ramènerait la moitié de la base ; une année seule ne cherche que chez soi.
    if (mots.isEmpty ? millesime == null : mots.join().length < 2) return const [];
    final chezMoi = _chezMoi(cave, journal, envies);

    List<GroupeDeResultats> passe(List<String> mots, {bool tolerante = false}) {
      final trouves = [
        ...chezMoi.chercher(mots, millesime, tolerante: tolerante),
        if (mots.isNotEmpty) ..._base.chercher(mots, millesime, tolerante: tolerante),
      ];
      final groupes = <OrigineDuResultat, List<(double, _Entree)>>{};
      for (final t in trouves) {
        final liste = groupes[t.$2.origine] ??= [];
        if (liste.length < parGroupe) liste.add(t);
      }
      int rang(OrigineDuResultat o) => o.index <= OrigineDuResultat.envie.index ? o.index : 100;
      final ordre = groupes.keys.toList()
        ..sort((a, b) {
          final r = rang(a).compareTo(rang(b));
          if (r != 0) return r;
          final s = groupes[b]!.first.$1.compareTo(groupes[a]!.first.$1);
          return s != 0 ? s : a.index.compareTo(b.index);
        });
      return [
        for (final o in ordre) (o, [for (final (note, e) in groupes[o]!) e.resultat(note, millesime)]),
      ];
    }

    final exacts = passe(mots);
    if (exacts.isNotEmpty) return exacts;
    // « Gevrey-Chambertin blanc » n'existe pas : on propose le Gevrey-Chambertin.
    final sansCouleur = [for (final m in mots) if (!_toutesLesCouleurs.contains(m)) m];
    if (sansCouleur.isNotEmpty && sansCouleur.length < mots.length) {
      final autres = passe(sansCouleur);
      if (autres.isNotEmpty) return autres;
    }
    return mots.join().length < 5 ? const [] : passe(mots, tolerante: true);
  }

  /// Prépare la base par petites tranches, pour qu'aucune lettre tapée n'attende : à l'ouverture de l'écran.
  static Future<void> preparer() => _base.finirDoucement();

  /// Combien de vins, d'appellations et de domaines l'app connaît sans réseau.
  static int get tailleDeLaBase => _base.taille;

  static List<String> _enMots(Iterable<String?> textes) => {
        for (final t in textes)
          for (final m in VinsConnus.normaliser(t).split(' '))
            if (m.isNotEmpty) m,
      }.toList();

  /// Les champs où chercher, du plus parlant au moins parlant.
  static List<(List<String>, double)> _champs({
    required String nom,
    String? cuvee,
    Iterable<String> alias = const [],
    List<String> saufAlias = const [],
    String? domaine,
    String? appellation,
    Iterable<String> cepages = const [],
    String? region,
    String? pays,
    String? couleur,
  }) {
    // Un alias (« Alsace pinot noir », « Bourgogne blanc ») répète souvent un cépage, une couleur ou la région :
    // ces mots-là comptent dans leur champ, pas comme un nom.
    final lieu = {..._enMots([region]), ..._nomsDuPays(pays)}.toList();
    final ailleurs = {..._toutesLesCouleurs, ...lieu, ...saufAlias, ..._enMots(cepages)};
    return [
      (_enMots([nom, cuvee]), 100),
      if (alias.isNotEmpty) ([for (final m in _enMots(alias)) if (!ailleurs.contains(m)) m], 90),
      if (domaine != null) (_enMots([domaine]), 85),
      if (appellation != null) (_enMots([appellation]), 55),
      if (cepages.isNotEmpty) (_enMots([cepages.first]), 45),
      if (couleur != null) (_motsDeCouleur[couleur] ?? const [], 30),
      // « Champagne rosé », « porto blanc » : des bulles, un muté ou un moelleux ont aussi une robe.
      if (_aussiUneRobe.contains(couleur)) (_robes, 20),
      if (lieu.isNotEmpty) (lieu, 25),
      if (cepages.length > 1) (_enMots(cepages.skip(1)), 15),
    ];
  }

  static final _paysDits = <String, List<String>>{};

  /// « Italie », « Italy », « Italia » : le pays se cherche dans les quatre langues.
  static List<String> _nomsDuPays(String? pays) => (pays ?? '').trim().isEmpty
      ? const []
      : _paysDits[pays!] ??= _enMots([pays, for (final langue in Langue.supportees) Pays.nom(pays, langue)]);

  // ─── Chez moi ───────────────────────────────────────────────────────────────────────────────────

  static (List<Bottle>, List<TastingEntry>, List<EnvieVin>, _Index)? _dernierChezMoi;

  /// Mes vins ne changent pas d'une lettre à l'autre : leur index non plus.
  static _Index _chezMoi(List<Bottle> cave, List<TastingEntry> journal, List<EnvieVin> envies) {
    final d = _dernierChezMoi;
    if (d != null && identical(d.$1, cave) && identical(d.$2, journal) && identical(d.$3, envies)) return d.$4;
    final index = _Index([..._deLaCave(cave), ..._duJournal(journal), ..._desEnvies(envies)]);
    _dernierChezMoi = (cave, journal, envies, index);
    return index;
  }

  static Iterable<_Entree> _deLaCave(Iterable<Bottle> cave) sync* {
    for (final b in cave) {
      final w = b.wine;
      if (w == null || b.quantity <= 0) continue;
      yield _Entree(
        OrigineDuResultat.cave,
        nom: w.name,
        titre: _avecMillesime(w.name, w.vintage),
        detail: () => _ligne([_libelleDuType(w.type), w.producer, w.appellation ?? w.region], sauf: w.name),
        type: w.type,
        millesime: w.vintage,
        champs: _champs(
          nom: w.name,
          cuvee: w.cuveeParcel,
          domaine: w.producer,
          appellation: w.appellation,
          cepages: [for (final g in w.grapes) g.name],
          region: w.region,
          pays: w.country,
          couleur: VinsConnus.couleurDe(w.type),
        ),
        bouteille: b,
      );
    }
  }

  static Iterable<_Entree> _duJournal(Iterable<TastingEntry> journal) sync* {
    // Un vin bu trois fois : une seule ligne, la dernière.
    final vus = <String>{};
    final recents = [...journal]..sort((a, b) => b.consumedAt.compareTo(a.consumedAt));
    for (final t in recents) {
      final nom = (t.wineName ?? '').trim();
      if (nom.isEmpty || !vus.add(VinsConnus.normaliser('$nom ${t.producer ?? ''} ${t.vintage ?? ''}'))) continue;
      yield _Entree(
        OrigineDuResultat.journal,
        nom: nom,
        titre: _avecMillesime(nom, t.vintage),
        detail: () => _ligne([_libelleDuType(t.wineType), t.producer, t.appellation ?? t.region], sauf: nom),
        type: t.wineType,
        millesime: t.vintage,
        champs: _champs(
          nom: nom,
          cuvee: t.cuveeParcel,
          domaine: t.producer,
          appellation: t.appellation,
          cepages: t.cepages,
          region: t.region,
          pays: t.country,
          couleur: VinsConnus.couleurDe(t.wineType),
        ),
        degustation: t,
      );
    }
  }

  static Iterable<_Entree> _desEnvies(Iterable<EnvieVin> envies) sync* {
    for (final e in envies) {
      if (e.estAchete || e.nomLibre.trim().isEmpty) continue;
      yield _Entree(
        OrigineDuResultat.envie,
        nom: e.nomLibre,
        titre: e.titreAffiche,
        detail: () => _ligne([_libelleDuType(e.couleur), e.producteur, e.region, e.libelleSource], sauf: e.nomLibre),
        type: (e.couleur ?? '').trim().isEmpty ? null : e.couleur,
        millesime: e.millesime,
        champs: _champs(nom: e.nomLibre, domaine: e.producteur, region: e.region, couleur: VinsConnus.couleurDe(e.couleur)),
        fiche: (type, annee) => _fiche(
            nom: e.nomLibre, producteur: e.producteur, millesime: e.millesime ?? annee, type: type, pays: '', region: e.region),
      );
    }
  }

  // ─── Ce que l'app embarque ──────────────────────────────────────────────────────────────────────

  static final _Index _base = _Index(_toutCeQueLAppSait());

  static Iterable<_Entree> _toutCeQueLAppSait() sync* {
    yield* _appellations();
    yield* _vins();
    yield* _domaines();
  }

  static _Entree _vin(String nom, String? domaine, String couleur, List<String> cepages, String? appellation, String pays,
          List<String> alias, {String? region}) =>
      _Entree(
        OrigineDuResultat.vin,
        nom: nom,
        titre: nom,
        detail: () => _ligne([libelleDeCouleur(couleur), domaine, appellation ?? region, Pays.nom(pays)], sauf: nom),
        type: typeDeCouleur(couleur),
        champs: _champs(
            nom: nom, alias: alias, domaine: domaine, appellation: appellation, cepages: cepages, pays: pays, couleur: couleur),
        fiche: (type, annee) => _fiche(
            nom: nom,
            producteur: domaine ?? nom,
            millesime: annee,
            type: type,
            pays: pays,
            region: region,
            appellation: appellation,
            cepages: cepages),
      );

  static Iterable<_Entree> _vins() sync* {
    final vus = <String>{};
    // « Cabassaou » de Tempier est dans la base et parmi les fiches de cuvées : une seule ligne.
    String cle(String nom, String? domaine, String couleur) =>
        '${VinsConnus.normaliser(nom)}|${VinsConnus.normaliser(domaine).split(' ').last}|$couleur';
    for (final a in VinsConnus.appellations) {
      for (final v in a.vins) {
        vus.add(cle(v.nom, v.de, v.couleur));
        final appellation = AppellationDUnVinConnu.de(v, a);
        yield _vin(v.nom, v.de, v.couleur, v.cepages.isNotEmpty ? v.cepages : a.cepagesPour(v.couleur), appellation, a.pays, v.alias,
            region: appellation == null ? _region(a.nom, a.pays) : null);
      }
    }
    for (final c in FichesCuveesResolver.toutesCuvees) {
      // « La Tourtine (Bandol Rouge) » : la cuvée, puis son appellation entre parenthèses.
      final parenthese = c.nomCuvee.indexOf(' (');
      final nom = parenthese < 0 ? c.nomCuvee : c.nomCuvee.substring(0, parenthese);
      final appellation = VinsConnus.appellation(appellation: c.nomCuvee, pays: c.pays);
      for (final couleur in c.couleurs) {
        if (!vus.add(cle(nom, c.nomDomaine, couleur))) continue;
        yield _vin(nom, c.nomDomaine, couleur, appellation?.cepagesPour(couleur) ?? const [], appellation?.nom, c.pays, c.alias);
      }
    }
  }

  /// Une ligne par couleur que l'appellation produit vraiment : « Sancerre blanc », « Sancerre rouge »…
  static Iterable<_Entree> _lignes(
    String nom,
    String pays,
    List<String> couleurs, {
    List<String> Function(String couleur)? cepages,
    Iterable<String> alias = const [],
    int Function(String couleur)? connus,
  }) sync* {
    // « Langhe Nebbiolo » mène au Langhe rouge par son cépage, pas au blanc par cet alias.
    final deTous = _enMots([for (final c in couleurs) ...?cepages?.call(c)]);
    for (final couleur in couleurs) {
      final raisins = cepages?.call(couleur) ?? const <String>[];
      yield _Entree(
        OrigineDuResultat.appellation,
        nom: nom,
        titre: nom,
        couleurDuTitre: couleurs.length > 1 ? couleur : null,
        detail: () => _ligne([
          if (couleurs.length == 1) libelleDeCouleur(couleur),
          raisins.take(3).join(', '),
          _region(nom, pays),
          Pays.nom(pays),
        ], sauf: nom),
        type: typeDeCouleur(couleur),
        champs: _champs(nom: nom, alias: alias, saufAlias: deTous, cepages: raisins, pays: pays, couleur: couleur),
        notoriete: connus?.call(couleur) ?? 0,
        fiche: (type, annee) =>
            _fiche(nom: nom, millesime: annee, type: type, pays: pays, appellation: nom, cepages: raisins),
      );
    }
    if (couleurs.isEmpty) {
      // On ne sait pas de quelle couleur elle est : on le demandera, plutôt que d'en choisir une.
      yield _Entree(
        OrigineDuResultat.appellation,
        nom: nom,
        titre: nom,
        detail: () => _ligne([_region(nom, pays), Pays.nom(pays)], sauf: nom),
        champs: _champs(nom: nom, alias: alias, pays: pays),
        fiche: (type, annee) => _fiche(nom: nom, millesime: annee, type: type, pays: pays, appellation: nom),
      );
    }
  }

  static Iterable<_Entree> _appellations() sync* {
    // Sans espaces : « Passetoutgrains » et « Passe-tout-grains » sont la même.
    String cle(String nom) => VinsConnus.normaliser(nom).replaceAll(' ', '');
    final registre = <String, AopEuropeenne>{for (final a in AopEurope.toutes) cle(a.nom): a};
    final horsEurope = {for (final g in GiMonde.toutes) cle(g.nom)};
    final faites = <String>{};
    // Les appellations aux vins les plus connus d'abord.
    final connues = [...VinsConnus.appellations.indexed]
      ..sort((x, y) => y.$2.vins.length != x.$2.vins.length ? y.$2.vins.length - x.$2.vins.length : x.$1 - y.$1);
    final connuesParLeurNom = {for (final a in VinsConnus.appellations) cle(a.nom)};
    final sous = <(AppellationConnue, List<String>, AopEuropeenne)>[];
    for (final (_, a) in connues) {
      final couleurs = CouleursDesAppellations.de(a);
      faites.add(cle(a.nom));
      final alias = <String>[];
      for (final n in a.alias) {
        if (cle(n) != cle(a.nom) && horsEurope.contains(cle(n))) continue; // « Oakville », rangée sous Napa Valley.
        final aop = registre[cle(n)];
        final laMeme = aop == null ||
            CouleursDesAppellations.memeAppellation.contains(aop.nom) ||
            [aop.nom, ...aop.alias].any((x) => cle(x) == cle(a.nom));
        if (laMeme) {
          alias.add(n);
          faites.add(cle(n));
        } else {
          sous.add((a, couleurs, aop)); // « Côtes du Jura », rangée sous Arbois, garde son nom.
        }
      }
      if (!CouleursDesAppellations.regroupements.contains(a.nom)) {
        yield* _lignes(a.nom, a.pays, couleurs,
            cepages: a.cepagesPour, alias: alias, connus: (c) => a.vins.where((v) => v.couleur == c).length);
      }
    }
    for (final (a, couleurs, aop) in sous) {
      if (!faites.add(cle(aop.nom))) continue;
      yield* _lignes(aop.nom, aop.pays, CouleursDesAppellations.sousUneAutre(aop, couleurs),
          cepages: (c) => a.cepagesPour(c).isNotEmpty ? a.cepagesPour(c) : aop.cepagesPour(c), alias: aop.alias);
    }
    for (final g in GiMonde.toutes) {
      if (!faites.add(cle(g.nom))) continue;
      yield* _lignes(
          g.nom, g.pays, [if (g.cepagesRouge.isNotEmpty) 'red', if (g.cepagesBlanc.isNotEmpty) 'white'],
          cepages: g.cepagesPour, alias: g.alias);
    }
    // Les autres appellations d'Europe. Leurs cépages autorisés ne disent pas leur couleur (un Pommard, toujours
    // rouge, peut contenir un peu de chardonnay) : elle ne s'affirme que quand le registre ou le nom la donne.
    for (final a in AopEurope.toutes) {
      if (!faites.add(cle(a.nom)) || a.alias.any((n) => connuesParLeurNom.contains(cle(n)))) continue;
      yield* _lignes(a.nom, a.pays, CouleursDesAppellations.duRegistre(a), cepages: a.cepagesPour, alias: a.alias);
    }
  }

  static Iterable<_Entree> _domaines() sync* {
    for (final d in FichesDomainesResolver.tousDomaines) {
      yield _Entree(
        OrigineDuResultat.domaine,
        nom: d.nomOfficiel,
        titre: d.nomOfficiel,
        detail: () => _ligne([d.region, Pays.nom(d.pays)], sauf: d.nomOfficiel),
        champs: _champs(nom: d.nomOfficiel, alias: d.alias, region: d.region, pays: d.pays),
        domaine: d,
      );
    }
  }

  // ─── La fiche ouverte ───────────────────────────────────────────────────────────────────────────

  static ScanResult _fiche({
    required String nom,
    String? producteur,
    int? millesime,
    required String type,
    required String pays,
    String? region,
    String? appellation,
    List<String> cepages = const [],
  }) =>
      ScanResult(
        name: nom,
        producer: producteur,
        vintage: millesime,
        wineType: type,
        country: pays,
        region: region ?? RegionDUneAppellation.de(appellation, pays) ?? '',
        appellation: appellation,
        grapes: [for (final c in cepages) Grape(name: c)],
      );

  /// La couleur de la base, comme l'app écrit le type d'un vin.
  static String typeDeCouleur(String couleur) => switch (couleur) { 'rose' => 'rosé', 'sweet' => 'dessert', _ => couleur };

  /// « Rouge », « Blanc »… dans la langue de l'app.
  static String libelleDeCouleur(String couleur) => switch (couleur) {
        'red' => tr('Rouge', 'Red'),
        'white' => tr('Blanc', 'White'),
        'rose' => tr('Rosé', 'Rosé'),
        'sparkling' => tr('Effervescent', 'Sparkling'),
        'sweet' => tr('Moelleux', 'Sweet'),
        'fortified' => tr('Muté', 'Fortified'),
        'orange' => tr('Orange', 'Orange'),
        _ => '',
      };

  static String _libelleDuType(String? type) => libelleDeCouleur(VinsConnus.couleurDe(type) ?? '');

  static String? _region(String appellation, String pays) =>
      switch (RegionDUneAppellation.de(appellation, pays)) { final r? => valeurAffichee(r), _ => null };

  static String _avecMillesime(String nom, int? annee) => annee == null || nom.contains('$annee') ? nom : '$nom $annee';

  /// « Domaine Tempier · Bandol · France », sans répéter ce que dit déjà le titre.
  static String _ligne(List<String?> morceaux, {required String sauf}) {
    final dits = <String>{VinsConnus.normaliser(sauf)};
    return [
      for (final m in morceaux)
        if ((m ?? '').trim().isNotEmpty && dits.add(VinsConnus.normaliser(m))) m!.trim(),
    ].join(' · ');
  }
}

/// Un vin, une appellation ou un domaine où chercher.
class _Entree {
  final OrigineDuResultat origine;
  final String nom;
  final String titre;

  /// « Sancerre » existe en trois couleurs : la sienne s'ajoute à son titre.
  final String? couleurDuTitre;

  /// Écrit au résultat seulement : une région se cherche, et des milliers de lignes ne se montrent jamais.
  final String Function() detail;
  final String? type;
  final int? millesime;
  final List<(List<String>, double)> champs;

  /// Combien de vins connus : à égalité, « riesling » propose l'Alsace avant la Barossa.
  final int notoriete;
  final Bottle? bouteille;
  final TastingEntry? degustation;
  final FicheDomaineEmbarquee? domaine;
  final ScanResult Function(String type, int? millesime)? fiche;

  const _Entree(
    this.origine, {
    required this.nom,
    required this.titre,
    required this.detail,
    required this.champs,
    this.couleurDuTitre,
    this.type,
    this.millesime,
    this.notoriete = 0,
    this.bouteille,
    this.degustation,
    this.domaine,
    this.fiche,
  });

  ResultatDeRecherche resultat(double score, int? annee) {
    final couleur = couleurDuTitre == null ? null : RechercheDeVin.libelleDeCouleur(couleurDuTitre!);
    final complet = couleur == null
        ? titre
        : Langue.code == 'en'
            ? '$couleur $titre'
            : '$titre ${couleur.toLowerCase()}';
    return ResultatDeRecherche(
      origine: origine,
      titre: fiche != null && millesime == null ? RechercheDeVin._avecMillesime(complet, annee) : complet,
      detail: detail,
      type: type,
      score: score,
      bouteille: bouteille,
      degustation: degustation,
      domaine: domaine,
      fiche: fiche == null ? null : (t) => fiche!(t, annee),
    );
  }
}

/// Les entrées, rangées par mot : chercher ne relit pas toute la base à chaque lettre.
class _Index {
  final Iterator<_Entree> _reste;
  final _entrees = <_Entree>[];
  final _parMot = <String, List<(int, double)>>{};
  bool _fini = false;
  late final List<String> _mots = _parMot.keys.toList()..sort();
  Future<void>? _preparation;

  _Index(Iterable<_Entree> entrees) : _reste = entrees.iterator;

  bool _avancer() {
    if (_fini) return false;
    if (!_reste.moveNext()) {
      _fini = true;
      return false;
    }
    final e = _reste.current;
    for (final (mots, poids) in e.champs) {
      for (final m in mots) {
        (_parMot[m] ??= []).add((_entrees.length, poids));
      }
    }
    _entrees.add(e);
    return true;
  }

  void _finir() {
    while (_avancer()) {}
  }

  int get taille {
    _finir();
    return _entrees.length;
  }

  /// Des tranches de quelques millisecondes, entre deux images.
  Future<void> finirDoucement() => _preparation ??= () async {
        final chrono = Stopwatch()..start();
        while (_avancer()) {
          if (chrono.elapsedMilliseconds < 6) continue;
          await Future<void>.delayed(Duration.zero);
          chrono.reset();
        }
      }();

  int _premierApres(String mot) {
    var bas = 0, haut = _mots.length;
    while (bas < haut) {
      final milieu = (bas + haut) >> 1;
      _mots[milieu].compareTo(mot) < 0 ? bas = milieu + 1 : haut = milieu;
    }
    return bas;
  }

  /// Le meilleur poids de ce mot dans chaque entrée qui le contient.
  Map<int, double> _trouver(String mot, {required bool tolerante}) {
    final notes = <int, double>{};
    void retenir(String m, double part) {
      for (final (n, poids) in _parMot[m]!) {
        final v = part * poids;
        if (v > (notes[n] ?? 0)) notes[n] = v;
      }
    }

    for (var i = _premierApres(mot); i < _mots.length && _mots[i].startsWith(mot); i++) {
      retenir(_mots[i], _mots[i] == mot ? 1 : 0.8);
    }
    if (tolerante) {
      final initiale = mot[0];
      for (var i = _premierApres(initiale); i < _mots.length && _mots[i].startsWith(initiale); i++) {
        if (_presque(mot, _mots[i])) retenir(_mots[i], 0.5);
      }
    }
    return notes;
  }

  /// Les entrées qui contiennent tous les mots, la meilleure d'abord.
  List<(double, _Entree)> chercher(List<String> mots, int? millesime, {required bool tolerante}) {
    _finir();
    if (_entrees.isEmpty) return const [];
    Map<int, double>? notes;
    for (final m in mots) {
      final trouves = _trouver(m, tolerante: tolerante);
      notes = notes == null
          ? trouves
          : {
              for (final e in notes.entries)
                if (trouves[e.key] case final v?) e.key: e.value + v,
            };
      if (notes.isEmpty) return const [];
    }
    notes ??= {for (var i = 0; i < _entrees.length; i++) if (_entrees[i].millesime == millesime) i: 0};

    final phrase = mots.join(' ');
    final sansCouleur = [for (final m in mots) if (!RechercheDeVin._toutesLesCouleurs.contains(m)) m].join(' ');
    double ressemblance(String nom) {
      double de(String p) =>
          p.isEmpty ? 0 : (nom == ' $p ' ? 60 : (nom.startsWith(' $p') ? 30 : (nom.contains(' $p') ? 15 : 0)));
      return math.max(de(phrase), de(sansCouleur));
    }

    final liste = <(double, int)>[];
    notes.forEach((i, somme) {
      final e = _entrees[i];
      var note = mots.isEmpty ? 0.0 : somme / mots.length + ressemblance(_nomNorme(e.nom));
      if (millesime != null && e.millesime != null) note += e.millesime == millesime ? 50 : -30;
      liste.add((note, i));
    });
    // À égalité, la plus connue ; puis l'ordre de la base, où les grands noms sont en tête.
    liste.sort((a, b) {
      if (b.$1 != a.$1) return b.$1.compareTo(a.$1);
      final connus = _entrees[b.$2].notoriete - _entrees[a.$2].notoriete;
      return connus != 0 ? connus : a.$2 - b.$2;
    });
    return [for (final (note, i) in liste) (note, _entrees[i])];
  }

  static String _nomNorme(String nom) =>
      ' ${[for (final m in VinsConnus.normaliser(nom).split(' ')) if (!RechercheDeVin._motsVides.contains(m)) m].join(' ')} ';

  /// Une lettre de trop, de moins ou changée (deux dans un mot long) : « chateaunef », « gevry ».
  static bool _presque(String tape, String mot) {
    if (tape.length < 4 || mot.length < 4) return false;
    final permis = tape.length >= 8 ? 2 : 1;
    final debut = mot.length > tape.length + permis ? mot.substring(0, tape.length) : mot;
    if ((debut.length - tape.length).abs() > permis) return false;
    var avant = List.generate(debut.length + 1, (j) => j);
    for (var i = 1; i <= tape.length; i++) {
      final ligne = List.filled(debut.length + 1, i);
      for (var j = 1; j <= debut.length; j++) {
        ligne[j] = math.min(
          math.min(ligne[j - 1], avant[j]) + 1,
          avant[j - 1] + (tape.codeUnitAt(i - 1) == debut.codeUnitAt(j - 1) ? 0 : 1),
        );
      }
      avant = ligne;
    }
    return avant.last <= permis;
  }
}

/// Le titre d'une origine, au-dessus de ses résultats.
String titreDeLOrigine(OrigineDuResultat o) => switch (o) {
      OrigineDuResultat.cave => tr('Dans votre cave', 'In your cellar'),
      OrigineDuResultat.journal => tr('Dans votre journal', 'In your journal'),
      OrigineDuResultat.envie => tr('Dans vos envies', 'In your wishlist'),
      OrigineDuResultat.appellation => tr('Appellations', 'Appellations'),
      OrigineDuResultat.vin => tr('Vins connus', 'Known wines'),
      OrigineDuResultat.domaine => tr('Domaines', 'Estates'),
    };
