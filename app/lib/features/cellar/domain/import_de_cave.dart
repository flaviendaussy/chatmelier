import '../data/excel_import_service.dart';

/// Ce qu'un import a donné : les vins rangés, les bouteilles qu'ils font, et ce qui a échoué.
class ResultatDImport {
  final List<ImportedWineCandidate> ranges;
  final int bouteilles;
  final Object? erreur;

  const ResultatDImport({required this.ranges, required this.bouteilles, this.erreur});
}

/// Range dans la cave TOUS les vins retenus d'un fichier.
///
/// Jusqu'au 01/12, un compte sans « Privilège » n'en importait que quinze, puis lisait « Import
/// terminé ! » et l'écran se fermait : le reste de la cave était perdu, sans un mot. Une panne au
/// milieu laissait aussi dans la liste des vins déjà rangés, que l'essai suivant doublait.
class ImportDeCave {
  ImportDeCave._();

  /// Trois refus d'affilée : ce n'est plus un vin, c'est le réseau ou la cave. On s'arrête, et ce qui
  /// reste attend dans la liste.
  static const refusDAffilee = 3;

  static Future<ResultatDImport> ranger(
    List<ImportedWineCandidate> vins,
    Future<void> Function(ImportedWineCandidate vin) ajouter, {
    void Function(int faits)? progres,
    bool Function()? continuer,
  }) async {
    final ranges = <ImportedWineCandidate>[];
    var bouteilles = 0;
    var refus = 0;
    Object? erreur;
    for (final (i, vin) in vins.indexed) {
      if (continuer != null && !continuer()) break;
      try {
        await ajouter(vin);
        ranges.add(vin);
        bouteilles += vin.quantity;
        refus = 0;
      } catch (e) {
        erreur = e;
        if (++refus >= refusDAffilee) break;
      }
      progres?.call(i + 1);
    }
    return ResultatDImport(ranges: ranges, bouteilles: bouteilles, erreur: erreur);
  }
}
