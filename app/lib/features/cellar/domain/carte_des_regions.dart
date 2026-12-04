import '../../../shared/utils/langue.dart';
import '../../../shared/utils/pays.dart';
import '../../../shared/utils/sans_accents.dart';
import 'bottle.dart';
import 'type_de_vin.dart';

/// Une région (ou un pays) de la cave, et sa part.
class PartDeLaCave {
  final String nom;
  final int bouteilles;
  final double part;
  const PartDeLaCave(this.nom, this.bouteilles, this.part);
}

/// Une grande région du vin que la cave n'a pas encore, et pourquoi y goûter.
class RegionADecouvrir {
  final String nom;
  final String pays;

  /// Les mots qui la reconnaissent dans une région ou une appellation de la cave (sans accents).
  final List<String> mots;

  /// Pourquoi y goûter, en une phrase.
  final Phrase pourquoi;

  const RegionADecouvrir(this.nom, this.pays, this.mots, this.pourquoi);
}

/// La cave vue par ses régions et ses pays (1.20.0, gardé par Flavien le 03/12) : d'où viennent les
/// bouteilles, ce qui domine, et les grandes régions classiques encore absentes — choisies d'abord hors du
/// pays qui domine, pour que les suggestions dépaysent vraiment.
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
          '{region} makes up {p}% of your cellar: a clear taste, or a habit?', {'region': r.nom, 'p': (r.part * 100).round()});
    }
    return null;
  }

  /// Les grandes régions classiques, d'Europe et d'ailleurs.
  static const classiques = [
    RegionADecouvrir('Bourgogne', 'France', ['bourgogne', 'burgundy', 'chablis', 'beaujolais', 'macon'],
        Phrase('Le pinot noir et le chardonnay sur leurs terres d\'origine, parcelle par parcelle.',
            'Pinot noir and chardonnay on their home ground, plot by plot.')),
    RegionADecouvrir('Bordeaux', 'France', ['bordeaux', 'medoc', 'saint-emilion', 'pomerol', 'graves', 'sauternes'],
        Phrase('Les grands assemblages de cabernet et de merlot, faits pour vieillir.',
            'The great cabernet and merlot blends, made to age.')),
    RegionADecouvrir('Vallée du Rhône', 'France', ['rhone', 'chateauneuf', 'hermitage', 'cote-rotie', 'gigondas'],
        Phrase('La syrah au nord, le grenache au sud : du poivre et du soleil.',
            'Syrah in the north, grenache in the south: pepper and sunshine.')),
    RegionADecouvrir('Loire', 'France', ['loire', 'sancerre', 'vouvray', 'chinon', 'muscadet', 'saumur', 'anjou'],
        Phrase('Des blancs vifs de chenin et de sauvignon, des rouges légers de cabernet franc.',
            'Crisp chenin and sauvignon whites, light cabernet franc reds.')),
    RegionADecouvrir('Alsace', 'France', ['alsace'],
        Phrase('Riesling, gewurztraminer, pinot gris : des blancs aromatiques, du très sec au doux.',
            'Riesling, gewurztraminer, pinot gris: aromatic whites, from bone dry to sweet.')),
    RegionADecouvrir('Champagne', 'France', ['champagne'],
        Phrase('Les bulles de référence, de l\'apéritif au repas entier.', 'The benchmark bubbles, from aperitif to a whole meal.')),
    RegionADecouvrir('Piémont', 'Italie', ['piemont', 'piedmont', 'piemonte', 'barolo', 'barbaresco'],
        Phrase('Le nebbiolo, pâle et tannique, qui sent la rose et le goudron.', 'Nebbiolo, pale and tannic, smelling of roses and tar.')),
    RegionADecouvrir('Toscane', 'Italie', ['toscane', 'tuscany', 'toscana', 'chianti', 'montalcino'],
        Phrase('Le sangiovese, cerise acidulée et herbes sèches, né pour la table.',
            'Sangiovese, tart cherry and dried herbs, born for the table.')),
    RegionADecouvrir('Rioja', 'Espagne', ['rioja', 'ribera'],
        Phrase('Le tempranillo élevé en fût : vanille, fruits rouges, longue garde.',
            'Oak-aged tempranillo: vanilla, red fruit, long ageing.')),
    RegionADecouvrir('Douro', 'Portugal', ['douro', 'porto'],
        Phrase('Des rouges denses et le porto, sur des terrasses de schiste.', 'Dense reds and port, from schist terraces.')),
    RegionADecouvrir('Moselle', 'Allemagne', ['mosel', 'moselle', 'rheingau', 'pfalz'],
        Phrase('Le riesling léger et tendu, souvent avec une pointe de sucre.', 'Light, taut riesling, often with a touch of sweetness.')),
    RegionADecouvrir('Mendoza', 'Argentine', ['mendoza'],
        Phrase('Le malbec d\'altitude : fruit noir, velours, soleil.', 'High-altitude malbec: black fruit, velvet, sunshine.')),
    RegionADecouvrir('Marlborough', 'Nouvelle-Zélande', ['marlborough'],
        Phrase('Le sauvignon blanc le plus expressif : agrumes et fruit de la passion.',
            'The most expressive sauvignon blanc: citrus and passion fruit.')),
  ];

  static CarteDesRegions analyser(List<Bottle> bouteilles, {int combien = 3}) {
    final parPays = <String, int>{};
    final parRegion = <String, int>{};
    final textes = <String>[];
    var total = 0;
    for (final b in bouteilles) {
      final w = b.wine;
      if (w == null || b.quantity <= 0 || b.isConsumed || !TypeDeVin.estUnVin(w.type)) continue;
      total += b.quantity;
      final pays = w.country.trim();
      if (pays.isNotEmpty) parPays[pays] = (parPays[pays] ?? 0) + b.quantity;
      final region = w.region.trim();
      if (region.isNotEmpty) parRegion[region] = (parRegion[region] ?? 0) + b.quantity;
      textes.add(sansAccents('${w.region} ${w.appellation ?? ''} ${w.subRegion ?? ''} ${w.name}').toLowerCase());
    }
    List<PartDeLaCave> parts(Map<String, int> m) {
      final l = [for (final e in m.entries) PartDeLaCave(e.key, e.value, total == 0 ? 0 : e.value / total)]
        ..sort((a, b) => b.bouteilles.compareTo(a.bouteilles));
      return l;
    }

    final pays = parts(parPays);
    final dominant = pays.firstOrNull?.nom;
    bool presente(RegionADecouvrir r) => textes.any((t) => r.mots.any(t.contains));
    final absentes = [for (final r in classiques) if (!presente(r)) r];
    // D'abord hors du pays qui domine, un pays à la fois ; puis le reste, dans l'ordre des classiques.
    final choix = <RegionADecouvrir>[];
    final paysPris = <String>{};
    for (final r in absentes) {
      if (choix.length >= combien) break;
      if (r.pays == dominant || paysPris.contains(r.pays)) continue;
      choix.add(r);
      paysPris.add(r.pays);
    }
    for (final r in absentes) {
      if (choix.length >= combien) break;
      if (!choix.contains(r)) choix.add(r);
    }
    return CarteDesRegions(total: total, pays: pays, regions: parts(parRegion), aDecouvrir: total == 0 ? const [] : choix);
  }
}
