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
        final norm = sansAccents((brut ?? '').trim()).replaceAll(RegExp(r'\s+'), ' ');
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
        // 3. Recherche par inclusion la plus longue dans le pays (ex. « Pauillac Grand Cru Classé » → « Pauillac »)
        final liste = codePays != null ? (aopParPays[codePays] ?? const <AtlasAopGeom>[]) : aopEuGeoms;
        AtlasAopGeom? meilleur;
        var meilleurLen = 0;
        for (final cand in liste) {
          if (cand.nomNorm.length < 4) continue;
          if ((norm.contains(cand.nomNorm) || cand.nomNorm == sansPrefixe) && cand.nomNorm.length > meilleurLen) {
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

    // Ingestion de la cave (bouteilles actives uniquement)
    for (final b in bottles) {
      if (!b.isInCellar || b.quantity <= 0 || b.wine == null) continue;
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
