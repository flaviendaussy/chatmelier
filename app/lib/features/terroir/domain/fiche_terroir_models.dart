import '../../../shared/utils/langue.dart';
import 'chroniques_millesimes.dart';
import 'fiches_cuvees_resolver.dart';

/// Archétype géologique dominant d'une appellation.
///
/// Six archétypes possèdent une coupe aquarelle dédiée (sans aucun texte incrusté,
/// pour rester exact dans toutes les langues). Les trois archétypes continentaux restants
/// (granit, argilo-calcaire/marnes sans mer, cône alluvial de vallée) utilisent un dessin
/// géologique vectoriel sur mesure afin de ne jamais afficher une mer, un volcan ou un
/// estuaire trompeur.
enum ArchetypeSol {
  volcanique,
  calcaireLittoral,
  craieKimmeridgien,
  schistesRiviere,
  galetsRoules,
  gravesEstuaire,
  granitPentes,
  argiloCalcaire,
  alluvialVallee,
}

extension ArchetypeSolX on ArchetypeSol {
  /// Chemin d'asset WebP quand une coupe aquarelle correspond fidèlement, sinon `null`
  /// (rendu vectoriel géologique exact à la place).
  String? get assetPath => switch (this) {
        ArchetypeSol.volcanique => 'assets/images/terroirs/sol_volcanique.webp',
        ArchetypeSol.calcaireLittoral => 'assets/images/terroirs/sol_calcaire_littoral.webp',
        ArchetypeSol.craieKimmeridgien => 'assets/images/terroirs/sol_craie_kimmeridgien.webp',
        ArchetypeSol.schistesRiviere => 'assets/images/terroirs/sol_schistes_riviere.webp',
        ArchetypeSol.galetsRoules => 'assets/images/terroirs/sol_galets_roules.webp',
        ArchetypeSol.gravesEstuaire => 'assets/images/terroirs/sol_graves_estuaire.webp',
        ArchetypeSol.granitPentes ||
        ArchetypeSol.argiloCalcaire ||
        ArchetypeSol.alluvialVallee =>
          null,
      };

  String get libelle => switch (this) {
        ArchetypeSol.volcanique => tr('Sols volcaniques stratifiés', 'Stratified volcanic soils'),
        ArchetypeSol.calcaireLittoral => tr('Coteaux & restanques calcaires', 'Coastal limestone terraces'),
        ArchetypeSol.craieKimmeridgien => tr('Craie & marnes calcaires marines', 'Chalk & marine limestone marl'),
        ArchetypeSol.schistesRiviere => tr('Terrasses escarpées de schistes', 'Steep slate & schist terraces'),
        ArchetypeSol.galetsRoules => tr('Galets roulés sur argile rouge', 'Rolled cobbles over red clay'),
        ArchetypeSol.gravesEstuaire => tr('Croupes de graves filtrantes', 'Draining alluvial gravel mounds'),
        ArchetypeSol.granitPentes => tr('Coteaux granitiques & arène', 'Granite slopes & granitic sand'),
        ArchetypeSol.argiloCalcaire => tr('Marnes & coteaux argilo-calcaires', 'Clay-limestone & marl hills'),
        ArchetypeSol.alluvialVallee => tr('Cônes alluviaux de vallée & piémont', 'Alluvial valley & benchland fans'),
      };
}

/// Catégorie d'une règle officielle du cahier des charges.
enum CategorieRegle {
  elevage,
  irrigation,
  vendanges,
  cepage,
  rendement,
  vinification,
  origine,
}

/// Une règle concrète et vérifiée du cahier des charges officiel d'une appellation.
class RegleAppellation {
  final CategorieRegle categorie;
  final Phrase texte;
  final Phrase? badge;

  const RegleAppellation(this.categorie, this.texte, {this.badge});
}

/// Catégorie visuelle de l'effet concret du terroir dans le verre.
enum CategorieImpact {
  tension,
  fraicheur,
  structure,
  garde,
  aromatique,
  maturite,
}

/// Pont pédagogique entre la géologie / topologie / climat et ce qu'on ressent dans le verre.
class ImpactVerre {
  final CategorieImpact categorie;
  final Phrase titre;
  final Phrase detail;

  const ImpactVerre(this.categorie, this.titre, this.detail);
}

/// Fiche encyclopédique 100 % factuelle et sourcée d'une appellation viticole.
///
/// Règle absolue : aucun champ n'est deviné. Un champ non vérifié reste `null` et n'est
/// simplement pas affiché à l'écran. Chaque fiche déclare obligatoirement [source] et
/// [verifieLe] (contrôlés par tests d'invariants).
class FicheAppellation {
  final String id;
  final String nomOfficiel;
  final String pays;
  final String region;

