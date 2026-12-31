import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/aging_reference.dart';
import '../../cellar/domain/ancre_du_vin.dart';
import '../../cellar/domain/qualite_millesime.dart';
import '../../cellar/domain/terroir_geo_data.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_world/wine_world.dart';
import 'chroniques_millesimes.dart';
import 'fiche_terroir_models.dart';
import 'fiches_appellations_europe.dart';
import 'fiches_appellations_europe_v6.dart';
import 'fiches_appellations_france.dart';
import 'fiches_appellations_france_v6.dart';
import 'fiches_appellations_monde.dart';
import 'fiches_appellations_monde_v6.dart';
import 'fiches_cuvees_resolver.dart';
import 'fiches_domaines_resolver.dart';

/// Résolveur unifié et strictement factuel du Carnet Terroir.
///
/// Priorité :
/// 1. Fiche encyclopédique vérifiée (`FichesAppellations`) complétée par le registre officiel
///    (`AopEurope` eAmbrosia / `GiMonde`) et `QualiteMillesime` ;
/// 2. Repli honnête sur les registres officiels (`AopEurope` 1 177 AOP UE, `GiMonde` 149 GI hors-UE,
///    `WineWorld`, `TerroirGeoData` exact) — sans jamais inventer ni coupe géologique ni chiffre ;
/// 3. Si aucun lieu n'est reconnu mais qu'un producteur est connu : `NiveauDonneesTerroir.domaineSeul`.
class CarnetTerroirResolver {
  CarnetTerroirResolver._();

  static const List<FicheAppellation> toutesFiches = [
    ...fichesAppellationsFrance,
    ...fichesAppellationsFranceV6,
    ...fichesAppellationsEurope,
    ...fichesAppellationsEuropeV6,
    ...fichesAppellationsMonde,
    ...fichesAppellationsMondeV6,
  ];

  static final Map<String, FicheAppellation> _parId = {
    for (final f in toutesFiches) f.id: f,
  };

  /// Retrouve une fiche appellation vérifiée par son identifiant canonique (`fr_bandol`, `pt_dao`…).
  static FicheAppellation? ficheParId(String? id) => id == null ? null : _parId[id];

  static final RegExp _horsMots = RegExp(r'[^a-z0-9]+');
  static String _norm(String? s) =>
      s == null || s.isEmpty ? '' : sansAccents(s).replaceAll(_horsMots, ' ').trim();

  /// Les noms de chaque fiche, normalisés une fois : les refaire pour chaque vin de la cave coûtait
  /// des centaines de millisecondes à « À découvrir » et à l'atlas (28/12).
  static final List<(FicheAppellation, List<String>)> _aliasNormes = [
    for (final f in toutesFiches) (f, [for (final al in f.alias) _norm(al)]),
  ];

  static bool _contientMot(String textePad, String cible) => textePad.contains(' $cible ');

  static String _couleur(String? type) {
    final t = _norm(type);
    if (t.contains('sweet') || t.contains('dessert') || t.contains('liquoreux') || t.contains('moelleux')) {
      return 'sweet';
    }
    if (t.contains('fortif') || t.contains('mute') || t.contains('porto') || t.contains('port') || t.contains('sherry')) {
      return 'fortified';
    }
    if (t.contains('spark') || t.contains('champagne') || t.contains('effervescent') || t.contains('cremant')) {
      return 'sparkling';
    }
    if (t.contains('rose')) return 'rose';
    if (t.contains('white') || t.contains('blanc') || t.contains('orange')) return 'white';
    return 'red';
  }

