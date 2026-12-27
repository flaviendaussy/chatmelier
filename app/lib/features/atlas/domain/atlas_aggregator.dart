import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../../../shared/utils/langue.dart';
import '../../../shared/utils/pays.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/terroir_geo_data.dart';
import '../../journal/domain/tasting_entry.dart';
import 'atlas_models.dart';
import 'atlas_projection.dart';

/// Accumulateur interne pour agréger les bouteilles en cave et les dégustations sur un territoire.
class _Accum {
  final String id;
  final AtlasGranularite niveau;
  String nom;
  String? sousTitre;
  double lon;
  double lat;
  int nbCave = 0;
  int nbDegust = 0;
  double sommeNotes = 0;
  int nbNotes = 0;
  final Set<String> enfants = {};
  final Set<String> domaines = {};
  final Set<int> millesimesCave = {};
  final List<AtlasVinApercu> vinsCave = [];
  final List<AtlasVinApercu> degustations = [];

  _Accum({
    required this.id,
    required this.niveau,
    required this.nom,
    this.sousTitre,
    required this.lon,
    required this.lat,
  });

  AtlasStatut get statut {
    if (nbCave > 0 && nbDegust > 0) return AtlasStatut.lesDeux;
    if (nbCave > 0) return AtlasStatut.enCave;
    if (nbDegust > 0) return AtlasStatut.goute;
    return AtlasStatut.inexplore;
  }

  double? get noteMoyenne => nbNotes == 0 ? null : sommeNotes / nbNotes;

  AtlasTerritoireStats finir() {
    vinsCave.sort((a, b) => b.quantite.compareTo(a.quantite));
    degustations.sort((a, b) => (b.note ?? 0).compareTo(a.note ?? 0));
    final domList = domaines.toList()..sort();
    return AtlasTerritoireStats(
      id: id,
      niveau: niveau,
      nom: nom,
      sousTitre: sousTitre,
      statut: statut,
      nbBouteillesCave: nbCave,
      nbDegustations: nbDegust,
      noteMoyenne: noteMoyenne,
      nbEnfants: enfants.length,
      lon: lon,
      lat: lat,
      centre: AtlasProjection.project(lon, lat),
      vinsCave: vinsCave.take(8).toList(),
      degustations: degustations.take(8).toList(),
      nomsDomaines: domList.take(8).toList(),
    );
  }
}

/// Agrège la cave et le journal de dégustation sur les 5 granularités de « Mon Atlas »
/// (`Continent → Pays → Région viticole → Appellation → Domaine`). 100 % Dart pur.
class AtlasAggregator {
  AtlasAggregator._();

  static const Map<String, ({String fr, String en, double lon, double lat})> continentsMeta = {
    'europe': (fr: 'Europe', en: 'Europe', lon: 11.0, lat: 48.0),
    'amerique_nord': (fr: 'Amérique du Nord', en: 'North America', lon: -102.0, lat: 43.0),
    'amerique_sud': (fr: 'Amérique du Sud', en: 'South America', lon: -62.0, lat: -22.0),
    'afrique': (fr: 'Afrique', en: 'Africa', lon: 20.0, lat: 4.0),
    'asie': (fr: 'Asie & Moyen-Orient', en: 'Asia & Middle East', lon: 84.0, lat: 36.0),
    'oceanie': (fr: 'Océanie', en: 'Oceania', lon: 138.0, lat: -26.0),
  };

