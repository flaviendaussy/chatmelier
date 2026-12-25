import '../domain/apogee.dart';
import '../domain/vin_importe.dart';
import '../domain/wine.dart';
import '../domain/wine_world/wine_world.dart';

/// Ce qu'un vin importé devient en base : sa fiche, puis sa bouteille (24/12).
///
/// La fiche part avec sa fenêtre de garde et son élevage, estimés sur l'appareil. Sans eux, l'ouverture suivante de la
/// cave les écrirait elle-même, vin par vin : plus de mille requêtes après une liste de cinq cents.
class LignesDImport {
  LignesDImport._();

  static Map<String, dynamic> fiche(ImportedWineCandidate v) {
    final saisie = v.drinkStart != null && v.drinkEnd != null;
    final vin = Wine(
      id: v.idDuVin,
      name: v.name,
      producer: v.producer,
      cuveeParcel: v.cuvee,
      type: v.type,
      country: v.country ?? '',
      region: v.region ?? '',
      subRegion: v.subRegion,
      appellation: v.appellation,
      classification: v.classification,
      vintage: v.vintage,
      alcoholPct: v.alcoholPct,
      grapes: [for (final c in v.cepages) Grape(name: c)],
      drinkStart: v.drinkStart,
      drinkEnd: v.drinkEnd,
      userOverrides: saisie ? _gardeSaisie : const [],
    );
    final fenetre = vin.vintage == null || vin.sansFenetreDeGarde ? null : vin.fenetreEffective;
    final elevage = WineWorld.elevage(
        pays: vin.country, region: vin.region, appellation: vin.appellation, nom: vin.name, producteur: vin.producer, type: vin.type, cepages: v.cepages);
    return {
      'id': v.idDuVin,
      'name': v.name,
      'vintage': v.vintage,
      'producer': v.producer,
      'cuvee_parcel': v.cuvee,
      'wine_type': v.type,
      'country': v.country,
      'region': v.region,
      'sub_region': v.subRegion,
      'appellation': v.appellation,
      'classification': v.classification,
      'alcohol_pct': v.alcoholPct,
      'grapes': [for (final g in vin.grapes) g.toJson()],
      'ideal_drinking_start': fenetre?.drinkStart ?? v.drinkStart,
      'ideal_drinking_end': fenetre?.drinkEnd ?? v.drinkEnd,
      'peak_drinking_start': fenetre?.peakStart,
      'peak_drinking_end': fenetre?.peakEnd,
      'elevage_type': elevage?.contenant.name,
      'elevage_months': elevage?.mois,
      'user_overrides': saisie ? _gardeSaisie : const <String>[],
      'external_links': {
        if (saisie) 'user_overrides': _gardeSaisie,
        if (saisie || fenetre != null)
          ...Apogee.metadonnees({if (!saisie) 'apogee_confidence': 'faible'}, source: saisie ? SourceApogee.utilisateur : SourceApogee.estimationStyle),
      },
    };
  }

  static const _gardeSaisie = ['ideal_drinking_start', 'ideal_drinking_end'];

  static Map<String, dynamic> bouteille(ImportedWineCandidate v, {required String cave, required String moi}) => {
        'id': v.idDeLaBouteille,
        'cellar_id': cave,
        'wine_id': v.idDuVin,
        'added_by': moi,
        'owner_id': moi,
        'quantity': v.quantity,
        'purchase_price': v.purchasePrice,
        'currency': v.currency,
        'purchase_location': v.purchaseLocation,
        'purchase_date': v.purchaseDate,
        'rack': v.rack,
        'shelf': v.shelf,
        'position': v.position,
        'notes': v.notes,
        'status': 'in_cellar',
        'bottle_size': v.bottleSize,
      };
}
