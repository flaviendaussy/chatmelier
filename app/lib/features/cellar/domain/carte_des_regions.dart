import '../../../shared/utils/langue.dart';
import '../../../shared/utils/pays.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../auth/domain/palais.dart';
import '../../auth/domain/taste_profile.dart';
import '../../sommelier/domain/taste_frontier_engine.dart';
import 'bottle.dart';
import 'styles_de_vin.dart';
import 'type_de_vin.dart';

/// Une région (ou un pays) de la cave, et sa part.
class PartDeLaCave {
  /// Une région : son nom canonique ([CarteDesRegions.nomDeRegion] le traduit). Un pays : le nom lu sur
  /// la première bouteille ([Pays.nom] le traduit).
  final String nom;
  final int bouteilles;
  final double part;
  const PartDeLaCave(this.nom, this.bouteilles, this.part);
}

/// Une grande région du vin que la cave n'a pas encore, et pourquoi y goûter.
class RegionADecouvrir {
  /// Son nom canonique, en français ; [libelle] le dit dans la langue de l'écran.
  final String nom;
  final String pays;

  /// Les mots qui la reconnaissent dans une région ou une appellation de la cave (sans accents).
  final List<String> mots;

  /// Pourquoi y goûter, en une phrase.
  final Phrase pourquoi;

  /// Les styles de [StylesDeVin] qui la représentent : ce que le palais en penserait (04/12).
  final List<String> styles;

  /// Sa proximité au palais, de 0 à 1, par le meilleur de ses styles ; nulle tant que le palais ne connaît
  /// pas la famille de ses vins.
  final double? affinite;

  const RegionADecouvrir(this.nom, this.pays, this.mots, this.pourquoi, {this.styles = const [], this.affinite});

  /// Au-delà, « Selon vos goûts » : en moyenne moins d'un point et demi d'écart sur les axes du palais.
  static const seuilProche = 0.7;

  bool get procheDuPalais => (affinite ?? 0) >= seuilProche;

  String get libelle => CarteDesRegions.nomDeRegion(nom);

  RegionADecouvrir _avec(double? a) => RegionADecouvrir(nom, pays, mots, pourquoi, styles: styles, affinite: a);
}

/// La cave vue par ses régions et ses pays (1.20.0, gardé par Flavien le 03/12) : d'où viennent les
/// bouteilles, ce qui domine, et les grandes régions classiques encore absentes — choisies d'abord hors du
/// pays qui domine, pour que les suggestions dépaysent vraiment.
///
/// 04/12 : les découvertes suivent le palais — jamais une région dont tous les vins heurtent une aversion
/// dite, et d'abord celles qui lui ressemblent. Les pays se regroupent par code (« Italy » et « Italie » ne
/// font qu'un), les régions par leurs noms connus (« Burgundy » est la Bourgogne).
class CarteDesRegions {
  final int total;
  final List<PartDeLaCave> pays;
  final List<PartDeLaCave> regions;
  final List<RegionADecouvrir> aDecouvrir;

  const CarteDesRegions({required this.total, required this.pays, required this.regions, required this.aDecouvrir});

  /// Une région au-delà de la moitié de la cave, ou un seul pays : la phrase qui le dit ; nulle sinon.
  String? get concentration {
    if (total < 6) return null;
    if (pays.length == 1) {
      return tr('Toute votre cave vient de {pays} : un vin d\'ailleurs changerait vos repères.',
          'Your whole cellar comes from {pays}: a wine from elsewhere would shift your bearings.', {'pays': Pays.nom(pays.first.nom)});
    }
    final r = regions.firstOrNull;
    if (r != null && r.part >= 0.5) {
      return tr('{region} fait {p} % de votre cave : un goût affirmé, ou une habitude ?',
          '{region} makes up {p}% of your cellar: a clear taste, or a habit?', {'region': nomDeRegion(r.nom), 'p': (r.part * 100).round()});
    }
    return null;
  }