  /// Cherche la fiche encyclopédique vérifiée la plus précise pour ces champs.
  ///
  /// Règle « zéro bullshit » : si une appellation distincte est explicitement nommée (ex.
  /// `Fitou`, `Petit Chablis`, `Valpolicella`) sans correspondre à une fiche encyclopédique,
  /// on ne retombe PAS sur le champ `region` pour éviter de coller une autre appellation.
  static FicheAppellation? trouverFiche({
    String? appellation,
    String? nom,
    String? region,
    String? sousRegion,
    String? pays,
  }) {
    final aAppellationExplicite = _norm(appellation).length >= 3 &&
        _norm(appellation) != _norm(region);
    final champs = <(String?, bool)>[
      (appellation, false),
      (sousRegion, false),
      (nom, true),
      if (!aAppellationExplicite) (region, false),
    ];
    final memePays = <String, bool>{};
    for (final (champ, strict) in champs) {
      final n = _norm(champ);
      if (n.length < 3) continue;
      final pad = ' $n ';
      FicheAppellation? meilleure;
      var bestLen = 0;
      for (final (f, alias) in _aliasNormes) {
        if (!(memePays[f.pays] ??= WineWorld.memePays(f.pays, pays))) continue;
        for (final a in alias) {
          if (a.length <= bestLen) continue;
          if (strict && a.length < 5) continue;
          if (_contientMot(pad, a)) {
            meilleure = f;
            bestLen = a.length;
          }
        }
      }
      if (meilleure != null) return meilleure;
    }
    return null;
  }

  /// Résout la fiche culturelle complète ou officielle pour un [Wine], ou `null` pour un
  /// spiritueux ou un vin sans aucune information d'origine ni de producteur.
  static FicheTerroirResolue? resoudrePourVin(Wine vin) {
    if (vin.isSpirit) return null;
    return resoudre(
      nom: vin.name,
      producteur: vin.producer,
      cuvee: vin.cuveeParcel,
      appellation: vin.appellation,
      region: vin.region,
      sousRegion: vin.subRegion,
      pays: vin.country,
      type: vin.type,
      millesime: vin.vintage,
    );
  }

