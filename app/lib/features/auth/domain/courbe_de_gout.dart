import 'dart:math' as math;

import 'aversion.dart';
import 'carte_des_gouts.dart';
import 'palais.dart';

/// Une courbe de goût (maquette choisie par Flavien le 24/12) : le long d'un axe, plus c'est haut, plus on aime.
///
/// Elle remplace la forme du radar, qui ne donnait qu'un point par axe. Elle vient des vins goûtés quand il y en
/// a ([depuisLaCarte]), du palais seul sinon ([depuisLePalais]) : un convive, un ami dont on ne voit pas les vins.
class CourbeDeGout {
  final String axe;

  /// La hauteur à chaque quart de point de l'axe, de 0 (n'aime pas) à 1 (adore). La moitié : le seuil à partir
  /// duquel un vin plaît.
  final List<double> hauteurs;

  /// Ce qu'on en sait à chaque quart de point, de 0 (deviné) à 1 (plusieurs vins goûtés tout près) : la courbe
  /// pâlit là où elle devine.
  final List<double> appuis;

  /// Combien de vins goûtés en parlent ; aucun : elle est devinée.
  final int vins;

  const CourbeDeGout({required this.axe, required this.hauteurs, required this.appuis, this.vins = 0});

  static const int points = AxeDeLaCarte.points;

  /// Six dixièmes de point au-dessus du seuil font passer la hauteur de la moitié aux trois quarts : une note
  /// d'écart se voit, le bruit d'une demi-note non.
  static const double _pente = 0.6;

  static double _hauteur(double auDessusDuSeuil) => 1 / (1 + math.exp(-auDessusDuSeuil / _pente));

  /// La hauteur où se poserait un vin noté [note] par quelqu'un dont le seuil est [seuil].
  static double hauteurDUneNote(double note, double seuil) => _hauteur(note - seuil);

  /// La courbe d'un axe où des vins ont été goûtés.
  ///
  /// [evite] : ce que la personne dit ne pas aimer. Là où aucun vin goûté n'en parle, la courbe la croit et
  /// descend ; là où des vins ont plu, ce sont eux qu'on écoute.
  factory CourbeDeGout.depuisLaCarte(AxeDeLaCarte axe, {Set<Aversion> evite = const {}}) {
    // Qui note sévèrement ne passe jamais le seuil : son sommet reste un sommet.
    final seuil = seuilAffiche(axe);
    return CourbeDeGout(
      axe: axe.axe,
      hauteurs: _lisser([
        for (var k = 0; k < points; k++)
          _hauteur(axe.plaisir[k] - seuil) * (1 - 0.8 * _part(axe.axe, evite, k) * (1 - axe.presence[k])),
      ]),
      appuis: axe.presence,
      vins: axe.vins.length,
    );
  }

  /// Le seuil de la courbe : celui de la personne, ou trois quarts de point sous son sommet quand rien ne le passe.
  static double seuilAffiche(AxeDeLaCarte axe) => math.min(axe.seuil, axe.plaisir.reduce(math.max) - 0.75);

  /// La courbe d'un palais dont on ne connaît pas les vins : ses plages, sinon son point préféré, d'autant plus
  /// basse et plus large qu'on le connaît mal. [vins] : les dégustations qui ont appris cet axe, si on les a comptées.
  factory CourbeDeGout.depuisLePalais(PalaisDeFamille palais, String axe, {Set<Aversion> evite = const {}, int vins = 0}) {
    final connu = palais.connait(axe);
    final appui = palais.confianceDe(axe).clamp(0.0, 1.0).toDouble();
    final plages = palais.zones[axe] ?? const <Plage>[];
    final prefere = palais.valeur(axe);
    // Au-dessus du seuil, comme le palais appris dans la carte : un point et quart au point préféré, quatre
    // cinquièmes de moins par point d'écart. Un axe dont on ne sait rien monte moins et descend plus doucement.
    final (sommet, pente) = connu || plages.isNotEmpty ? (1.25, 0.8) : (0.55, 0.45);
    double auDessus(double x) {
      if (plages.isEmpty) return sommet - pente * (x - prefere).abs();
      var meilleur = -double.infinity;
      for (final (a, b) in plages) {
        // Le bord d'une plage est au seuil ; un point plus loin dedans, c'est le sommet.
        final dedans = math.min(x - a, b - x);
        final montee = math.min(1.0, math.max(0.25, (b - a) / 2));
        final v = dedans >= 0 ? sommet * math.min(1.0, dedans / montee) : dedans;
        if (v > meilleur) meilleur = v;
      }
      return meilleur;
    }

    return CourbeDeGout(
      axe: axe,
      hauteurs: _lisser([
        for (var k = 0; k < points; k++) _hauteur(auDessus(AxeDeLaCarte.position(k))) * (1 - 0.8 * _part(axe, evite, k)),
      ]),
      appuis: List.filled(points, connu ? math.max(appui, 0.15) : appui),
      vins: vins,
    );
  }

