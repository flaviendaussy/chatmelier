import 'dart:math' as math;

import '../../../shared/utils/currency_helper.dart';
import '../../../shared/utils/langue.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/wine.dart';
import '../../journal/domain/tasting_entry.dart';
import '../domain/badge.dart';
import '../domain/fetes_calendrier.dart';
import 'badge_catalog.dart';

/// Évalue l'ensemble des 64 badges de Chatmelier côté client (aucune table SQL).
class BadgeEvaluator {
  BadgeEvaluator._();

  static final _faultNotesPattern = RegExp(
    r'bouchon|corked|\btca\b|mad[ée]ris|oxyd[ée]|oxidiz',
    caseSensitive: false,
  );

  static const Map<String, String> _countryAliases = {
    'fr': 'france',
    'france': 'france',
    'it': 'italy',
    'italie': 'italy',
    'italy': 'italy',
    'italia': 'italy',
    'es': 'spain',
    'espagne': 'spain',
    'spain': 'spain',
    'españa': 'spain',
    'espana': 'spain',
    'pt': 'portugal',
    'portugal': 'portugal',
    'de': 'germany',
    'allemagne': 'germany',
    'germany': 'germany',
    'deutschland': 'germany',
    'at': 'austria',
    'autriche': 'austria',
    'austria': 'austria',
    'ch': 'switzerland',
    'suisse': 'switzerland',
    'switzerland': 'switzerland',
    'us': 'usa',
    'usa': 'usa',
    'etats-unis': 'usa',
    'états-unis': 'usa',
    'united states': 'usa',
    'united states of america': 'usa',
    'ar': 'argentina',
    'argentine': 'argentina',
    'argentina': 'argentina',
    'cl': 'chile',
    'chili': 'chile',
    'chile': 'chile',
    'au': 'australia',
    'australie': 'australia',
    'australia': 'australia',
    'nz': 'new_zealand',
    'nouvelle-zelande': 'new_zealand',
    'nouvelle-zélande': 'new_zealand',
    'new zealand': 'new_zealand',
    'za': 'south_africa',
    'afrique du sud': 'south_africa',
    'south africa': 'south_africa',
    'lb': 'lebanon',
    'liban': 'lebanon',
    'lebanon': 'lebanon',
    'gr': 'greece',
    'grece': 'greece',
    'grèce': 'greece',
    'greece': 'greece',
    'hu': 'hungary',
    'hongrie': 'hungary',
    'hungary': 'hungary',
    'ge': 'georgia',
    'georgie': 'georgia',
    'géorgie': 'georgia',
    'georgia': 'georgia',
  };

  static String? normalizeCountry(String? raw) {
    final cleaned = (raw ?? '').trim().toLowerCase();
    if (cleaned.isEmpty || cleaned == 'unknown' || cleaned == 'inconnu') return null;
    return _countryAliases[cleaned] ?? cleaned;
  }

  static String? normalizeStyleBucket(String? rawType) {
    final t = (rawType ?? '').trim().toLowerCase();
    if (t.isEmpty) return null;
    if (t.contains('spark') || t.contains('efferv') || t.contains('champ') || t.contains('bulles')) {
      return 'sparkling';
    }
    if (t.contains('ros')) return 'rose';
    if (t.contains('dessert') ||
        t.contains('sweet') ||
        t.contains('moelleux') ||
        t.contains('liquoreux') ||
        t.contains('fortif') ||
        t.contains('porto') ||
        t.contains('spirit') ||
        t.contains('whisky') ||
        t.contains('rhum') ||
        t.contains('cognac')) {
      return 'sweet_or_spirit';
    }
    if (t.contains('white') || t.contains('blanc') || t.contains('orange')) return 'white';
    if (t.contains('red') || t.contains('rouge')) return 'red';
    return null;
  }

  static BadgeContributor _fromBottle(Bottle b, {String? subtitle}) {
    final w = b.wine;
    return BadgeContributor(
      id: b.id,
      name: (w?.name.trim().isNotEmpty ?? false) ? w!.name : tr('Bouteille en cave', 'Cellar bottle'),
      producer: w?.producer,
      vintage: w?.vintage,
      subtitle: subtitle ?? w?.region,
      isTasting: false,
    );
  }