  /// Résolution directe depuis des champs bruts (utilisable aussi hors modèle `Wine`, ex. au scan).
  static FicheTerroirResolue? resoudre({
    String? nom,
    String? producteur,
    String? cuvee,
    String? appellation,
    String? region,
    String? sousRegion,
    String? pays,
    String? type,
    int? millesime,
  }) {
    final couleur = _couleur(type);
    final aop = AopEurope.trouver(
      appellation: appellation,
      nom: nom,
      region: region,
      pays: pays,
    );
    var fiche = trouverFiche(
      appellation: appellation,
      nom: nom,
      region: region,
      sousRegion: sousRegion,
      pays: pays,
    );
    // Garde-fou anti-substitution (ex. « Petit Chablis » ne reçoit pas la fiche « Chablis »,
    // « Lussac-Saint-Émilion » ne reçoit pas la fiche « Saint-Émilion ») : si le registre
    // européen eAmbrosia identifie une AOP distincte dont le nom exact n'est couvert par
    // aucun alias de cette fiche, on privilégie les données exactes de l'AOP officielle.
    if (fiche != null && aop != null) {
      final nAop = _norm(aop.nom);
      final couverte = fiche.alias.any((al) {
        final a = _norm(al);
        return a == nAop || (nAop.startsWith(a) && nAop.length - a.length <= 4) || a.contains(nAop);
      });
      if (!couverte && _norm(appellation).contains(nAop)) {
        fiche = null;
      }
    }

    final aopFinal = aop ??
        AopEurope.trouver(
          appellation: fiche?.nomOfficiel,
          pays: pays ?? fiche?.pays,
        );
    final gi = aopFinal == null
        ? GiMonde.trouver(
            appellation: appellation ?? fiche?.nomOfficiel,
            nom: nom,
            region: region,
            pays: pays ?? fiche?.pays,
          )
        : null;

    final regionWW = AgingReference.regionDe(
      pays: pays ?? fiche?.pays ?? aopFinal?.pays ?? gi?.pays,
      region: region ?? fiche?.region,
      sousRegion: sousRegion,
      appellation: appellation ?? aopFinal?.nom ?? gi?.nom ?? fiche?.nomOfficiel,
    );
    final regionId = fiche?.regionWineWorldId ?? gi?.regionId ?? regionWW?.id;

    final grandes = QualiteMillesime.grandesAnnees(regionId, couleur: couleur).reversed.toList();
    final precoces = QualiteMillesime.anneesPrecoces(regionId, couleur: couleur).reversed.toList();
    final zoneMil = QualiteMillesime.zoneEffectiveDe(regionId, couleur: couleur);
    final chroniques = ChroniquesMillesimesResolver.toutesPourZone(zoneMil);
    final chroniqueVin = ChroniquesMillesimesResolver.trouver(zoneMil, millesime);
    final cuveeVerifiee = FichesCuveesResolver.trouver(
      nom: nom,
      producteur: producteur,
      cuvee: cuvee,
      pays: pays ?? fiche?.pays ?? aopFinal?.pays ?? gi?.pays,
      type: type,
    );
    String? qualMil;
    if (millesime != null && millesime >= 1900 && regionId != null) {
      final f = QualiteMillesime.facteur(regionId, millesime, couleur: couleur);
      if (f > QualiteMillesime.classique) {
        qualMil = 'grande_garde';
      } else if (f < QualiteMillesime.classique) {
        qualMil = 'precoce';
      } else if (grandes.isNotEmpty || precoces.isNotEmpty) {
        qualMil = 'classique';
      }
    }

    // 1. Fiche encyclopédique complète vérifiée.
    if (fiche != null) {
      final rendement = fiche.rendementMaxHl ?? aopFinal?.rendementMaxHl;
      final cepages = _cepagesPour(aop: aopFinal, gi: gi, regionWW: regionWW, couleur: couleur);
      final sousTitre = [
        fiche.region,
        fiche.pays,
        if (fiche.anneeCreation != null)
          tr('Reconnue en {a}', 'Recognised {a}', {'a': fiche.anneeCreation}),
      ].join(' · ');

      return FicheTerroirResolue(
        niveau: NiveauDonneesTerroir.ficheComplete,
        titreAppellation: fiche.nomOfficiel,
        sousTitreLieu: sousTitre,
        statut: fiche.statut,
        anneeCreation: fiche.anneeCreation,
        surfaceHa: fiche.surfaceHa,
        nombreDomaines: fiche.nombreDomaines,
        rendementMaxHl: rendement,
        histoire: fiche.histoire.texte,
        regles: fiche.regles,
        archetypeSol: fiche.archetypeSol,
        solDetail: fiche.solDetail.texte,
        topologie: fiche.topologie?.texte,
        altitude: fiche.altitude,
        climat: fiche.climat.texte,
        impactVerre: fiche.impactVerre,
        cepagesOfficiels: cepages,
        urlRegistreOfficiel: aopFinal?.urlEAmbrosia,
        sourceOfficielle: fiche.source,
        regionWineWorldId: regionId,
        grandesAnnees: grandes,
        anneesPrecoces: precoces,
        qualiteMillesimeVin: qualMil,
        chroniqueMillesimeVin: chroniqueVin,
        chroniquesMillesimes: chroniques,
        cuveeVerifiee: cuveeVerifiee,
      );
    }

    // 2. Repli 100 % factuel : AOP européenne eAmbrosia, GI hors-UE, ou région WineWorld.
    if (aopFinal != null || gi != null || regionWW != null) {
      final regles = <RegleAppellation>[];
      final cepages = _cepagesPour(aop: aopFinal, gi: gi, regionWW: regionWW, couleur: couleur);

      if (aopFinal != null) {
        final cats = _libelleCategoriesAop(aopFinal);
        if (cats != null) {
          final txt = tr('Catégories officielles autorisées : {c}', 'Official authorised categories: {c}', {'c': cats});
          regles.add(RegleAppellation(
            CategorieRegle.origine,
            Phrase(txt, txt),
            badge: const Phrase('eAmbrosia UE', 'EU eAmbrosia'),
          ));
        }
        if (aopFinal.rendementMaxHl != null) {
          final txt = tr('Rendement maximal du cahier des charges : {r} hl/ha',
              'Statutory maximum yield: {r} hl/ha', {'r': aopFinal.rendementMaxHl});
          regles.add(RegleAppellation(CategorieRegle.rendement, Phrase(txt, txt)));
        }
      } else if (gi != null) {
        final txt = tr('Indication géographique officielle ({t}) — {p}',
            'Official geographical indication ({t}) — {p}', {'t': gi.type, 'p': gi.pays});
        regles.add(RegleAppellation(
          CategorieRegle.origine,
          Phrase(txt, txt),
          badge: Phrase(gi.type, gi.type),
        ));
      }

      if (cepages.isNotEmpty) {
        final liste = cepages.join(', ');
        final txt = tr('Encépagement typique / officiel : {c}', 'Typical / official grape varieties: {c}', {'c': liste});
        regles.add(RegleAppellation(CategorieRegle.cepage, Phrase(txt, txt)));
      }

      final elevage = regionWW?.elevages[couleur];
      if (elevage != null && elevage.impose) {
        final lib = _libelleElevage(elevage);
        final txt = tr('Élevage minimal imposé par l\'appellation : {e}',
            'Minimum ageing required by the appellation: {e}', {'e': lib});
        regles.add(RegleAppellation(
          CategorieRegle.elevage,
          Phrase(txt, txt),
          badge: const Phrase('Imposé', 'Mandatory'),
        ));
      }

      // On ne récupère sol/climat de TerroirGeoData QUE s'il s'agit d'une correspondance précise
      // (pas d'un repli pays générique !).
      final geo = _geoExact(
        country: pays ?? aopFinal?.pays ?? gi?.pays ?? regionWW?.pays ?? '',
        region: region ?? regionWW?.nom ?? '',
        appellation: appellation ?? aopFinal?.nom ?? gi?.nom,
      );

      final titre = aopFinal != null
          ? '${aopFinal.nom} (${tr('AOP', 'PDO')})'
          : gi != null
              ? '${gi.nom} (${gi.type})'
              : regionWW!.nom;
      final paysAffiche = aopFinal?.pays ?? gi?.pays ?? regionWW?.pays;
      final source = aopFinal != null
          ? tr('Registre officiel européen eAmbrosia ({id})',
              'Official EU eAmbrosia register ({id})', {'id': aopFinal.pdoId})
          : gi != null
              ? tr('Registre officiel des indications géographiques ({id})',
                  'Official Geographical Indications register ({id})', {'id': gi.id})
              : tr('Référentiel viticole Chatmelier', 'Chatmelier wine reference');

      return FicheTerroirResolue(
        niveau: NiveauDonneesTerroir.registreOfficiel,
        titreAppellation: titre,
        sousTitreLieu: [
          if ((region ?? '').trim().isNotEmpty && _norm(region) != _norm(titre)) region!.trim(),
          if (paysAffiche != null && paysAffiche.isNotEmpty) paysAffiche,
        ].join(' · '),
        statut: aopFinal != null ? tr('AOP UE', 'EU PDO') : gi?.type,
        rendementMaxHl: aopFinal?.rendementMaxHl,
        regles: regles,
        // Jamais de coupe géologique inventée sur un repli registre !
        archetypeSol: null,
        solDetail: geo?.solAffiche,
        altitude: geo?.altitudeAffichee,
        climat: geo?.climatAffiche,
        cepagesOfficiels: cepages,
        urlRegistreOfficiel: aopFinal?.urlEAmbrosia,
        sourceOfficielle: source,
        regionWineWorldId: regionId,
        grandesAnnees: grandes,
        anneesPrecoces: precoces,
        qualiteMillesimeVin: qualMil,
        chroniqueMillesimeVin: chroniqueVin,
        chroniquesMillesimes: chroniques,
        cuveeVerifiee: cuveeVerifiee,
      );
    }

    // 3. Aucun lieu reconnu : si on connaît un producteur (ou un domaine de la base embarquée),
    // on garde au moins l'onglet Domaine.
    final domaineEmbarque = FichesDomainesResolver.trouver(
      producteur: producteur,
      nom: nom,
      pays: pays,
    );
    if ((producteur ?? '').trim().isNotEmpty || domaineEmbarque != null) {
      return FicheTerroirResolue(
        niveau: NiveauDonneesTerroir.domaineSeul,
        titreAppellation: (producteur ?? '').trim().isNotEmpty
            ? producteur!.trim()
            : domaineEmbarque!.nomOfficiel,
        sousTitreLieu: {
          if ((appellation ?? '').trim().isNotEmpty) appellation!.trim(),
          if ((region ?? '').trim().isNotEmpty) region!.trim(),
          if ((pays ?? '').trim().isNotEmpty) pays!.trim(),
        }.join(' · '),
      );
    }

    return null;
  }

