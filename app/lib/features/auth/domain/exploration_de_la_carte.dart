import 'dart:math' as math;

import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/vins_connus/vins_connus.dart';
import '../../cellar/domain/wine.dart';
import '../../sommelier/domain/profil_du_vin.dart';
import 'carte_des_gouts.dart';
import 'palais.dart';
import 'taste_profile.dart';

/// Un vin à goûter pour préciser la carte des goûts : tout porte à croire qu'il plaira,
/// et il ne ressemble à aucun de ceux qu'on a goûtés.
class VinAExplorer {
  final String nom;

  /// Le domaine ou l'appellation, pour le reconnaître.
  final String? detail;

  /// Une bouteille qu'on a déjà : la meilleure façon de préciser sa carte ce soir.
  final bool enCave;

  /// En quoi il est neuf : l'axe où il s'éloigne le plus du vin goûté le plus proche, et ce
  /// vin.
  final String axe;
  final bool plusHaut;
  final String plusProche;
  final double score;

  const VinAExplorer({
    required this.nom,
    this.detail,
    required this.enCave,
    required this.axe,
    required this.plusHaut,
    required this.plusProche,
    required this.score,
  });

  String get raison => tr('Il devrait vous plaire, et ne ressemble à aucun de vos vins : {comparatif} que {proche}.',
      'It should please you, and is unlike any of your wines: {comparatif} than {proche}.',
      {'comparatif': comparatif(axe, plusHaut), 'proche': plusProche});

  /// « plus boisé », « aux tanins plus souples »…
  static String comparatif(String axe, bool plusHaut) => switch ((axe, plusHaut)) {
        (AxesDuPalais.fraicheur, true) => tr('plus vif', 'crisper'),
        (AxesDuPalais.fraicheur, false) => tr('plus rond', 'softer'),
        (AxesDuPalais.corps, true) => tr('plus puissant', 'fuller'),
        (AxesDuPalais.corps, false) => tr('plus léger', 'lighter'),
        (AxesDuPalais.tanins, true) => tr('aux tanins plus fermes', 'with firmer tannins'),
        (AxesDuPalais.tanins, false) => tr('aux tanins plus souples', 'with softer tannins'),
        (AxesDuPalais.boise, true) => tr('plus boisé', 'oakier'),
        (AxesDuPalais.boise, false) => tr('moins boisé', 'less oaky'),
        (AxesDuPalais.douceur, true) => tr('plus doux', 'sweeter'),
        (AxesDuPalais.douceur, false) => tr('plus sec', 'drier'),
        (_, true) => tr('plus évolué', 'more mature'),
        (_, false) => tr('plus jeune', 'younger'),
      };
}

/// Un vin candidat, déjà placé sur les axes (0–10). [groupe] : son appellation, pour ne pas
/// proposer deux vins du même endroit.
typedef VinCandidat = ({String nom, String? detail, String groupe, bool enCave, Map<String, double> places});

/// Ce que la carte des goûts propose de goûter (28/10).
///
/// La carte dit où l'on aime ; elle dit aussi où elle ne sait pas, et c'est là qu'un vin
/// apprend le plus. Ce qui est neuf ne se lit pas axe par axe — dix vins couvrent déjà
/// presque chaque axe — mais dans leur combinaison : un vin léger ET boisé, quand on n'a
/// bu que des légers sans bois et des puissants boisés. Un vin proposé devrait plaire sur
/// chaque axe d'après la carte, ne tombe dans rien de ce qui a déplu, et s'éloigne de
/// tous les vins goûtés.
class ExplorationDeLaCarte {
  ExplorationDeLaCarte._();

