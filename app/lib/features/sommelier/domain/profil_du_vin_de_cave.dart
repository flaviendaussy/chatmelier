import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../../shared/utils/sans_accents.dart';
import '../../auth/domain/wine_taste_radar.dart';
import '../../cellar/domain/vins_connus/vins_connus.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_world/wine_world.dart';
import '../../journal/domain/questionnaire_de_degustation.dart';

/// Le profil sur huit axes (0–10) d'un vin de cave, estimé d'après sa fiche (V2.3 · J8).
///
/// L'accord multi-palais à la maison ne connaissait d'un vin que sa couleur, sa région
/// et deux ou trois cépages : trois Bourgognes recevaient le même profil, donc le même
/// score — les ex æquo à 72 % du 29/09. La fiche en dit davantage : les cépages (ceux de
/// l'appellation quand elle n'en dit rien), l'élevage, le degré, l'âge du vin et les mots
/// de sa note de dégustation. Chaque signal déplace le profil de la couleur ; aucun ne
/// l'invente quand la fiche se tait.
class ProfilDuVinDeCave {
  static WineTasteRadarMetrics estimer(Wine wine, {int? annee}) {
    final couleur = couleurDuQuestionnaire(wine.type);
    final p = _Axes.pourLaCouleur(couleur);
    // L'appellation de la fiche, sinon celle que porte le nom dans son propre pays
    // (« Chambolle-Musigny », région « Bourgogne ») : sans elle, un premier cru de la
    // Côte de Nuits passait pour un bourgogne régional élevé en cuve.
    final appellation = wine.appellation ??
        (WineWorld.appellationDansLeNom(wine.name, pays: wine.country) ? wine.name : null);

    // 1. Les cépages : ceux de la fiche, sinon ceux de l'appellation — de la couleur du
    // vin seulement : la Côte de Beaune plante pinot noir et chardonnay, un Meursault
    // n'est pas fait de pinot.
    final deLaCouleur = switch (couleur) {
      'red' || 'rose' => const [_rouges],
      // Un vin orange est un blanc qui a macéré : mêmes cépages.
      'white' || 'dessert' || 'orange' => const [_blancs],
      _ => const <Map<String, Map<String, double>>>[],
    };
    // Le cépage écrit dans le nom passe avant ceux de la région : « Ungrafted Cinsault » de
    // la Maipo n'est pas un cabernet, ni « Finca Notables Tannat » un malbec de Salta. Le
    // 22/10, un vin bu dehors arrivait sans cépages, et le Cinsault était lu tannique à
    // 0,83 et boisé à 0,67.
    final nomNormalise = ' ${_norm('${wine.name} ${wine.cuveeParcel ?? ''}')} ';
    final dansLeNom = [
      for (final t in deLaCouleur)
        for (final c in t.keys)
          if (!_lieuxPlutotQueCepages.contains(c) && nomNormalise.contains(' $c ')) c,
    ];
    final deLaFiche = [for (final g in wine.grapes) _norm(g.name)].where((c) => c.isNotEmpty).toList();
    // La base des vins connus (23/10) : la cuvée d'abord quand elle fixe ses cépages
    // (Château Margaux, Gran Reserva 904, Koonunga Hill), puis le cépage du nom, puis
    // l'encépagement de l'appellation pour la couleur du vin, et la région en dernier.
    // Ses listes vont du dominant au moindre.
    final connu = deLaFiche.isNotEmpty
        ? null
        : VinsConnus.trouver(
            nom: wine.name,
            producteur: wine.producer,
            cuvee: wine.cuveeParcel,
            appellation: wine.appellation,
            region: wine.region,
            pays: wine.country,
            type: wine.type,
          );
    final deLaCuvee = connu != null && connu.cepagesDeLaCuvee ? [for (final c in connu.cepages) _norm(c)] : const <String>[];
    final deLaBase = deLaFiche.isNotEmpty || deLaCuvee.isNotEmpty || dansLeNom.isNotEmpty
        ? const <String>[]
        : [
            for (final c in connu?.cepages ??
                VinsConnus.cepagesPour(
                    nom: wine.name, appellation: wine.appellation, region: wine.region, pays: wine.country, type: wine.type))
              _norm(c),
          ];
    final cepages = deLaFiche.isNotEmpty
        ? deLaFiche
        : deLaCuvee.isNotEmpty
            ? deLaCuvee
            : dansLeNom.isNotEmpty
                ? dansLeNom
                : deLaBase.isNotEmpty
                    ? deLaBase
                    : (WineWorld.region(pays: wine.country, region: wine.region, appellation: appellation)?.cepages ??
                            const <String>[])
                        .map(_norm)
                        .toList();
    // Les cépages se lisent d'abord dans la table de la couleur : le grenache blanc d'un
    // Châteauneuf blanc n'est pas le grenache d'un rouge, ni le pinot noir d'un blanc de noirs
    // celui d'un bourgogne rouge.
    final tables = deLaFiche.isNotEmpty || deLaCuvee.isNotEmpty
        ? (couleur == 'red' || couleur == 'rose' ? const [_rouges, _blancs] : const [_blancs, _rouges])
        : deLaCouleur;
    final connus = <Map<String, double>>[];
    final parts = <double?>[];
    for (final (i, c) in cepages.indexed) {
      final delta = duCepage(c, tables);
      if (delta == null) continue;
      connus.add(delta);
      parts.add(deLaFiche.isNotEmpty ? wine.grapes.where((g) => _norm(g.name).isNotEmpty).elementAtOrNull(i)?.pct : null);
    }
    if (connus.isNotEmpty) {
      // Les proportions de la fiche, quand elle les donne : un cabernet à 85 % pèse plus que son
      // petit verdot à 3 %. Sans elles, un assemblage pèse chaque cépage à parts égales : on ne
      // prétend pas savoir lequel domine. Les listes de la base, elles, vont du dominant
      // au moindre : le premier pèse le plus (1, 1/2, 1/3…).
      final ordonnes = deLaFiche.isEmpty && (deLaCuvee.isNotEmpty || deLaBase.isNotEmpty);
      final dites = [for (final x in parts) if (x != null && x > 0) x];
      final tues = parts.length - dites.length;
      // Les cépages sans proportion se partagent ce qui reste, et jamais plus que le moindre de ceux
      // qui en ont une.
      final reste = dites.isEmpty || tues == 0
          ? 0.0
          : _min((100 - dites.fold(0.0, (s, x) => s + x)).clamp(0.0, 100.0) / tues, dites.reduce(_min));
      final rangs = [
        for (var i = 0; i < connus.length; i++)
          if (dites.isEmpty) (ordonnes ? 1 / (i + 1) : 1.0) else (parts[i] != null && parts[i]! > 0 ? parts[i]! : reste),
      ];
      final total = rangs.fold(0.0, (s, r) => s + r);
      if (total > 0) {
        for (var i = 0; i < connus.length; i++) {
          p.ajouter(connus[i], rangs[i] / total);
        }
      }
    }

    // 2. Le lieu, quand il dit plus que le cépage : un chardonnay de Chablis n'est pas
    // un chardonnay de Meursault.
    //
    // L'appellation d'abord ; le nom seulement quand elle manque : le « Domaine de l'Hermitage » est à
    // Bandol. Par mots entiers, et le lieu le plus précis : Crozes-Hermitage n'est pas l'Hermitage.
    // Un lieu ne parle que de ses couleurs : un Bandol rosé n'a pas de tanins.
    final lieu = ' ${_norm('${appellation ?? wine.name} ${wine.subRegion ?? ''} ${wine.region}')}';
    final lieuxDits = [
      for (final l in _parLieu)
        if (lieu.contains(' ${l.nom}')) l,
    ];
    for (final l in lieuxDits) {
      final plusPrecis = lieuxDits.any((x) => x.nom.length > l.nom.length && x.nom.contains(l.nom));
      if (!plusPrecis && l.couleurs.contains(couleur)) p.ajouter(l.delta, 1);
    }

    // 3. L'élevage : celui de la fiche, sinon celui de l'appellation (contenant et durée).
    final duReferentiel = WineWorld.elevage(
      pays: wine.country,
      region: wine.region,
      appellation: appellation,
      nom: wine.name,
      producteur: wine.producer,
      type: wine.type,
      cepages: cepages,
    );
    final deLaFicheContenant = _contenantDeLaFiche(wine);
    final contenant = deLaFicheContenant ?? duReferentiel?.contenant;
    final mois = wine.elevageMois ?? (deLaFicheContenant == null ? duReferentiel?.mois : null);
    p.oak = _ajusterBoiseElevage(wine, contenant: contenant, mois: mois, oakActuel: p.oak);
    // Ce que l'étiquette dit de l'élevage, quand la fiche n'en dit rien (28/10).
    if (deLaFicheContenant == null) {
      switch (mentionDElevage(wine)) {
        case (final min?, _):
          p.oak = _max(p.oak, min);
        case (_, final max?):
          p.oak = _min(p.oak, max);
        default:
      }
    }

    // 4. Le degré : la chaleur et l'ampleur.
    final degre = wine.alcoholPct;
    if (degre != null) {
      if (degre >= 14.5) {
        p.body += 1.0;
        p.ripeFruit += 0.5;
      } else if (degre >= 13.5) {
        p.body += 0.4;
      } else if (degre <= 12.0) {
        p.body -= 0.7;
        p.acidity += 0.3;
      }
    }

    // 5. L'âge : les tanins se fondent, le fruit cède la place aux notes d'évolution.
    final millesime = wine.vintage;
    if (millesime != null) {
      final age = (annee ?? DateTime.now().year) - millesime;
      if (couleur == 'red') {
        // Les tanins se fondent lentement : un Cornas de sept ans reste ferme.
        if (age >= 15) {
          p.tannin -= 1.5;
          p.freshFruit -= 1.0;
          p.ripeFruit -= 0.5;
          p.spice += 1.0;
        } else if (age >= 10) {
          p.tannin -= 0.8;
          p.freshFruit -= 0.5;
          p.spice += 0.5;
        } else if (age >= 6) {
          p.tannin -= 0.3;
        } else if (age <= 3) {
          p.tannin += 0.5;
        }
      } else if (couleur == 'white' && age >= 8) {
        p.body += 0.5;
        p.freshFruit -= 1.0;
        p.spice += 0.5;
      }
    }

    // 6. La note de dégustation de la fiche : ce qu'elle dit du vin, en français ou en
    // anglais. Un mot ne déplace un axe qu'une fois.
    final note = _norm(wine.tastingNotes ?? '');
    if (note.isNotEmpty) {
      for (final m in _parMot) {
        if (m.mots.any(note.contains)) p.ajouter(m.delta, 1);
      }
    }

    return p.borne();
  }