  /// Les grandes régions classiques, d'Europe et d'ailleurs, avec les styles qui les représentent.
  static const classiques = [
    RegionADecouvrir('Bourgogne', 'France', ['bourgogne', 'burgundy', 'borgona', 'borgogna', 'chablis', 'beaujolais', 'macon'],
        Phrase('Le pinot noir et le chardonnay sur leurs terres d\'origine, parcelle par parcelle.',
            'Pinot noir and chardonnay on their home ground, plot by plot.'),
        styles: ['rouge_pinot', 'blanc_boise', 'blanc_vif']),
    RegionADecouvrir('Bordeaux', 'France', ['bordeaux', 'burdeos', 'medoc', 'saint-emilion', 'pomerol', 'graves', 'sauternes'],
        Phrase('Les grands assemblages de cabernet et de merlot, faits pour vieillir.',
            'The great cabernet and merlot blends, made to age.'),
        styles: ['rouge_bordelais', 'rouge_merlot', 'liquoreux']),
    RegionADecouvrir('Vallée du Rhône', 'France', ['rhone', 'rodano', 'chateauneuf', 'hermitage', 'cote-rotie', 'gigondas'],
        Phrase('La syrah au nord, le grenache au sud : du poivre et du soleil.',
            'Syrah in the north, grenache in the south: pepper and sunshine.'),
        styles: ['rouge_syrah_nord', 'rouge_mediterraneen', 'blanc_rhone']),
    RegionADecouvrir('Loire', 'France', ['loire', 'loira', 'sancerre', 'vouvray', 'chinon', 'muscadet', 'saumur', 'anjou'],
        Phrase('Des blancs vifs de chenin et de sauvignon, des rouges légers de cabernet franc.',
            'Crisp chenin and sauvignon whites, light cabernet franc reds.'),
        styles: ['blanc_vif', 'blanc_chenin', 'rouge_loire']),
    RegionADecouvrir('Alsace', 'France', ['alsace', 'alsacia', 'alsazia', 'elsass'],
        Phrase('Riesling, gewurztraminer, pinot gris : des blancs aromatiques, du très sec au doux.',
            'Riesling, gewurztraminer, pinot gris: aromatic whites, from bone dry to sweet.'),
        styles: ['blanc_aromatique', 'blanc_riesling']),
    RegionADecouvrir('Champagne', 'France', ['champagne', 'champana'],
        Phrase('Les bulles de référence, de l\'apéritif au repas entier.', 'The benchmark bubbles, from aperitif to a whole meal.'),
        styles: ['bulles_tradition']),
    RegionADecouvrir('Piémont', 'Italie', ['piemont', 'piedmont', 'piemonte', 'piamonte', 'barolo', 'barbaresco'],
        Phrase('Le nebbiolo, pâle et tannique, qui sent la rose et le goudron.', 'Nebbiolo, pale and tannic, smelling of roses and tar.'),
        styles: ['rouge_nebbiolo']),
    RegionADecouvrir('Toscane', 'Italie', ['toscane', 'tuscany', 'toscana', 'chianti', 'montalcino'],
        Phrase('Le sangiovese, cerise acidulée et herbes sèches, né pour la table.',
            'Sangiovese, tart cherry and dried herbs, born for the table.'),
        styles: ['rouge_toscan']),
    RegionADecouvrir('Rioja', 'Espagne', ['rioja', 'ribera'],
        Phrase('Le tempranillo élevé en fût : vanille, fruits rouges, longue garde.',
            'Oak-aged tempranillo: vanilla, red fruit, long ageing.'),
        styles: ['rouge_tempranillo']),
    RegionADecouvrir('Douro', 'Portugal', ['douro', 'porto'],
        Phrase('Des rouges denses et le porto, sur des terrasses de schiste.', 'Dense reds and port, from schist terraces.'),
        styles: ['rouge_puissant', 'vin_mute']),
    RegionADecouvrir('Moselle', 'Allemagne', ['mosel', 'moselle', 'rheingau', 'pfalz'],
        Phrase('Le riesling léger et tendu, souvent avec une pointe de sucre.', 'Light, taut riesling, often with a touch of sweetness.'),
        styles: ['blanc_riesling']),
    RegionADecouvrir('Mendoza', 'Argentine', ['mendoza'],
        Phrase('Le malbec d\'altitude : fruit noir, velours, soleil.', 'High-altitude malbec: black fruit, velvet, sunshine.'),
        styles: ['rouge_puissant']),
    RegionADecouvrir('Marlborough', 'Nouvelle-Zélande', ['marlborough'],
        Phrase('Le sauvignon blanc le plus expressif : agrumes et fruit de la passion.',
            'The most expressive sauvignon blanc: citrus and passion fruit.'),
        styles: ['blanc_aromatique', 'blanc_vif']),
  ];

  /// Les noms des grandes régions dans les langues de l'app, par nom canonique. Pas la Champagne : le
  /// catalogue espagnol traduit déjà « Champagne » par « Espumoso », pour la couleur du vin.
  static const _noms = <String, Phrase>{
    'Bourgogne': Phrase('Bourgogne', 'Burgundy'),
    'Bordeaux': Phrase('Bordeaux', 'Bordeaux'),
    'Vallée du Rhône': Phrase('Vallée du Rhône', 'Rhône Valley'),
    'Loire': Phrase('Loire', 'Loire'),
    'Alsace': Phrase('Alsace', 'Alsace'),
    'Piémont': Phrase('Piémont', 'Piedmont'),
    'Toscane': Phrase('Toscane', 'Tuscany'),
    'Moselle': Phrase('Moselle', 'Mosel'),
    'Provence': Phrase('Provence', 'Provence'),
    'Sicile': Phrase('Sicile', 'Sicily'),
    'Vénétie': Phrase('Vénétie', 'Veneto'),
    'Catalogne': Phrase('Catalogne', 'Catalonia'),
    'Savoie': Phrase('Savoie', 'Savoy'),
    'Sud-Ouest': Phrase('Sud-Ouest', 'South West France'),
  };