  /// Identifiant `WineWorld` correspondant (permet de relier aux grandes années `QualiteMillesime`).
  final String? regionWineWorldId;

  /// Mots-clés / alias normalisés permettant de faire correspondre l'appellation scannée.
  final List<String> alias;

  /// Statut officiel (ex. `AOC`, `DOCG`, `DOCa`, `AVA`, `GI`, `WO`, `Prädikatswein`).
  final String statut;

  /// Année de reconnaissance officielle si historiquement établie (ex. 1941 pour Bandol).
  final int? anneeCreation;

  /// Ordre de grandeur officiel de la surface (ex. `'~1 600 ha'`), ou `null` si incertain.
  final String? surfaceHa;

  /// Ordre de grandeur officiel du nombre de domaines/producteurs, ou `null` si incertain.
  final String? nombreDomaines;

  /// Rendement maximal réglementaire (hl/ha) si précisé ; sinon repris automatiquement d'`AopEurope`.
  final int? rendementMaxHl;

  /// Histoire courte & identité de l'appellation (2–3 phrases factuelles).
  final Phrase histoire;

  /// Règles marquantes du cahier des charges (élevage imposé, irrigation, vendanges, encépagement…).
  final List<RegleAppellation> regles;

  /// Archétype géologique vérifié, ou `null` si trop hétérogène pour une seule coupe.
  final ArchetypeSol? archetypeSol;

  /// Description précise et vérifiée des sols (ex. `'Basalte, cendres et ponces volcaniques'`).
  final Phrase solDetail;

  /// Relief / topologie notable (ex. `'Versants volcaniques en terrasses (400–1 000 m)'`).
  final Phrase? topologie;

  /// Fourchette d'altitude vérifiée à afficher en badge sur la coupe (ex. `'400–1 000 m'`).
  final String? altitude;

  /// Climat vérifié (ex. `'Méditerranéen d'altitude — fortes amplitudes jour/nuit'`).
  final Phrase climat;

  /// 2 à 3 conséquences concrètes et indiscutables dans le verre.
  final List<ImpactVerre> impactVerre;

  /// Source officielle vérifiée (ex. `'Cahier des charges INAO / eAmbrosia'`).
  final String source;

  /// Date de vérification ISO (`YYYY-MM-DD`).
  final String verifieLe;

  const FicheAppellation({
    required this.id,
    required this.nomOfficiel,
    required this.pays,
    required this.region,
    this.regionWineWorldId,
    required this.alias,
    required this.statut,
    this.anneeCreation,
    this.surfaceHa,
    this.nombreDomaines,
    this.rendementMaxHl,
    required this.histoire,
    required this.regles,
    this.archetypeSol,
    required this.solDetail,
    this.topologie,
    this.altitude,
    required this.climat,
    required this.impactVerre,
    required this.source,
    required this.verifieLe,
  });
}

/// Niveau de richesse factuelle disponible pour un vin donné.
enum NiveauDonneesTerroir {
  /// Fiche encyclopédique complète vérifiée (cahier des charges + sol + climat + impact verre).
  ficheComplete,

  /// Données factuelles issues des registres officiels (`AopEurope` eAmbrosia / `GiMonde` / `WineWorld` / `QualiteMillesime`).
  registreOfficiel,

  /// Aucune donnée d'appellation ou de région vérifiée (seul l'onglet Domaine peut être consulté si un producteur est présent).
  domaineSeul,
}

/// Résultat unifié prêt à afficher par `CarnetTerroirSheet` et les tuiles de résumé en cave/scan.
class FicheTerroirResolue {
  final NiveauDonneesTerroir niveau;
  final String titreAppellation;
  final String? sousTitreLieu;
  final String? statut;
  final int? anneeCreation;
  final String? surfaceHa;
  final String? nombreDomaines;
  final int? rendementMaxHl;
  final String? histoire;
  final List<RegleAppellation> regles;
  final ArchetypeSol? archetypeSol;
  final String? solDetail;
  final String? topologie;
  final String? altitude;
  final String? climat;
  final List<ImpactVerre> impactVerre;
  final List<String> cepagesOfficiels;
  final String? urlRegistreOfficiel;
  final String? sourceOfficielle;
  final String? regionWineWorldId;

