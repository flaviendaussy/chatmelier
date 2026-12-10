import 'menu_wine.dart';

/// Ce que le radar de comparaison ne peut pas montrer, et qu'il doit dire (retour du 07/12 : « il y a trois
/// vins, mais seulement deux sur le radar »).
///
/// Un vin dont la carte ne dit rien du goût garde les valeurs par défaut de `MenuWineRadarMetrics` : deux
/// vins dans ce cas ont exactement le même tracé, et l'un cache l'autre. Ceux-là ne sont pas tracés ; deux
/// vins de profils (presque) identiques le sont, mais on dit qu'ils se superposent.
class RadarDeComparaison {
  /// L'écart au-dessous duquel deux tracés se confondent à l'œil, sur chaque axe (échelle 1 à 10).
  static const ecartVisible = 0.3;

  static final _parDefaut = const MenuWineRadarMetrics().toJson();

  /// La carte ne disait rien de son goût : ses mesures sont toutes celles par défaut.
  static bool sansProfil(MenuWine vin) {
    final m = vin.metrics.toJson();
    return _parDefaut.entries.every((e) => m[e.key] == e.value);
  }

  static List<double> valeurs(MenuWine vin, {required bool modeBlanc}) =>
      modeBlanc ? vin.metrics.toWhiteValues() : vin.metrics.toRedValues();

  /// Les vins qu'on trace, et ceux qu'on ne trace pas faute de profil.
  static ({List<MenuWine> traces, List<MenuWine> sansProfil}) partager(List<MenuWine> vins) => (
        traces: vins.where((w) => !sansProfil(w)).toList(),
        sansProfil: vins.where(sansProfil).toList(),
      );

  /// Les groupes de vins tracés dont les tracés se confondent (deux au moins par groupe).
  static List<List<MenuWine>> superposes(List<MenuWine> traces, {required bool modeBlanc}) {
    final groupes = <List<MenuWine>>[];
    for (final w in traces) {
      final v = valeurs(w, modeBlanc: modeBlanc);
      final g = groupes.where((g) {
        final r = valeurs(g.first, modeBlanc: modeBlanc);
        for (var i = 0; i < v.length; i++) {
          if ((v[i] - r[i]).abs() >= ecartVisible) return false;
        }
        return true;
      }).firstOrNull;
      if (g != null) {
        g.add(w);
      } else {
        groupes.add([w]);
      }
    }
    return groupes.where((g) => g.length > 1).toList();
  }
}
