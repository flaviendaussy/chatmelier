import '../../../../shared/utils/sans_accents.dart';
import 'aop_europe.dart';
import 'gi_monde.dart';
import 'regions_europe.dart';
import 'regions_france.dart';
import 'regions_iberie.dart';
import 'regions_italie.dart';
import 'regions_nouveau_monde.dart';
import 'wine_world_model.dart';

export 'aop_europe.dart';
export 'classements_officiels.dart';
export 'gi_monde.dart';
export 'wine_world_model.dart';

/// La base des régions viticoles — une seule, pour tous les usages.
///
/// Elle remplace la dispersion précédente : `AgingReference` décrivait des longévités,
/// `TerroirGISCatalog` des géographies, et les deux parlaient des mêmes régions sans se
/// connaître. Deux tables sur le même sujet divergent toujours — celle qu'on met à jour,
/// et l'autre.
///
/// Le dosage suit deux critères, jamais la simple exhaustivité :
///
///  - **le coût de l'erreur** : se tromper sur un Yquem ou un Barolo déçoit durablement,
///    parce que ce sont des bouteilles qu'on garde et qu'on attend ;
///  - **la fréquence de l'erreur** : se tromper sur un Casillero del Diablo ou un
///    Marlborough Sauvignon se produit des milliers de fois, parce qu'ils sont scannés
///    des milliers de fois.
///
/// Un Pétrus est rarement scanné, un Yellow Tail l'est tous les jours : les deux ont leur
/// place ici, pour des raisons opposées.
class WineWorld {
  static const List<RegionVin> regions = [
    ...regionsFrance,
    ...regionsItalie,
    ...regionsIberie,
    ...regionsEurope,
    ...regionsNouveauMonde,
  ];

  // Le trait d'union compte comme une espace : « Côtes-du-Rhône » et « Côtes du Rhône »
  // sont la même appellation, et seule la seconde graphie était reconnue (30/09).
  static final _horsDesMots = RegExp(r"[^a-z0-9\s']");
  static final _espaces = RegExp(r'\s+');
  static String _norm(String? s) => sansAccents(s ?? '').replaceAll(_horsDesMots, ' ').replaceAll(_espaces, ' ').trim();

  /// Un texte en mots entiers, pour chercher dedans : « l'Angélus » fait deux mots.
  ///
  /// Chercher par morceaux rangeait « Castilla y León » dans l'Asti, le Jurançon dans le Jura, le
  /// Porto-Vecchio dans le Porto, et prenait Château Lagrange pour le Grange de Penfolds (audit du 01/12).
  static String _enMots(String norme) => ' ${norme.replaceAll("'", ' ').replaceAll(_espaces, ' ').trim()} ';
  static bool _contient(String enMots, String cible) => cible.length > 2 && enMots.contains(cible);

  /// La base, normalisée une fois pour toutes (20/10). `region()` et la recherche des
  /// références renormalisaient chaque alias de chaque région à chaque appel : 10 à 15 ms
  /// par vin, plusieurs fois par fenêtre de garde — et la cave triée par maturité en
  /// calculait des milliers.
  static final List<_RegionNormee> _normees = [
    for (final r in regions)
      _RegionNormee(
        r,
        alias: [for (final a in r.alias) _norm(a)],
        aliasEnMots: [for (final a in r.alias) if (_norm(a) case final n when n.isNotEmpty) _enMots(n)],
        cepages: [for (final c in r.cepages) _norm(c)],
        pays: _norm(r.pays),
        cles: [
          for (final ref in r.references)
            for (final cle in [ref.nom, ...ref.alias])
              if (_norm(cle) case final c when c.isNotEmpty) (_enMots(c), ref),
        ],
      ),
  ];
  static final Map<RegionVin, _RegionNormee> _parRegion = {for (final n in _normees) n.region: n};
  static final Map<String, RegionVin> _parId = {for (final r in regions) r.id: r};

  /// La région par son identifiant (`us_napa`, `cl_colchagua`…), ou nulle.
  static RegionVin? regionParId(String? id) => id == null ? null : _parId[id];