  /// Celle des vins goûtés s'il y en a, celle du palais sinon.
  factory CourbeDeGout.de(PalaisDeFamille palais, String axe, {AxeDeLaCarte? carte, Set<Aversion> evite = const {}, int vins = 0}) =>
      carte != null && carte.vins.isNotEmpty
          ? CourbeDeGout.depuisLaCarte(carte, evite: evite)
          : CourbeDeGout.depuisLePalais(palais, axe, evite: evite, vins: vins);

  /// Toutes les courbes d'une famille, dans l'ordre où on les lit.
  static Map<String, CourbeDeGout> toutes(
    PalaisDeFamille palais, {
    Map<String, AxeDeLaCarte>? carte,
    Iterable<String> evite = const [],
    int Function(String axe)? observations,
  }) {
    final aversions = Aversion.lire(evite);
    return {
      for (final a in AxesDuPalais.desCourbes(palais.famille))
        a: CourbeDeGout.de(palais, a, carte: carte?[a], evite: aversions, vins: observations?.call(a) ?? 0),
    };
  }

  static double _part(String axe, Set<Aversion> evite, int k) {
    final a = Aversion.deLAxe(axe);
    return a == null || !evite.contains(a) ? 0.0 : a.partReveillee(AxeDeLaCarte.position(k));
  }

  /// La hauteur en [x] (0–10).
  double hauteurEn(double x) => _entre(hauteurs, x);

  /// Ce qu'on en sait en [x] (0–10).
  double appuiEn(double x) => _entre(appuis, x);

  static double _entre(List<double> grille, double x) {
    final t = x.clamp(0.0, 10.0) / AxeDeLaCarte.pas;
    final k = t.floor().clamp(0, points - 1);
    final k2 = math.min(k + 1, points - 1);
    return grille[k] * (1 - (t - k)) + grille[k2] * (t - k);
  }

  /// Devinée, pour l'essentiel : là où elle est haute, peu de vins goûtés la portent.
  bool get estDevinee {
    var haut = 0.0;
    var su = 0.0;
    for (var k = 0; k < points; k++) {
      haut += hauteurs[k];
      su += hauteurs[k] * appuis[k];
    }
    return haut <= 0 || su / haut < 0.4;
  }

  /// Ce qui plaît : là où la courbe passe la moitié, sur un demi-point au moins.
  List<Plage> get plages => plagesDe(hauteurs);

  static List<Plage> plagesDe(List<double> hauteurs) {
    final sortie = <Plage>[];
    int? debut;
    for (var k = 0; k <= hauteurs.length; k++) {
      final dedans = k < hauteurs.length && hauteurs[k] >= 0.5;
      if (dedans) {
        debut ??= k;
      } else if (debut != null) {
        final (a, b) = (AxeDeLaCarte.position(debut), AxeDeLaCarte.position(k - 1));
        if (b - a >= 0.5) sortie.add((a, b));
        debut = null;
      }
    }
    return sortie;
  }

  /// Ce que tout le monde aime : à chaque endroit, la plus basse des courbes.
  static List<double> communes(List<CourbeDeGout> courbes) => [
        if (courbes.isNotEmpty)
          for (var k = 0; k < points; k++) courbes.map((c) => c.hauteurs[k]).reduce(math.min),
      ];

  /// Un passage de lissage : là où le palais appris prend le relais des vins goûtés, la courbe fait un angle qui
  /// ne veut rien dire.
  static List<double> _lisser(List<double> h) {
    const poids = [1, 4, 6, 4, 1];
    return [
      for (var k = 0; k < h.length; k++)
        () {
          var somme = 0.0;
          var total = 0;
          for (var d = -2; d <= 2; d++) {
            final i = k + d;
            if (i < 0 || i >= h.length) continue;
            somme += poids[d + 2] * h[i];
            total += poids[d + 2];
          }
          return somme / total;
        }(),
    ];
  }
}