  /// Le boisé que dit l'étiquette, (au moins, au plus) sur 10 :
  ///   · les mentions espagnoles sont des durées minimales sous bois (Rioja : Crianza et
  ///     Reserva un an, Gran Reserva deux) — un Gran Reserva se lisait boisé à 6, comme un
  ///     Bordeaux ordinaire ;
  ///   · une Riserva italienne, une Garrafeira portugaise vieillissent longtemps, le plus
  ///     souvent sous bois ;
  ///   · « élevé en fût », « barrique », « oak aged », dans toutes les langues ;
  ///   · « non boisé », « unoaked », « cuve inox » : le contraire.
  static (double?, double?) mentionDElevage(Wine wine) {
    final nom = ' ${_norm('${wine.name} ${wine.cuveeParcel ?? ''} ${wine.classification ?? ''}')} ';
    final pays = _norm(wine.country);
    bool dit(List<String> mots) => mots.any((m) => nom.contains(' $m '));
    if (dit(['non boise', 'sans bois', 'unoaked', 'no oak', 'cuve inox', 'inox', 'sin barrica'])) return (null, 1.5);
    if (pays.contains('espagne') || pays.contains('spain') || pays.contains('espana')) {
      if (dit(['gran reserva'])) return (7.5, null);
      if (dit(['reserva', 'crianza'])) return (6.25, null);
    }
    if (dit(['eleve en fut', 'eleve en futs', 'elevee en fut', 'elevee en futs', 'fut de chene', 'futs de chene', 'barrique',
        'barriques', 'oak aged', 'barrel aged', 'aged in oak', 'barrel fermented', 'fermente en fut', 'barricato'])) {
      return (6.5, null);
    }
    if ((pays.contains('italie') || pays.contains('italy') || pays.contains('italia')) && dit(['riserva'])) return (5.5, null);
    if (pays.contains('portugal') && dit(['garrafeira'])) return (6.0, null);
    return (null, null);
  }

  /// L'élevage de ce vin est-il connu — par sa fiche, le cahier des charges de son
  /// appellation ou ce que dit l'étiquette ? Sinon, le questionnaire demande son bois.
  static bool elevageConnu(Wine wine) {
    // Un rosé, une bulle ne voient presque jamais de bois : rien à demander.
    final couleur = _norm(wine.type);
    if (couleur.contains('ros') || couleur.contains('sparkl') || couleur.contains('effervesc') || couleur.contains('bulle')) {
      return true;
    }
    if (_contenantDeLaFiche(wine) != null || wine.elevageMois != null) return true;
    if (mentionDElevage(wine) != (null, null)) return true;
    final cepages = [for (final g in wine.grapes) g.name];
    return WineWorld.elevage(
          pays: wine.country,
          region: wine.region,
          appellation: wine.appellation ??
              (WineWorld.appellationDansLeNom(wine.name, pays: wine.country) ? wine.name : null),
          nom: wine.name,
          producteur: wine.producer,
          type: wine.type,
          cepages: cepages,
        ) !=
        null;
  }