  static List<String> _cepagesPour({
    required AopEuropeenne? aop,
    required GiMondeEntree? gi,
    required RegionVin? regionWW,
    required String couleur,
  }) {
    final cAop = aop?.cepagesPour(couleur) ?? const <String>[];
    if (cAop.isNotEmpty) return cAop;
    final cGi = gi?.cepagesPour(couleur) ?? const <String>[];
    if (cGi.isNotEmpty) return cGi;
    return regionWW?.cepages ?? const <String>[];
  }

  static String? _libelleCategoriesAop(AopEuropeenne aop) {
    final parts = <String>[];
    if ((aop.categories & AopEuropeenne.catTranquille) != 0) parts.add(tr('Vin tranquille', 'Still wine'));
    if ((aop.categories & AopEuropeenne.catEffervescent) != 0) parts.add(tr('Effervescent', 'Sparkling'));
    if ((aop.categories & AopEuropeenne.catDoux) != 0) parts.add(tr('Doux / liquoreux', 'Sweet'));
    if ((aop.categories & AopEuropeenne.catMute) != 0) parts.add(tr('Vin de liqueur / muté', 'Fortified'));
    return parts.isEmpty ? null : parts.join(', ');
  }

  static String _libelleElevage(Elevage e) {
    final cont = switch (e.contenant) {
      ContenantElevage.barrique => tr('barrique', 'oak barrel'),
      ContenantElevage.foudre => tr('foudre', 'large oak cask'),
      ContenantElevage.bouteille => tr('sur lattes en bouteille', 'in bottle on lees'),
      ContenantElevage.inox => tr('cuve inox', 'stainless steel'),
      ContenantElevage.beton => tr('cuve béton', 'concrete vat'),
      ContenantElevage.amphore => tr('amphore', 'amphora'),
      ContenantElevage.oeuf => tr('œuf béton', 'concrete egg'),
    };
    return '${e.mois} ${tr('mois', 'months')} ($cont)';
  }