  /// Les réponses déjà données : la base ne change pas, les mêmes vins reviennent à
  /// chaque écran. Bornées, pour ne pas grossir sans fin.
  static final Map<String, RegionVin?> _memoRegion = {};
  static final Map<String, ReferenceVin?> _memoReference = {};
  static final Map<String, String?> _memoPays = {};
  static const _memoMax = 4000;

  static V _memoise<V>(Map<String, V> memo, String cle, V Function() calcul) {
    if (memo.containsKey(cle)) return memo[cle] as V;
    final v = calcul();
    if (memo.length >= _memoMax) memo.clear();
    memo[cle] = v;
    return v;
  }

  /// La région qui correspond, du plus spécifique au plus général.
  ///
  /// L'ordre de déclaration vaut priorité : les fichiers listent les appellations
  /// nommées avant les mentions larges, faute de quoi un Morgon serait capturé par
  /// « Bourgogne » et un Koonunga Hill par « Barossa ».
  ///
  /// [parCepage] faux (04/12) : jamais de région devinée par le cépage. C'est ce qu'il faut pour une
  /// longévité — un IGP du Mont-Caume en grenache-syrah devenait un Châteauneuf-du-Pape (dix-huit ans),
  /// un vin espagnol sans pays un Médoc.
  static RegionVin? region({
    String? pays,
    String? region,
    String? appellation,
    List<String> cepages = const [],
    bool parCepage = true,
  }) {
    final app = _norm(appellation);
    final reg = _norm(region);
    final pay = _norm(pays);
    final ceps = parCepage ? cepages.map(_norm).toList() : const <String>[];
    return _memoise(_memoRegion, '$app|$reg|$pay|${ceps.join('|')}', () => _region(app, reg, pay, ceps));
  }

  static RegionVin? _region(String app, String reg, String pay, List<String> ceps) {
    // Un pays connu écarte les régions d'ailleurs : un « Chablis » californien n'est pas un chablis. Un
    // pays qu'on ne connaît pas (« Toscane ») n'écarte rien.
    final pays = _paysConnus.contains(_pays[pay] ?? pay) ? pay : '';
    bool ici(_RegionNormee n) => pays.isEmpty || (_pays[n.pays] ?? n.pays) == (_pays[pays] ?? pays);
    // 1. L'appellation, qui est le signal le plus précis. 2. La région déclarée.
    for (final texte in [app, reg]) {
      if (texte.isEmpty) continue;
      final mots = _enMots(texte);
      for (final n in _normees) {
        if (ici(n) && n.aliasEnMots.any((a) => _contient(mots, a))) return n.region;
      }
    }
    // 2 bis. Indications géographiques officielles hors UE (AVAs US, GIs AU/NZ, DO Chili, IG Argentine, WO ZA, AOC Suisse).
    final gi = GiMonde.trouver(appellation: app, region: reg, pays: pays.isEmpty ? null : pays);
    if (gi != null) {
      final mere = _parId[gi.regionId];
      if (mere != null) return mere;
    }
    // 3. Le cépage, qui trahit souvent l'origine à défaut de mieux.
    for (final n in _normees) {
      if (ceps.isEmpty) break;
      if (n.cepages.any(ceps.contains) && (pay.isEmpty || n.pays.contains(pay) || pay.contains(n.pays))) return n.region;
    }
    return null;
  }

  /// Les pays de la base, sous leur nom français normalisé.
  static final Set<String> _paysConnus = {for (final n in _normees) _pays[n.pays] ?? n.pays, ..._pays.values};

  /// Le nom du vin désigne-t-il une appellation de la base, dans son propre pays ?
  ///
  /// Une fiche sans appellation la porte souvent dans son nom : « Châteauneuf-du-Pape »,
  /// région « Vallée du Rhône ». Le pays garde du contresens : un « Chablis » californien
  /// n'est pas un chablis.
  static bool appellationDansLeNom(String? nom, {String? pays}) {
    final r = region(appellation: nom, pays: pays);
    if (r != null && memePays(r.pays, pays)) return true;
    return AopEurope.appellationLueDans(nom, pays: pays) != null ||
        GiMonde.appellationLueDans(nom, pays: pays) != null;
  }

