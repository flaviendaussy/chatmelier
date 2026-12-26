import 'tasting_entry.dart';

/// Les dégustations qui attendent une note (05/12) : les miennes, des [jours] derniers jours, ni notées ni
/// marquées d'un défaut (un bouchonné n'a pas à être noté), ni retirées manuellement par l'utilisateur
/// ([ignorees]), de la plus récente à la plus ancienne.
List<TastingEntry> degustationsANoter(
  List<TastingEntry> entries, {
  String? moi,
  DateTime? maintenant,
  int jours = 30,
  Set<String> ignorees = const {},
}) {
  final depuis = (maintenant ?? DateTime.now()).subtract(Duration(days: jours));
  return [
    for (final e in entries)
      if (e.estDe(moi) &&
          e.rating == null &&
          e.fault == null &&
          !ignorees.contains(e.id) &&
          !e.consumedAt.isBefore(depuis))
        e,
  ]..sort((a, b) => b.consumedAt.compareTo(a.consumedAt));
}
