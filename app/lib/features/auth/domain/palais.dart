import '../../../shared/utils/langue.dart';

/// Les six axes du palais (V2.6 · P2), dans l'ordre du radar.
///
/// Le radar en avait huit : le fruit frais doublait la fraîcheur, le fruit mûr le corps,
/// les épices et la minéralité ne s'apprenaient presque jamais et ne servaient à rien pour
/// choisir. Il manquait en revanche ce qui partage le plus les gens : la douceur et l'âge.
class AxesDuPalais {
  AxesDuPalais._();

  static const fraicheur = 'acidity';
  static const douceur = 'sweetness';
  static const corps = 'body';
  static const tanins = 'tannin';
  static const boise = 'oak';
  static const evolution = 'evolution';

  static const tous = [fraicheur, douceur, corps, tanins, boise, evolution];

  /// Les axes que l'on demande à la personne ; l'évolution se lit sur le millésime.
  static const demandables = [douceur, fraicheur, corps, tanins, boise];

  /// Les tanins ne se jugent que sur un rouge.
  static bool deLaFamille(String famille, String axe) => axe != tanins || famille == 'rouge';

  static List<String> de(String famille) => [for (final a in tous) if (deLaFamille(famille, a)) a];

  /// Les axes que montre le radar d'une famille : cinq chacune. La douceur d'un rouge
  /// reste apprise et comparée (un lambrusco amabile n'ira pas à qui fuit le sucre), mais
  /// presque tous les rouges sont secs : sur le radar, ce ne serait qu'un creux.
  static List<String> duRadar(String famille) =>
      [for (final a in de(famille)) if (a != douceur || famille != 'rouge') a];

  /// Les axes des courbes de goût (24/12), dans l'ordre où l'on en parle : ce que le vin pèse, ses tanins — sa
  /// douceur pour un blanc —, son bois, sa fraîcheur, son âge.
  static List<String> desCourbes(String famille) =>
      [corps, if (famille == 'rouge') tanins else douceur, boise, fraicheur, evolution];

  static String nom(String axe) => switch (axe) {
        fraicheur => tr('Fraîcheur', 'Freshness'),
        douceur => tr('Douceur', 'Sweetness'),
        corps => tr('Corps', 'Body'),
        tanins => tr('Tanins', 'Tannins'),
        boise => tr('Boisé', 'Oak'),
        evolution => tr('Évolution', 'Maturity'),
        _ => axe,
      };

  /// Les deux bouts de l'axe, en mots de tous les jours : bas, haut.
  static (String, String) bouts(String axe) => switch (axe) {
        fraicheur => (tr('Rond', 'Soft'), tr('Vif', 'Crisp')),
        douceur => (tr('Sec', 'Dry'), tr('Doux', 'Sweet')),
        corps => (tr('Léger', 'Light'), tr('Puissant', 'Full')),
        tanins => (tr('Souples', 'Supple'), tr('Fermes', 'Firm')),
        boise => (tr('Sans bois', 'Unoaked'), tr('Boisé', 'Oaky')),
        evolution => (tr('Jeune', 'Young'), tr('Évolué', 'Mature')),
        _ => ('', ''),
      };

  /// Les bouts d'une courbe de goût : l'axe s'y lit d'un extrême à l'autre (« sans bois » … « très boisé »).
  static (String, String) boutsDeLaCourbe(String axe) => switch (axe) {
        fraicheur => (tr('rond', 'soft'), tr('vif', 'crisp')),
        douceur => (tr('sec', 'dry'), tr('doux', 'sweet')),
        corps => (tr('léger', 'light'), tr('puissant', 'full')),
        tanins => (tr('souples', 'supple'), tr('marqués', 'firm')),
        boise => (tr('sans bois', 'unoaked'), tr('très boisé', 'very oaky')),
        evolution => (tr('jeune', 'young'), tr('mûr', 'mature')),
        _ => ('', ''),
      };

