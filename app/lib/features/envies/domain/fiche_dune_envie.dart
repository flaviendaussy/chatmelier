import '../../cellar/domain/vins_connus/vins_connus.dart';
import '../../recherche/domain/recherche_de_vin.dart';
import '../../scan/domain/scan_result.dart';
import 'envie_vin.dart';

/// La fiche qu'ouvre un vin de la liste d'envies (28/12 : « Je souhaiterais voir la fiche de ce vin »).
///
/// Du plus riche au plus simple : la fiche déjà lue sur ce téléphone, celle de la base si l'envie y est
/// rattachée, sinon ce que l'envie sait. Rien d'inventé : sans couleur, l'écran la demande.
class FicheDUneEnvie {
  FicheDUneEnvie._();

  static ScanResult? dejaLue(EnvieVin e, Iterable<ScanResult> lues) {
    final nom = VinsConnus.normaliser(e.nomLibre);
    if (nom.isEmpty) return null;
    final producteur = VinsConnus.normaliser(e.producteur ?? '');
    for (final v in lues) {
      if (VinsConnus.normaliser(v.name) != nom) continue;
      if (e.millesime != null && v.vintage != e.millesime) continue;
      final sien = VinsConnus.normaliser(v.producer ?? '');
      if (producteur.isNotEmpty && sien.isNotEmpty && sien != producteur) continue;
      return v;
    }
    return null;
  }

  /// Ce que l'envie sait, et rien de plus.
  static ScanResult minimale(EnvieVin e, String couleur) => ScanResult(
        name: e.nomLibre,
        producer: e.producteur,
        vintage: e.millesime,
        wineType: RechercheDeVin.typeDeCouleur(couleur),
        country: e.pays ?? '',
        region: e.region ?? '',
      );
}