  /// L'appellation telle que le nom l'écrit, et elle seule : « Côte-Rôtie » dans
  /// « Côte-Rôtie Fructus Voluptas », « Bandol » dans « Bandol Pour Lulu » (17/10 : la cuvée
  /// passait pour un terroir). Mot à mot, dans le pays du vin ; un cépage qui sert d'alias
  /// (« Albariño ») n'est pas une appellation. Nulle si le nom n'en porte aucune.
  static String? appellationLueDans(String? nom, {String? pays}) {
    final r = region(appellation: nom, pays: pays);
    if (nom == null) return null;
    if (r == null || !memePays(r.pays, pays)) {
      return AopEurope.appellationLueDans(nom, pays: pays) ?? GiMonde.appellationLueDans(nom, pays: pays);
    }
    final mots = _mots.allMatches(nom).toList();
    final normes = [for (final m in mots) _norm(m.group(0))];
    final n = _parRegion[r]!;
    final cepages = n.cepages.toSet();
    String? lue;
    for (final cible in n.alias) {
      if (cible.isEmpty || cepages.contains(cible)) continue;
      final morceaux = cible.split(' ');
      for (var i = 0; i + morceaux.length <= normes.length; i++) {
        var pareil = true;
        for (var j = 0; j < morceaux.length && pareil; j++) {
          pareil = normes[i + j] == morceaux[j];
        }
        if (!pareil) continue;
        final texte = nom.substring(mots[i].start, mots[i + morceaux.length - 1].end);
        if (lue == null || texte.length > lue.length) lue = texte;
      }
    }
    return lue ?? AopEurope.appellationLueDans(nom, pays: pays) ?? GiMonde.appellationLueDans(nom, pays: pays);
  }

  /// Le pays d'une appellation ou d'une région nommée, quand le nom ne laisse aucun doute :
  /// « Morgon » est en France, « Ribera del Duero » en Espagne (V2.5 · F6 : le journal de
  /// Flavien n'avait de pays pour aucun vin bu dehors, donc aucun drapeau).
  ///
  /// Mot à mot, et non par morceaux : « Castilla » contient « asti », et `region` en faisait
  /// un vin italien. Sans les cépages qui servent d'alias (un albariño pousse aussi au
  /// Portugal et en Uruguay), ni les mots partagés par plusieurs pays (un crémant peut être
  /// luxembourgeois, la Central Valley est au Chili et en Californie). Nul si deux pays se
  /// disputent le nom.
  static String? paysDe({String? appellation, String? region}) =>
      _memoise(_memoPays, '${_norm(appellation)}|${_norm(region)}', () => _paysDe(appellation, region));

  static String? _paysDe(String? appellation, String? region) {
    for (final texte in [appellation, region]) {
      final mots = ' ${_norm(texte)} ';
      if (mots.trim().isEmpty) continue;
      final trouves = <String>{};
      for (final n in _normees) {
        final cepages = n.cepages.toSet();
        for (final cible in n.alias) {
          if (cible.isEmpty || cepages.contains(cible) || _aliasPartages.contains(cible)) continue;
          if (mots.contains(' $cible ')) {
            trouves.add(n.region.pays);
            break;
          }
        }
      }
      if (trouves.length == 1) return trouves.single;
      if (trouves.length > 1) return null;
    }
    return AopEurope.paysDe(appellation: appellation, region: region) ??
        GiMonde.paysDe(appellation: appellation, region: region);
  }

  static const _aliasPartages = {'cremant', 'vin mousseux', 'central valley'};
  static final _mots = RegExp(r"[\p{L}\p{N}']+", unicode: true);

  /// Deux noms du même pays, en français, en anglais ou en espagnol. Un pays inconnu
  /// ou absent ne contredit rien.
  static bool memePays(String? a, String? b) {
    final x = _norm(a);
    final y = _norm(b);
    if (x.isEmpty || y.isEmpty) return true;
    return (_pays[x] ?? x) == (_pays[y] ?? y);
  }