  /// Grandes années triées décroissantes (`QualiteMillesime`), vide si non couverte.
  final List<int> grandesAnnees;

  /// Millésimes précoces triés décroissants (`QualiteMillesime`), vide si non couverte.
  final List<int> anneesPrecoces;

  /// Qualification du millésime précis de la bouteille (`grande_garde` / `classique` / `precoce` / null).
  final String? qualiteMillesimeVin;

  /// Chronique météo et style du millésime précis de la bouteille, si documenté.
  final ChroniqueMillesime? chroniqueMillesimeVin;

  /// Toutes les chroniques climatiques documentées pour cette zone (clé = année).
  final Map<int, ChroniqueMillesime> chroniquesMillesimes;

  /// Fiche vérifiée de la cuvée / du parcellaire exact si reconnu (ex. « Saint-Ferréol »).
  final FicheCuveeEmbarquee? cuveeVerifiee;

  const FicheTerroirResolue({
    required this.niveau,
    required this.titreAppellation,
    this.sousTitreLieu,
    this.statut,
    this.anneeCreation,
    this.surfaceHa,
    this.nombreDomaines,
    this.rendementMaxHl,
    this.histoire,
    this.regles = const [],
    this.archetypeSol,
    this.solDetail,
    this.topologie,
    this.altitude,
    this.climat,
    this.impactVerre = const [],
    this.cepagesOfficiels = const [],
    this.urlRegistreOfficiel,
    this.sourceOfficielle,
    this.regionWineWorldId,
    this.grandesAnnees = const [],
    this.anneesPrecoces = const [],
    this.qualiteMillesimeVin,
    this.chroniqueMillesimeVin,
    this.chroniquesMillesimes = const {},
    this.cuveeVerifiee,
  });

  bool get aOngletSolClimat =>
      (solDetail ?? '').isNotEmpty || (climat ?? '').isNotEmpty || impactVerre.isNotEmpty;

  bool get aOngletGrandesAnnees => grandesAnnees.isNotEmpty;

  bool get aDonneesAppellation => niveau != NiveauDonneesTerroir.domaineSeul;
}

/// Fiche encyclopédique vérifiée d'un domaine / château / maison viticole embarquée dans
/// l'application (accès instantané 0 ms hors-ligne, 0 €).
///
/// Règle « zéro bullshit » : uniquement des faits publics historiques, géographiques et
/// viticoles établis (aucune note de critique, aucune date ou surface inventée). Tout champ
/// incertain reste `null`. Chaque fiche porte obligatoirement [source] et [verifieLe].
class FicheDomaineEmbarquee {
  final String id;
  final String nomOfficiel;
  final List<String> alias;
  final String pays;
  final String region;
  final Phrase lieu;
  final String? anneeFondation;
  final String? surfaceHa;
  final List<Phrase> pratiques;
  final List<String> parcellesCles;
  final Phrase histoire;
  final Phrase? specificites;
  final List<int> millesimesMarquants;
  final String? urlSiteOfficiel;
  final String source;
  final String verifieLe;

  const FicheDomaineEmbarquee({
    required this.id,
    required this.nomOfficiel,
    required this.alias,
    required this.pays,
    required this.region,
    required this.lieu,
    this.anneeFondation,
    this.surfaceHa,
    this.pratiques = const [],
    this.parcellesCles = const [],
    required this.histoire,
    this.specificites,
    this.millesimesMarquants = const [],
    this.urlSiteOfficiel,
    required this.source,
    required this.verifieLe,
  });

  /// Convertit cette fiche embarquée vérifiée en [FicheDomaineCulture] prête pour l'UI.
  FicheDomaineCulture versFicheCulture() => FicheDomaineCulture(
        verifie: true,
        estBaseEmbarquee: true,
        sourceEmbarquee: source,
        nomDomaine: nomOfficiel,
        lieu: lieu.texte,
        anneeFondation: anneeFondation,
        surfaceHa: surfaceHa,
        pratiques: [for (final p in pratiques) p.texte],
        parcellesCles: parcellesCles,
        histoire: histoire.texte,
        specificites: specificites?.texte,
        millesimesMarquants: millesimesMarquants,
        sources: urlSiteOfficiel != null
            ? [(titre: nomOfficiel, url: urlSiteOfficiel!)]
            : const [],
        urlSiteDomaine: urlSiteOfficiel,
      );
}

