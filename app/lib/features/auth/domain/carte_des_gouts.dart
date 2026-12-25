import 'dart:math' as math;

import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../sommelier/domain/profil_du_vin.dart';
import 'palais.dart';
import 'taste_profile.dart';
import 'v3/familles_v3.dart';

/// Un vin goûté, vu depuis un axe : où il se place, et ce qu'on en a pensé.
class VinSurLAxe {
  /// Sa place sur l'axe, de 0 à 10, estimée comme pour la cave (cépages, lieu, élevage, âge
  /// le jour où il a été bu).
  final double position;

  /// Sa note, sur 10.
  final double note;
  final String nom;
  final DateTime? quand;

  /// Le vin, d'une dégustation à l'autre (`CarteDesGouts.cleDuVin`) : c'est lui qu'on
  /// corrige.
  final String cle;

  /// Sa place vient de la personne (« plus boisé que ça », son bois dit au questionnaire),
  /// pas de l'estimation.
  final bool corrige;

  /// Ce qu'il pèse dans la courbe : un favori plus qu'un autre.
  final double poids;

  const VinSurLAxe({
    required this.position,
    required this.note,
    required this.nom,
    this.quand,
    this.cle = '',
    this.corrige = false,
    this.poids = 1,
  });
}

/// Un axe de la carte des goûts (28/10) : ce qu'on aime tout le long de l'axe, plutôt qu'un
/// point.
///
/// Le radar ne disait qu'une chose par axe : « vous préférez le boisé à 3 ». Il ne disait
/// pas si un vin boisé à 8 vous déplaît, vous laisse froid ou vous plaît encore — et les
/// trois existent : on peut préférer les vins peu boisés et aimer aussi les très boisés, ou
/// n'aimer que les boisés. La courbe se lit dans les vins goûtés : chacun, à sa place sur
/// l'axe, apporte sa note à son voisinage (un point de part et d'autre). Là où aucun vin
/// ne renseigne, elle suit le palais appris — son point préféré — et le dit : on la dessine
/// pâle. Entre deux endroits qu'on aime, elle fait un plateau tant que rien ne dit le contraire
/// ([_relierLesSommets], 24/12).
class AxeDeLaCarte {
  final String famille;
  final String axe;

  /// Le point préféré du palais appris (0–10), qui tient compte des « trop » et « pas
  /// assez » dits à chaque dégustation.
  final double prefere;
  final List<VinSurLAxe> vins;

  /// Le plaisir attendu à chaque position de la grille, sur 10.
  final List<double> plaisir;

  /// Ce que les vins goûtés renseignent à chaque position, de 0 (rien, la courbe est
  /// devinée) à 1 (plusieurs vins tout près).
  final List<double> presence;

  /// À partir de quel plaisir un vin « plaît » : un quart de point sous la note moyenne de
  /// la personne, entre 6,5 et 8 — on ne note pas tous pareil, et qui met 8 à tout n'aime
  /// pas tout autant ; mais un vin noté comme d'habitude plaît.
  final double seuil;

  /// Les plages où le plaisir passe le seuil : une, deux… C'est elles que comptent les
  /// accords.
  final List<Plage> zones;

  /// Dans ce qui plaît, le plus large endroit où aucun vin n'a été goûté : là, le plateau est
  /// deviné, et on le dit. Nul quand les vins goûtés se suivent d'assez près.
  final Plage? entreDeux;

  const AxeDeLaCarte._({
    required this.famille,
    required this.axe,
    required this.prefere,
    required this.vins,
    required this.plaisir,
    required this.presence,
    required this.seuil,
    required this.zones,
    this.entreDeux,
  });

  /// La grille : tous les quarts de point, de 0 à 10.
  static const double pas = 0.25;
  static const int points = 41;
  static double position(int k) => k * pas;

  /// La largeur du voisinage d'un vin : un point de part et d'autre. Les places des vins
  /// sont estimées ; plus fin, on lirait du bruit.
  static const double largeur = 1.0;

  /// Ce que pèse le palais appris en un point qu'aucun vin ne renseigne : un peu moins
  /// qu'un vin. Il s'efface à mesure que des vins goûtés s'en approchent : là où ils
  /// parlent, c'est eux qu'on écoute (sinon un second plaisir, loin du point préféré, ne
  /// se voyait jamais).
  static const double poidsDuPalais = 0.8;

  /// À partir de combien de vins goûtés un axe a des plages qui comptent dans les accords.
  static const int vinsPourLesAccords = 3;

