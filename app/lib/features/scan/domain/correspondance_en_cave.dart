import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/bottle.dart';
import '../../journal/domain/tasting_entry.dart';

/// Retrouver un vin lu sur une étiquette dans ce qu'on a déjà (05/12) : la cave (une bouteille en stock) et le
/// journal (une dégustation). Les mêmes règles que le doublon de l'écran d'ajout, sans le format de bouteille :
/// un magnum bu compte comme la bouteille de la cave.
class CorrespondanceEnCave {
  CorrespondanceEnCave._();

  // Les accents se replient d'abord : Côte-Rôtie et Cote-Rotie, Léoville et Leoville sont le même vin.
  static String domaine(String? s) => sansAccents((s ?? '').toLowerCase())
      .replaceAll(RegExp(r'\b(domaine|chateau|maison|vignoble|vignobles|clos|cave|de|la|les|du|des|le)\b'), '')
      .replaceAll(RegExp(r'[^a-z0-9]'), '')
      .trim();

  static String nom(String? s) => sansAccents((s ?? '').toLowerCase())
      .replaceAll(RegExp(r'\b(rouge|blanc|rose|brut|sec|demi-sec|grand cru|premier cru|cru)\b'), '')
      .replaceAll(RegExp(r'[^a-z0-9]'), '')
      .trim();

  /// Les bulles avant le blanc (« Champagne Blanc de Blancs »), les doux à part.
  static String couleur(String? type) {
    final t = sansAccents((type ?? '').toLowerCase().trim());
    if (t.contains('spark') || t.contains('effervesc') || t.contains('champagne') || t.contains('mousseux') ||
        t.contains('cremant') || t.contains('prosecco') || t.contains('cava')) {
      return 'sparkling';
    }
    if (t.contains('sweet') || t.contains('dessert') || t.contains('liquoreux') || t.contains('moelleux')) return 'sweet';
    if (t.startsWith('ros')) return 'rose';
    if (t.contains('white') || t.contains('blanc')) return 'white';
    if (t.contains('red') || t.contains('rouge')) return 'red';
    return t;
  }

  /// Le même vin : même millésime (s'il est dit d'un côté), même domaine (ou le domaine dans le nom), même cuvée,
  /// et un nom presque identique.
  static bool memeVin({
    required String nom1,
    String? domaine1,
    int? millesime1,
    String? cuvee1,
    required String nom2,
    String? domaine2,
    int? millesime2,
    String? cuvee2,
  }) {
    if ((millesime1 != null || millesime2 != null) && millesime1 != millesime2) return false;
    final n1 = nom(nom1), n2 = nom(nom2);
    if (n1.isEmpty || n2.isEmpty) return false;
    final d1 = domaine(domaine1), d2 = domaine(domaine2);
    if (d1.isNotEmpty && d2.isNotEmpty) {
      var ok = d1 == d2;
      if (!ok && d1.length >= 5 && d2.length >= 5) ok = d1.contains(d2) || d2.contains(d1);
      if (!ok) return false;
    } else if (d1.isNotEmpty && !n2.contains(d1)) {
      return false;
    } else if (d2.isNotEmpty && !n1.contains(d2)) {
      return false;
    }
    final c1 = nom(cuvee1), c2 = nom(cuvee2);
    if (c1.isNotEmpty && c2.isNotEmpty && c1 != c2 && !c1.contains(c2) && !c2.contains(c1)) return false;
    if (c1.length >= 4 && c2.isEmpty && !n2.contains(c1)) return false;
    if (c2.length >= 4 && c1.isEmpty && !n1.contains(c2)) return false;
    final ecart = (n1.length - n2.length).abs();
    return n1 == n2 || (ecart <= 3 && n1.length >= 6 && n2.length >= 6 && (n1.contains(n2) || n2.contains(n1)));
  }

  /// Les bouteilles en stock de ce vin (de la même couleur, si elle est connue).
  static List<Bottle> enStock(List<Bottle> cave,
      {required String nom, String? domaine, int? millesime, String? cuvee, String? type}) {
    final teinte = couleur(type);
    return [
      for (final b in cave)
        // En cave seulement : ni bue, ni offerte, ni vendue.
        if (b.isInCellar &&
            b.quantity > 0 &&
            b.wine != null &&
            (teinte.isEmpty || couleur(b.wine!.type).isEmpty || couleur(b.wine!.type) == teinte) &&
            memeVin(
              nom1: nom,
              domaine1: domaine,
              millesime1: millesime,
              cuvee1: cuvee,
              nom2: b.wine!.name,
              domaine2: b.wine!.producer,
              millesime2: b.wine!.vintage,
              cuvee2: b.wine!.cuveeParcel,
            ))
          b,
    ];
  }

  /// La dernière fois que ce vin a été goûté (par moi), ou nulle.
  static TastingEntry? dejaGoute(List<TastingEntry> journal,
      {required String nom, String? domaine, int? millesime, String? cuvee, String? type, String? moi}) {
    final teinte = couleur(type);
    final miennes = [
      for (final e in journal)
        if (e.estDe(moi) &&
            (teinte.isEmpty || couleur(e.wineType).isEmpty || couleur(e.wineType) == teinte) &&
            memeVin(
              nom1: nom,
              domaine1: domaine,
              millesime1: millesime,
              cuvee1: cuvee,
              nom2: e.wineName ?? '',
              domaine2: e.producer,
              millesime2: e.vintage,
              cuvee2: e.cuveeParcel,
            ))
          e,
    ]..sort((a, b) => b.consumedAt.compareTo(a.consumedAt));
    return miennes.firstOrNull;
  }
}
