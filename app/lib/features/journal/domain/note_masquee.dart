import '../../../shared/utils/sans_accents.dart';
import '../../friends/domain/user_notification.dart';
import 'meme_verre.dart';
import 'tasting_entry.dart';

/// Un vin bu ensemble se note chacun pour soi : la note et les mots de l'autre ne se montrent
/// qu'après les siens (retour terrain, novembre 2026 : lue avant, la note de l'autre devient la sienne).
///
/// On ne masque que ce dont on est sûr : une dégustation des deux derniers jours, d'un autre, où je
/// suis nommé parmi les convives ou invité à noter ce vin, et que je n'ai pas encore noté.
class NoteMasquee {
  NoteMasquee._();

  static const fenetre = Duration(hours: 48);

  static String _n(String? s) => sansAccents((s ?? '').trim().toLowerCase());

  static bool pour(
    TastingEntry e, {
    required String? moi,
    String? prenom,
    Iterable<TastingEntry> miennes = const [],
    Iterable<UserNotification> invitations = const [],
    DateTime? maintenant,
  }) {
    if (moi == null || e.estDe(moi) || e.rating == null) return false;
    final t = maintenant ?? DateTime.now();
    if (t.difference(e.consumedAt) > fenetre) return false;

    final nom = e.wineName ?? '';
    final deja = MemeVerre.dejaAuJournal(miennes, nom: nom, producteur: e.producer, millesime: e.vintage, quand: e.consumedAt);
    if (deja?.rating != null) return false;

    final p = _n(prenom);
    if (p.isNotEmpty && e.coTasters.any((c) => _n(c) == p)) return true;
    return invitations.any((n) {
      final vin = n.data['vin'];
      if (n.type != 'invitation_a_noter' || vin is! Map) return false;
      if (n.createdAt.difference(e.consumedAt).abs() > MemeVerre.ecart) return false;
      final annee = vin['millesime'];
      return MemeVerre.memeVin(
        nom: nom,
        producteur: e.producer,
        millesime: e.vintage,
        autreNom: vin['nom']?.toString(),
        autreProducteur: vin['producteur']?.toString(),
        autreMillesime: annee is num ? annee.toInt() : int.tryParse('${annee ?? ''}'),
      );
    });
  }
}