  /// Les noms sous lesquels une étiquette, ou un téléphone dans une autre langue, range une grande région
  /// (en minuscules, sans accents ni tirets) → son nom canonique.
  static const _alias = <String, String>{
    'bourgogne': 'Bourgogne', 'burgundy': 'Bourgogne', 'borgona': 'Bourgogne', 'borgogna': 'Bourgogne',
    'bourgogne franche comte': 'Bourgogne',
    'bordeaux': 'Bordeaux', 'burdeos': 'Bordeaux', 'bordelais': 'Bordeaux',
    'rhone': 'Vallée du Rhône', 'vallee du rhone': 'Vallée du Rhône', 'rhone valley': 'Vallée du Rhône',
    'cotes du rhone': 'Vallée du Rhône', 'northern rhone': 'Vallée du Rhône', 'southern rhone': 'Vallée du Rhône',
    'rhone nord': 'Vallée du Rhône', 'rhone sud': 'Vallée du Rhône', 'rhone septentrional': 'Vallée du Rhône',
    'rhone meridional': 'Vallée du Rhône', 'valle del rodano': 'Vallée du Rhône',
    'loire': 'Loire', 'vallee de la loire': 'Loire', 'loire valley': 'Loire', 'val de loire': 'Loire',
    'valle del loira': 'Loire', 'valle della loira': 'Loire',
    'alsace': 'Alsace', 'alsacia': 'Alsace', 'alsazia': 'Alsace', 'elsass': 'Alsace',
    'champagne': 'Champagne', 'champana': 'Champagne',
    'piemont': 'Piémont', 'piedmont': 'Piémont', 'piemonte': 'Piémont', 'piamonte': 'Piémont',
    'toscane': 'Toscane', 'tuscany': 'Toscane', 'toscana': 'Toscane',
    'rioja': 'Rioja', 'la rioja': 'Rioja',
    'douro': 'Douro', 'vale do douro': 'Douro', 'douro valley': 'Douro',
    'mosel': 'Moselle', 'moselle': 'Moselle', 'mosel saar ruwer': 'Moselle', 'mosela': 'Moselle', 'mosella': 'Moselle',
    'mendoza': 'Mendoza', 'marlborough': 'Marlborough',
    'provence': 'Provence', 'provenza': 'Provence',
    'sicile': 'Sicile', 'sicily': 'Sicile', 'sicilia': 'Sicile',
    'venetie': 'Vénétie', 'veneto': 'Vénétie',
    'catalogne': 'Catalogne', 'catalonia': 'Catalogne', 'cataluna': 'Catalogne', 'catalunya': 'Catalogne',
    'savoie': 'Savoie', 'savoy': 'Savoie', 'saboya': 'Savoie', 'savoia': 'Savoie',
    'sud ouest': 'Sud-Ouest', 'south west france': 'Sud-Ouest', 'southwest france': 'Sud-Ouest',
  };

  /// Une région de la cave dans la langue de l'écran : traduite si elle est connue, telle quelle sinon.
  static String nomDeRegion(String nom) => _noms[nom]?.texte ?? nom;