  static const Map<String, String> _pays = {
    'francia': 'france', 'frankreich': 'france',
    'spain': 'espagne', 'espana': 'espagne',
    'italy': 'italie', 'italia': 'italie',
    'germany': 'allemagne', 'alemania': 'allemagne', 'deutschland': 'allemagne',
    'austria': 'autriche', 'osterreich': 'autriche',
    'england': 'angleterre', 'uk': 'angleterre', 'united kingdom': 'angleterre',
    'royaume uni': 'angleterre', 'inglaterra': 'angleterre', 'reino unido': 'angleterre',
    'greece': 'grece', 'grecia': 'grece',
    'hungary': 'hongrie', 'hungria': 'hongrie',
    'usa': 'etats unis', 'us': 'etats unis', 'united states': 'etats unis',
    'estados unidos': 'etats unis', 'eeuu': 'etats unis',
    'argentina': 'argentine',
    'chile': 'chili',
    'australia': 'australie',
    'new zealand': 'nouvelle zelande', 'nueva zelanda': 'nouvelle zelande',
    'south africa': 'afrique du sud', 'sudafrica': 'afrique du sud',
    // Les pays de la base des vins connus (23/10).
    'switzerland': 'suisse', 'suiza': 'suisse', 'svizzera': 'suisse', 'schweiz': 'suisse',
    'lebanon': 'liban', 'libano': 'liban',
    'georgia': 'georgie',
    'morocco': 'maroc', 'marruecos': 'maroc',
    'uruguay': 'uruguay',
    'canada': 'canada',
    // Pays viticoles supplémentaires & synonymes italiens/anglais/espagnols (20/12).
    'japan': 'japon', 'giappone': 'japon',
    'brazil': 'bresil', 'brasil': 'bresil', 'brasile': 'bresil',
    'mexico': 'mexique', 'messico': 'mexique',
    'china': 'chine', 'cina': 'chine',
    'israele': 'israel',
    'spagna': 'espagne', 'germania': 'allemagne', 'portogallo': 'portugal',
    'ungheria': 'hongrie', 'regno unito': 'angleterre', 'inghilterra': 'angleterre',
    'stati uniti': 'etats unis', 'nuova zelanda': 'nouvelle zelande',
    'cile': 'chili', 'marocco': 'maroc',
    'united states of america': 'etats unis', 'u s a': 'etats unis',
    'scotland': 'angleterre', 'wales': 'angleterre',
    // Pays viticoles UE de l'inventaire AOP européen (Candiago 2022 / eAmbrosia).
    'portugal': 'portugal',
    'romania': 'roumanie', 'rumania': 'roumanie', 'romenia': 'roumanie',
    'bulgaria': 'bulgarie',
    'croatia': 'croatie', 'croacia': 'croatie', 'croazia': 'croatie', 'hrvatska': 'croatie',
    'slovenia': 'slovenie', 'eslovenia': 'slovenie',
    'czechia': 'republique tcheque', 'czech republic': 'republique tcheque', 'tchequie': 'republique tcheque',
    'slovakia': 'slovaquie', 'eslovaquia': 'slovaquie', 'slovacchia': 'slovaquie',
    'belgium': 'belgique', 'belgica': 'belgique', 'belgio': 'belgique',
    'netherlands': 'pays bas', 'hollande': 'pays bas', 'paises bajos': 'pays bas', 'paesi bassi': 'pays bas',
    'cyprus': 'chypre', 'chipre': 'chypre', 'cipro': 'chypre',
    'malta': 'malte',
    'denmark': 'danemark', 'dinamarca': 'danemark', 'danimarca': 'danemark',
    'luxembourg': 'luxembourg', 'luxemburgo': 'luxembourg', 'lussemburgo': 'luxembourg',
  };

