import '../../../shared/utils/sans_accents.dart';
import 'tasting_entry.dart';

/// Le même verre, noté par deux chemins (Caro, 06/11 : elle en avait deux entrées, dont une sans
/// note). Une invitation à noter et une dégustation proposée, pour le même vin, le même soir, ne
/// font qu'une ligne de journal. Le serveur suit la même règle (`accepter_degustation`, 083).
class MemeVerre {
  MemeVerre._();

  /// L'écart au-delà duquel on l'a rebu, plutôt que noté deux fois.
  static const ecart = Duration(hours: 18);

  static String _n(String? s) => sansAccents((s ?? '').trim().toLowerCase());

  static bool memeVin({
    required String nom,
    String? producteur,
    int? millesime,
    required String? autreNom,
    String? autreProducteur,
    int? autreMillesime,
  }) {
    if (_n(nom).isEmpty || _n(nom) != _n(autreNom)) return false;
    if (millesime != null && autreMillesime != null && millesime != autreMillesime) return false;
    final a = _n(producteur), b = _n(autreProducteur);
    return a.isEmpty || b.isEmpty || a == b;
  }

  /// La dégustation de ce vin déjà au journal autour de [quand] : celle qui a une note d'abord.
  static TastingEntry? dejaAuJournal(
    Iterable<TastingEntry> journal, {
    required String nom,
    String? producteur,
    int? millesime,
    required DateTime quand,
  }) {
    final trouvees = [
      for (final e in journal)
        if (e.consumedAt.difference(quand).abs() <= ecart &&
            memeVin(
                nom: nom, producteur: producteur, millesime: millesime,
                autreNom: e.wineName, autreProducteur: e.producer, autreMillesime: e.vintage))
          e,
    ];
    if (trouvees.isEmpty) return null;
    trouvees.sort((a, b) {
      if ((a.rating == null) != (b.rating == null)) return a.rating == null ? 1 : -1;
      return a.consumedAt.difference(quand).abs().compareTo(b.consumedAt.difference(quand).abs());
    });
    return trouvees.first;
  }

  /// Les convives d'une dégustation : jamais « Moi », le nom que porte son propre profil, qui ne veut
  /// rien dire chez un autre (Caro lisait « Partagé avec : Moi »).
  static List<String> convives(Iterable<String> noms) {
    final vus = <String>{};
    return [
      for (final n in noms)
        if (n.trim().isNotEmpty && !const {'moi', 'me', 'yo', 'io'}.contains(n.trim().toLowerCase()) && vus.add(n.trim().toLowerCase()))
          n.trim(),
    ];
  }
}