  /// Les meilleurs candidats : d'abord de la cave ([maxCave] au plus), puis d'ailleurs.
  /// [dejaGoutes] : les noms des vins du journal, qu'on ne repropose pas.
  static List<VinAExplorer> proposer(
    Map<String, AxeDeLaCarte> carte, {
    required String famille,
    required List<VinCandidat> candidats,
    Set<String> dejaGoutes = const {},
    int nombre = 3,
    int maxCave = 2,
  }) {
    final axes = [
      for (final a in AxesDuPalais.duRadar(famille))
        if (carte[a] case final axe? when axe.vins.isNotEmpty) axe,
    ];
    if (axes.isEmpty) return const [];
    final nuage = CarteDesGouts.plaisirsDuNuage(axes);
    double relatif(int i, double x) {
      final t = x.clamp(0.0, 10.0) / AxeDeLaCarte.pas;
      final k = t.floor().clamp(0, AxeDeLaCarte.points - 1);
      final k2 = math.min(k + 1, AxeDeLaCarte.points - 1);
      return nuage[i][k] * (1 - (t - k)) + nuage[i][k2] * (t - k);
    }

    // Les vins goûtés, chacun avec sa place sur chaque axe.
    final goutes = <String, ({String nom, Map<String, double> places})>{};
    for (final a in axes) {
      for (final v in a.vins) {
        (goutes[v.cle] ??= (nom: v.nom, places: {})).places[a.axe] = v.position;
      }
    }
    final noms = {for (final n in dejaGoutes) _norm(n)};
    final vus = <String>{};
    final notes = <(VinAExplorer, String)>[];
    for (final c in candidats) {
      final nom = _norm(c.nom);
      if (nom.isEmpty || noms.contains(nom) || !vus.add(nom)) continue;
      var somme = 0.0;
      var n = 0;
      var deplait = false;
      for (var i = 0; i < axes.length; i++) {
        final x = c.places[axes[i].axe];
        if (x == null) continue;
        final rel = relatif(i, x);
        // Écarté sur ce qu'on sait seulement : là où des vins ont déplu.
        if (rel < 0.2 && axes[i].presenceEn(x) >= 0.5) {
          deplait = true;
          break;
        }
        somme += rel;
        n++;
      }
      if (deplait || n < 2) continue;
      final attendu = somme / n;
      if (attendu < 0.55) continue;
      // Le vin goûté le plus proche, tous axes ensemble (écart quadratique moyen, sur 10).
      ({String nom, Map<String, double> places})? proche;
      var distance = double.infinity;
      for (final g in goutes.values) {
        var s = 0.0;
        var m = 0;
        for (final a in axes) {
          final x = c.places[a.axe], y = g.places[a.axe];
          if (x == null || y == null) continue;
          s += (x - y) * (x - y);
          m++;
        }
        if (m == 0) continue;
        final d = math.sqrt(s / m);
        if (d < distance) {
          distance = d;
          proche = g;
        }
      }
      if (proche == null) continue;
      final nouveaute = ((distance - 0.8) / 1.5).clamp(0.0, 1.0);
      if (nouveaute < 0.3) continue;
      // En quoi il est neuf : l'axe où il s'éloigne le plus de ce vin-là.
      var axe = axes.first.axe;
      var ecart = 0.0;
      for (final a in axes) {
        final x = c.places[a.axe], y = proche.places[a.axe];
        if (x == null || y == null) continue;
        if ((x - y).abs() > ecart.abs()) {
          ecart = x - y;
          axe = a.axe;
        }
      }
      notes.add((
        VinAExplorer(
          nom: c.nom,
          detail: c.detail,
          enCave: c.enCave,
          axe: axe,
          plusHaut: ecart > 0,
          plusProche: proche.nom,
          score: attendu * (0.35 + 0.65 * nouveaute),
        ),
        _norm(c.groupe),
      ));
    }
    notes.sort((a, b) => b.$1.score.compareTo(a.$1.score));
    // Un vin par appellation : trois Gattinara n'apprennent pas plus qu'un.
    final groupes = <String>{};
    final retenus = [for (final (v, g) in notes) if (groupes.add(g)) v];
    final deLaCave = retenus.where((v) => v.enCave).take(maxCave).toList();
    final ailleurs = retenus.where((v) => !v.enCave).take(math.max(0, nombre - deLaCave.length));
    return [...deLaCave, ...ailleurs];
  }

  /// Un vin, placé sur les axes du palais (0–10) le jour [le].
  static VinCandidat candidat(Wine vin, {bool enCave = false, DateTime? le}) {
    final profil = ProfilDuVin.deLaCave(vin, le: le);
    return (
      nom: vin.name,
      detail: _detail(vin),
      groupe: vin.appellation ?? vin.name,
      enCave: enCave,
      places: {
        for (final a in AxesDuPalais.tous)
          if (profil.sur10(a) case final x?) a: x,
      },
    );
  }

