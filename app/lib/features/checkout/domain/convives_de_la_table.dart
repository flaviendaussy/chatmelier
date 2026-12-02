import '../../auth/domain/taste_profile.dart';
import '../../friends/domain/friend.dart';

/// Les convives d'une table « Choisir ensemble », arrivés au débouchage (audit 1.3).
///
/// Ceux qui sont déjà un profil du foyer ou un ami sont cochés d'office, sous le nom que l'écran
/// affiche ; les autres (un convive ajouté à la main, un invité venu par le QR) sont proposés :
/// un geste en fait un profil. Rien n'est créé sans ce geste.
class ConvivesDeLaTable {
  const ConvivesDeLaTable._();

  static String _cle(String nom) => nom.trim().toLowerCase();

  /// Les noms à cocher, tels que l'écran les écrit (le profil d'abord, puis l'ami).
  static Set<String> coches(List<String> convives, List<TasteProfile> profils, List<Friend> amis) => {
        for (final nom in convives)
          if (_cle(nom).isNotEmpty)
            if (profils.where((p) => !p.isPrimary && _cle(p.name) == _cle(nom)).firstOrNull case final p?)
              p.name
            else if (amis.where((a) => _cle(a.displayName) == _cle(nom)).firstOrNull case final a?)
              a.displayName,
      };

  /// Les convives sans fiche, une fois chacun, dans l'ordre de la table.
  static List<String> sansFiche(List<String> convives, List<TasteProfile> profils, List<Friend> amis) {
    final vus = <String>{};
    return [
      for (final nom in convives)
        if (_cle(nom).isNotEmpty &&
            !profils.any((p) => _cle(p.name) == _cle(nom)) &&
            !amis.any((a) => _cle(a.displayName) == _cle(nom)) &&
            vus.add(_cle(nom)))
          nom.trim(),
    ];
  }
}
