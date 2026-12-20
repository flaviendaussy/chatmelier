import 'aging_reference.dart';
import 'estimation_locale.dart';
import 'vins_connus/vins_connus.dart';
import 'wine_world/wine_world.dart';

/// Ce que la base de Chatmelier sait d'un vin lu sur une étiquette (11/12) : son appellation, la cuvée si
/// elle est connue, les cépages, la fenêtre de garde de nos règles, l'élevage. Le serveur la donne au
/// sommelier comme repères avant qu'il décrive le vin : il part de là au lieu de deviner, et le même vin
/// reçoit la même garde d'un scan à l'autre.
///
/// En Dart pur, sans Flutter : `tool/reference/compiler_ancre.py` la compile en JavaScript pour les
/// fonctions du serveur. Une seule implémentation des règles, dans l'app et sur le serveur.
///
/// L'entrée et la sortie sont des cartes JSON, aux clés de la lecture d'étiquette (`name`, `producer`,
/// `cuvee_parcel`, `vintage`, `wine_type`, `country`, `region`, `sub_region`, `appellation`,
/// `classification`). Rien n'est inventé : une clé est absente quand la base ne sait pas.
class AncreDuVin {
  static Map<String, Object?> calculer(Map<String, Object?> lu) {
    String? texte(String cle) {
      final v = lu[cle];
      if (v is! String) return null;
      final t = v.trim();
      return t.isEmpty ? null : t;
    }

    final nom = texte('name');
    final producteur = texte('producer');
    final cuvee = texte('cuvee_parcel');
    final type = texte('wine_type');
    final pays = texte('country');
    final region = texte('region');
    final sousRegion = texte('sub_region');
    final appellation = texte('appellation');
    final classement = texte('classification');
    final millesime = switch (lu['vintage']) {
      final int v => v,
      final num v => v.toInt(),
      final String v => int.tryParse(v.trim()),
      _ => null,
    };
    final sortie = <String, Object?>{};
    if (VinsConnus.couleurDe(type) == 'autre') return sortie;

    final trouve = VinsConnus.trouver(
        nom: nom, producteur: producteur, cuvee: cuvee, appellation: appellation, region: region, pays: pays, type: type);
    final app = trouve?.appellationDeLaFiche ??
        trouve?.appellation ??
        VinsConnus.appellation(appellation: appellation, nom: nom, region: region, pays: pays);
    if (app != null) {
      // Une entrée de la base regroupe des appellations voisines (Rosso di Montalcino sous Brunello,
      // Quincy sous Menetou-Salon) : son nom n'est donné que s'il figure sur l'étiquette. Sinon, dire
      // « Brunello » au sommelier lui ferait décrire un Brunello.
      final surLEtiquette = ' ${VinsConnus.normaliser('${appellation ?? ''} ${nom ?? ''} ${cuvee ?? ''} ${region ?? ''} ${sousRegion ?? ''}')} ';
      final sonNom = VinsConnus.normaliser(app.nom);
      sortie[sonNom.isNotEmpty && surLEtiquette.contains(' $sonNom ') ? 'appellation' : 'groupe_d_appellation'] = app.nom;
      sortie['appellation_generique'] = app.generique;
    }
    final aopEu = AopEurope.trouver(appellation: appellation, nom: nom, region: region, pays: pays);
    if (aopEu != null) {
      sortie['aop_eu_id'] = aopEu.pdoId;
      sortie['aop_eu_nom'] = aopEu.nom;
      if (aopEu.rendementMaxHl != null) sortie['aop_eu_rendement_max_hl'] = aopEu.rendementMaxHl;
    } else {
      final giMonde = GiMonde.trouver(appellation: appellation, nom: nom, region: region, pays: pays);
      if (giMonde != null) {
        sortie['gi_hors_ue_id'] = giMonde.id;
        sortie['gi_hors_ue_nom'] = giMonde.nom;
        sortie['gi_hors_ue_type'] = giMonde.type;
      }
    }
    if (trouve != null) {
      sortie['cuvee'] = trouve.vin.nom;
      if (trouve.vin.de != null) sortie['domaine'] = trouve.vin.de;
      sortie['cepages_de_la_cuvee'] = trouve.cepagesDeLaCuvee;
    }
    final cepages = VinsConnus.cepagesPour(
        nom: nom, producteur: producteur, cuvee: cuvee, appellation: appellation, region: region, pays: pays, type: type);
    if (cepages.isNotEmpty) sortie['cepages'] = cepages;

    final elevage = WineWorld.elevage(
        pays: pays,
        region: region,
        appellation: appellation,
        nom: nom,
        producteur: producteur,
        type: type,
        cuvee: cuvee,
        cepages: cepages);
    if (elevage != null) {
      sortie['elevage'] = {'contenant': elevage.contenant.name, 'mois': elevage.mois, 'impose': elevage.impose};
    }

    if (millesime != null && millesime >= 1900) {
      final d = EstimationLocale.detail(
        couleur: AgingReference.couleurDe(type),
        vintage: millesime,
        country: pays,
        region: region,
        subRegion: sousRegion,
        appellation: appellation,
        classification: classement,
        wineName: nom,
        producer: producteur,
        cuveeParcel: cuvee,
        grapes: cepages,
        wineType: type,
      );
      final p = d.profil;
      final (debut, fin, picDebut, picFin) = EstimationLocale.ordonner(
          vintage: millesime,
          debut: millesime + p.debut,
          fin: millesime + p.fin,
          picDebut: millesime + p.picDebut,
          picFin: millesime + p.picFin);
      sortie['fenetre'] = {'debut': debut, 'fin': fin, 'pic_debut': picDebut, 'pic_fin': picFin};
      sortie['fenetre_par'] = d.parLeDomaine ? 'domaine' : 'categorie';
      sortie['rang'] = d.rang.name;
      sortie['millesime'] = d.facteurMillesime > 1.0
          ? 'grande_garde'
          : d.facteurMillesime < 1.0
              ? 'precoce'
              : 'classique';
      if (d.region != null) sortie['region_de_garde'] = d.region;
    }
    return sortie;
  }
}