  /// Le « pour vous » d'un axe : pas assez, juste, trop — dans l'ordre de l'axe.
  static (String, String, String) jugements(String axe) => switch (axe) {
        fraicheur => (tr('Trop mou', 'Too flat'), tr('Juste', 'Just right'), tr('Trop vif', 'Too sharp')),
        douceur => (tr('Trop sec', 'Too dry'), tr('Juste', 'Just right'), tr('Trop doux', 'Too sweet')),
        corps => (tr('Trop léger', 'Too light'), tr('Juste', 'Just right'), tr('Trop puissant', 'Too heavy')),
        tanins => (tr('Trop souple', 'Too soft'), tr('Juste', 'Just right'), tr('Trop tannique', 'Too tannic')),
        boise => (tr('Pas assez boisé', 'Not oaky enough'), tr('Juste', 'Just right'), tr('Trop boisé', 'Too oaky')),
        _ => ('', '', ''),
      };

  /// La question posée pour un axe.
  static String question(String axe) => switch (axe) {
        fraicheur => tr('Sa fraîcheur, pour vous ?', 'Its freshness, for you?'),
        douceur => tr('Sa douceur, pour vous ?', 'Its sweetness, for you?'),
        corps => tr('Son corps, pour vous ?', 'Its body, for you?'),
        tanins => tr('Ses tanins, pour vous ?', 'Its tannins, for you?'),
        boise => tr('Son boisé, pour vous ?', 'Its oak, for you?'),
        _ => '',
      };

  /// Ce qu'un palais neutre attend d'un axe (0–10) quand rien n'en est connu : un rouge
  /// est sec, un blanc presque, le corps d'un rouge dépasse celui d'un blanc.
  static double neutre(String famille, String axe) => switch (axe) {
        douceur => famille == 'rouge' ? 0.5 : 1.5,
        corps => famille == 'rouge' ? 6.0 : 4.5,
        fraicheur => famille == 'rouge' ? 5.0 : 6.0,
        tanins => 5.0,
        boise => 3.5,
        evolution => 4.0,
        _ => 5.0,
      };
}

/// Les familles de vins dont le palais s'apprend à part (V2.6 · P1).
class FamillesDeVins {
  FamillesDeVins._();
  static const rouge = 'rouge';
  static const blanc = 'blanc';
  static const toutes = [rouge, blanc];

  static String nom(String famille) =>
      famille == rouge ? tr('Rouges', 'Reds') : tr('Blancs, rosés, bulles', 'Whites, rosés, sparkling');

  /// Le nom court, là où la place manque (l'en-tête de l'empreinte).
  static String nomCourt(String famille) => famille == rouge ? tr('Rouges', 'Reds') : tr('Blancs', 'Whites');
}

/// Une plage d'un axe, de 0 à 10 : de là à là, le vin plaît.
typedef Plage = (double, double);

/// Un palais tel qu'on le montre et le compare : une famille, six axes de 0 à 10, et ce
/// qu'on sait de chacun (V2.6 · P5).
class PalaisDeFamille {
  final String famille;

  /// Chaque axe de la famille, de 0 à 10 : appris, sinon déclaré, sinon neutre.
  final Map<String, double> valeurs;

  /// Ce qu'on sait de chaque axe, de 0 (deviné) à 1 (bien établi).
  final Map<String, double> confiance;

  /// Les axes dont on sait quelque chose : appris (même par déduction) ou déclarés.
  final Set<String> connus;

  /// Ce qui plaît sur chaque axe, tiré des vins goûtés et de leurs notes (la carte des
  /// goûts, 28/10) : une plage ou plusieurs. On peut préférer les vins peu boisés et aimer
  /// encore les très boisés ; un seul point préféré ne le disait pas. Vide : on ne connaît
  /// que le point, et l'écart se mesure à lui, comme avant.
  final Map<String, List<Plage>> zones;

  const PalaisDeFamille({
    required this.famille,
    required this.valeurs,
    required this.confiance,
    this.connus = const {},
    this.zones = const {},
  });

  double valeur(String axe) => valeurs[axe] ?? AxesDuPalais.neutre(famille, axe);
  double confianceDe(String axe) => confiance[axe] ?? 0.0;
  bool connait(String axe) => connus.contains(axe);

  /// Ce que pèse, dans une plage qui plaît, l'écart au point préféré : trois dixièmes. Un
  /// vin dans la plage reste un peu moins proche qu'au cœur du goût, sans en être loin.
  static const double penteDansLesPlages = 0.3;