  /// La référence nommée qui correspond à ce vin, s'il y en a une.
  ///
  /// C'est le niveau qui règle les cas où un domaine s'écarte de sa catégorie :
  /// « Bandol rosé » donne quatorze ans, Terrebrune en tient vingt.
  ///
  /// [pays], s'il est connu, écarte les homonymes d'ailleurs : « Grange » est à Penfolds en Australie,
  /// pas à la Grange des Pères.
  ///
  /// 04/12 : la référence doit aussi venir d'où vient le vin. Une appellation connue qui la range dans une
  /// autre région l'écarte (« Petrus Desbois », Saint-Georges-Saint-Émilion, n'est pas Pétrus) ; une région
  /// d'un autre pays aussi (« Domaine de Grange Neuve », Bergerac, n'est pas le Grange de Penfolds). Les
  /// mots d'un autre vin de la maison ([ReferenceVin.exclus]) l'écartent aussi.
  static ReferenceVin? reference({
    String? nom,
    String? producteur,
    String? pays,
    String? region,
    String? appellation,
    String? cuvee,
  }) {
    // Le NOM du vin est cherché en premier, et il l'emporte sur le producteur.
    //
    // La spécificité n'est pas la longueur du libellé : « Domaine de La Tour du Bon »
    // fait vingt-cinq caractères et « En Sol » six, mais c'est la cuvée qui décrit le
    // vin. Cette cuvée est élevée en amphores quand le domaine élève en foudre — la
    // faire perdre au profit du nom de domaine donnait une réponse fausse.
    final p = _norm(pays);
    final n = _norm(nom);
    final cNorm = _norm(cuvee);
    final pNorm = _norm(producteur);
    final nEtC = _enMots(_norm('${nom ?? ''} ${cuvee ?? ''}'));
    final pMots = _enMots(pNorm);
    final toutNorm = _norm('${producteur ?? ''} ${nom ?? ''} ${cuvee ?? ''}');
    final tout = _enMots(toutNorm);
    final parAppellation = (appellation ?? '').trim().isEmpty ? null : WineWorld.region(appellation: appellation, pays: pays, parCepage: false);
    final parRegion = WineWorld.region(appellation: appellation, region: region, pays: pays, parCepage: false);
    bool prodMentionne(ReferenceVin ref) {
      if (pNorm.isEmpty) return false;
      for (final cle in [ref.nom, ...ref.alias]) {
        final c = _norm(cle);
        if (c.isNotEmpty && _contient(pMots, _enMots(c))) return true;
      }
      return false;
    }

    bool coherente(ReferenceVin? ref) {
      if (ref == null) return false;
      for (final e in ref.exclus) {
        final eMots = _enMots(_norm(e));
        if (_contient(nEtC, eMots)) return false;
        if (prodMentionne(ref) && _contient(pMots, eMots)) return false;
      }
      if (ref.requisDomaine.isNotEmpty &&
          !ref.requisDomaine.any((req) => _contient(tout, _enMots(_norm(req))))) {
        return false;
      }
      final sienne = _regionDeLaReference[ref];
      if (sienne == null) return true;
      if (parAppellation != null && parAppellation != sienne && !_memeFamille(parAppellation, sienne)) return false;
      if (parRegion != null && !memePays(parRegion.pays, sienne.pays)) return false;
      return true;
    }

    // 1. Le NOM du vin (et la CUVÉE dédiée) priment sur le producteur :
    //    - Si `nom` ou `cuvee` porte une cuvée/parcellaire calibrée, elle affine ou remplace un domaine générique.
    //    - Si `nom` trouve déjà une référence cohérente (sans cuvée explicite), `producteur` ne peut jamais
    //      dégrader cette réponse (invariant de monotonie).
    final parLeNom = _chercherDans(n, p, toutMots: tout);
    final parLaCuvee = cNorm.isEmpty ? null : _chercherDans(cNorm, p, toutMots: tout);
    final nomEtCuvee = cNorm.isEmpty ? null : _chercherDans(_norm('${nom ?? ''} ${cuvee ?? ''}'), p, toutMots: tout);

    if (parLeNom != null && parLeNom.estCuvee && coherente(parLeNom)) return parLeNom;
    if (parLaCuvee != null && parLaCuvee.estCuvee && coherente(parLaCuvee)) return parLaCuvee;
    if (nomEtCuvee != null && nomEtCuvee.estCuvee && coherente(nomEtCuvee)) return nomEtCuvee;

    if (coherente(parLeNom)) return parLeNom;
    if (coherente(parLaCuvee)) return parLaCuvee;
    if (coherente(nomEtCuvee)) return nomEtCuvee;

    // 2. Sinon : texte combiné (en excluant les seconds vins non modélisés), puis producteur.
    final ensemble = _chercherDans(toutNorm, p, toutMots: tout);
    if (ensemble != null && ensemble.estCuvee && coherente(ensemble)) return ensemble;
    // Le second vin d'un cru nommé (« Carillon de l'Angélus », Château Angélus) n'est pas le cru.
    if (_estUnSecondVin(n) || _estUnSecondVin(cNorm)) return null;
    if (coherente(ensemble)) return ensemble;
    final parLeDomaine = _chercherDans(_norm(producteur), p, toutMots: tout);
    return coherente(parLeDomaine) ? parLeDomaine : null;
  }