  factory AxeDeLaCarte.calculer({
    required String famille,
    required String axe,
    required double prefere,
    required List<VinSurLAxe> vins,
    double? moyenne,
  }) {
    final m = moyenne ?? (vins.isEmpty ? 7.0 : vins.fold<double>(0, (s, v) => s + v.note) / vins.length);
    // Sans vin pour le dire, le plaisir suit le palais appris : un peu au-dessus de la
    // moyenne à son point préféré, un peu moins de quatre cinquièmes de point en moins par
    // point d'écart.
    double aPriori(double x) => (m + 1 - 0.8 * (x - prefere).abs()).clamp(1.0, 10.0).toDouble();
    final plaisir = <double>[];
    final presence = <double>[];
    for (var k = 0; k < points; k++) {
      final x = position(k);
      var somme = 0.0;
      var masse = 0.0;
      for (final v in vins) {
        final d = (x - v.position) / largeur;
        final p = v.poids * math.exp(-d * d / 2);
        somme += p * v.note;
        masse += p;
      }
      final palais = poidsDuPalais * math.exp(-masse);
      plaisir.add((somme + palais * aPriori(x)) / (masse + palais));
      // Un vin tout près : la moitié ; trois : presque tout.
      presence.add(1 - math.exp(-masse / 1.5));
    }
    final seuil = (m - 0.25).clamp(6.5, 8.0).toDouble();
    _relierLesSommets(plaisir, seuil, vins);
    final zones = _zones(plaisir, seuil);
    return AxeDeLaCarte._(
      famille: famille,
      axe: axe,
      prefere: prefere,
      vins: vins,
      plaisir: plaisir,
      presence: presence,
      seuil: seuil,
      zones: zones,
      entreDeux: _entreDeux(zones, vins),
    );
  }

  /// Un creux se mérite (Flavien, 24/12 : « un plateau plutôt que deux gaussiennes de chaque côté »
  /// pour qui a des goûts larges).
  ///
  /// Entre deux endroits aimés, la courbe redescendait dès qu'aucun vin n'y avait été goûté : le palais
  /// appris s'y éloigne de son point préféré. Personne n'avait pourtant dit ne pas aimer l'entre-deux.
  /// Elle relie donc les deux sommets, sauf quand des vins goûtés là ont vraiment moins plu
  /// ([_creuxMerite]). Un seul vin moins aimé la creuse à moitié, sans couper la plage : il a pu déplaire
  /// pour tout autre chose.
  static void _relierLesSommets(List<double> plaisir, double seuil, List<VinSurLAxe> vins) {
    final s = _seuilAtteint(plaisir, seuil);
    final plages = _plagesAuDessus(plaisir, s);
    int sommet(Plage z) {
      var meilleur = (z.$1 / pas).round();
      for (var k = meilleur; k <= (z.$2 / pas).round(); k++) {
        if (plaisir[k] > plaisir[meilleur]) meilleur = k;
      }
      return meilleur;
    }

    for (var i = 0; i + 1 < plages.length; i++) {
      final (_, bas) = plages[i];
      final (haut, _) = plages[i + 1];
      final entre = [for (final v in vins) if (v.position > bas - pas && v.position < haut + pas) v];
      if (_creuxMerite(entre, s)) continue;
      final moinsAime = entre.any((v) => v.note < s);
      final a = sommet(plages[i]);
      final b = sommet(plages[i + 1]);
      final (depart, arrivee) = (plaisir[a], plaisir[b]);
      for (var k = a; k <= b; k++) {
        final droite = depart + (arrivee - depart) * (k - a) / (b - a);
        final relie = moinsAime ? math.max((plaisir[k] + droite) / 2, s) : droite;
        if (relie > plaisir[k]) plaisir[k] = relie;
      }
    }
  }

  /// Des vins goûtés entre deux endroits aimés disent-ils vraiment qu'on y aime moins ?
  ///
  /// Deux vins différents au moins, et un écart qui sort du bruit : au même boisé, deux notes de la même
  /// personne diffèrent couramment d'un point, pour tout autre chose. L'écart au seuil de tous les vins goûtés
  /// là, rapporté à la racine de leur nombre, doit donc atteindre deux : deux vins franchement moins aimés,
  /// ou quatre à un point sous le seuil. Ceux qui ont plu au même endroit comptent contre ; aucun ne pèse
  /// plus d'un point et demi.
  static bool _creuxMerite(List<VinSurLAxe> entre, double seuil) {
    final parVin = <Object, List<double>>{};
    for (final v in entre) {
      (parVin[v.cle.isEmpty ? v : v.cle] ??= []).add((seuil - v.note).clamp(-1.5, 1.5).toDouble());
    }
    final ecarts = [for (final l in parVin.values) l.reduce((a, b) => a + b) / l.length];
    if (ecarts.where((e) => e > 0).length < 2) return false;
    return ecarts.reduce((a, b) => a + b) / math.sqrt(ecarts.length) >= 2;
  }