  static BadgeContributor _fromTasting(TastingEntry t, {String? subtitle}) {
    return BadgeContributor(
      id: t.id,
      name: (t.wineName?.trim().isNotEmpty ?? false) ? t.wineName! : tr('Dégustation', 'Tasting'),
      producer: t.producer,
      vintage: t.vintage,
      subtitle: subtitle ?? t.region,
      rating: t.displayRating,
      isTasting: true,
    );
  }

  static final _grandCruPattern = RegExp(
    r'grand\s*cru|premier\s*cru|1er\s*cru|cru\s*class[ée]|gran\s*reserva|barolo|brunello',
    caseSensitive: false,
  );

  static bool _isGrandCru({String? classification, String? appellation, String? name}) {
    final text = '${classification ?? ''} ${appellation ?? ''} ${name ?? ''}';
    return _grandCruPattern.hasMatch(text);
  }

  static List<BadgeProgress> evaluate({
    required List<Bottle> bottles,
    required List<TastingEntry> tastings,
    int consultationsCount = 0,
    int localScanCount = 0,
    int scannedMenusCount = 0,
    int wishlistCount = 0,
    int? currentYear,
  }) {
    final year = currentYear ?? DateTime.now().year;
    final inCellar = [for (final b in bottles) if (b.isInCellar && b.quantity > 0) b];
    final bottlesById = {for (final b in bottles) b.id: b};

    // Pré-calcul une seule fois par famille (25 familles → 64 paliers).
    final countsByFamily = <String, int>{};
    final contributorsByFamily = <String, List<BadgeContributor>>{};

    void setFamily(String familyId, int count, List<BadgeContributor> items) {
      countsByFamily[familyId] = count;
      contributorsByFamily[familyId] = items;
    }

    // 1. cave_stock
    final totalStock = inCellar.fold<int>(0, (s, b) => s + b.quantity);
    setFamily('cave_stock', totalStock, [for (final b in inCellar.take(25)) _fromBottle(b)]);

    // 2. cave_scans
    final photoBottles = [for (final b in bottles) if ((b.photoUrl ?? '').startsWith('http')) b];
    final photoTastings = [for (final t in tastings) if (t.isExternal && (t.photoUrl ?? '').startsWith('http')) t];
    final estimatedScans = photoBottles.length + consultationsCount + photoTastings.length;
    setFamily(
      'cave_scans',
      math.max(localScanCount, estimatedScans),
      [
        for (final b in photoBottles.take(15)) _fromBottle(b),
        for (final t in photoTastings.take(10)) _fromTasting(t),
      ],
    );

    // 3. cave_rangement
    final placed = [for (final b in inCellar) if (b.hasLocation) b];
    final placedQty = placed.fold<int>(0, (s, b) => s + b.quantity);
    setFamily(
      'cave_rangement',
      placedQty,
      [for (final b in placed.take(25)) _fromBottle(b, subtitle: b.furnitureSlot ?? b.rack)],
    );

    // 4. cave_envies
    setFamily('cave_envies', wishlistCount, const []);

    // 5. cave_grands_formats
    final largeFormats = [for (final b in inCellar) if (b.sizeObject.volumeLiters > 0.75) b];
    setFamily(
      'cave_grands_formats',
      largeFormats.length,
      [for (final b in largeFormats.take(25)) _fromBottle(b, subtitle: b.sizeBadgeLabel)],
    );

    // 5. degust_carnet
    setFamily('degust_carnet', tastings.length, [for (final t in tastings.take(25)) _fromTasting(t)]);

    // 6. degust_excellence (note >= 9/10, vin sain)
    final topTastings = [
      for (final t in tastings)
        if (t.fault == null && t.displayRating != null && t.displayRating! >= 9.0) t,
    ];
    setFamily('degust_excellence', topTastings.length, [for (final t in topTastings.take(25)) _fromTasting(t)]);

    // 7. degust_perfection (note == 10/10, vin sain)
    final perfectTastings = [
      for (final t in tastings)
        if (t.fault == null && t.displayRating != null && t.displayRating! >= 10.0) t,
    ];
    setFamily('degust_perfection', perfectTastings.length, [for (final t in perfectTastings.take(25)) _fromTasting(t)]);

    // 8. degust_dehors (vins goûtés dehors + cartes de restaurant scannées)
    final externalTastings = [for (final t in tastings) if (t.isExternal) t];
    setFamily(
      'degust_dehors',
      externalTastings.length + scannedMenusCount,
      [for (final t in externalTastings.take(25)) _fromTasting(t, subtitle: t.locationName ?? t.region)],
    );

    // 10. degust_convive
    final sharedTastings = [for (final t in tastings) if (t.coTasters.isNotEmpty) t];
    final giftedBottles = [for (final b in bottles) if (b.isGifted || (b.giftedQuantity ?? 0) > 0) b];
    setFamily(
      'degust_convive',
      sharedTastings.length + giftedBottles.length,
      [
        for (final t in sharedTastings.take(15)) _fromTasting(t, subtitle: t.coTasters.join(', ')),
        for (final b in giftedBottles.take(10)) _fromBottle(b, subtitle: b.giftedTo),
      ],
    );

    // 11. degust_aveugle
    final blindTastings = [for (final t in tastings) if (t.isBlind) t];
    setFamily('degust_aveugle', blindTastings.length, [for (final t in blindTastings.take(25)) _fromTasting(t)]);

    // 12. explo_pays
    final countries = <String>{};
    final countryItems = <BadgeContributor>[];
    for (final b in bottles) {
      final c = normalizeCountry(b.wine?.country);
      if (c != null && countries.add(c)) countryItems.add(_fromBottle(b, subtitle: b.wine?.country));
    }
    for (final t in tastings) {
      final c = normalizeCountry(t.country);
      if (c != null && countries.add(c)) countryItems.add(_fromTasting(t, subtitle: t.country));
    }
    setFamily('explo_pays', countries.length, countryItems.take(25).toList());

    // 13. explo_regions
    final regions = <String>{};
    final regionItems = <BadgeContributor>[];
    void collectRegion(String? raw, BadgeContributor Function(String) make) {
      final cleaned = (raw ?? '').trim();
      final key = cleaned.toLowerCase();
      if (key.length < 2 || key == 'unknown' || key == 'inconnu') return;
      if (regions.add(key)) regionItems.add(make(cleaned));
    }

    for (final b in bottles) {
      collectRegion(b.wine?.region, (label) => _fromBottle(b, subtitle: label));
    }
    for (final t in tastings) {
      collectRegion(t.region, (label) => _fromTasting(t, subtitle: label));
    }
    setFamily('explo_regions', regions.length, regionItems.take(25).toList());

    // 11. explo_cepages
    final grapes = <String>{};
    final grapeItems = <BadgeContributor>[];
    void collectGrape(String raw, BadgeContributor Function(String) make) {
      final cleaned = raw.trim().toLowerCase();
      if (cleaned.length < 2) return;
      if (grapes.add(cleaned)) grapeItems.add(make(raw.trim()));
    }

    for (final b in bottles) {
      for (final g in b.wine?.grapes ?? const <Grape>[]) {
        collectGrape(g.name, (label) => _fromBottle(b, subtitle: label));
      }
    }
    for (final t in tastings) {
      for (final g in t.grapes) {
        collectGrape(g.name, (label) => _fromTasting(t, subtitle: label));
      }
      for (final name in t.cepages) {
        collectGrape(name, (label) => _fromTasting(t, subtitle: label));
      }
    }
    setFamily('explo_cepages', grapes.length, grapeItems.take(25).toList());

    // 12. explo_vieux (âge maximal d'un millésime)
    var maxAge = 0;
    final oldItems = <BadgeContributor>[];
    for (final b in bottles) {
      final v = b.wine?.vintage;
      if (v != null && v >= 1900 && v <= year) {
        final age = year - v;
        if (age > maxAge) maxAge = age;
        if (age >= 5) oldItems.add(_fromBottle(b, subtitle: '$v'));
      }
    }
    for (final t in tastings) {
      final v = t.vintage;
      if (v != null && v >= 1900 && v <= year) {
        final age = year - v;
        if (age > maxAge) maxAge = age;
        if (age >= 5) oldItems.add(_fromTasting(t, subtitle: '$v'));
      }
    }
    setFamily('explo_vieux', maxAge, oldItems.take(25).toList());

    // 13. explo_palette (styles distincts)
    final styles = <String>{};
    final styleItems = <BadgeContributor>[];
    for (final b in bottles) {
      final s = normalizeStyleBucket(b.wine?.type);
      if (s != null && styles.add(s)) styleItems.add(_fromBottle(b));
    }
    for (final t in tastings) {
      final s = normalizeStyleBucket(t.wineType);
      if (s != null && styles.add(s)) styleItems.add(_fromTasting(t));
    }
    setFamily('explo_palette', styles.length, styleItems);

    // 14. explo_apogee (bouteilles de cave bues en pleine apogée)
    final atPeakSeen = <String>{};
    final atPeakItems = <BadgeContributor>[];
    for (final b in bottles) {
      final w = b.wine;
      if (!b.isConsumed || w == null || w.sansFenetreDeGarde) continue;
      final checkYear = b.consumedAt?.year ?? year;
      if (b.statutEn(checkYear) == DrinkWindowStatus.inPeak && atPeakSeen.add(b.id)) {
        atPeakItems.add(_fromBottle(b));
      }
    }
    for (final t in tastings) {
      if (t.isExternal || t.bottleId == null) continue;
      final b = bottlesById[t.bottleId!];
      final w = b?.wine;
      if (b == null || w == null || w.sansFenetreDeGarde) continue;
      if (b.statutEn(t.consumedAt.year) == DrinkWindowStatus.inPeak && atPeakSeen.add(b.id)) {
        atPeakItems.add(_fromTasting(t));
      }
    }
    setFamily('explo_apogee', atPeakItems.length, atPeakItems.take(25).toList());

    // 18. explo_grands_crus
    final grandCruItems = <BadgeContributor>[];
    final grandCruWineIds = <String>{};
    for (final b in bottles) {
      final w = b.wine;
      if (w != null && _isGrandCru(classification: w.classification, appellation: w.appellation, name: w.name)) {
        final key = b.wineId.isNotEmpty ? b.wineId : b.id;
        if (grandCruWineIds.add(key)) grandCruItems.add(_fromBottle(b, subtitle: w.classification ?? w.appellation));
      }
    }
    for (final t in tastings) {
      if (_isGrandCru(classification: t.classification, appellation: t.appellation, name: t.wineName)) {
        final key = t.wineId.isNotEmpty ? t.wineId : t.id;
        if (grandCruWineIds.add(key)) grandCruItems.add(_fromTasting(t, subtitle: t.classification ?? t.appellation));
      }
    }
    setFamily('explo_grands_crus', grandCruItems.length, grandCruItems.take(25).toList());

    // 19. explo_bulles
    final sparklingItems = <BadgeContributor>[];
    final sparklingIds = <String>{};
    for (final b in bottles) {
      if (normalizeStyleBucket(b.wine?.type) == 'sparkling') {
        final key = b.wineId.isNotEmpty ? b.wineId : b.id;
        if (sparklingIds.add(key)) sparklingItems.add(_fromBottle(b));
      }
    }
    for (final t in tastings) {
      if (normalizeStyleBucket(t.wineType) == 'sparkling') {
        final key = t.wineId.isNotEmpty ? t.wineId : t.id;
        if (sparklingIds.add(key)) sparklingItems.add(_fromTasting(t));
      }
    }
    setFamily('explo_bulles', sparklingItems.length, sparklingItems.take(25).toList());

    // 14. neg_piquette (< 5 €)
    var cheapCount = 0;
    final cheapItems = <BadgeContributor>[];
    for (final b in bottles) {
      final p = b.purchasePrice;
      if (p != null && p > 0 && p < 5.0) {
        cheapCount += b.quantity > 0 ? b.quantity : 1;
        cheapItems.add(_fromBottle(b, subtitle: CurrencyHelper.formatPrice(p, currency: b.currency, decimals: 2)));
      }
    }
    setFamily('neg_piquette', cheapCount, cheapItems.take(25).toList());

    // 15. neg_fiasco (note <= 3.5/10)
    final badTastings = [
      for (final t in tastings)
        if (t.displayRating != null && t.displayRating! <= 3.5) t,
    ];
    setFamily('neg_fiasco', badTastings.length, [for (final t in badTastings.take(25)) _fromTasting(t)]);

    // 16. neg_bouchonne (défaut déclaré ou mention bouchon/oxydation)
    final faultyTastings = [
      for (final t in tastings)
        if (t.fault != null || _faultNotesPattern.hasMatch(t.tastingNotes ?? '')) t,
    ];
    setFamily('neg_bouchonne', faultyTastings.length, [for (final t in faultyTastings.take(25)) _fromTasting(t)]);

    // 17. neg_vinaigre (apogée dépassée)
    final pastPeakItems = <BadgeContributor>[];
    for (final b in bottles) {
      final w = b.wine;
      if (w == null || w.sansFenetreDeGarde) continue;
      final checkYear = b.isConsumed ? (b.consumedAt?.year ?? year) : year;
      if (b.statutEn(checkYear) == DrinkWindowStatus.pastPeak) {
        pastPeakItems.add(_fromBottle(b));
      }
    }
    setFamily('neg_vinaigre', pastPeakItems.length, pastPeakItems.take(25).toList());

    // 18. neg_impatient (bouteille de cave bue avant l'ouverture de sa fenêtre de garde)
    final tooEarlySeen = <String>{};
    final tooEarlyItems = <BadgeContributor>[];
    for (final b in bottles) {
      final w = b.wine;
      if (!b.isConsumed || w == null || w.sansFenetreDeGarde) continue;
      final checkYear = b.consumedAt?.year ?? year;
      if (b.statutEn(checkYear) == DrinkWindowStatus.tooYoung && tooEarlySeen.add(b.id)) {
        tooEarlyItems.add(_fromBottle(b));
      }
    }
    for (final t in tastings) {
      if (t.isExternal || t.bottleId == null) continue;
      final b = bottlesById[t.bottleId!];
      final w = b?.wine;
      if (b == null || w == null || w.sansFenetreDeGarde) continue;
      if (b.statutEn(t.consumedAt.year) == DrinkWindowStatus.tooYoung && tooEarlySeen.add(b.id)) {
        tooEarlyItems.add(_fromTasting(t));
      }
    }
    setFamily('neg_impatient', tooEarlyItems.length, tooEarlyItems.take(25).toList());

    // 25. neg_plantage (Chatmelier annonçait >= 75 %, noté <= 4.5/10 sur un vin sain)
    final sommelierMisses = [
      for (final t in tastings)
        if (t.fault == null &&
            t.predictedMatchScore != null &&
            t.predictedMatchScore! >= 75.0 &&
            t.displayRating != null &&
            t.displayRating! <= 4.5)
          t,
    ];
    setFamily('neg_plantage', sommelierMisses.length, [for (final t in sommelierMisses.take(25)) _fromTasting(t)]);

    // 26–31. Fêtes & Saisons (Noël, Nouvel An, Saint-Valentin, Pâques, Halloween, Beaujolais Nouveau)
    final fetesItems = <String, List<BadgeContributor>>{
      FetesCalendrier.noel: [],
      FetesCalendrier.nouvelAn: [],
      FetesCalendrier.saintValentin: [],
      FetesCalendrier.paques: [],
      FetesCalendrier.halloween: [],
      FetesCalendrier.beaujolais: [],
    };
    for (final t in tastings) {
      for (final fam in FetesCalendrier.famillesPourDate(t.consumedAt)) {
        fetesItems[fam]?.add(_fromTasting(t));
      }
      final linkedWine = t.bottleId != null ? bottlesById[t.bottleId!]?.wine : null;
      final estBeaujolais = FetesCalendrier.estBeaujolaisNouveau(
            nom: t.wineName,
            producteur: t.producer,
            appellation: t.appellation,
            region: t.region,
            cuvee: t.cuveeParcel,
            classification: t.classification,
          ) ||
          (linkedWine != null &&
              FetesCalendrier.estBeaujolaisNouveau(
                nom: linkedWine.name,
                producteur: linkedWine.producer,
                appellation: linkedWine.appellation,
                region: linkedWine.region,
                cuvee: linkedWine.cuveeParcel,
                classification: linkedWine.classification,
              ));
      if (estBeaujolais) {
        fetesItems[FetesCalendrier.beaujolais]?.add(_fromTasting(t));
      }
    }
    for (final entry in fetesItems.entries) {
      setFamily(entry.key, entry.value.length, entry.value.take(25).toList());
    }

    return [
      for (final badge in BadgeCatalog.allBadges)
        BadgeProgress(
          badge: badge,
          currentCount: countsByFamily[badge.familyId] ?? 0,
          contributors: contributorsByFamily[badge.familyId] ?? const [],
        ),
    ];
  }

  /// Regroupe les 64 badges évalués en 25 familles ordonnées (1 médaillon par famille).
  static List<BadgeFamilyProgress> groupByFamily(List<BadgeProgress> all) {
    final map = <String, List<BadgeProgress>>{};
    for (final bp in all) {
      map.putIfAbsent(bp.badge.familyId, () => []).add(bp);
    }
    return [
      for (final id in BadgeCatalog.familyIds)
        if (map[id] case final tiers? when tiers.isNotEmpty)
          BadgeFamilyProgress(familyId: id, tiers: tiers),
    ];
  }
}