  /// La région de chaque référence.
  static final Map<ReferenceVin, RegionVin> _regionDeLaReference = {
    for (final r in regions)
      for (final ref in r.references) ref: r,
  };

  /// La région d'une référence de la base.
  static RegionVin? regionDe(ReferenceVin ref) => _regionDeLaReference[ref];

  /// Deux régions qui se partagent les mêmes domaines sans contresens de garde : le Rhône nord et ses
  /// villages, Tavel et le Rhône sud. Bordeaux n'en fait pas partie — Pomerol et ses satellites, Pauillac
  /// et le Bordeaux générique n'ont pas la même garde.
  static bool _memeFamille(RegionVin a, RegionVin b) {
    const familles = [
      {'fr_chablis_grand_cru', 'fr_chablis'},
      {'fr_alsace_grand_cru', 'fr_alsace'},
      {'fr_rhone_nord_village', 'fr_rhone_nord'},
      {'fr_chateauneuf', 'fr_gigondas', 'fr_crus_rhone_sud', 'fr_rhone_villages', 'fr_tavel'},
      {'fr_bandol', 'fr_provence', 'fr_igp'},
      {'fr_languedoc', 'fr_roussillon', 'fr_igp'},
      {'it_barolo', 'it_barbaresco', 'it_langhe_nebbiolo', 'it_piemonte_autres'},
      {'it_rosso_montalcino', 'it_brunello'},
      {'it_chianti_classico', 'it_chianti', 'it_bolgheri'},
      {'it_amarone', 'it_veneto'},
      {'es_priorat', 'es_montsant'},
      {'pt_vintage_port', 'pt_porto', 'pt_douro'},
      {'au_barossa', 'au_coonawarra', 'au_margaret_victoria', 'au_generique'},
    ];
    return familles.any((f) => f.contains(a.id) && f.contains(b.id));
  }

  static ReferenceVin? _chercherDans(String texte, String pays, {String? toutMots}) {
    if (texte.isEmpty) return null;
    final contexte = toutMots ?? _enMots(texte);
    return _memoise(_memoReference, '$texte|$pays|$contexte', () => _chercher(texte, pays, contexte));
  }

  static bool _aUnProfil(ReferenceVin r) =>
      r.longevite != null || r.longevitesParCouleur != null || r.elevage != null;