  static String _cle(String brut) =>
      sansAccents(brut).replaceAll(RegExp(r"[-'’_.]"), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Le nom canonique d'une grande région connue ; nul sinon.
  static String? regionConnue(String brut) => _alias[_cle(brut)];

  static String _clePays(String brut) => Pays.code(brut) ?? _cle(brut);

  static CarteDesRegions analyser(List<Bottle> bouteilles, {TasteProfile? profil, int combien = 3}) {
    // Par clé : (le nom montré, les bouteilles).
    final parPays = <String, (String, int)>{};
    final parRegion = <String, (String, int)>{};
    final textes = <String>[];
    var total = 0;
    void compter(Map<String, (String, int)> m, String cle, String nom, int n) {
      final avant = m[cle];
      m[cle] = (avant?.$1 ?? nom, (avant?.$2 ?? 0) + n);
    }

    for (final b in bouteilles) {
      final w = b.wine;
      if (w == null || b.quantity <= 0 || b.isConsumed || !TypeDeVin.estUnVin(w.type)) continue;
      total += b.quantity;
      final pays = w.country.trim();
      if (pays.isNotEmpty) compter(parPays, _clePays(pays), pays, b.quantity);
      final region = w.region.trim();
      if (region.isNotEmpty) {
        final connue = regionConnue(region);
        compter(parRegion, connue ?? _cle(region), connue ?? region, b.quantity);
      }
      textes.add(sansAccents('${w.region} ${w.appellation ?? ''} ${w.subRegion ?? ''} ${w.name}').toLowerCase());
    }
    List<PartDeLaCave> parts(Map<String, (String, int)> m) => [
          for (final e in m.values) PartDeLaCave(e.$1, e.$2, total == 0 ? 0 : e.$2 / total),
        ]..sort((a, b) => b.bouteilles != a.bouteilles ? b.bouteilles.compareTo(a.bouteilles) : a.nom.compareTo(b.nom));

    final pays = parts(parPays);
    final dominant = pays.isEmpty ? null : _clePays(pays.first.nom);
    bool presente(RegionADecouvrir r) => textes.any((t) => r.mots.any(t.contains));

    // Les absentes, jugées au palais : écartées si tous leurs vins heurtent une aversion, puis rangées de
    // la plus proche à la plus lointaine. Un palais inconnu les laisse dans l'ordre des classiques.
    final jugees = <(RegionADecouvrir, double?)>[];
    for (final r in classiques) {
      if (presente(r)) continue;
      if (profil == null) {
        jugees.add((r, null));
        continue;
      }
      final permis = [
        for (final id in r.styles)
          if (StylesDeVin.parId(id) case final s when !TasteFrontierEngine.heurteUneAversion(_profilDuStyle(s), profil)) s,
      ];
      if (r.styles.isNotEmpty && permis.isEmpty) continue;
      double? meilleure;
      for (final s in permis) {
        final a = affiniteDuStyle(s, profil);
        if (a != null && (meilleure == null || a > meilleure)) meilleure = a;
      }
      jugees.add((r, meilleure));
    }
    // Un tri stable : à affinité égale (ou inconnue), l'ordre des classiques.
    final ordre = [for (var i = 0; i < jugees.length; i++) (i, jugees[i])]
      ..sort((a, b) {
        final c = (b.$2.$2 ?? affiniteInconnue).compareTo(a.$2.$2 ?? affiniteInconnue);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    final absentes = [for (final (_, (r, a)) in ordre) r._avec(a)];

    // D'abord hors du pays qui domine, un pays à la fois ; puis le reste, dans le même ordre.
    final choix = <RegionADecouvrir>[];
    final paysPris = <String>{};
    for (final r in absentes) {
      if (choix.length >= combien) break;
      final cle = _clePays(r.pays);
      if (cle == dominant || paysPris.contains(cle)) continue;
      choix.add(r);
      paysPris.add(cle);
    }
    for (final r in absentes) {
      if (choix.length >= combien) break;
      if (!choix.contains(r)) choix.add(r);
    }
    return CarteDesRegions(total: total, pays: pays, regions: parts(parRegion), aDecouvrir: total == 0 ? const [] : choix);
  }

  /// Ce que vaut, pour le tri, une région dont le palais ne sait rien : le milieu.
  static const affiniteInconnue = 0.5;

  /// La proximité d'un style au palais de sa famille, de 0 à 1 : un moins l'écart moyen sur ses axes
  /// (sur 5 : deux points et demi d'écart font 0,5). Les axes connus pèsent quatre à huit fois plus que
  /// les autres, selon ce qu'on en sait. Nulle si le palais connaît moins de deux axes de la famille, ou
  /// pour un muté, qui n'a pas de famille.
  static double? affiniteDuStyle(StyleDeVin s, TasteProfile profil) {
    final famille = s.famille;
    if (famille == null) return null;
    final palais = profil.palaisPour(famille);
    if (palais.connus.length < 2) return null;
    var somme = 0.0;
    var poids = 0.0;
    for (final axe in AxesDuPalais.de(famille)) {
      final v = s.axes[axe];
      if (v == null) continue;
      final w = palais.connait(axe) ? 1.0 + palais.confianceDe(axe) : 0.25;
      somme += w * palais.ecartA(axe, v).abs();
      poids += w;
    }
    if (poids == 0) return null;
    return (1 - somme / poids / 5).clamp(0.0, 1.0).toDouble();
  }

  /// Le style vu par le garde des aversions : tous ses axes du palais, même pour un muté (un porto heurte
  /// qui fuit le sucre).
  static ProfilDeVin _profilDuStyle(StyleDeVin s) => ProfilDeVin(
        {for (final axe in AxesDuPalais.tous) if (s.axes[axe] case final v?) axe: v},
        famille: s.famille,
        estime: true,
      );
}
