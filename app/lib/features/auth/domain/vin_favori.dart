import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/bottle.dart';
import '../../journal/domain/tasting_entry.dart';

/// Un vin que la personne a mis en favori, qu'elle l'ait goûté, qu'il soit en cave, ou les deux.
class VinFavori {
  final String nom;
  final String? producteur;
  final int? millesime;
  final String? couleur;
  final String? lieu;

  /// Sa note la plus récente, sur 10.
  final double? note;
  final DateTime? gouteLe;

  /// Combien de bouteilles restent en cave.
  final int enCave;

  /// Les identifiants du cœur (vin, bouteille, dégustation) : les retirer tous retire le favori.
  final Set<String> cles;
  final String? bouteilleId;
  final TastingEntry? degustation;

  const VinFavori({
    required this.nom,
    this.producteur,
    this.millesime,
    this.couleur,
    this.lieu,
    this.note,
    this.gouteLe,
    this.enCave = 0,
    this.cles = const {},
    this.bouteilleId,
    this.degustation,
  });

  String get titre => '$nom${millesime != null && millesime! > 0 ? ' $millesime' : ''}';

  /// Les favoris de la personne, le plus récemment goûté d'abord, puis ceux de la cave par nom. Le
  /// même vin, goûté et en cave, ne fait qu'une ligne.
  static List<VinFavori> dresser(Set<String> favoris, {required List<TastingEntry> journal, required List<Bottle> bouteilles}) {
    final parVin = <String, VinFavori>{};
    String cle(String? nom, String? prod, int? an) => [nom, prod, an?.toString()].map((s) => sansAccents((s ?? '').trim().toLowerCase())).join('|');

    final recents = [...journal]..sort((a, b) => b.consumedAt.compareTo(a.consumedAt));
    for (final e in recents) {
      final cles = {e.wineId, e.bottleId ?? '', e.id}.where((x) => x.isNotEmpty && favoris.contains(x)).toSet();
      if (cles.isEmpty && !e.isFavorite) continue;
      final k = cle(e.wineName, e.producer, e.vintage);
      final deja = parVin[k];
      parVin[k] = VinFavori(
        nom: e.wineName ?? '',
        producteur: e.producer,
        millesime: e.vintage,
        couleur: e.wineType,
        lieu: e.appellation ?? e.region,
        note: deja?.note ?? e.displayRating,
        gouteLe: deja?.gouteLe ?? e.consumedAt,
        cles: {...?deja?.cles, ...cles},
        degustation: deja?.degustation ?? e,
      );
    }
    for (final b in bouteilles) {
      final w = b.wine;
      if (w == null || b.quantity <= 0) continue;
      final cles = {w.id, b.id}.where(favoris.contains).toSet();
      final k = cle(w.name, w.producer, w.vintage);
      final deja = parVin[k];
      if (cles.isEmpty && deja == null) continue;
      parVin[k] = VinFavori(
        nom: w.name,
        producteur: w.producer,
        millesime: w.vintage,
        couleur: w.type,
        lieu: deja?.lieu ?? w.appellation ?? (w.region.isEmpty ? null : w.region),
        note: deja?.note,
        gouteLe: deja?.gouteLe,
        enCave: (deja?.enCave ?? 0) + b.quantity,
        cles: {...?deja?.cles, ...cles},
        bouteilleId: deja?.bouteilleId ?? b.id,
        degustation: deja?.degustation,
      );
    }
    final liste = parVin.values.where((v) => v.nom.trim().isNotEmpty).toList();
    liste.sort((a, b) {
      final da = a.gouteLe, db = b.gouteLe;
      if (da != null && db != null) return db.compareTo(da);
      if (da != null) return -1;
      if (db != null) return 1;
      return sansAccents(a.nom).compareTo(sansAccents(b.nom));
    });
    return liste;
  }
}