  static ReferenceVin? _chercher(String texte, String pays, String toutMots) {
    ReferenceVin? meilleure;
    var meilleureLongueur = 0;
    var meilleurePriorite = -1;
    final mots = _enMots(texte);
    final connu = _paysConnus.contains(_pays[pays] ?? pays) ? (_pays[pays] ?? pays) : '';
    for (final n in _normees) {
      if (connu.isNotEmpty && (_pays[n.pays] ?? n.pays) != connu) continue;
      for (final (c, ref) in n.cles) {
        // Des mots entiers, quelle que soit la longueur du libellé : « ott » dans « Domaines Ott »
        // oui, dans « Lotte » non ; « grange » dans « Lagrange » non plus.
        final ou = mots.indexOf(c);
        if (ou < 0 || c.length <= 2) continue;
        // Contrôle d'appartenance au domaine pour les noms de lieux-dits partagés.
        if (ref.requisDomaine.isNotEmpty &&
            !ref.requisDomaine.any((req) => _contient(toutMots, _enMots(_norm(req))))) {
          continue;
        }
        // Un cru bordelais suivi d'un autre nom n'est pas le cru : « Petrus Desbois », « Mouton Cadet »
        // (04/12) ; précédé d'autre chose non plus (« Carruades de Lafite »).
        if (_bordeaux.contains(n.region.id) &&
            (_autreCruDuNom(mots.substring(0, ou)) || _autreCruDuNom(mots.substring(ou + c.length)))) {
          continue;
        }
        // Priorité stricte :
        //  2 = cuvée/parcellaire calibré (« Saint-Ferréol », « La Migoua », « En Sol »)
        //  1 = domaine calibré (« Domaine de La Tour du Bon », « Domaine Tempier »)
        //  0 = simple reconnaissance nominale ; à niveau égal, le libellé le plus long.
        final calibree = _aUnProfil(ref);
        final priorite = calibree ? (ref.estCuvee ? 2 : 1) : 0;
        final mieux = priorite > meilleurePriorite ||
            (priorite == meilleurePriorite && c.length > meilleureLongueur);
        if (mieux) {
          meilleureLongueur = c.length;
          meilleurePriorite = priorite;
          meilleure = ref;
        }
      }
    }
    return meilleure;
  }

  /// Là où un nom de cru se prête à d'autres vins : « Carruades de Lafite », « Petit Mouton », « Y
  /// d'Yquem », « Larrivet Haut-Brion ». Ce qui précède le nom ne doit être qu'un titre ou une commune.
  static const _bordeaux = {
    'fr_medoc_crus', 'fr_moulis_listrac', 'fr_medoc_haut', 'fr_satellites_libournais', 'fr_saint_emilion', 'fr_pomerol',
    'fr_pessac', 'fr_graves', 'fr_bordeaux_generique', 'fr_sauternes', 'fr_liquoreux_voisins',
  };
  static const _titres = {
    'chateau', 'ch', 'cht', 'domaine', 'grand', 'grands', 'vin', 'vins', 'cru', 'crus', 'classe', 'premier', '1er', 'second', 'superieur',
    'de', 'du', 'des', 'd', 'l', 'le', 'la', 'les', 'a', 'b', 'bordeaux', 'medoc', 'haut', 'pauillac', 'margaux', 'saint', 'st', 'julien',
    'estephe', 'emilion', 'pomerol', 'pessac', 'leognan', 'graves', 'sauternes', 'barsac', 'aoc', 'aop', 'appellation', 'rouge', 'blanc',
    'controlee', 'protegee', 'red', 'white', 'wine', 'vintage', 'millesime', 'classes', 'en', 'mis', 'bouteille', 'au',
    // Les rangs du classement de 1855 (05/12) : « Château Lynch-Bages 5e cru classé » reste Lynch-Bages.
    '2e', '2eme', '3e', '3eme', '4e', '4eme', '5e', '5eme', 'deuxieme', 'troisieme', 'quatrieme', 'cinquieme', 'gcc', 'cc',
  };

  static bool _autreCruDuNom(String avant) => avant.split(' ').any((m) => m.isNotEmpty && !_titres.contains(m) && int.tryParse(m) == null);