  /// Dans une plage qui plaît, le plus grand écart entre deux vins goûtés qui se suivent, dès deux points et demi.
  static Plage? _entreDeux(List<Plage> zones, List<VinSurLAxe> vins) {
    Plage? large;
    for (final (a, b) in zones) {
      final places = [for (final v in vins) if (v.position >= a - pas && v.position <= b + pas) v.position]..sort();
      for (var i = 0; i + 1 < places.length; i++) {
        final ecart = places[i + 1] - places[i];
        if (ecart >= 2.5 && (large == null || ecart > large.$2 - large.$1)) large = (places[i], places[i + 1]);
      }
    }
    return large;
  }

  /// Le seuil que la courbe atteint : le sien, ou trois quarts de point sous son sommet quand rien ne
  /// le passe (qui note sévèrement).
  static double _seuilAtteint(List<double> plaisir, double seuil) {
    final sommet = plaisir.reduce(math.max);
    return sommet >= seuil ? seuil : sommet - 0.75;
  }

  static List<Plage> _plagesAuDessus(List<double> plaisir, double s) {
    final brutes = <Plage>[];
    int? debut;
    for (var k = 0; k <= points; k++) {
      final dedans = k < points && plaisir[k] >= s;
      if (dedans && debut == null) debut = k;
      if (!dedans && debut != null) {
        brutes.add((position(debut), position(k - 1)));
        debut = null;
      }
    }
    // Deux plages à moins de trois quarts de point l'une de l'autre n'en font qu'une : le
    // creux entre elles est un accident de la courbe.
    final fusion = <Plage>[];
    for (final p in brutes) {
      if (fusion.isNotEmpty && p.$1 - fusion.last.$2 <= 0.75) {
        fusion[fusion.length - 1] = (fusion.last.$1, p.$2);
      } else {
        fusion.add(p);
      }
    }
    return fusion;
  }

  static List<Plage> _zones(List<double> plaisir, double seuil) {
    var zones = _plagesAuDessus(plaisir, seuil);
    // Une plage de moins d'un demi-point, à côté d'autres, n'est qu'une bosse.
    if (zones.length > 1) zones = [for (final z in zones) if (z.$2 - z.$1 >= 0.5) z];
    if (zones.isNotEmpty) return zones;
    // Rien ne passe le seuil (qui note sévèrement) : ce qui plaît le plus, à trois quarts
    // de point près.
    return _plagesAuDessus(plaisir, plaisir.reduce(math.max) - 0.75);
  }

  /// Le plaisir attendu en [x] (0–10), entre deux points de la grille.
  double plaisirEn(double x) => _entre(plaisir, x);

  /// Ce que les vins goûtés renseignent en [x], de 0 à 1.
  double presenceEn(double x) => _entre(presence, x);

  static double _entre(List<double> grille, double x) {
    final t = (x.clamp(0.0, 10.0) / pas);
    final k = t.floor().clamp(0, points - 1);
    final k2 = math.min(k + 1, points - 1);
    final f = t - k;
    return grille[k] * (1 - f) + grille[k2] * f;
  }

  /// Ce qui plaît, en peu de mots : « 0–5 », « 1–4 · 7–9 ».
  String get plagesEnBref => zones.map((z) {
        final a = z.$1.round(), b = z.$2.round();
        return a == b ? '$a' : '$a–$b';
      }).join(' · ');

  /// Plusieurs plages qui plaisent, séparées par un creux.
  bool get plusieursPlaisirs => zones.length >= 2;

  /// L'endroit le moins aimé parmi ceux que des vins renseignent vraiment, s'il déplaît
  /// franchement (un point et demi sous le seuil) et hors de ce qui plaît.
  double? get moinsAime {
    double? ou;
    var pire = seuil - 1.5;
    for (var k = 0; k < points; k++) {
      final x = position(k);
      if (presence[k] < 0.5 || plaisir[k] > pire) continue;
      if (zones.any((z) => x >= z.$1 - 0.5 && x <= z.$2 + 0.5)) continue;
      pire = plaisir[k];
      ou = x;
    }
    return ou;
  }

  /// Ce que la courbe dit, en une ou deux phrases.
  String get phrase => phrasePour(soi: true);