  /// Ce que la fiche dit de l'élevage, dans l'ordre où il faut le lire.
  static final List<(RegExp, ContenantElevage)> _contenants = [
    // Le contraire d'abord : « unoaked », « no oak », « non élevé en fût » contiennent le mot du bois.
    (
      RegExp(r'\bunoaked\b|\bun oaked\b|\bno (new )?oak\b|\bwithout oak\b|\bno barrels?\b|\bnon boisee?s?\b|\bsans (bois|fut|futs|barriques?|chene)\b|'
          r'\b(non|pas|jamais|ni) (eleve|elevee|vieilli|vieillie|passe|passee|de passage|d elevage)s?( en| sous| de)? (fut|futs|bois|barriques?|chene)\b|'
          r'\baucun (elevage|passage|bois|fut)|\bsin (barrica|crianza|madera)\b|\bsenza legno\b'),
      ContenantElevage.inox,
    ),
    (RegExp(r'\bfoudres?\b|\bdemi muids?\b|\bgrands? futs?\b|\bbotti?\b|\bbotte\b'), ContenantElevage.foudre),
    (RegExp(r'\bbarri(que|ca|co|l)|\bfuts?\b|\bchene|\boak|\bbarrel|\broble\b'), ContenantElevage.barrique),
    (RegExp(r'\bamphor|\banfora|\bjarres?\b|\bqvevri\b|\btinaja|\btalha'), ContenantElevage.amphore),
    (RegExp(r'\boeufs?\b|\beggs?\b'), ContenantElevage.oeuf),
    (RegExp(r'\bbeton|\bconcrete\b|\bcemento\b|\bcement\b'), ContenantElevage.beton),
    // « cuve », et non « cuvée ».
    (RegExp(r'\binox\b|\bsteel\b|\bcuves?\b|\bacciaio\b|\bacero\b|\btanks?\b'), ContenantElevage.inox),
    (RegExp(r'\bbouteilles?\b|\bbottles?\b'), ContenantElevage.bouteille),
  ];

  /// Distingue le bois neuf / toasté / vanillé du vieux bois neutre (foudre, demi-muid,
  /// vieilles barriques) : 18 mois en vieux foudres de Bandol ≠ 18 mois en 100 % barriques neuves.
  static final _reBoisNeutre = RegExp(
    r'\b(vieux futs?|vieilles? barriques?|barriques? anciennes?|futs? anciens?|futs? neutres?|'
    r'bois neutre|sans bois neuf|no new oak|neutral (oak|barrels?|wood|foudres?)|old (oak|barrels?|casks?)|'
    r'used (oak|barrels?)|grandi botti|botti|demi muids?|foudres? anciens?|foudres? neutres?|stockinger)\b',
  );
  static final _reBoisNeuf = RegExp(
    r'\b(barriques? neuves?|futs? neufs?|bois neuf|new (french |american |slavonian )?oak|'
    r'new barrels?|chene americain|american oak|toastee?s?|toasted|vanill\w*|fortement boise|heavy oak)\b',
  );
  static final _rePctBoisNeuf = RegExp(r'(\d{1,3})\s*%\s*(de\s+)?(barriques?\s+neuves?|futs?\s+neufs?|bois\s+neuf|new\s+(french\s+|american\s+)?oak|neuf)');

  static double _ajusterBoiseElevage(
    Wine wine, {
    required ContenantElevage? contenant,
    required int? mois,
    required double oakActuel,
  }) {
    final texte = ' ${_norm('${wine.elevageType ?? ''} ${wine.barrelAging ?? ''} ${wine.vinificationMethod ?? ''}')} ';
    final estNeutre = _reBoisNeutre.hasMatch(texte);
    final estNeuf = _reBoisNeuf.hasMatch(texte);
    final mPct = _rePctBoisNeuf.firstMatch(texte);
    final pctNeuf = mPct != null ? (int.tryParse(mPct.group(1) ?? '')?.clamp(0, 100)) : null;

    if (contenant == ContenantElevage.barrique) {
      if (estNeutre && !estNeuf && (pctNeuf == null || pctNeuf <= 15)) {
        // Vieilles barriques / demi-muids neutres : patine oxydative fine, pas d'empreinte vanillée.
        return _min(_max(oakActuel, 2.8), 3.8);
      }
      final base = 5.0 + ((mois ?? 12).clamp(0, 24) / 24.0) * 2.5;
      if (pctNeuf != null) {
        // Modulation continue selon la part de bois neuf : 0 % -> ~3.3, 50 % -> ~6.3, 100 % -> ~8.6.
        final cible = (3.2 + (pctNeuf / 100.0) * 5.4).clamp(2.8, 8.8);
        return _max(oakActuel, cible);
      }
      if (estNeuf) {
        return _max(oakActuel, (base + 1.3).clamp(7.0, 8.8));
      }
      return _max(oakActuel, base);
    }
    if (contenant == ContenantElevage.foudre) {
      return _min(_max(oakActuel, estNeutre ? 2.8 : 3.4), 4.0);
    }
    if (contenant != null && contenant != ContenantElevage.bouteille) {
      return _min(oakActuel, 1.0);
    }
    if (estNeuf) return _max(oakActuel, 7.4);
    if (estNeutre) return _min(_max(oakActuel, 2.8), 3.8);
    return oakActuel;
  }

  static ContenantElevage? _contenantDeLaFiche(Wine wine) {
    final t = ' ${_norm('${wine.elevageType ?? ''} ${wine.barrelAging ?? ''}')} ';
    if (t.trim().isEmpty) return null;
    for (final (motif, contenant) in _contenants) {
      if (motif.hasMatch(t)) return contenant;
    }
    return null;
  }

  static final _ponctuation = RegExp(r"[-'.’]+");
  static final _blancsDeSuite = RegExp(r'\s+');
  static String _norm(String s) => sansAccents(s).replaceAll(_ponctuation, ' ').replaceAll(_blancsDeSuite, ' ').trim();

  /// Ce que change un cépage : le nom le plus long qui s'y lit, par mots (« grenache blanc » avant
  /// « grenache », « cabernet sauvignon » avant « sauvignon »). À longueur égale, la première table.
  @visibleForTesting
  static Map<String, double>? duCepage(String cepage, List<Map<String, Map<String, double>>> tables) =>
      _lireLeCepage(cepage, tables)?.$2;