  /// Le nom désigne un second vin (soit le nom d'un cru bordelais précédé d'autre chose, soit un nom
  /// propre de second vin qui ne reprend pas celui du grand vin : « Le Petit Cheval » chez Cheval Blanc,
  /// « Pavillon Rouge », « Carruades », « Les Forts de Latour », 13/12).
  static const _marqueursSecondVin = [
    'le petit ', 'petit cheval', 'petit mouton', 'petit lion', 'pavillon rouge', 'pavillon blanc',
    'forts de latour', 'carruades', 'clarence de', 'chapelle d', 'bahans', 'carillon',
    'pagodes de', 'dame de montrose', 'sarget de', 'fiefs de lagrange', 'tourelles de longueville',
    'croix de beaucaillou', 'blason d issan', 'alter ego', 'segla', 'connetable',
    'marquis de calon', 'la parde de', 'benjamin de', 'echo de', 'aile d argent', 'y d yquem',
    'amiral de beychevelle', 'lacoste borie', 'moulin de duhart', 'pastourelle de clerc',
    'duluc de branaire', 'brio de cantenac', 'sirene de giscours', 'baron de brane',
    'dame de gaffeliere', 'croix canon', 'virginie de valandraud', 'dragon de quintus',
    'guidalberto', 'le difese', 'le serre nuove', 'le volte', 'flor de pingus',
  ];

  static bool _estUnSecondVin(String nom) {
    if (nom.isEmpty) return false;
    final mots = _enMots(nom);
    for (final m in _marqueursSecondVin) {
      if (mots.contains(' $m')) return true;
    }
    for (final n in _normees) {
      if (!_bordeaux.contains(n.region.id)) continue;
      for (final (c, _) in n.cles) {
        final ou = mots.indexOf(c);
        if (ou >= 0 && c.length > 2 && _autreCruDuNom(mots.substring(0, ou))) return true;
      }
    }
    return false;
  }

  /// L'élevage de ce vin : celui du domaine s'il est connu, sinon celui de sa région.
  ///
  /// Beaucoup d'appellations IMPOSENT une durée minimale — Barolo dix-huit mois sous
  /// bois, Brunello vingt-quatre, Rioja Crianza douze. Là où l'enrichissement ne dit
  /// rien, le cahier des charges, lui, est connu : c'est une source déterministe et
  /// gratuite, et `Elevage.impose` distingue le fait de l'estimation.
  static Elevage? elevage({
    String? pays,
    String? region,
    String? appellation,
    String? nom,
    String? producteur,
    String? type,
    String? cuvee,
    List<String> cepages = const [],
  }) {
    // La même référence que la longévité (05/12) : cohérente avec la région et l'appellation, sans cuvée exclue.
    final duDomaine =
        reference(nom: nom, producteur: producteur, pays: pays, region: region, appellation: appellation, cuvee: cuvee)?.elevage;
    if (duDomaine != null) return duDomaine;

    final r = WineWorld.region(
      pays: pays, region: region, appellation: appellation, cepages: cepages, parCepage: false);
    return r?.elevagePour(_couleur(type));
  }

  static String _couleur(String? type) {
    final t = _norm(type);
    if (t.contains('fortifi') || t.contains('mute')) return 'fortified';
    if (t.contains('moelleux') ||
        t.contains('liquoreux') ||
        t.contains('sweet') ||
        t.contains('dessert')) {
      return 'sweet';
    }
    if (t.contains('bulle') || t.contains('sparkl') || t.contains('effervesc')) {
      return 'sparkling';
    }
    if (t.contains('orange')) return 'orange';
    if (t.contains('ros')) return 'rose';
    if (t.contains('blanc') || t.contains('white')) return 'white';
    return 'red';
  }

  /// Combien de régions et de références, par pays. Sert au test de couverture.
  static Map<String, ({int regions, int references})> couverture() {
    final m = <String, ({int regions, int references})>{};
    for (final r in regions) {
      final actuel = m[r.pays] ?? (regions: 0, references: 0);
      m[r.pays] = (
        regions: actuel.regions + 1,
        references: actuel.references + r.references.length,
      );
    }
    return m;
  }
}

/// Une région de la base et ses noms déjà normalisés.
class _RegionNormee {
  final RegionVin region;
  final List<String> alias;

  /// Les mêmes, entourés d'espaces et sans apostrophes : pour les chercher en mots entiers.
  final List<String> aliasEnMots;
  final List<String> cepages;
  final String pays;

  /// Les noms et alias de ses références, normalisés et non vides, dans l'ordre de la base.
  final List<(String, ReferenceVin)> cles;

  const _RegionNormee(this.region,
      {required this.alias, required this.aliasEnMots, required this.cepages, required this.pays, required this.cles});
}