  /// La même ; [soi] faux : la courbe d'un ami, dont on parle à la troisième personne.
  String phrasePour({required bool soi}) {
    if (vins.isEmpty) {
      return soi
          ? tr('Aucun vin goûté ne le dit encore : la courbe suit votre palais, deviné.',
              'No wine tasted says it yet: the curve follows your palate, guessed.')
          : tr('Aucun vin goûté ne le dit encore : la courbe suit son palais, deviné.',
              'No wine tasted says it yet: the curve follows their palate, guessed.');
    }
    String n(double x) => '${x.round()}';
    final (bas, haut) = AxesDuPalais.bouts(axe);
    String cote(Plage z) {
      final centre = (z.$1 + z.$2) / 2;
      if (centre < 4) return tr('plutôt {bout}', 'rather {bout}', {'bout': bas.toLowerCase()});
      if (centre > 6) return tr('plutôt {bout}', 'rather {bout}', {'bout': haut.toLowerCase()});
      return tr('au milieu', 'in the middle');
    }

    final String principal;
    if (plusieursPlaisirs) {
      // Les deux plages où le plaisir monte le plus.
      double sommet(Plage z) => [
            for (var k = 0; k < points; k++)
              if (position(k) >= z.$1 && position(k) <= z.$2) plaisir[k],
          ].reduce(math.max);
      final deux = ([...zones]..sort((a, b) => sommet(b).compareTo(sommet(a)))).take(2).toList()
        ..sort((a, b) => a.$1.compareTo(b.$1));
      final bornes = {'a': n(deux[0].$1), 'b': n(deux[0].$2), 'c': n(deux[1].$1), 'd': n(deux[1].$2)};
      principal = soi
          ? tr('Vous aimez deux styles : de {a} à {b}, et de {c} à {d} sur 10.', 'You like two styles: {a} to {b}, and {c} to {d} out of 10.', bornes)
          : tr('Deux styles lui plaisent : de {a} à {b}, et de {c} à {d} sur 10.', 'They like two styles: {a} to {b}, and {c} to {d} out of 10.', bornes);
    } else {
      final z = zones.first;
      final bornes = {'a': n(z.$1), 'b': n(z.$2), 'cote': cote(z)};
      if (z.$2 - z.$1 >= 6) {
        principal = soi
            ? tr('Large : de {a} à {b} sur 10, presque tout vous plaît.', 'Broad: {a} to {b} out of 10, almost anything goes.', bornes)
            : tr('Large : de {a} à {b} sur 10, presque tout lui plaît.', 'Broad: {a} to {b} out of 10, almost anything goes.', bornes);
      } else if (n(z.$1) == n(z.$2)) {
        principal = soi
            ? tr('Ce qui vous plaît : autour de {a} sur 10, {cote}.', 'What you enjoy: around {a} out of 10, {cote}.', bornes)
            : tr('Ce qui lui plaît : autour de {a} sur 10, {cote}.', 'What they enjoy: around {a} out of 10, {cote}.', bornes);
      } else {
        principal = soi
            ? tr('Ce qui vous plaît : de {a} à {b} sur 10, {cote}.', 'What you enjoy: {a} to {b} out of 10, {cote}.', bornes)
            : tr('Ce qui lui plaît : de {a} à {b} sur 10, {cote}.', 'What they enjoy: {a} to {b} out of 10, {cote}.', bornes);
      }
    }
    final suite = <String>[
      principal,
      if (entreDeux case final e?)
        tr('Entre {a} et {b}, c\'est deviné : aucun vin goûté là.', 'Between {a} and {b} it\'s a guess: no wine tasted there.',
            {'a': n(e.$1), 'b': n(e.$2)}),
      if (moinsAime case final x?) tr('Moins aimé : autour de {x}.', 'Less enjoyed: around {x}.', {'x': n(x)}),
      if (vins.length < vinsPourLesAccords) tr('Encore peu de vins pour en être sûr.', 'Still few wines to be sure.'),
    ];
    return suite.join(' ');
  }
}

/// La carte des goûts d'une personne : ses vins goûtés, à leur place sur chaque axe de
/// chaque famille, et ce qu'elle en a pensé.
class CarteDesGouts {
  CarteDesGouts._();

  /// Ce que pèse un vin favori, par rapport à un vin noté.
  static const double poidsDUnFavori = 1.5;

  /// Le même vin d'une dégustation à l'autre : son nom, son domaine et son millésime, sans
  /// accents ni casse.
  static String cleDuVin(String? nom, String? producteur, int? millesime) =>
      [nom, producteur, millesime?.toString()].map((s) => sansAccents(s ?? '').trim()).join('|');