/// Fiche culturelle d'un domaine précis : issue soit de la base vérifiée embarquée
/// (`estBaseEmbarquee == true`, 0 ms hors-ligne), soit d'une recherche vérifiée à la demande
/// (`taches-ia` → `fiche_domaine_culture`, Lot B/C).
///
/// Règle anti-hallucination : si aucune source fiable n'a été trouvée, [verifie] vaut `false`
/// et aucun texte inventé n'est affiché.
class FicheDomaineCulture {
  final bool verifie;
  final bool estBaseEmbarquee;
  final String? sourceEmbarquee;
  final String nomDomaine;
  final String? lieu;
  final String? anneeFondation;
  final String? surfaceHa;
  final List<String> pratiques;
  final List<String> parcellesCles;
  final String? histoire;
  final String? specificites;
  final List<int> millesimesMarquants;
  final List<({String titre, String url})> sources;
  final String? urlSiteDomaine;
  final Map<String, dynamic>? suggestionsGoogle;

  const FicheDomaineCulture({
    required this.verifie,
    this.estBaseEmbarquee = false,
    this.sourceEmbarquee,
    required this.nomDomaine,
    this.lieu,
    this.anneeFondation,
    this.surfaceHa,
    this.pratiques = const [],
    this.parcellesCles = const [],
    this.histoire,
    this.specificites,
    this.millesimesMarquants = const [],
    this.sources = const [],
    this.urlSiteDomaine,
    this.suggestionsGoogle,
  });

  bool get aContenuUtile =>
      verifie &&
      ((histoire ?? '').isNotEmpty ||
          (specificites ?? '').isNotEmpty ||
          pratiques.isNotEmpty ||
          parcellesCles.isNotEmpty);

  Map<String, dynamic> toJson() => {
        'verifie': verifie,
        'nom_domaine': nomDomaine,
        if (lieu != null) 'lieu': lieu,
        if (anneeFondation != null) 'annee_fondation': anneeFondation,
        if (surfaceHa != null) 'surface_ha': surfaceHa,
        'pratiques': pratiques,
        'parcelles_cles': parcellesCles,
        if (histoire != null) 'histoire': histoire,
        if (specificites != null) 'specificites': specificites,
        'millesimes_marquants': millesimesMarquants,
        'sources': [for (final s in sources) {'titre': s.titre, 'url': s.url}],
        if (urlSiteDomaine != null) 'url_site_domaine': urlSiteDomaine,
        if (suggestionsGoogle != null) 'suggestions_google': suggestionsGoogle,
      };

  static FicheDomaineCulture? lire(Object? brut, {Object? sourcesBrutes, Object? suggestionsGoogle}) {
    if (brut is! Map) return null;
    String? str(String k) {
      final v = brut[k];
      if (v is! String) return null;
      final t = v.trim();
      return t.isEmpty ? null : t;
    }

    List<String> strList(String k) {
      final v = brut[k];
      if (v is! List) return const [];
      return v.whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    }

    List<int> intList(String k) {
      final v = brut[k];
      if (v is! List) return const [];
      final out = <int>[];
      for (final x in v) {
        final n = x is int ? x : int.tryParse('$x');
        if (n != null && n >= 1900 && n <= 2030) out.add(n);
      }
      return out..sort((a, b) => b.compareTo(a));
    }

    final sBrut = sourcesBrutes ?? brut['sources'];
    final srcs = <({String titre, String url})>[];
    if (sBrut is List) {
      for (final s in sBrut) {
        if (s is Map && s['url'] is String && (s['url'] as String).startsWith('https://')) {
          final url = s['url'] as String;
          final titre = (s['titre'] is String && (s['titre'] as String).trim().isNotEmpty)
              ? (s['titre'] as String).trim()
              : url;
          srcs.add((titre: titre, url: url));
        }
      }
    }

    final sugg = suggestionsGoogle ?? brut['suggestions_google'];
    final nom = str('nom_domaine') ?? '';
    final verifie = brut['verifie'] == true && (srcs.isNotEmpty || str('url_site_domaine') != null);
    return FicheDomaineCulture(
      verifie: verifie,
      nomDomaine: nom,
      lieu: str('lieu'),
      anneeFondation: str('annee_fondation'),
      surfaceHa: str('surface_ha'),
      pratiques: strList('pratiques'),
      parcellesCles: strList('parcelles_cles'),
      histoire: str('histoire'),
      specificites: str('specificites'),
      millesimesMarquants: intList('millesimes_marquants'),
      sources: srcs,
      urlSiteDomaine: str('url_site_domaine'),
      suggestionsGoogle: sugg is Map ? Map<String, dynamic>.from(sugg) : null,
    );
  }
}