  static (Map<String, Map<String, double>>, Map<String, double>)? _lireLeCepage(
      String cepage, List<Map<String, Map<String, double>>> tables) {
    final c = ' ${_norm(cepage)} ';
    String? trouve;
    (Map<String, Map<String, double>>, Map<String, double>)? lu;
    for (final table in tables) {
      for (final e in table.entries) {
        if (trouve != null && e.key.length <= trouve.length) continue;
        // Un début de mot suffit (« macab » lit macabeu et macabeo), sauf pour un nom très court.
        if (c.contains(e.key.length <= 3 ? ' ${e.key} ' : ' ${e.key}')) {
          trouve = e.key;
          lu = (table, e.value);
        }
      }
    }
    return lu;
  }

  @visibleForTesting
  static List<Map<String, Map<String, double>>> get tablesDesCepages => const [_rouges, _blancs];

  /// Un cépage blanc ? D'après la table où son nom se lit ; nul quand aucune ne le connaît.
  static bool? cepageBlanc(String cepage) => switch (_lireLeCepage(cepage, tablesDesCepages)) {
        null => null,
        (final table, _) => identical(table, _blancs),
      };

  /// Des cépages qui sont aussi des lieux : dans un nom, « Vino Nobile di Montepulciano »
  /// est un sangiovese, et « país » se lit sur bien des étiquettes qui n'en contiennent pas.
  /// De même « Côtes de Duras », Jaén, un « Moulin du Meunier », un vin « prieto ».
  static const _lieuxPlutotQueCepages = {'montepulciano', 'pais', 'duras', 'jaen', 'meunier', 'prieto', 'greco', 'ruche', 'cesar', 'vidal', 'petit rouge'};
  static double _max(double a, double b) => a > b ? a : b;
  static double _min(double a, double b) => a < b ? a : b;