  /// Retourne le code continent canonique d'un code pays ISO-2.
  static String? continentPourPays(String? codePays, Map<String, AtlasPaysGeom> paysGeoms) {
    if (codePays == null) return null;
    final iso2 = codePays.split('-').first;
    final geom = paysGeoms[iso2];
    if (geom != null) return geom.continent;
    const secours = {
      'FR': 'europe', 'IT': 'europe', 'ES': 'europe', 'PT': 'europe', 'DE': 'europe',
      'AT': 'europe', 'CH': 'europe', 'HU': 'europe', 'GR': 'europe', 'GB': 'europe',
      'IE': 'europe', 'SI': 'europe', 'HR': 'europe', 'RO': 'europe', 'BG': 'europe',
      'MD': 'europe', 'CY': 'europe', 'LU': 'europe', 'CZ': 'europe', 'SK': 'europe',
      'RS': 'europe', 'MK': 'europe', 'UA': 'europe', 'BE': 'europe', 'NL': 'europe',
      'DK': 'europe', 'SE': 'europe', 'PL': 'europe', 'RU': 'europe',
      'GE': 'asie', 'LB': 'asie', 'IL': 'asie', 'TR': 'asie', 'AM': 'asie',
      'CN': 'asie', 'JP': 'asie', 'IN': 'asie', 'TW': 'asie',
      'MA': 'afrique', 'TN': 'afrique', 'DZ': 'afrique', 'ZA': 'afrique',
      'US': 'amerique_nord', 'CA': 'amerique_nord', 'MX': 'amerique_nord',
      'CL': 'amerique_sud', 'AR': 'amerique_sud', 'UY': 'amerique_sud',
      'BR': 'amerique_sud', 'PE': 'amerique_sud',
      'AU': 'oceanie', 'NZ': 'oceanie',
    };
    return secours[iso2];
  }

  /// Normalise une couleur de vin en famille filtre (`red`, `white`, `rose`, `sparkling`, `sweet`).
  static String? bucketCouleur(String? rawType) {
    final t = (rawType ?? '').trim().toLowerCase();
    if (t.isEmpty) return null;
    if (t.contains('spark') || t.contains('efferv') || t.contains('champ') || t.contains('bulles')) return 'sparkling';
    if (t.contains('ros')) return 'rose';
    if (t.contains('dessert') || t.contains('sweet') || t.contains('moelleux') || t.contains('liquoreux') || t.contains('fortif') || t.contains('porto')) {
      return 'sweet';
    }
    if (t.contains('white') || t.contains('blanc') || t.contains('orange')) return 'white';
    if (t.contains('red') || t.contains('rouge')) return 'red';
    return null;
  }

