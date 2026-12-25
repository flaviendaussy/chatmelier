import 'bottle.dart';
import 'liste_de_cave.dart';
import 'vin_importe.dart';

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

  /// Cinquante vins par envoi : cinq cents en vingt requêtes, au lieu de mille une par une (24/12).
  static const tailleDUnLot = 50;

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

  /// La même chose par lots. Une coupure se retente une fois, puis l'import s'arrête et ce qui reste attend. Un lot
  /// refusé se coupe en deux jusqu'au vin fautif : un seul ne retient pas les quarante-neuf autres.
  static Future<ResultatDImport> rangerParLots(
    List<ImportedWineCandidate> vins,
    Future<void> Function(List<ImportedWineCandidate> lot) ranger, {
    required bool Function(Object erreur) estUneCoupure,
    void Function(int faits)? progres,
    bool Function()? continuer,
    Duration pause = const Duration(seconds: 2),
  }) async {
    final pile = [
      for (var i = 0; i < vins.length; i += tailleDUnLot) vins.sublist(i, (i + tailleDUnLot).clamp(0, vins.length)),
    ].reversed.toList();
    final ranges = <ImportedWineCandidate>[];
    var bouteilles = 0, faits = 0, refus = 0;
    var dejaRetente = false;
    Object? erreur;
    while (pile.isNotEmpty) {
      if (continuer != null && !continuer()) break;
      final lot = pile.removeLast();
      try {
        await ranger(lot);
        ranges.addAll(lot);
        bouteilles += lot.fold(0, (s, v) => s + v.quantity);
        faits += lot.length;
        refus = 0;
        dejaRetente = false;
        progres?.call(faits);
      } catch (e) {
        if (estUneCoupure(e)) {
          if (dejaRetente) {
            erreur = e;
            break;
          }
          dejaRetente = true;
          pile.add(lot);
          await Future<void>.delayed(pause);
        } else if (lot.length > 1) {
          pile
            ..add(lot.sublist(lot.length ~/ 2))
            ..add(lot.sublist(0, lot.length ~/ 2));
        } else {
          erreur = e;
          faits++;
          if (++refus >= refusDAffilee) break;
          progres?.call(faits);
        }
      }
    }
    return ResultatDImport(ranges: ranges, bouteilles: bouteilles, erreur: erreur);
  }
}

/// Un import déjà fait, reconnu à ses bouteilles : beaucoup, entrées à quelques secondes l'une de l'autre.
///
/// Il peut se retirer d'un geste : le 24/12, un testeur s'est retrouvé avec 173 « Unknown Wine » à effacer une par une.
class ImportPasse {
  final DateTime le;
  final List<Bottle> bouteilles;

  const ImportPasse(this.le, this.bouteilles);

  int get nombre => bouteilles.fold(0, (s, b) => s + b.quantity);

  /// Un import qui n'a pas su lire les noms.
  bool get rate => bouteilles.where((b) => ListeDeCave.sansNom(b.wine?.name)).length >= bouteilles.length * 0.2;

  /// Personne n'ajoute huit vins à la main en moins de quinze secondes chacun.
  static List<ImportPasse> trouver(Iterable<Bottle> cave, {int auMoins = 8, Duration ecart = const Duration(seconds: 15)}) {
    final parDate = [for (final b in cave) if (b.isInCellar) b]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final imports = <ImportPasse>[];
    var suite = <Bottle>[];
    void finir() {
      if (suite.length >= auMoins) imports.add(ImportPasse(suite.first.createdAt, suite));
      suite = <Bottle>[];
    }

    for (final b in parDate) {
      if (suite.isNotEmpty && b.createdAt.difference(suite.last.createdAt) > ecart) finir();
      suite.add(b);
    }
    finir();
    return imports.reversed.toList();
  }
}