  /// Les axes d'une famille, tirés du [journal] de la personne dont [profil] est le palais.
  /// [corrections] : les places qu'elle a données elle-même à ses vins (vin → axe → 0–10).
  ///
  /// [seulement] : les vins d'une seule des cinq familles du palais (les rosés, les bulles, les doux, les
  /// blancs secs sans eux), avec le [palais] que l'on a appris d'elle.
  static Map<String, AxeDeLaCarte> pour(
    TasteProfile profil,
    String famille,
    List<TastingEntry> journal, {
    Map<String, Map<String, double>> corrections = const {},
    Set<String> favoris = const {},
    FamilleV3? seulement,
    PalaisDeFamille? palais,
  }) {
    final depart = palais ?? profil.palaisPour(famille);
    final notes = <({ProfilDuVin vin, double note, String nom, DateTime quand, String cle, double poids})>[];
    for (final e in journal) {
      final note = e.displayRating;
      // Une bouteille défectueuse n'apprend rien des goûts ; un vin non noté non plus.
      if (note == null || !e.isUsableForTasteModel) continue;
      if (seulement != null ? VecteurVinV3.depuisDegustation(e)?.famille != seulement : TasteProfile.familleDe(e.wineType) != famille) {
        continue;
      }
      notes.add((
        vin: ProfilDuVin.deLaCave(e.enVin, le: e.consumedAt),
        note: note,
        nom: _nom(e),
        quand: e.consumedAt,
        cle: cleDuVin(e.wineName, e.producer, e.vintage),
        // Un favori pèse une fois et demie (Caro, 24/10) : on l'a dit deux fois, par la note et par
        // le cœur.
        poids: e.isFavorite || favoris.contains(e.wineId) || favoris.contains(e.bottleId) || favoris.contains(e.id) ? poidsDUnFavori : 1,
      ));
    }
    final moyenne = notes.isEmpty ? null : notes.fold<double>(0, (s, n) => s + n.note) / notes.length;
    return {
      for (final axe in AxesDuPalais.de(famille))
        axe: AxeDeLaCarte.calculer(
          famille: famille,
          axe: axe,
          prefere: depart.valeur(axe),
          moyenne: moyenne,
          vins: [
            for (final n in notes)
              if (corrections[n.cle]?[axe] case final x?)
                VinSurLAxe(position: x, note: n.note, nom: n.nom, quand: n.quand, cle: n.cle, poids: n.poids, corrige: true)
              else if (n.vin.sur10(axe) case final x?)
                VinSurLAxe(position: x, note: n.note, nom: n.nom, quand: n.quand, cle: n.cle, poids: n.poids),
          ],
        ),
    };
  }

  /// Les plages qui comptent dans les accords : celles des axes que trois vins au moins
  /// renseignent. Ailleurs, le point préféré suffit, comme avant.
  static Map<String, Map<String, List<Plage>>> zones(
    TasteProfile profil,
    List<TastingEntry> journal, {
    Map<String, Map<String, double>> corrections = const {},
    Set<String> favoris = const {},
  }) {
    final sortie = <String, Map<String, List<Plage>>>{};
    for (final famille in FamillesDeVins.toutes) {
      final axes = pour(profil, famille, journal, corrections: corrections, favoris: favoris);
      final retenues = {
        for (final e in axes.entries)
          if (e.value.vins.length >= AxeDeLaCarte.vinsPourLesAccords) e.key: e.value.zones,
      };
      if (retenues.isNotEmpty) sortie[famille] = retenues;
    }
    return sortie;
  }

  /// Le plaisir des [axes] tel que le radar le peint, de 0 à 1 à chaque point de la grille
  /// (28/10) : calé sur les extrêmes de la personne — son dixième le moins aimé à 0, son
  /// meilleur à 1 — pour que le nuage ne sature jamais, qu'elle ait goûté deux vins ou deux
  /// cents ; puis contrasté (puissance 1,5), pour que ce qu'elle adore ressorte.
  static List<List<double>> plaisirsDuNuage(List<AxeDeLaCarte> axes) {
    if (axes.isEmpty) return const [];
    final tout = [for (final a in axes) ...a.plaisir]..sort();
    final bas = tout[(0.10 * tout.length).floor()];
    final haut = math.max(tout[(0.97 * tout.length).floor() - 1], bas + 0.5);
    return [
      for (final a in axes)
        [for (final v in a.plaisir) math.pow(((v - bas) / (haut - bas)).clamp(0.0, 1.0), 1.5).toDouble()],
    ];
  }

  static String _nom(TastingEntry e) =>
      '${e.wineName ?? tr('Vin', 'Wine')}${e.vintage != null && e.vintage! > 0 ? ' ${e.vintage}' : ''}';
}