  static AtlasSnapshot construire({
    required List<Bottle> bottles,
    required List<TastingEntry> tastings,
    List<AtlasPaysGeom> paysGeoms = const [],
    List<AtlasAopGeom> aopEuGeoms = const [],
    String? filtreCouleur,
    double? noteMin,
  }) {
    final paysParCode = {for (final p in paysGeoms) p.code: p};
    // Index rapide des 1 177 AOP européennes par nom normalisé (+ index par pays).
    final aopParNorm = <String, AtlasAopGeom>{};
    final aopParPays = <String, List<AtlasAopGeom>>{};
    for (final a in aopEuGeoms) {
      aopParNorm.putIfAbsent(a.nomNorm, () => a);
      (aopParPays[a.codePays] ??= []).add(a);
    }

    final accContinents = <String, _Accum>{};
    final accPays = <String, _Accum>{};
    final accRegions = <String, _Accum>{};
    final accAppellations = <String, _Accum>{};
    final accDomaines = <String, _Accum>{};
    final domaineMeta = <String, ({String? app, String? reg, String? cc, double spreadLon, double spreadLat})>{};
    final polygonesHorsEu = <String, List<Offset>>{};

    AtlasAopGeom? chercherAopEu(String? appellation, String? region, String? codePays) {
      if (aopEuGeoms.isEmpty) return null;
      for (final brut in [appellation, region]) {
        final norm = sansAccents((brut ?? '').trim()).replaceAll(RegExp(r'[\s\-]+'), ' ').trim();
        if (norm.length < 3) continue;
        // 1. Correspondance exacte
        final exact = aopParNorm[norm];
        if (exact != null && (codePays == null || exact.codePays == codePays)) return exact;
        // 2. Retirer préfixes usuels (« AOC », « AOP », « DOC », « DOCG », « DO »)
        final sansPrefixe = norm.replaceFirst(RegExp(r'^(aoc|aop|docg|doc|dop|do|igp|vdp)\s+'), '');
        if (sansPrefixe != norm) {
          final epure = aopParNorm[sansPrefixe];
          if (epure != null && (codePays == null || epure.codePays == codePays)) return epure;
        }
        // 3. Recherche par mot entier le plus long dans le pays (ex. « Pauillac Grand Cru Classé » → « Pauillac »)
        final liste = codePays != null ? (aopParPays[codePays] ?? const <AtlasAopGeom>[]) : aopEuGeoms;
        AtlasAopGeom? meilleur;
        var meilleurLen = 0;
        for (final cand in liste) {
          if (cand.nomNorm.length < 4) continue;
          final estMot = cand.nomNorm == sansPrefixe || _contientMotEntier(norm, cand.nomNorm);
          if (estMot && cand.nomNorm.length > meilleurLen) {
            meilleur = cand;
            meilleurLen = cand.nomNorm.length;
          }
        }
        if (meilleur != null) return meilleur;
      }
      return null;
    }

    void ingerer({
      required bool enCave,
      required int quantite,
      required String nomVin,
      String? producteur,
      int? millesime,
      double? note,
      String? wineType,
      String? paysBrut,
      String? regionBrute,
      String? sousRegion,
      String? appellationBrute,
    }) {
      if (filtreCouleur != null && bucketCouleur(wineType) != filtreCouleur) return;

      // 1. Résoudre le pays (via Pays.code ou inférence depuis la région viticole)
      var codePays = Pays.code(paysBrut)?.split('-').first;
      final regionDef = AtlasRegions.trouver(
        region: regionBrute,
        subRegion: sousRegion,
        appellation: appellationBrute,
        codePays: codePays,
      );
      codePays ??= regionDef?.codePays;
      final aopEu = chercherAopEu(appellationBrute, sousRegion ?? regionBrute, codePays);
      codePays ??= aopEu?.codePays;

      // Terroir de secours (hors Europe ou coordonnées fines de commune/cru, strict sans repli Pauillac)
      final terroirGeo = TerroirGeoResolver.trouver(
        country: paysBrut ?? '',
        region: regionBrute ?? '',
        subRegion: sousRegion,
        appellation: appellationBrute,
        wineType: wineType,
        wineName: nomVin,
        producer: producteur,
      );
      if (codePays == null && terroirGeo != null && terroirGeo.countryCode.isNotEmpty) {
        codePays = terroirGeo.countryCode.split('-').first.toUpperCase();
      }

      final apercu = AtlasVinApercu(
        nom: nomVin,
        producteur: producteur,
        millesime: millesime,
        quantite: quantite,
        note: note,
        enCave: enCave,
      );

      void nourrir(_Accum acc, {String? enfantId, String? domNom}) {
        if (enCave) {
          acc.nbCave += quantite;
          if (millesime != null) acc.millesimesCave.add(millesime);
          acc.vinsCave.add(apercu);
        } else {
          acc.nbDegust += 1;
          if (note != null && note > 0) {
            acc.sommeNotes += note;
            acc.nbNotes += 1;
          }
          acc.degustations.add(apercu);
        }
        if (enfantId != null) acc.enfants.add(enfantId);
        if (domNom != null && domNom.isNotEmpty) acc.domaines.add(domNom);
      }

      final prodPropre = (producteur ?? '').trim();
      final nomDomaine = prodPropre.isNotEmpty ? prodPropre : nomVin.trim();

      // 2. Continent
      final contId = continentPourPays(codePays, paysParCode);
      if (contId != null && continentsMeta.containsKey(contId)) {
        final cm = continentsMeta[contId]!;
        final acc = accContinents.putIfAbsent(
          contId,
          () => _Accum(
            id: contId,
            niveau: AtlasGranularite.continent,
            nom: tr(cm.fr, cm.en),
            lon: cm.lon,
            lat: cm.lat,
          ),
        );
        nourrir(acc, enfantId: codePays, domNom: nomDomaine);
      }

      // 3. Pays
      if (codePays != null) {
        final pGeom = paysParCode[codePays];
        final nomPays = Pays.nom(codePays);
        final acc = accPays.putIfAbsent(
          codePays,
          () => _Accum(
            id: codePays!,
            niveau: AtlasGranularite.pays,
            nom: nomPays,
            sousTitre: contId != null && continentsMeta[contId] != null
                ? tr(continentsMeta[contId]!.fr, continentsMeta[contId]!.en)
                : null,
            lon: pGeom?.lon ?? regionDef?.lon ?? terroirGeo?.center.longitude ?? 0,
            lat: pGeom?.lat ?? regionDef?.lat ?? terroirGeo?.center.latitude ?? 0,
          ),
        );
        nourrir(acc, enfantId: regionDef?.id ?? aopEu?.id, domNom: nomDomaine);
      }

      // 4. Région viticole
      if (regionDef != null) {
        final nomPays = Pays.nom(regionDef.codePays);
        final acc = accRegions.putIfAbsent(
          regionDef.id,
          () => _Accum(
            id: regionDef.id,
            niveau: AtlasGranularite.region,
            nom: regionDef.nomAffiche,
            sousTitre: nomPays,
            lon: regionDef.lon,
            lat: regionDef.lat,
          ),
        );
        nourrir(acc, enfantId: aopEu?.id ?? appellationBrute, domNom: nomDomaine);
      }

      // 5. Appellation (vrai polygone EU PDO en priorité, sinon terroir géolocalisé hors EU)
      String? appId;
      String? appNom;
      double? baseLon;
      double? baseLat;
      double spreadLon = 0.08;
      double spreadLat = 0.05;

      if (aopEu != null) {
        appId = aopEu.id;
        appNom = aopEu.nom;
        baseLon = aopEu.lon;
        baseLat = aopEu.lat;
        spreadLon = ((aopEu.maxLon - aopEu.minLon) * 0.28).clamp(0.02, 0.35);
        spreadLat = ((aopEu.maxLat - aopEu.minLat) * 0.28).clamp(0.015, 0.25);
        final sousTitreParts = [
          if (regionDef != null) regionDef.nomAffiche,
          Pays.nom(aopEu.codePays),
        ];
        final acc = accAppellations.putIfAbsent(
          appId,
          () => _Accum(
            id: appId!,
            niveau: AtlasGranularite.appellation,
            nom: aopEu.nom,
            sousTitre: sousTitreParts.isEmpty ? null : sousTitreParts.join(' · '),
            lon: aopEu.lon,
            lat: aopEu.lat,
          ),
        );
        nourrir(acc, enfantId: nomDomaine.isNotEmpty ? sansAccents(nomDomaine) : null, domNom: nomDomaine);
      } else if (terroirGeo != null && !terroirGeo.estUnStyle) {
        appId = 'geo:${terroirGeo.id}';
        appNom = terroirGeo.appellation.trim().isNotEmpty ? terroirGeo.appellation : terroirGeo.nomAffiche;
        baseLon = terroirGeo.center.longitude;
        baseLat = terroirGeo.center.latitude;
        spreadLon = 0.14;
        spreadLat = 0.09;
        polygonesHorsEu.putIfAbsent(appId, () => _polygoneOrganique(appId!, baseLon!, baseLat!, 0.22, 0.14));
        final sousTitreParts = [
          if (regionDef != null) regionDef.nomAffiche else if (terroirGeo.region.isNotEmpty) terroirGeo.region,
          if (codePays != null) Pays.nom(codePays),
        ];
        final acc = accAppellations.putIfAbsent(
          appId,
          () => _Accum(
            id: appId!,
            niveau: AtlasGranularite.appellation,
            nom: appNom!,
            sousTitre: sousTitreParts.isEmpty ? null : sousTitreParts.join(' · '),
            lon: baseLon!,
            lat: baseLat!,
          ),
        );
        nourrir(acc, enfantId: nomDomaine.isNotEmpty ? sansAccents(nomDomaine) : null, domNom: nomDomaine);
      } else if (regionDef != null) {
        // Repli hors Europe / appellation non référencée individuellement : on crée une silhouette
        // organique centrée sur la région viticole afin que le terroir ne disparaisse jamais en zoomant sur AOP.
        final appLibelle = (appellationBrute ?? '').trim().isNotEmpty
            ? appellationBrute!.trim()
            : regionDef.nomAffiche;
        final cleApp = sansAccents(appLibelle).replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
        appId = 'reg:${regionDef.id}:${cleApp.isNotEmpty ? cleApp : regionDef.id}';
        appNom = appLibelle;
        baseLon = regionDef.lon;
        baseLat = regionDef.lat;
        spreadLon = 0.20;
        spreadLat = 0.14;
        polygonesHorsEu.putIfAbsent(
          appId,
          () => _polygoneOrganique(appId!, baseLon!, baseLat!, math.max(0.32, regionDef.rxLon * 0.42), math.max(0.22, regionDef.ryLat * 0.42)),
        );
        final acc = accAppellations.putIfAbsent(
          appId,
          () => _Accum(
            id: appId!,
            niveau: AtlasGranularite.appellation,
            nom: appNom!,
            sousTitre: '${regionDef.nomAffiche} · ${Pays.nom(regionDef.codePays)}',
            lon: baseLon!,
            lat: baseLat!,
          ),
        );
        nourrir(acc, enfantId: nomDomaine.isNotEmpty ? sansAccents(nomDomaine) : null, domNom: nomDomaine);
      }

      // 6. Domaine (placé dans son appellation ou sa région, avec dispersion en spirale dorée)
      baseLon ??= regionDef?.lon ?? (codePays != null ? paysParCode[codePays]?.lon : null);
      baseLat ??= regionDef?.lat ?? (codePays != null ? paysParCode[codePays]?.lat : null);
      if (baseLon != null && baseLat != null && nomDomaine.isNotEmpty) {
        final domCle = '${sansAccents(nomDomaine)}|${appId ?? regionDef?.id ?? codePays ?? ''}';
        final acc = accDomaines.putIfAbsent(
          domCle,
          () => _Accum(
            id: domCle,
            niveau: AtlasGranularite.domaine,
            nom: nomDomaine,
            sousTitre: appNom ?? regionDef?.nomAffiche,
            lon: baseLon!,
            lat: baseLat!,
          ),
        );
        domaineMeta.putIfAbsent(
          domCle,
          () => (
            app: appNom ?? appellationBrute,
            reg: regionDef?.nomAffiche ?? regionBrute,
            cc: codePays,
            spreadLon: spreadLon,
            spreadLat: spreadLat,
          ),
        );
        nourrir(acc);
      }
    }

    // Quand un filtre de note minimale est actif (ex. ≥ 8/10 ou ≥ 9/10), on ne retient
    // que les dégustations qui atteignent ce seuil et les bouteilles en cave dont le vin
    // a déjà reçu cette note.
    final vinsEligiblesNote = noteMin == null
        ? null
        : <String>{
            for (final t in tastings)
              if (t.displayRating != null && t.displayRating! >= noteMin && t.wineId.isNotEmpty) t.wineId,
          };

    // Ingestion de la cave (bouteilles actives uniquement)
    for (final b in bottles) {
      if (!b.isInCellar || b.quantity <= 0 || b.wine == null) continue;
      if (vinsEligiblesNote != null && !vinsEligiblesNote.contains(b.wineId)) continue;
      final w = b.wine!;
      ingerer(
        enCave: true,
        quantite: b.quantity,
        nomVin: w.name,
        producteur: w.producer,
        millesime: w.vintage,
        wineType: w.type,
        paysBrut: w.country,
        regionBrute: w.region,
        sousRegion: w.subRegion,
        appellationBrute: w.appellation,
      );
    }

    // Ingestion du journal de dégustation
    for (final t in tastings) {
      if (noteMin != null && (t.displayRating == null || t.displayRating! < noteMin)) continue;
      ingerer(
        enCave: false,
        quantite: 1,
        nomVin: (t.wineName ?? '').trim().isNotEmpty ? t.wineName! : tr('Dégustation', 'Tasting'),
        producteur: t.producer,
        millesime: t.vintage,
        note: t.displayRating,
        wineType: t.wineType,
        paysBrut: t.country,
        regionBrute: t.region,
        appellationBrute: t.appellation,
      );
    }

    // Dispersion déterministe en spirale dorée pour les domaines partageant le même centre terroir.
    final parAncre = <String, List<_Accum>>{};
    for (final d in accDomaines.values) {
      final ancre = '${d.lon.toStringAsFixed(3)},${d.lat.toStringAsFixed(3)}';
      (parAncre[ancre] ??= []).add(d);
    }

    final domaines = <AtlasDomainePoint>[];
    const angleOr = 2.399963229728653; // ~137,5°
    for (final groupe in parAncre.values) {
      groupe.sort((a, b) => a.id.compareTo(b.id));
      for (var i = 0; i < groupe.length; i++) {
        final d = groupe[i];
        final meta = domaineMeta[d.id]!;
        var lon = d.lon;
        var lat = d.lat;
        if (groupe.length > 1) {
          final r = math.sqrt((i + 0.5) / groupe.length);
          final theta = i * angleOr;
          lon += meta.spreadLon * r * math.cos(theta);
          lat += meta.spreadLat * r * math.sin(theta);
        }
        final millesimes = d.millesimesCave.toList()..sort();
        d.vinsCave.sort((a, b) => b.quantite.compareTo(a.quantite));
        d.degustations.sort((a, b) => (b.note ?? 0).compareTo(a.note ?? 0));
        domaines.add(
          AtlasDomainePoint(
            id: d.id,
            nom: d.nom,
            appellation: meta.app,
            region: meta.reg,
            codePays: meta.cc,
            statut: d.statut,
            nbBouteillesCave: d.nbCave,
            nbDegustations: d.nbDegust,
            noteMoyenne: d.noteMoyenne,
            lon: lon,
            lat: lat,
            position: AtlasProjection.project(lon, lat),
            millesimesCave: millesimes,
            vinsCave: d.vinsCave.take(6).toList(),
            degustations: d.degustations.take(6).toList(),
          ),
        );
      }
    }

    return AtlasSnapshot(
      continents: {for (final e in accContinents.entries) e.key: e.value.finir()},
      pays: {for (final e in accPays.entries) e.key: e.value.finir()},
      regions: {for (final e in accRegions.entries) e.key: e.value.finir()},
      appellations: {for (final e in accAppellations.entries) e.key: e.value.finir()},
      domaines: domaines,
      polygonesHorsEu: polygonesHorsEu,
    );
  }