  /// L'écart d'un vin (sa valeur [v] sur 10) à ce palais sur un axe, signé : positif, le
  /// vin en a plus que ce qu'on préfère. Sans plage connue, l'écart au point préféré.
  /// Avec : la distance à la plage la plus proche (nulle dedans), plus trois dixièmes de
  /// l'écart au point préféré. Qui aime surtout les vins peu boisés (3) mais apprécie aussi
  /// les très boisés (7 à 9) ne voit plus un vin boisé à 8 à cinq points de son goût,
  /// mais à un et demi.
  /// Le vin (sa valeur [v] sur 10) tombe-t-il dans une plage qui plaît ?
  bool plait(String axe, double v) => (zones[axe] ?? const <Plage>[]).any((z) => v >= z.$1 && v <= z.$2);

  double ecartA(String axe, double v) {
    final prefere = valeur(axe);
    final plages = zones[axe];
    if (plages == null || plages.isEmpty) return v - prefere;
    var bord = double.infinity;
    for (final (a, b) in plages) {
      final d = v < a ? a - v : (v > b ? v - b : 0.0);
      if (d < bord) bord = d;
    }
    final ecart = bord + penteDansLesPlages * (v - prefere).abs();
    return v >= prefere ? ecart : -ecart;
  }

  /// La moyenne de ce qu'on sait des axes que montre le radar de la famille. La douceur
  /// d'un rouge ne se demande ni ne se montre : la compter tiendrait un palais des rouges
  /// à jamais « connu à 80 % ».
  double get connaissance {
    final axes = AxesDuPalais.duRadar(famille);
    return axes.fold<double>(0, (s, a) => s + confianceDe(a)) / axes.length;
  }

  Map<String, dynamic> toJson() => {
        'valeurs': {for (final e in valeurs.entries) e.key: double.parse(e.value.toStringAsFixed(1))},
        'confiance': {for (final e in confiance.entries) e.key: double.parse(e.value.toStringAsFixed(2))},
        if (connus.isNotEmpty) 'connus': connus.toList(),
        if (zones.isNotEmpty) 'zones': plagesVersJson(zones),
      };

  /// Les plages par axe, au quart de point : `{axe: [[a, b], …]}`.
  static Map<String, List<List<double>>> plagesVersJson(Map<String, List<Plage>> zones) => {
        for (final e in zones.entries)
          if (e.value.isNotEmpty)
            e.key: [
              for (final (a, b) in e.value) [(a * 4).round() / 4, (b * 4).round() / 4],
            ],
      };

  /// L'inverse de [plagesVersJson] ; ce qui ne se lit pas est ignoré.
  static Map<String, List<Plage>> plagesDepuisJson(dynamic brut) {
    if (brut is! Map) return const {};
    final sortie = <String, List<Plage>>{};
    for (final e in brut.entries) {
      if (e.value is! List) continue;
      final plages = <Plage>[
        for (final p in e.value as List)
          if (p is List && p.length == 2 && p[0] is num && p[1] is num)
            ((p[0] as num).toDouble().clamp(0.0, 10.0).toDouble(), (p[1] as num).toDouble().clamp(0.0, 10.0).toDouble()),
      ]..removeWhere((p) => p.$2 < p.$1);
      if (plages.isNotEmpty) sortie[e.key.toString()] = plages;
    }
    return sortie;
  }

  static PalaisDeFamille? fromJson(String famille, dynamic json) {
    if (json is! Map) return null;
    Map<String, double> nombres(dynamic m) => m is Map
        ? {
            for (final e in m.entries)
              if (double.tryParse(e.value.toString()) case final v?) e.key.toString(): v,
          }
        : const {};
    return PalaisDeFamille(
      famille: famille,
      valeurs: {for (final e in nombres(json['valeurs']).entries) e.key: e.value.clamp(0.0, 10.0).toDouble()},
      confiance: {for (final e in nombres(json['confiance']).entries) e.key: e.value.clamp(0.0, 1.0).toDouble()},
      connus: {for (final c in (json['connus'] as List? ?? const [])) c.toString()},
      zones: plagesDepuisJson(json['zones']),
    );
  }
}