  /// Ce qu'un cépage change au profil de sa couleur : la clé la plus longue qui se lit dans le nom
  /// normalisé du cépage ([duCepage]). Un essai tient la liste complète : chaque cépage de la base
  /// des vins connus (`Cep`) y a sa ligne.
  static const Map<String, Map<String, double>> _rouges = {
    'syrah': {'spice': 4.0, 'body': 1.0, 'tannin': 1.0, 'ripeFruit': 0.5},
    'shiraz': {'spice': 3.5, 'body': 1.5, 'tannin': 1.0, 'ripeFruit': 1.0},
    'grenache': {'ripeFruit': 1.5, 'body': 1.0, 'spice': 1.5, 'tannin': -0.5, 'acidity': -0.5},
    'garnacha': {'ripeFruit': 1.5, 'body': 1.0, 'spice': 1.5, 'tannin': -0.5, 'acidity': -0.5},
    'mourvedre': {'tannin': 1.5, 'body': 1.0, 'spice': 2.0, 'ripeFruit': 0.5},
    'monastrell': {'tannin': 1.5, 'body': 1.0, 'spice': 2.0, 'ripeFruit': 0.5},
    'pinot noir': {'tannin': -1.5, 'freshFruit': 2.5, 'acidity': 1.3, 'minerality': 1.5, 'body': -1.0},
    'gamay': {'tannin': -2.5, 'freshFruit': 3.0, 'body': -2.0, 'acidity': 1.0},
    'cabernet sauvignon': {'tannin': 1.8, 'body': 1.3, 'ripeFruit': 0.5},
    'merlot': {'tannin': 0.3, 'ripeFruit': 1.5, 'body': 0.8, 'acidity': -0.5},
    'cabernet franc': {'freshFruit': 1.5, 'tannin': 0.5, 'spice': 0.5, 'body': -0.5},
    'nebbiolo': {'tannin': 2.5, 'acidity': 2.0, 'body': 0.5, 'freshFruit': 0.5},
    'sangiovese': {'acidity': 1.5, 'tannin': 1.0, 'freshFruit': 1.0},
    'tempranillo': {'tannin': 0.8, 'body': 0.5, 'ripeFruit': 0.5, 'spice': 0.5},
    'malbec': {'ripeFruit': 2.0, 'body': 1.5, 'tannin': 1.0},
    'cot': {'ripeFruit': 1.5, 'body': 1.5, 'tannin': 1.5},
    'tannat': {'tannin': 3.0, 'body': 1.5},
    'carignan': {'tannin': 1.0, 'spice': 1.0, 'acidity': 0.5},
    'cinsault': {'tannin': -1.5, 'freshFruit': 1.5, 'body': -1.0},
    'zinfandel': {'ripeFruit': 2.5, 'body': 1.5, 'spice': 1.0},
    'primitivo': {'ripeFruit': 2.5, 'body': 1.5, 'spice': 1.0},
    // Les cépages que la base des vins connus apporte (23/10).
    'tinta roriz': {'tannin': 0.8, 'body': 0.5, 'ripeFruit': 0.5, 'spice': 0.5},
    'aragonez': {'tannin': 0.8, 'body': 0.5, 'ripeFruit': 0.5, 'spice': 0.5},
    'tinta de toro': {'tannin': 1.5, 'body': 1.5, 'ripeFruit': 1.0},
    'touriga': {'tannin': 1.5, 'body': 1.5, 'ripeFruit': 1.0, 'spice': 0.5},
    'aglianico': {'tannin': 2.5, 'acidity': 1.5, 'body': 1.0},
    'sagrantino': {'tannin': 3.0, 'body': 1.5},
    'nero d avola': {'ripeFruit': 1.5, 'body': 1.0, 'tannin': 0.5},
    'nerello': {'acidity': 1.5, 'tannin': 1.0, 'freshFruit': 1.0, 'body': -0.5, 'minerality': 1.0},
    'frappato': {'tannin': -2.0, 'freshFruit': 2.5, 'body': -1.5},
    'montepulciano': {'ripeFruit': 1.0, 'tannin': 1.0, 'body': 1.0},
    'corvina': {'acidity': 1.0, 'freshFruit': 1.5, 'tannin': -0.5, 'body': -0.5},
    'barbera': {'acidity': 2.0, 'tannin': -1.0, 'freshFruit': 1.0},
    'dolcetto': {'tannin': 0.3, 'freshFruit': 1.0, 'acidity': -0.5},
    'mencia': {'freshFruit': 1.5, 'acidity': 0.5, 'tannin': -0.3},
    'blaufrankisch': {'acidity': 1.5, 'spice': 1.5, 'freshFruit': 1.0},
    'kekfrankos': {'acidity': 1.5, 'spice': 1.5, 'freshFruit': 1.0},
    'zweigelt': {'tannin': -1.0, 'freshFruit': 2.0, 'body': -0.5},
    'saperavi': {'tannin': 1.5, 'acidity': 1.5, 'body': 1.0, 'ripeFruit': 1.0},
    'pinotage': {'ripeFruit': 1.5, 'body': 1.0, 'tannin': 0.5, 'spice': 0.5},
    'carmenere': {'spice': 1.5, 'ripeFruit': 1.0, 'tannin': 0.5},
    'petit verdot': {'tannin': 2.0, 'body': 1.5, 'spice': 1.0},
    'petite sirah': {'tannin': 2.5, 'body': 2.0, 'ripeFruit': 1.0},
    'xinomavro': {'tannin': 2.5, 'acidity': 2.0, 'freshFruit': 0.5},
    'agiorgitiko': {'ripeFruit': 1.5, 'tannin': 0.3},
    'baga': {'tannin': 2.5, 'acidity': 2.0},
    'alicante bouschet': {'tannin': 1.5, 'body': 1.5, 'ripeFruit': 1.0},
    'trincadeira': {'acidity': 1.0, 'spice': 1.0, 'freshFruit': 0.5},
    'castelao': {'freshFruit': 1.0, 'ripeFruit': 0.5},
    'trousseau': {'tannin': -1.0, 'freshFruit': 1.5, 'body': -0.5, 'acidity': 0.5},
    'poulsard': {'tannin': -2.5, 'freshFruit': 2.0, 'body': -2.0, 'acidity': 0.5},
    'mondeuse': {'spice': 2.0, 'acidity': 1.0, 'freshFruit': 1.0},
    'negrette': {'freshFruit': 1.0, 'spice': 1.0, 'tannin': -0.5},
    'teroldego': {'ripeFruit': 1.0, 'acidity': 1.0},
    'lagrein': {'tannin': 1.0, 'body': 1.0, 'ripeFruit': 1.0},
    'schiava': {'tannin': -2.0, 'body': -1.5, 'freshFruit': 1.5},
    'nielluccio': {'acidity': 1.5, 'tannin': 1.0, 'freshFruit': 1.0},
    'sciaccarellu': {'tannin': -1.0, 'spice': 1.5, 'freshFruit': 1.0, 'body': -0.5},
    'cannonau': {'ripeFruit': 1.5, 'body': 1.0, 'spice': 1.5, 'tannin': -0.5, 'acidity': -0.5},
    'graciano': {'acidity': 1.0, 'tannin': 1.0, 'spice': 0.5},
    'mazuelo': {'tannin': 1.0, 'spice': 1.0, 'acidity': 0.5},
    'bobal': {'tannin': 1.0, 'freshFruit': 1.0, 'acidity': 0.5},
    'listan negro': {'tannin': -0.5, 'spice': 1.0, 'freshFruit': 1.0, 'minerality': 1.0},
    'pais': {'tannin': -0.5, 'freshFruit': 1.0, 'body': -1.0},
    // Les cépages qui manquaient à la base des vins connus (01/12).
    'fer servadou': {'tannin': 0.5, 'spice': 1.0, 'freshFruit': 1.0},
    'duras': {'spice': 1.5, 'tannin': 0.3, 'freshFruit': 0.5},
    'meunier': {'freshFruit': 1.5, 'acidity': 0.5, 'tannin': -1.5, 'body': -0.5},
    'pineau d aunis': {'spice': 2.0, 'tannin': -1.0, 'freshFruit': 1.0, 'body': -1.5},
    'counoise': {'spice': 1.0, 'tannin': -1.0, 'freshFruit': 1.0, 'acidity': 0.3},
    'vaccarese': {'spice': 1.0, 'tannin': 0.3, 'freshFruit': 0.3},
    'terret noir': {'tannin': -1.0, 'body': -0.5, 'freshFruit': 1.0},
    'muscardin': {'freshFruit': 1.0, 'spice': 0.5, 'body': -0.5, 'tannin': -0.5},
    'tibouren': {'tannin': -1.5, 'freshFruit': 1.0, 'spice': 0.8, 'body': -0.5},
    'braquet': {'tannin': -1.5, 'freshFruit': 1.5, 'body': -1.0},
    'folle noire': {'freshFruit': 1.0, 'spice': 0.5, 'tannin': 0.3},
    'brachetto': {'tannin': -2.0, 'freshFruit': 2.0, 'body': -1.5},
    'ruche': {'spice': 1.5, 'freshFruit': 1.0, 'tannin': 0.3},
    'canaiolo': {'tannin': -0.5, 'freshFruit': 1.0},
    'colorino': {'tannin': 1.0, 'body': 0.5},
    'corvinone': {'acidity': 0.8, 'freshFruit': 1.0, 'tannin': 0.3},
    'rondinella': {'freshFruit': 1.0, 'tannin': -0.5, 'acidity': 0.3},
    'molinara': {'tannin': -1.5, 'body': -1.0, 'acidity': 0.5},
    'oseleta': {'tannin': 2.0, 'body': 1.0},
    'refosco': {'acidity': 1.5, 'tannin': 0.8, 'freshFruit': 0.5},
    'lambrusco': {'acidity': 1.0, 'freshFruit': 2.0, 'body': -1.0, 'tannin': -0.5},
    'negroamaro': {'ripeFruit': 1.5, 'tannin': 0.8, 'body': 1.0, 'spice': 0.5},
    'lacrima': {'spice': 1.0, 'freshFruit': 1.5, 'tannin': -0.3},
    'carinena': {'tannin': 1.0, 'spice': 1.0, 'acidity': 0.5},
    'prieto': {'acidity': 0.8, 'tannin': 0.5, 'freshFruit': 1.0},
    'tinta barroca': {'ripeFruit': 1.5, 'body': 0.5, 'tannin': -0.3},
    'tinto cao': {'spice': 1.0, 'acidity': 0.5, 'tannin': 0.5},
    'sousao': {'acidity': 2.0, 'tannin': 1.0, 'body': 0.5},
    'jaen': {'freshFruit': 1.5, 'acidity': 0.3, 'tannin': -0.3},
    'alfrocheiro': {'freshFruit': 1.0, 'tannin': -0.3, 'acidity': 0.5},
    'tinta negra': {'ripeFruit': 0.5, 'tannin': -0.5},
    'sankt laurent': {'tannin': -0.3, 'freshFruit': 1.5, 'spice': 0.5, 'acidity': 0.8},
    'st laurent': {'tannin': -0.3, 'freshFruit': 1.5, 'spice': 0.5, 'acidity': 0.8},
    'kadarka': {'tannin': -1.0, 'spice': 1.5, 'freshFruit': 1.0, 'body': -1.0},
    'mandilaria': {'tannin': 1.5, 'acidity': 0.5},
    'cornalin': {'acidity': 0.5, 'tannin': 0.5, 'freshFruit': 1.0},
    'humagne rouge': {'tannin': 0.3, 'spice': 1.0, 'freshFruit': 0.8, 'body': -0.3},
    'bonarda': {'freshFruit': 1.0, 'ripeFruit': 0.5, 'tannin': -0.5},
    'mataro': {'tannin': 1.5, 'body': 1.0, 'spice': 2.0, 'ripeFruit': 0.5},
    'cesar': {'tannin': 1.5, 'body': 0.5, 'freshFruit': 0.5},
    'grolleau': {'tannin': -1.5, 'freshFruit': 1.5, 'body': -1.5, 'acidity': 0.5},
    'piedirosso': {'tannin': -0.5, 'freshFruit': 1.0, 'acidity': -0.3},
    'nero di troia': {'tannin': 1.5, 'body': 0.5, 'ripeFruit': 0.5},
    'gaglioppo': {'tannin': 1.0, 'acidity': 0.5, 'spice': 0.5, 'body': -0.3},
    'cesanese': {'spice': 1.0, 'freshFruit': 0.8, 'tannin': 0.3},
    'perricone': {'tannin': 1.0, 'spice': 0.5, 'body': 0.5},
    'bovale': {'tannin': 1.2, 'body': 0.8, 'ripeFruit': 0.5},
    'fumin': {'tannin': 1.0, 'spice': 1.0, 'acidity': 0.5},
    'petit rouge': {'freshFruit': 1.5, 'tannin': -0.5, 'acidity': 0.5},
    'espadeiro': {'acidity': 1.5, 'freshFruit': 1.0, 'body': -1.0},
    'vinhao': {'acidity': 2.0, 'tannin': 1.0, 'body': 0.5},
    'rufete': {'tannin': -0.5, 'freshFruit': 1.0, 'body': -0.5},
  };