  /// Recherche rapide (insensible aux accents) sur tous les niveaux de « Mon Atlas » :
  /// territoires explorés en priorité, puis pays & 1 177 AOP européennes à découvrir.
  static List<AtlasRechercheResultat> rechercher({
    required String requete,
    required AtlasSnapshot snapshot,
    List<AtlasPaysGeom> paysGeoms = const [],
    List<AtlasAopGeom> aopEuGeoms = const [],
    int limite = 12,
  }) {
    final q = sansAccents(requete.trim()).replaceAll(RegExp(r'\s+'), ' ');
    if (q.length < 2) return const [];

    final candidats = <({AtlasRechercheResultat item, int score})>[];
    final vus = <String>{};

    int? scorer(String nom, {String? secondaire, required bool explore}) {
      final n = sansAccents(nom);
      final s = secondaire == null ? '' : sansAccents(secondaire);
      int base;
      if (n == q) {
        base = 100;
      } else if (n.startsWith(q)) {
        base = 80;
      } else if (n.contains(q)) {
        base = 55;
      } else if (s.contains(q)) {
        base = 35;
      } else {
        return null;
      }
      return base + (explore ? 40 : 0);
    }

    void ajouter(AtlasRechercheResultat item, int score) {
      final cle = '${item.niveau.name}:${item.id}';
      if (!vus.add(cle)) return;
      candidats.add((item: item, score: score));
    }

    // 1. Territoires explorés (pays, régions, appellations, domaines)
    for (final p in snapshot.pays.values) {
      final sc = scorer(p.nom, secondaire: p.sousTitre, explore: true);
      if (sc != null) {
        ajouter(
          AtlasRechercheResultat(
            id: p.id,
            nom: p.nom,
            sousTitre: p.sousTitre ?? p.niveau.libelleLong,
            niveau: AtlasGranularite.pays,
            statut: p.statut,
            centre: p.centre,
            selection: AtlasSelectionTerritoire(p),
          ),
          sc + 8,
        );
      }
    }
    for (final r in snapshot.regions.values) {
      final sc = scorer(r.nom, secondaire: r.sousTitre, explore: true);
      if (sc != null) {
        ajouter(
          AtlasRechercheResultat(
            id: r.id,
            nom: r.nom,
            sousTitre: r.sousTitre ?? r.niveau.libelleLong,
            niveau: AtlasGranularite.region,
            statut: r.statut,
            centre: r.centre,
            selection: AtlasSelectionTerritoire(r),
          ),
          sc + 10,
        );
      }
    }
    for (final a in snapshot.appellations.values) {
      final sc = scorer(a.nom, secondaire: a.sousTitre, explore: true);
      if (sc != null) {
        ajouter(
          AtlasRechercheResultat(
            id: a.id,
            nom: a.nom,
            sousTitre: a.sousTitre ?? a.niveau.libelleLong,
            niveau: AtlasGranularite.appellation,
            statut: a.statut,
            centre: a.centre,
            selection: AtlasSelectionTerritoire(a),
          ),
          sc + 12,
        );
      }
    }
    for (final d in snapshot.domaines) {
      final sous = [if (d.appellation != null) d.appellation!, if (d.region != null) d.region!].join(' · ');
      final sc = scorer(d.nom, secondaire: sous, explore: true);
      if (sc != null) {
        ajouter(
          AtlasRechercheResultat(
            id: d.id,
            nom: d.nom,
            sousTitre: sous.isEmpty ? AtlasGranularite.domaine.libelleLong : sous,
            niveau: AtlasGranularite.domaine,
            statut: d.statut,
            centre: d.position,
            selection: AtlasSelectionDomaine(d),
          ),
          sc + 14,
        );
      }
    }

    // 2. Pays, régions connues et 1 177 AOP européennes pas encore grattées
    for (final p in paysGeoms) {
      if (snapshot.pays.containsKey(p.code)) continue;
      final nom = Pays.nom(p.code);
      final sc = scorer(nom, secondaire: p.nomEn, explore: false);
      if (sc != null) {
        final c = AtlasProjection.project(p.lon, p.lat);
        ajouter(
          AtlasRechercheResultat(
            id: p.code,
            nom: nom,
            sousTitre: tr('Pays · À découvrir', 'Country · Unexplored'),
            niveau: AtlasGranularite.pays,
            statut: AtlasStatut.inexplore,
            centre: c,
            selection: AtlasSelectionTerritoire(AtlasTerritoireStats(
              id: p.code,
              niveau: AtlasGranularite.pays,
              nom: nom,
              statut: AtlasStatut.inexplore,
              nbBouteillesCave: 0,
              nbDegustations: 0,
              lon: p.lon,
              lat: p.lat,
              centre: c,
            )),
          ),
          sc,
        );
      }
    }
    for (final r in AtlasRegions.toutes) {
      if (snapshot.regions.containsKey(r.id)) continue;
      final sc = scorer(r.nomAffiche, secondaire: Pays.nom(r.codePays), explore: false);
      if (sc != null) {
        final c = AtlasProjection.project(r.lon, r.lat);
        ajouter(
          AtlasRechercheResultat(
            id: r.id,
            nom: r.nomAffiche,
            sousTitre: '${Pays.nom(r.codePays)} · ${tr('Région', 'Region')}',
            niveau: AtlasGranularite.region,
            statut: AtlasStatut.inexplore,
            centre: c,
            selection: AtlasSelectionTerritoire(AtlasTerritoireStats(
              id: r.id,
              niveau: AtlasGranularite.region,
              nom: r.nomAffiche,
              sousTitre: Pays.nom(r.codePays),
              statut: AtlasStatut.inexplore,
              nbBouteillesCave: 0,
              nbDegustations: 0,
              lon: r.lon,
              lat: r.lat,
              centre: c,
            )),
          ),
          sc + 2,
        );
      }
    }
    for (final a in aopEuGeoms) {
      if (snapshot.appellations.containsKey(a.id)) continue;
      final sc = scorer(a.nom, explore: false);
      if (sc != null) {
        final c = AtlasProjection.project(a.lon, a.lat);
        ajouter(
          AtlasRechercheResultat(
            id: a.id,
            nom: a.nom,
            sousTitre: '${Pays.nom(a.codePays)} · AOP',
            niveau: AtlasGranularite.appellation,
            statut: AtlasStatut.inexplore,
            centre: c,
            selection: AtlasSelectionTerritoire(AtlasTerritoireStats(
              id: a.id,
              niveau: AtlasGranularite.appellation,
              nom: a.nom,
              sousTitre: Pays.nom(a.codePays),
              statut: AtlasStatut.inexplore,
              nbBouteillesCave: 0,
              nbDegustations: 0,
              lon: a.lon,
              lat: a.lat,
              centre: c,
            )),
          ),
          sc + 1,
        );
      }
    }

    candidats.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      return cmp != 0 ? cmp : a.item.nom.compareTo(b.item.nom);
    });
    return [for (final c in candidats.take(limite)) c.item];
  }

  static bool _contientMotEntier(String texte, String terme) {
    if (texte == terme) return true;
    var pos = texte.indexOf(terme);
    while (pos >= 0) {
      final avantOk = pos == 0 || !_estAlnum(texte.codeUnitAt(pos - 1));
      final fin = pos + terme.length;
      final apresOk = fin == texte.length || !_estAlnum(texte.codeUnitAt(fin));
      if (avantOk && apresOk) return true;
      pos = texte.indexOf(terme, pos + 1);
    }
    return false;
  }

  static bool _estAlnum(int c) =>
      (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122);

  static List<Offset> _polygoneOrganique(String seedKey, double lon, double lat, double rx, double ry) {
    const n = 24;
    final seed = seedKey.hashCode & 0xFFFF;
    return [
      for (var i = 0; i < n; i++)
        () {
          final t = (i * 2.0 * math.pi) / n;
          final w = 1.0 + 0.14 * math.sin(3 * t + seed) + 0.06 * math.cos(5 * t - seed);
          return AtlasProjection.project(lon + rx * w * math.cos(t), lat + ry * w * math.sin(t));
        }(),
    ];
  }
}