  static TerroirGeoProfile? _geoExact({
    required String country,
    required String region,
    String? appellation,
  }) {
    if (appellation == null || appellation.trim().isEmpty) return null;
    final p = TerroirGeoResolver.trouver(
      country: country,
      region: region,
      appellation: appellation,
    );
    if (p == null || p.estUnStyle) return null;
    // Vérifie qu'on a bien reconnu l'appellation (pas un profil pays trop vague).
    final nApp = _norm(appellation);
    final nNom = _norm(p.name);
    final nProfApp = _norm(p.appellation);
    if (nApp.length >= 4 && (nNom.contains(nApp) || nProfApp.contains(nApp) || nApp.contains(nProfApp))) {
      return p;
    }
    return null;
  }
}

/// Raccourci pour vérifier si un vin mérite d'afficher les contrôles du Carnet Terroir
/// sans recalculer inutilement toute la fiche.
bool vinACarnetTerroir(Wine vin) => CarnetTerroirResolver.resoudrePourVin(vin) != null;

/// Expose aussi l'évaluation brute `AncreDuVin` si besoin de cohérence stricte sur la fenêtre.
Map<String, Object?> ancrePourVin(Wine vin) => AncreDuVin.calculer({
      'name': vin.name,
      'producer': vin.producer,
      'cuvee_parcel': vin.cuveeParcel,
      'vintage': vin.vintage,
      'wine_type': vin.type,
      'country': vin.country,
      'region': vin.region,
      'sub_region': vin.subRegion,
      'appellation': vin.appellation,
      'classification': vin.classification,
    });