  static const Map<String, Map<String, double>> _blancs = {
    'chardonnay': {'body': 1.0, 'ripeFruit': 0.5, 'acidity': -0.5},
    'sauvignon': {'acidity': 1.5, 'freshFruit': 1.0, 'minerality': 1.5},
    // Les cépages aromatiques se vinifient presque toujours sans bois : leur boisé descend
    // sous celui d'un blanc quelconque (un Riesling de Moselle lu boisé à 0,35, 22/10).
    'riesling': {'acidity': 2.0, 'minerality': 2.0, 'freshFruit': 1.0, 'oak': -2.5},
    'chenin': {'acidity': 1.5, 'minerality': 1.0, 'ripeFruit': 0.5},
    'viognier': {'body': 1.5, 'ripeFruit': 2.0, 'acidity': -1.5},
    'gewurztraminer': {'ripeFruit': 2.0, 'spice': 3.0, 'acidity': -2.0, 'body': 1.0, 'oak': -2.5},
    'muscat': {'ripeFruit': 2.0, 'acidity': -2.0, 'oak': -2.5},
    'moscatel': {'ripeFruit': 2.0, 'acidity': -2.0, 'oak': -2.5},
    'moscato': {'ripeFruit': 2.0, 'acidity': -2.0, 'oak': -2.5, 'body': -1.0},
    'albarino': {'acidity': 1.5, 'minerality': 1.5, 'freshFruit': 1.0, 'oak': -2.0},
    'alvarinho': {'acidity': 1.5, 'minerality': 1.5, 'freshFruit': 1.0, 'oak': -2.0},
    'melon': {'acidity': 1.5, 'minerality': 2.0, 'body': -1.0},
    'marsanne': {'body': 1.5, 'ripeFruit': 1.0, 'acidity': -1.0},
    'roussanne': {'body': 1.5, 'ripeFruit': 1.0, 'acidity': -1.0},
    'semillon': {'body': 1.0, 'ripeFruit': 1.0},
    'gruner': {'acidity': 1.0, 'spice': 1.5, 'minerality': 1.0},
    'pinot gris': {'body': 1.0, 'ripeFruit': 1.0, 'acidity': -0.5},
    'savagnin': {'acidity': 1.0, 'minerality': 1.0, 'spice': 0.5},
    'assyrtiko': {'acidity': 2.0, 'minerality': 2.5},
    // Les cépages que la base des vins connus apporte (23/10).
    'grenache blanc': {'body': 1.0, 'ripeFruit': 0.5, 'acidity': -1.0},
    'garnacha blanca': {'body': 1.0, 'ripeFruit': 0.5, 'acidity': -1.0},
    'pinot blanc': {'body': 0.5, 'acidity': -0.5},
    'chasselas': {'acidity': -1.0, 'body': -1.0, 'minerality': 1.0, 'oak': -2.0},
    'petite arvine': {'acidity': 1.5, 'minerality': 1.5, 'ripeFruit': 0.5},
    'vermentino': {'acidity': 0.5, 'freshFruit': 1.0, 'minerality': 1.0},
    'rolle': {'acidity': 0.5, 'freshFruit': 1.0, 'minerality': 1.0},
    'garganega': {'minerality': 1.0, 'freshFruit': 0.5},
    'verdejo': {'acidity': 1.0, 'freshFruit': 1.0},
    'godello': {'body': 0.5, 'minerality': 1.0},
    'furmint': {'acidity': 2.0, 'minerality': 1.5},
    'aligote': {'acidity': 2.0, 'body': -1.0},
    'palomino': {'body': -0.5, 'acidity': -1.0, 'minerality': 1.5},
    'torrontes': {'ripeFruit': 1.5, 'acidity': -1.0, 'oak': -2.0},
    'ugni': {'acidity': 1.0, 'body': -1.0},
    'trebbiano': {'acidity': 1.0, 'body': -1.0},
    'clairette': {'body': 0.5, 'acidity': -0.5},
    'picpoul': {'acidity': 2.0, 'minerality': 1.0},
    'arneis': {'ripeFruit': 0.5, 'acidity': -0.5},
    'cortese': {'acidity': 1.0, 'minerality': 0.5},
    'fiano': {'body': 1.0, 'ripeFruit': 0.5},
    'greco': {'acidity': 1.0, 'minerality': 1.0},
    'carricante': {'acidity': 2.0, 'minerality': 2.0},
    'verdicchio': {'acidity': 1.5, 'minerality': 1.0},
    'friulano': {'body': 0.5},
    'ribolla': {'acidity': 1.0, 'minerality': 0.5},
    'viura': {'acidity': 0.5},
    'macab': {'acidity': 0.5},
    'xarel': {'acidity': 0.5, 'body': 0.5},
    'encruzado': {'body': 1.0, 'minerality': 1.0},
    'arinto': {'acidity': 2.0, 'minerality': 1.0},
    'loureiro': {'acidity': 1.0, 'freshFruit': 1.0, 'body': -1.0},
    'silvaner': {'minerality': 1.0, 'acidity': 0.5, 'body': -0.5},
    'sylvaner': {'minerality': 1.0, 'acidity': 0.5, 'body': -0.5},
    'muller thurgau': {'body': -1.0, 'acidity': -0.5},
    'jacquere': {'acidity': 1.0, 'body': -1.5},
    'altesse': {'acidity': 1.0, 'minerality': 1.0},
    'petit manseng': {'acidity': 2.0, 'ripeFruit': 1.5, 'body': 1.0},
    'gros manseng': {'acidity': 1.5, 'ripeFruit': 1.0},
    'malvasia': {'ripeFruit': 1.5, 'body': 0.5, 'acidity': -0.5},
    'rkatsiteli': {'acidity': 1.5},
    'romorantin': {'acidity': 2.0, 'minerality': 1.0},
    'zibibbo': {'ripeFruit': 2.0, 'acidity': -2.0, 'oak': -2.5},
    'grillo': {'acidity': 0.5, 'freshFruit': 1.0},
    'pecorino': {'acidity': 1.0, 'minerality': 1.0},
    'glera': {'freshFruit': 1.0, 'body': -1.0},
    'bacchus': {'acidity': 1.0, 'freshFruit': 1.5},
    // Les cépages qui manquaient à la base des vins connus (01/12).
    'muscadelle': {'ripeFruit': 1.0, 'freshFruit': 0.5, 'acidity': -0.5},
    'courbu': {'acidity': 1.0, 'body': 0.5, 'ripeFruit': 0.5},
    'mauzac': {'acidity': 0.5, 'freshFruit': 1.0},
    'len de l el': {'body': 0.5, 'ripeFruit': 0.5, 'acidity': -0.5},
    'colombard': {'acidity': 1.5, 'freshFruit': 1.0, 'body': -0.5, 'oak': -2.0},
    'auxerrois': {'body': 0.5, 'acidity': -0.5},
    'bourboulenc': {'acidity': 0.5, 'minerality': 0.5},
    'picardan': {'acidity': 0.5},
    'vernaccia': {'acidity': 1.0, 'minerality': 0.5},
    'falanghina': {'acidity': 1.0, 'freshFruit': 0.5, 'minerality': 0.5},
    'catarratto': {'body': 0.5, 'acidity': 0.5},
    'grecanico': {'acidity': 1.0, 'minerality': 0.5},
    'treixadura': {'freshFruit': 0.5, 'acidity': 0.3, 'body': 0.3},
    'trajadura': {'freshFruit': 0.5, 'acidity': 0.3, 'body': 0.3},
    'loureira': {'acidity': 1.0, 'freshFruit': 1.0, 'body': -1.0},
    'parellada': {'acidity': 0.5, 'freshFruit': 0.5, 'body': -1.0},
    'pedro ximenez': {'ripeFruit': 2.0, 'body': 1.5, 'acidity': -1.5},
    'antao vaz': {'body': 1.0, 'ripeFruit': 1.0, 'acidity': -0.5},
    'roupeiro': {'freshFruit': 0.5, 'acidity': 0.3},
    'rabigato': {'acidity': 1.5, 'minerality': 1.0},
    'viosinho': {'body': 0.5, 'freshFruit': 0.5, 'acidity': 0.5},
    'gouveio': {'acidity': 1.0, 'body': 0.5},
    'codega': {'ripeFruit': 0.5, 'acidity': -0.5},
    'sercial': {'acidity': 2.5, 'body': -0.5},
    'verdelho': {'acidity': 1.0, 'freshFruit': 1.0},
    'boal': {'acidity': 0.5, 'ripeFruit': 1.0, 'body': 0.5},
    'bual': {'acidity': 0.5, 'ripeFruit': 1.0, 'body': 0.5},
    'fernao pires': {'ripeFruit': 1.0, 'freshFruit': 0.5, 'acidity': -0.5},
    'bical': {'acidity': 1.0, 'minerality': 0.5},
    'scheurebe': {'acidity': 1.0, 'ripeFruit': 1.0, 'freshFruit': 0.5, 'oak': -2.5},
    'harslevelu': {'acidity': 0.8, 'ripeFruit': 1.0, 'body': 0.5},
    'sargamuskotaly': {'ripeFruit': 2.0, 'acidity': -1.0, 'oak': -2.5},
    'athiri': {'freshFruit': 0.5, 'body': -0.5},
    'aidani': {'freshFruit': 0.5, 'acidity': -0.3},
    'moschofilero': {'acidity': 1.0, 'spice': 1.0, 'freshFruit': 0.5, 'body': -1.0, 'oak': -2.5},
    'malagousia': {'ripeFruit': 1.5, 'body': 0.5, 'acidity': -0.5},
    'mtsvane': {'freshFruit': 1.0, 'acidity': 0.5},
    'kisi': {'ripeFruit': 0.5, 'body': 0.5},
    'obaideh': {'body': 0.5, 'acidity': -0.5},
    'merwah': {'acidity': 0.5, 'minerality': 0.5},
    'seyval': {'acidity': 1.5, 'freshFruit': 0.5, 'body': -0.5},
    'tressallier': {'acidity': 1.0, 'body': -0.5},
    'grechetto': {'body': 0.5, 'acidity': 0.5},
    'inzolia': {'body': 0.3, 'acidity': -0.3},
    'ansonica': {'body': 0.3, 'acidity': -0.3},
    'caino blanco': {'acidity': 1.5, 'minerality': 0.5},
    'hondarrabi zuri': {'acidity': 2.0, 'minerality': 1.0, 'body': -1.0},
    'airen': {'body': -0.5},
    'listan blanco': {'acidity': -0.5, 'minerality': 1.0},
    'welschriesling': {'acidity': 1.0, 'freshFruit': 0.5, 'body': -0.5, 'oak': -2.0},
    'chinuri': {'acidity': 1.0, 'freshFruit': 0.5},
    'vidal': {'acidity': 1.0, 'ripeFruit': 1.0},
    // Les noirs pressés en blanc (blanc de noirs, champagnes) : du corps et du fruit, pas de tanins.
    'pinot noir': {'body': 0.5, 'freshFruit': 0.5},
    'meunier': {'body': 0.3, 'freshFruit': 1.0},
  };