  /// Les vins de la base des vins connus (deux mille, les cuvées qui fixent leur
  /// appellation), gardés une fois pour toutes.
  static List<Wine> vinsConnus() => _connus ??= [
        for (final app in VinsConnus.appellations)
          for (final v in app.vins)
            Wine(
              id: 'connu:${app.nom}:${v.nom}',
              name: v.nom,
              producer: v.de,
              type: v.couleur,
              country: app.pays,
              region: '',
              appellation: app.generique ? null : app.nom,
              grapes: [for (final c in v.cepages) Grape(name: c)],
            ),
      ];
  static List<Wine>? _connus;

  /// Les vins connus d'une famille, placés : deux mille estimations, une demi-seconde —
  /// à faire hors de l'écran (`compute`), une fois par famille.
  static List<VinCandidat> vinsConnusPlaces(String famille) => [
        for (final w in vinsConnus())
          if (TasteProfile.familleDe(w.type) == famille) candidat(w),
      ];

  static String? _detail(Wine w) {
    final morceaux = [w.producer, w.appellation].whereType<String>().where((s) => s.trim().isNotEmpty);
    final nom = _norm(w.name);
    final utiles = [for (final m in morceaux) if (!nom.contains(_norm(m))) m.trim()];
    return utiles.isEmpty ? null : utiles.join(' · ');
  }

  static String _norm(String s) => sansAccents(s).trim();
}

/// Là où deux palais se retrouvent, axe par axe (28/10) : ce qui plaît à l'un et à l'autre.
/// La table qui choisit une bouteille cherche là.
class TerrainCommun {
  TerrainCommun._();

  /// Ce qui plaît sur un axe : les plages de la carte des goûts, sinon le point préféré à
  /// un point et demi près.
  static List<Plage> plages(PalaisDeFamille p, String axe) {
    final z = p.zones[axe];
    if (z != null && z.isNotEmpty) return z;
    final v = p.valeur(axe);
    return [((v - 1.5).clamp(0.0, 10.0).toDouble(), (v + 1.5).clamp(0.0, 10.0).toDouble())];
  }

  /// Axe → plages communes (vide : les deux palais ne se retrouvent pas sur cet axe).
  static Map<String, List<Plage>> entre(PalaisDeFamille a, PalaisDeFamille b) => {
        for (final axe in AxesDuPalais.duRadar(a.famille))
          axe: [
            for (final (a1, b1) in plages(a, axe))
              for (final (a2, b2) in plages(b, axe))
                if (math.min(b1, b2) - math.max(a1, a2) >= 0.5) (math.max(a1, a2), math.min(b1, b2)),
          ],
      };

  static String _bref(List<Plage> p) => p.map((z) {
        final a = z.$1.round(), b = z.$2.round();
        return a == b ? '$a' : '$a–$b';
      }).join(' · ');

  /// La ligne d'un axe : « Boisé : 2–4 pour vous deux », ou « Boisé : vous 1–4, Caro 6–9 ».
  /// [nomDuPremier] nul : le premier palais est celui de la personne qui lit (« vous »).
  static String phrase(String axe, PalaisDeFamille premier, PalaisDeFamille second, String nomDuSecond,
      {String? nomDuPremier}) {
    final communes = entre(premier, second)[axe] ?? const [];
    if (communes.isNotEmpty) {
      return nomDuPremier == null
          ? tr('{axe} : {plages} pour vous deux', '{axe}: {plages} for you both',
              {'axe': AxesDuPalais.nom(axe), 'plages': _bref(communes)})
          : tr('{axe} : {plages} pour les deux', '{axe}: {plages} for both',
              {'axe': AxesDuPalais.nom(axe), 'plages': _bref(communes)});
    }
    return nomDuPremier == null
        ? tr('{axe} : vous {les_votres}, {ami} {siennes}', '{axe}: you {les_votres}, {ami} {siennes}', {
            'axe': AxesDuPalais.nom(axe),
            'les_votres': _bref(plages(premier, axe)),
            'ami': nomDuSecond,
            'siennes': _bref(plages(second, axe)),
          })
        : tr('{axe} : {un} {siennes1}, {deux} {siennes2}', '{axe}: {un} {siennes1}, {deux} {siennes2}', {
            'axe': AxesDuPalais.nom(axe),
            'un': nomDuPremier,
            'siennes1': _bref(plages(premier, axe)),
            'deux': nomDuSecond,
            'siennes2': _bref(plages(second, axe)),
          });
  }
}
