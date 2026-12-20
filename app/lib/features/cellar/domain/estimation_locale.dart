import 'dart:math' as math;

import '../../../shared/utils/sans_accents.dart';
import 'aging_reference.dart';
import 'qualite_millesime.dart';
import 'wine_world/wine_world.dart';

/// La longévité estimée localement, en années depuis le millésime : le domaine nommé s'il est connu, sinon
/// l'appellation (jamais devinée par le cépage) et son rang, sinon la couleur ; puis la qualité du
/// millésime de la région.
///
/// En Dart pur (11/12), sans Flutter : le même code tourne dans l'app et, compilé en JavaScript, dans les
/// fonctions du serveur (`AncreDuVin`). Une seule implémentation des règles de garde, jamais deux.
class EstimationLocale {
  static AgingProfile calculer({
    required String couleur,
    required int vintage,
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    String? wineName,
    String? producer,
    String? cuveeParcel,
    List<String> grapes = const [],
    String? wineType,
  }) {
    final d = detail(
      couleur: couleur,
      vintage: vintage,
      country: country,
      region: region,
      subRegion: subRegion,
      appellation: appellation,
      classification: classification,
      wineName: wineName,
      producer: producer,
      cuveeParcel: cuveeParcel,
      grapes: grapes,
      wineType: wineType,
    );
    return d.profil;
  }

  /// Le calcul et d'où il vient : le domaine nommé ou la catégorie, son rang, le facteur du millésime.
  static ({AgingProfile profil, bool parLeDomaine, WineTier rang, double facteurMillesime, String? region}) detail({
    required String couleur,
    required int vintage,
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    String? wineName,
    String? producer,
    String? cuveeParcel,
    List<String> grapes = const [],
    String? wineType,
  }) {
    // Une fiche sans appellation la porte souvent dans son nom : « Châteauneuf-du-Pape », région « Vallée
    // du Rhône » (30/09).
    final appellationRetenue = (appellation ?? '').trim().isNotEmpty
        ? appellation
        : (WineWorld.appellationDansLeNom(wineName, pays: country) ? wineName : null);
    final regionVin = AgingReference.regionDe(
      pays: country,
      region: region,
      sousRegion: subRegion,
      appellation: appellationRetenue,
      cepages: grapes,
    );
    // Un domaine nommé prime sur sa catégorie : « Bandol » donne quinze ans, Pibarnon vingt.
    final nommee = WineWorld.reference(
      nom: wineName,
      producteur: producer,
      pays: country,
      region: region,
      appellation: appellationRetenue,
      cuvee: cuveeParcel,
    )?.longevitePour(couleur);
    final rang = AgingReference.rangDe(
      nom: wineName,
      classification: classification,
      appellation: appellation,
      producteur: producer,
      region: region,
      sousRegion: subRegion,
      cuvee: cuveeParcel,
      pays: country,
      type: wineType,
    );
    final base = nommee ??
        AgingReference.chercher(
          pays: country,
          region: region,
          sousRegion: subRegion,
          appellation: appellationRetenue,
          type: wineType,
          cepages: grapes,
        )!
            .pourRang(rang);
    final facteur = QualiteMillesime.facteur(regionVin?.id, vintage, couleur: couleur);
    var profil = base.fois(facteur, suffixe: 'millesime');
    // Plancher réglementaire de mise sur le marché (DOCG/DOCa/AOC : ex. Rioja Gran Reserva 5 ans,
    // Champagne millésimé 4 ans, Brunello 5 ans, Vin Jaune 7 ans).
    final texteNorme = sansAccents(
      '${wineName ?? ''} ${cuveeParcel ?? ''} ${classification ?? ''} ${appellationRetenue ?? ''}',
    ).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    final delaiLegal = ClassementsOfficiels.delaiLegalMinimum(
      regionId: regionVin?.id,
      couleur: couleur,
      texteNorme: texteNorme,
      rang: rang,
    );
    if (delaiLegal > profil.debut) {
      final d = delaiLegal;
      final f = math.max(profil.fin, d + 2);
      final p1 = math.max(profil.picDebut, d).clamp(d, f);
      final p2 = math.max(profil.picFin, p1).clamp(p1, f);
      profil = AgingProfile(
        id: profil.id,
        libelle: profil.libelle,
        debut: d,
        picDebut: p1,
        picFin: p2,
        fin: f,
      );
    }
    return (
      profil: profil,
      parLeDomaine: nommee != null,
      rang: rang,
      facteurMillesime: facteur,
      region: regionVin?.nom,
    );
  }

  /// Des bornes rangées : rien avant la vendange, la fin après le début, le pic dans la fenêtre (05/12).
  static (int debut, int fin, int picDebut, int picFin) ordonner(
      {required int vintage, required int debut, required int fin, required int picDebut, required int picFin}) {
    final d = math.max(debut, vintage);
    final f = math.max(fin, d);
    final p1 = picDebut.clamp(d, f);
    final p2 = math.max(picFin, p1).clamp(p1, f);
    return (d, f, p1, p2);
  }
}