  static const _enRouge = {'red'};
  static const _enBlanc = {'white', 'dessert', 'orange'};
  static const _enTouteCouleur = {'red', 'white', 'rose', 'dessert', 'orange', 'sparkling'};

  /// Les lieux qui disent plus que leur cépage, pour les couleurs dont ils parlent.
  static const List<({String nom, Set<String> couleurs, Map<String, double> delta})> _parLieu = [
    // Le kimméridgien : le blanc minéral par excellence.
    (nom: 'chablis', couleurs: _enBlanc, delta: {'minerality': 3.0, 'acidity': 1.0, 'body': -0.5}),
    (nom: 'muscadet', couleurs: _enBlanc, delta: {'minerality': 1.0}),
    (nom: 'mosel', couleurs: _enBlanc, delta: {'minerality': 1.0, 'acidity': 0.5}),
    (nom: 'santorin', couleurs: _enBlanc, delta: {'minerality': 1.5}),
    (nom: 'meursault', couleurs: _enBlanc, delta: {'body': 1.5, 'ripeFruit': 0.5}),
    (nom: 'sancerre', couleurs: _enBlanc, delta: {'minerality': 1.0}),
    (nom: 'pouilly fume', couleurs: _enBlanc, delta: {'minerality': 1.0}),
    (nom: 'pommard', couleurs: _enRouge, delta: {'tannin': 1.0, 'body': 0.5}),
    (nom: 'volnay', couleurs: _enRouge, delta: {'tannin': -0.5, 'freshFruit': 0.5}),
    (nom: 'chambolle', couleurs: _enRouge, delta: {'tannin': -0.5, 'freshFruit': 0.5}),
    (nom: 'gevrey', couleurs: _enRouge, delta: {'tannin': 0.8, 'body': 0.5}),
    (nom: 'pauillac', couleurs: _enRouge, delta: {'tannin': 1.0}),
    (nom: 'margaux', couleurs: _enRouge, delta: {'tannin': -0.3, 'freshFruit': 0.5}),
    (nom: 'pomerol', couleurs: _enRouge, delta: {'ripeFruit': 1.0, 'tannin': -0.3}),
    (nom: 'lalande de pomerol', couleurs: _enRouge, delta: {'ripeFruit': 0.7}),
    (nom: 'chateauneuf', couleurs: _enTouteCouleur, delta: {'body': 1.0, 'ripeFruit': 0.5}),
    (nom: 'cornas', couleurs: _enRouge, delta: {'tannin': 1.2, 'body': 0.5}),
    (nom: 'hermitage', couleurs: _enRouge, delta: {'tannin': 0.8, 'body': 0.5}),
    // Plus souple que la colline : des tanins déjà dits par la syrah.
    (nom: 'crozes hermitage', couleurs: _enRouge, delta: {'freshFruit': 0.5}),
    (nom: 'saint joseph', couleurs: _enRouge, delta: {'tannin': -0.3}),
    // Rhône septentrional (Côte-Rôtie) : syrah fraîche sur schistes, tanins fins et soyeux —
    // nettement plus tendue et moins solaire qu'un Bandol de Provence (Flavien, 13/12).
    (nom: 'cote rotie', couleurs: _enRouge, delta: {'acidity': 0.6, 'tannin': -0.3, 'freshFruit': 0.5, 'spice': 0.5}),
    (nom: 'barolo', couleurs: _enRouge, delta: {'tannin': 0.5}),
    (nom: 'bandol', couleurs: _enRouge, delta: {'tannin': 0.8, 'body': 0.7, 'acidity': -0.6, 'spice': 0.5}),
    (nom: 'madiran', couleurs: _enRouge, delta: {'tannin': 0.5}),
  ];

  /// Les mots d'une note de dégustation, en français et en anglais (sans accents).
  static const List<({List<String> mots, Map<String, double> delta})> _parMot = [
    (mots: ['boise', 'vanill', 'toast', 'oaky', 'oak'], delta: {'oak': 1.5}),
    (mots: ['mineral', 'silex', 'craie', 'crayeu', 'pierre a fusil', 'salin', 'iode', 'flint', 'chalk'], delta: {'minerality': 1.5}),
    (mots: ['tanins fermes', 'tanins serres', 'tannique', 'charpent', 'firm tannin', 'grippy'], delta: {'tannin': 1.0}),
    (mots: ['souple', 'soyeu', 'tanins fondus', 'velout', 'silky', 'supple'], delta: {'tannin': -1.0}),
    (mots: ['fruits noirs', 'cassis', 'mure', 'confitur', 'black fruit', 'blackberry', 'blackcurrant'], delta: {'ripeFruit': 1.0}),
    (mots: ['fruits rouges', 'cerise', 'framboise', 'groseille', 'red fruit', 'cherry', 'raspberry'], delta: {'freshFruit': 1.0}),
    (mots: ['agrume', 'citron', 'vif', 'tendu', 'tension', 'citrus', 'lemon', 'crisp'], delta: {'acidity': 1.0}),
    (mots: ['epice', 'poivre', 'reglisse', 'garrigue', 'spice', 'pepper', 'licorice'], delta: {'spice': 1.0}),
    (mots: ['ample', 'opulent', 'puissant', 'concentr', 'full bodied', 'rich'], delta: {'body': 1.0}),
    (mots: ['leger', 'delicat', 'light bodied', 'delicate'], delta: {'body': -0.7}),
  ];
}

/// Un profil qu'on déplace, axe par axe, avant de le borner.
class _Axes {
  double tannin, body, oak, ripeFruit, spice, freshFruit, minerality, acidity;

  _Axes(this.tannin, this.body, this.oak, this.ripeFruit, this.spice, this.freshFruit, this.minerality, this.acidity);

  /// Le point de départ de chaque couleur ; un type inconnu garde le milieu.
  factory _Axes.pourLaCouleur(String couleur) => switch (couleur) {
        'red' => _Axes(6.0, 6.5, 3.0, 6.5, 3.0, 5.0, 5.0, 5.5),
        'white' => _Axes(0.5, 4.5, 3.0, 5.0, 3.0, 7.0, 5.0, 7.0),
        'rose' => _Axes(1.0, 4.0, 1.5, 5.0, 2.5, 7.5, 5.5, 6.5),
        'orange' => _Axes(4.0, 5.5, 2.2, 5.5, 4.0, 5.5, 6.5, 6.8),
        'sparkling' => _Axes(0.5, 4.0, 3.0, 5.0, 3.0, 7.2, 8.0, 8.5),
        'dessert' => _Axes(0.5, 7.0, 3.0, 8.0, 4.0, 4.0, 4.5, 6.5),
        _ => _Axes(3.0, 5.0, 3.0, 5.0, 3.0, 6.0, 5.0, 5.5),
      };

  void ajouter(Map<String, double> delta, double poids) {
    for (final e in delta.entries) {
      final d = e.value * poids;
      switch (e.key) {
        case 'tannin':
          tannin += d;
        case 'body':
          body += d;
        case 'oak':
          oak += d;
        case 'ripeFruit':
          ripeFruit += d;
        case 'spice':
          spice += d;
        case 'freshFruit':
          freshFruit += d;
        case 'minerality':
          minerality += d;
        case 'acidity':
          acidity += d;
      }
    }
  }

  WineTasteRadarMetrics borne() {
    double b(double v) => v.clamp(0.0, 10.0);
    return WineTasteRadarMetrics(
      tannin: b(tannin),
      body: b(body),
      oak: b(oak),
      ripeFruit: b(ripeFruit),
      spice: b(spice),
      freshFruit: b(freshFruit),
      minerality: b(minerality),
      acidity: b(acidity),
    );
  }
}
